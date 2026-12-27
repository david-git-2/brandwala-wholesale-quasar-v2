-- AR collect + allocate must be one transaction (task 132).
BEGIN;

SELECT plan(5);

CREATE TEMP TABLE cap_ctx (
  tenant_id bigint,
  cust_prof_id bigint,
  bill_id bigint,
  lot_id bigint
);

DO $$
DECLARE
  v_ctx jsonb;
  v_tenant bigint;
  v_cust bigint;
  v_lot bigint;
  v_bill bigint;
BEGIN
  v_ctx := public._test_money_kernel_bootstrap();
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  v_cust := (v_ctx ->> 'customer_profile_id')::bigint;
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant);

  v_lot := public.fn_provision_kernel_cashbook_currency(v_tenant, v_cust, 'BDT', 'main', 1);
  v_bill := public._test_issue_ar_bill(v_tenant, v_cust, 100.0000, 'CAP-AR-100');

  INSERT INTO cap_ctx VALUES (v_tenant, v_cust, v_bill, v_lot);
END;
$$;

-- Happy path: due goes to 0 and lot is not left with extra collect cash
DO $$
DECLARE
  c cap_ctx;
  v_due numeric;
  v_lot numeric;
  v_res jsonb;
BEGIN
  SELECT * INTO c FROM cap_ctx;
  v_res := public.rpc_collect_and_pay_bills(
    c.tenant_id, c.cust_prof_id, 100.0000,
    jsonb_build_array(jsonb_build_object('bill_id', c.bill_id, 'amount', 100.0000)),
    'BDT', c.lot_id, NULL, NULL, '{}'::jsonb, '{}'::jsonb, 'cap-happy-1'
  );
  IF v_res IS NULL OR (v_res ->> 'pays_id') IS NULL THEN
    RAISE EXCEPTION 'collect+pay returned %', v_res;
  END IF;
  SELECT due_amount INTO v_due FROM money_kernel.bills WHERE id = c.bill_id;
  SELECT amount INTO v_lot FROM money_kernel.cash_bundles WHERE id = c.lot_id;
  IF v_due <> 0 OR v_lot <> 0 THEN
    RAISE EXCEPTION 'after collect+pay due=% lot=% res=%', v_due, v_lot, v_res;
  END IF;
END;
$$;

SELECT pass('collect+pay posts due=0 and does not leave extra lot cash');

-- Retry same key does not double-deposit
SELECT is(
  (
    SELECT count(*)::int
      FROM cap_ctx c
      JOIN money_kernel.pays p ON p.tenant_id = c.tenant_id
     WHERE p.idempotency_key IN ('cap-happy-1', 'cap-happy-1-collect')
       AND p.status = 'posted'
  ),
  2,
  'one deposit pays and one payment pays for the collect key'
);

DO $$
DECLARE
  c cap_ctx;
  v_bill bigint;
  v_lot_before numeric;
  v_lot_after numeric;
  v_due numeric;
BEGIN
  SELECT * INTO c FROM cap_ctx;
  v_bill := public._test_issue_ar_bill(c.tenant_id, c.cust_prof_id, 40.0000, 'CAP-AR-40');
  SELECT amount INTO v_lot_before FROM money_kernel.cash_bundles WHERE id = c.lot_id;

  BEGIN
    PERFORM public.rpc_collect_and_pay_bills(
      c.tenant_id, c.cust_prof_id, 80.0000,
      jsonb_build_array(jsonb_build_object('bill_id', v_bill, 'amount', 80.0000)),
      'BDT', c.lot_id, NULL, NULL, '{}'::jsonb, '{}'::jsonb, 'cap-overdue-1'
    );
    RAISE EXCEPTION 'over-due collect+pay was allowed';
  EXCEPTION
    WHEN OTHERS THEN
      IF SQLERRM ILIKE '%over-due collect+pay was allowed%' THEN RAISE; END IF;
  END;

  SELECT amount INTO v_lot_after FROM money_kernel.cash_bundles WHERE id = c.lot_id;
  SELECT due_amount INTO v_due FROM money_kernel.bills WHERE id = v_bill;
  IF v_lot_after <> v_lot_before THEN
    RAISE EXCEPTION 'failed pay left extra lot cash: % -> %', v_lot_before, v_lot_after;
  END IF;
  IF v_due <> 40.0000 THEN
    RAISE EXCEPTION 'failed pay changed bill due to %', v_due;
  END IF;
