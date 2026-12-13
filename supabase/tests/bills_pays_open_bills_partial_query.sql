-- Open-bill picker: rpc_query_bills must match kernel status partial (not desk partially_paid).
BEGIN;

SELECT plan(2);

DO $$
DECLARE
  v_ctx jsonb;
  v_tenant bigint;
  v_cust bigint;
  v_bill_id bigint;
  v_bundle bigint;
  v_query jsonb;
  v_found boolean;
  v_legacy_miss boolean;
BEGIN
  v_ctx := public._test_money_kernel_bootstrap();
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  v_cust := (v_ctx ->> 'customer_profile_id')::bigint;
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant);

  v_bill_id := public._test_issue_ar_bill(v_tenant, v_cust, 100.0000, 'OPEN-PART');
  v_bundle := public.fn_provision_kernel_cashbook_currency(v_tenant, v_cust, 'BDT', 'main', 1);
  PERFORM public.rpc_deposit(v_tenant, v_cust, 200.0000, 'BDT', v_bundle, '{}'::jsonb, 'open-part-dep');
  PERFORM public.rpc_pay_bills(
    v_tenant,
    v_cust,
    v_bundle,
    60.0000,
    jsonb_build_array(jsonb_build_object('bill_id', v_bill_id, 'amount', 60.0000))
  );

  v_query := public.rpc_query_bills(
    p_tenant_id := v_tenant,
    p_statuses := ARRAY['issued', 'partial']::text[],
    p_counterparty_profile_id := v_cust,
    p_has_due := true,
    p_order_by := 'invoice_date ASC, id ASC',
    p_limit := 50
  );

  SELECT EXISTS (
    SELECT 1
    FROM jsonb_array_elements(v_query -> 'rows') row
    WHERE (row ->> 'bill_id')::bigint = v_bill_id
  ) INTO v_found;

  IF NOT v_found THEN
    RAISE EXCEPTION 'partial bill missing when filtering issued+partial';
  END IF;

  v_query := public.rpc_query_bills(
    p_tenant_id := v_tenant,
    p_statuses := ARRAY['issued', 'partially_paid']::text[],
    p_counterparty_profile_id := v_cust,
    p_has_due := true,
    p_order_by := 'invoice_date ASC, id ASC',
    p_limit := 50
  );

  SELECT EXISTS (
    SELECT 1
    FROM jsonb_array_elements(v_query -> 'rows') row
    WHERE (row ->> 'bill_id')::bigint = v_bill_id
  ) INTO v_legacy_miss;

  IF v_legacy_miss THEN
    RAISE EXCEPTION 'partially_paid filter should not match kernel partial rows';
  END IF;
END;
$$;

SELECT pass('issued+partial returns partly paid bill with remaining due');
SELECT pass('legacy partially_paid status filter does not match kernel partial');

SELECT * FROM finish();
ROLLBACK;