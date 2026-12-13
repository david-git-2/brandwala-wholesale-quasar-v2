-- Task #137: AR collect must not leave lot cash when pay is denied (due 0 / wrong pot).
-- One-step rpc_collect_and_pay_bills rolls back the deposit with the failed pay.
BEGIN;

SELECT plan(3);

CREATE TEMP TABLE torn_ctx (
  tenant_id bigint,
  cust_prof_id bigint,
  other_prof_id bigint,
  lot_id bigint,
  other_lot_id bigint
);

DO $$
DECLARE
  v_ctx jsonb;
  v_tenant bigint;
  v_cust bigint;
  v_other bigint;
  v_lot bigint;
  v_other_lot bigint;
BEGIN
  v_ctx := public._test_money_kernel_bootstrap();
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  v_cust := (v_ctx ->> 'customer_profile_id')::bigint;
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant);

  v_other := public.upsert_profile_for_party(
    v_tenant, 'customer'::public.profile_party_type, v_tenant * 1000 + 137,
    'Torn Other Cust', NULL, NULL, '+880', NULL, false, NULL, true, NULL
  );

  v_lot := public.fn_provision_kernel_cashbook_currency(v_tenant, v_cust, 'BDT', 'main', 1);
  v_other_lot := public.fn_provision_kernel_cashbook_currency(v_tenant, v_other, 'BDT', 'main', 1);

  INSERT INTO torn_ctx VALUES (v_tenant, v_cust, v_other, v_lot, v_other_lot);
END;
$$;

-- Happy-path AR collect still pays the bill (due and lot move together)
DO $$
DECLARE
  c torn_ctx;
  v_bill bigint;
  v_due numeric;
  v_lot numeric;
  v_res jsonb;
BEGIN
  SELECT * INTO c FROM torn_ctx;
  v_bill := public._test_issue_ar_bill(c.tenant_id, c.cust_prof_id, 80.0000, 'TORN-HAPPY-80');

  v_res := public.rpc_collect_and_pay_bills(
    c.tenant_id, c.cust_prof_id, 80.0000,
    jsonb_build_array(jsonb_build_object('bill_id', v_bill, 'amount', 80.0000)),
    'BDT', c.lot_id, NULL, NULL, '{}'::jsonb, '{}'::jsonb, 'torn-happy-1'
  );
  PERFORM money_kernel.flush_deferred_pays();

  IF v_res IS NULL OR (v_res ->> 'pays_id') IS NULL THEN
    RAISE EXCEPTION 'happy collect+pay returned %', v_res;
  END IF;
  SELECT due_amount INTO v_due FROM money_kernel.bills WHERE id = v_bill;
  SELECT amount INTO v_lot FROM money_kernel.cash_bundles WHERE id = c.lot_id;
  IF v_due <> 0 OR v_lot <> 0 THEN
    RAISE EXCEPTION 'happy collect due=% lot=%', v_due, v_lot;
  END IF;
END;
$$;

SELECT pass('happy-path collect+pay sets due=0 and does not leave extra lot cash');

-- Pay denied because due is 0: deposit must not stay on the lot
DO $$
DECLARE
  c torn_ctx;
  v_bill bigint;
  v_lot_before numeric;
  v_lot_after numeric;
  v_due numeric;
BEGIN
  SELECT * INTO c FROM torn_ctx;
  v_bill := public._test_issue_ar_bill(c.tenant_id, c.cust_prof_id, 50.0000, 'TORN-DUE0-50');
  PERFORM public.rpc_collect_and_pay_bills(
    c.tenant_id, c.cust_prof_id, 50.0000,
    jsonb_build_array(jsonb_build_object('bill_id', v_bill, 'amount', 50.0000)),
    'BDT', c.lot_id, NULL, NULL, '{}'::jsonb, '{}'::jsonb, 'torn-due0-pay'
  );
  PERFORM money_kernel.flush_deferred_pays();
  SELECT amount INTO v_lot_before FROM money_kernel.cash_bundles WHERE id = c.lot_id;

  BEGIN
    PERFORM public.rpc_collect_and_pay_bills(
      c.tenant_id, c.cust_prof_id, 50.0000,
      jsonb_build_array(jsonb_build_object('bill_id', v_bill, 'amount', 50.0000)),
      'BDT', c.lot_id, NULL, NULL, '{}'::jsonb, '{}'::jsonb, 'torn-due0-retry'
    );
    RAISE EXCEPTION 'collect+pay on due-0 bill was allowed';
  EXCEPTION
    WHEN OTHERS THEN
      IF SQLERRM ILIKE '%collect+pay on due-0 bill was allowed%' THEN RAISE; END IF;
  END;

  SELECT amount INTO v_lot_after FROM money_kernel.cash_bundles WHERE id = c.lot_id;
  SELECT due_amount INTO v_due FROM money_kernel.bills WHERE id = v_bill;
  IF v_lot_after <> v_lot_before THEN
    RAISE EXCEPTION 'due-0 collect left lot cash % -> %', v_lot_before, v_lot_after;
  END IF;
  IF v_due <> 0 THEN
    RAISE EXCEPTION 'due-0 collect changed due to %', v_due;
  END IF;
END;
$$;

SELECT pass('due-0 collect+pay rolls back deposit; lot cash unchanged');

-- Pay denied because the from lot is another party: deposit must not stay
DO $$
DECLARE
  c torn_ctx;
  v_bill bigint;
  v_lot_before numeric;
  v_lot_after numeric;
  v_other_before numeric;
  v_other_after numeric;
  v_due numeric;
BEGIN
  SELECT * INTO c FROM torn_ctx;
  v_bill := public._test_issue_ar_bill(c.tenant_id, c.cust_prof_id, 25.0000, 'TORN-WRONG-POT');
  SELECT amount INTO v_lot_before FROM money_kernel.cash_bundles WHERE id = c.lot_id;
  SELECT amount INTO v_other_before FROM money_kernel.cash_bundles WHERE id = c.other_lot_id;

  BEGIN
    PERFORM public.rpc_collect_and_pay_bills(
      c.tenant_id, c.cust_prof_id, 25.0000,
      jsonb_build_array(jsonb_build_object('bill_id', v_bill, 'amount', 25.0000)),
      'BDT', c.other_lot_id, NULL, NULL, '{}'::jsonb, '{}'::jsonb, 'torn-wrong-pot'
    );
    RAISE EXCEPTION 'collect+pay with foreign lot was allowed';
  EXCEPTION
    WHEN OTHERS THEN
      IF SQLERRM ILIKE '%collect+pay with foreign lot was allowed%' THEN RAISE; END IF;
  END;

  SELECT amount INTO v_lot_after FROM money_kernel.cash_bundles WHERE id = c.lot_id;
  SELECT amount INTO v_other_after FROM money_kernel.cash_bundles WHERE id = c.other_lot_id;
  SELECT due_amount INTO v_due FROM money_kernel.bills WHERE id = v_bill;
  IF v_lot_after <> v_lot_before OR v_other_after <> v_other_before THEN
    RAISE EXCEPTION 'wrong-pot collect left cash payer %->% other %->%',
      v_lot_before, v_lot_after, v_other_before, v_other_after;
  END IF;
  IF v_due <> 25.0000 THEN
    RAISE EXCEPTION 'wrong-pot collect changed due to %', v_due;
  END IF;
END;
$$;

SELECT pass('wrong-pot collect+pay rolls back; neither lot nor due changes');

SELECT * FROM finish();
ROLLBACK;