END;
$$;

SELECT pass('failed pay after collect rolls back lot cash and bill due');

-- Replay does not add a second deposit
SELECT is(
  (
    SELECT (public.rpc_collect_and_pay_bills(
      c.tenant_id, c.cust_prof_id, 100.0000,
      jsonb_build_array(jsonb_build_object('bill_id', c.bill_id, 'amount', 100.0000)),
      'BDT', c.lot_id, NULL, NULL, '{}'::jsonb, '{}'::jsonb, 'cap-happy-1'
    ) ->> 'idempotent')::boolean
    FROM cap_ctx c
  ),
  true,
  'retry of collect+pay is idempotent'
);

-- Foreign-currency AP bill (proxy_purchase_ap) collect+pay registers books_rate on bundle, pays, settlement, and bill meta
DO $$
DECLARE
  c cap_ctx;
  v_fx_bill bigint;
  v_res jsonb;
  v_pay_rate numeric;
  v_bundle_rate numeric;
  v_alloc_books numeric;
  v_bill_meta_rate numeric;
  v_view_rate numeric;
BEGIN
  SELECT * INTO c FROM cap_ctx;

  INSERT INTO money_kernel.bills (
    tenant_id, kind, status, invoice_no, invoice_date,
    from_profile_id, to_profile_id, counterparty_profile_id,
    currency_code, total_amount, paid_amount, due_amount,
    source_type, meta
  ) VALUES (
    c.tenant_id, 'proxy_purchase_ap', 'issued', 'AP-PP-TEST-FX-1', current_date,
    c.cust_prof_id, c.cust_prof_id, c.cust_prof_id,
    'GBP', 35.9900, 0.0000, 35.9900,
    'proxy_purchase', '{"pp_store_host":"shop.mango.com"}'::jsonb
  ) RETURNING id INTO v_fx_bill;

  v_res := public.rpc_collect_and_pay_bills(
    c.tenant_id,
    c.cust_prof_id,
    35.9900,
    jsonb_build_array(jsonb_build_object('bill_id', v_fx_bill, 'amount', 35.9900)),
    'GBP',
    NULL,
    NULL,
    NULL,
    '{}'::jsonb,
    '{"source":"bill_pay_add_money"}'::jsonb,
    'cap-fx-166',
    35.9900,
    'main',
    166.000000
  );

  SELECT books_rate INTO v_pay_rate
    FROM money_kernel.pays WHERE id = (v_res ->> 'pays_id')::bigint;
  SELECT books_rate INTO v_bundle_rate
    FROM money_kernel.cash_bundles WHERE id = (v_res ->> 'cash_bundle_id')::bigint;
  SELECT allocated_books_amount INTO v_alloc_books
    FROM money_kernel.bill_settlements WHERE bill_id = v_fx_bill AND pays_id = (v_res ->> 'pays_id')::bigint;
  SELECT (meta ->> 'books_exchange_rate')::numeric INTO v_bill_meta_rate
    FROM money_kernel.bills WHERE id = v_fx_bill;
  SELECT books_exchange_rate INTO v_view_rate
    FROM public.bills WHERE id = v_fx_bill;

  IF v_pay_rate <> 166 OR v_bundle_rate <> 166 OR v_alloc_books <> 5974.34 OR v_bill_meta_rate <> 166 OR v_view_rate <> 166 THEN
    RAISE EXCEPTION 'FX rate not persisted: pay=% bundle=% alloc_books=% bill_meta=% view=%',
      v_pay_rate, v_bundle_rate, v_alloc_books, v_bill_meta_rate, v_view_rate;
  END IF;
END;
$$;

SELECT pass('foreign-currency collect+pay registers books_rate across bundle, pay, settlement, and bill meta');

SELECT * FROM finish();
ROLLBACK;
