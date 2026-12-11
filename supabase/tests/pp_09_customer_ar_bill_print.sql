-- Phase 9: Customer Portal AR Bill Print Preview RPC
-- Verifies customer group scoping, cross-group rejection, and exclusion of internal supplier/cost fields.

BEGIN;

SELECT plan(7);

DO $$
DECLARE
  v_ctx jsonb;
  v_tenant_id bigint;
  v_cust_group_id bigint;
  v_cust_profile_id bigint;
  v_other_group_id bigint;
  v_other_profile_id bigint;

  v_req_id bigint;
  v_line_id bigint;
  v_bill_id bigint;
  v_other_bill_id bigint;
  v_res jsonb;
  v_other_rejected boolean := false;
  v_anon_rejected boolean := false;
BEGIN
  v_ctx := public._test_pp_bootstrap();
  v_tenant_id := (v_ctx ->> 'tenant_id')::bigint;
  v_cust_group_id := (v_ctx ->> 'customer_group_id')::bigint;

  SELECT profile_id INTO v_cust_profile_id
  FROM public.pp_people_group
  WHERE id = v_cust_group_id;

  -- Create another customer group + profile via RPC
  PERFORM public._test_pp_auth_staff();
  v_other_group_id := (public.create_pp_people_group(v_tenant_id, 'Other Customer Group', 'customer', 10) ->> 'id')::bigint;
  SELECT profile_id INTO v_other_profile_id
  FROM public.pp_people_group
  WHERE id = v_other_group_id;

  -- Create request + order line as customer
  PERFORM public._test_pp_auth_customer();
  v_req_id := (public.create_pp_purchase_request_draft(v_tenant_id) ->> 'id')::bigint;
  v_line_id := (public.add_pp_order_line(v_tenant_id, v_req_id, 'https://zara.com/coat', 2, 'Wool Coat') ->> 'id')::bigint;

  RESET ROLE;
  UPDATE public.pp_order_lines
  SET unit_price = 50, currency_code = 'GBP'
  WHERE id = v_line_id;

  -- Create an AR bill for this customer group and one for the other group
  INSERT INTO money_kernel.bills (
    tenant_id, kind, status, invoice_no, invoice_date, currency_code,
    total_amount, paid_amount, due_amount, counterparty_profile_id, meta
  ) VALUES (
    v_tenant_id, 'proxy_purchase_ar', 'draft', 'AR-PRINT-001', current_date, 'BDT',
    18000, 0, 18000, v_cust_profile_id,
    jsonb_build_object(
      'pp_customer_group_id', v_cust_group_id,
      'pp_store_host', 'zara.com',
      'pp_origin_order_number', 'ORD-900',
      'txn_currency_code', 'GBP',
      'books_exchange_rate', 150,
      'profit_pct', 20,
      'shipping_fee', 10
    )
  ) RETURNING id INTO v_bill_id;

  INSERT INTO money_kernel.bill_lines (
    tenant_id, bill_id, line_no, description, quantity, unit_price, line_total, source_entity, source_id
  ) VALUES (
    v_tenant_id, v_bill_id, 1, 'Wool Coat', 2, 50, 100, 'public.pp_order_lines', v_line_id::text
  );

  UPDATE money_kernel.bills SET status = 'issued' WHERE id = v_bill_id;

  INSERT INTO money_kernel.bills (
    tenant_id, kind, status, invoice_no, invoice_date, currency_code,
    total_amount, paid_amount, due_amount, counterparty_profile_id, meta
  ) VALUES (
    v_tenant_id, 'proxy_purchase_ar', 'issued', 'AR-OTHER-001', current_date, 'BDT',
    5000, 0, 5000, v_other_profile_id,
    jsonb_build_object('pp_customer_group_id', v_other_group_id)
  ) RETURNING id INTO v_other_bill_id;

  -- Test anon rejection (clear JWT claims + switch to anon role)
  PERFORM set_config('request.jwt.claims', '{}', true);
  SET LOCAL role = 'anon';
  BEGIN
    PERFORM public.get_pp_ar_bill_for_customer_print(v_tenant_id, v_bill_id);
  EXCEPTION WHEN OTHERS THEN
    v_anon_rejected := true;
  END;

  -- Test as customer
  RESET ROLE;
  PERFORM public._test_pp_auth_customer();
  v_res := public.get_pp_ar_bill_for_customer_print(v_tenant_id, v_bill_id);

  -- Test cross-group rejection
  BEGIN
    PERFORM public.get_pp_ar_bill_for_customer_print(v_tenant_id, v_other_bill_id);
  EXCEPTION WHEN SQLSTATE 'P0002' THEN
    v_other_rejected := true;
  END;

  CREATE TEMP TABLE pg_temp.print_check ON COMMIT DROP AS
  SELECT
    (v_res -> 'bill' ->> 'invoice_no') AS invoice_no,
    jsonb_array_length(v_res -> 'lines') AS line_count,
    (v_res ? 'ap_extras_summary') AS has_ap_extras,
    (v_res ? 'candidates') AS has_candidates,
    ((v_res -> 'lines' -> 0) ? 'purchase_batches') AS has_batches,
    ((v_res -> 'lines' -> 0) ? 'supplier_group_name') AS has_supplier_name,
    v_other_rejected AS other_rejected,
    v_anon_rejected AS anon_rejected;
END;
$$;

SELECT is((SELECT invoice_no FROM pg_temp.print_check), 'AR-PRINT-001', 'Customer print RPC returns bill header');
SELECT is((SELECT line_count FROM pg_temp.print_check), 1, 'Customer print RPC returns billed order line');
SELECT is((SELECT has_ap_extras FROM pg_temp.print_check), false, 'Customer print RPC excludes ap_extras_summary');
SELECT is((SELECT has_candidates FROM pg_temp.print_check), false, 'Customer print RPC excludes candidates');
SELECT is((SELECT has_batches OR has_supplier_name FROM pg_temp.print_check), false, 'Customer print RPC excludes purchase_batches and supplier_group_name');
SELECT is((SELECT other_rejected FROM pg_temp.print_check), true, 'Customer print RPC rejects bills from other customer groups');
SELECT is((SELECT anon_rejected FROM pg_temp.print_check), true, 'Customer print RPC rejects anon callers');

SELECT * FROM finish();

ROLLBACK;
