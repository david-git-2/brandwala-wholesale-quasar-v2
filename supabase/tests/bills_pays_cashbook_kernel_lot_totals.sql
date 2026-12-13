-- Party cashbook available = open kernel lots (not cashbook_accounts buckets).
BEGIN;

SELECT plan(5);

DO $$
DECLARE
  v_ctx jsonb;
  v_tenant bigint;
  v_cust bigint;
  v_bdt bigint;
  v_usd bigint;
  v_detail jsonb;
  v_avail numeric;
  v_pend numeric;
  v_list_bdt numeric;
  v_list_usd numeric;
  v_lot_sum numeric;
  v_all_rows bigint;
BEGIN
  v_ctx := public._test_money_kernel_bootstrap();
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  v_cust := (v_ctx ->> 'customer_profile_id')::bigint;
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant);

  v_bdt := public.fn_provision_kernel_cashbook_currency(v_tenant, v_cust, 'BDT', 'main', 1);
  v_usd := public.fn_provision_kernel_cashbook_currency(v_tenant, v_cust, 'USD', 'main', 1);

  PERFORM public.rpc_deposit(v_tenant, v_cust, 100.0000, 'BDT', v_bdt, '{}'::jsonb, 'cb-lot-bdt');
  PERFORM public.rpc_deposit(v_tenant, v_cust, 25.0000, 'USD', v_usd, '{}'::jsonb, 'cb-lot-usd');
  PERFORM money_kernel.flush_deferred_pays();

  SELECT coalesce(sum(cb.amount), 0) INTO v_lot_sum
  FROM money_kernel.cash_bundles cb
  JOIN money_kernel.cash_locations cl ON cl.id = cb.cash_location_id
  JOIN money_kernel.cashbooks a ON a.id = cl.cashbook_id
  WHERE a.tenant_id = v_tenant
    AND a.profile_id = v_cust
    AND cb.closed_at IS NULL
    AND cb.currency_code = 'BDT';

  v_detail := public.get_cashbook_detail_for_staff(v_tenant, 'customer', v_cust, 'BDT');
  IF coalesce((v_detail ->> 'success')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION 'detail failed: %', v_detail;
  END IF;
  v_avail := (v_detail -> 'account' ->> 'available_balance')::numeric;
  v_pend := (v_detail -> 'account' ->> 'pending_balance')::numeric;
  IF v_avail <> v_lot_sum OR v_avail <> 100.0000 THEN
    RAISE EXCEPTION 'BDT header % != lots %', v_avail, v_lot_sum;
  END IF;
  IF v_pend <> 0 THEN
    RAISE EXCEPTION 'pending should be 0, got %', v_pend;
  END IF;

  SELECT r.available_balance INTO v_list_bdt
  FROM public.list_cashbook_entities_for_staff(v_tenant, 'customer', 'pgTAP Customer', 20, 0, 'BDT') r
  WHERE r.entity_id = v_cust;
  IF v_list_bdt IS DISTINCT FROM 100.0000 THEN
    RAISE EXCEPTION 'BDT list available %, expected 100', v_list_bdt;
  END IF;

  SELECT r.available_balance INTO v_list_usd
  FROM public.list_cashbook_entities_for_staff(v_tenant, 'customer', 'pgTAP Customer', 20, 0, 'USD') r
  WHERE r.entity_id = v_cust;
  IF v_list_usd IS DISTINCT FROM 25.0000 THEN
    RAISE EXCEPTION 'USD list available %, expected 25 (must not hide USD behind BDT account)', v_list_usd;
  END IF;

  SELECT count(*)::bigint INTO v_all_rows
  FROM public.list_cashbook_entities_for_staff(v_tenant, 'customer', 'pgTAP Customer', 20, 0, NULL) r
  WHERE r.entity_id = v_cust;
  IF v_all_rows <> 2 THEN
    RAISE EXCEPTION 'all-currency list expected 2 rows (BDT+USD), got %', v_all_rows;
  END IF;
END;
$$;

SELECT pass('kernel BDT deposit matches cashbook party available');
SELECT pass('pending is 0 (no kernel pending bucket)');
SELECT pass('list BDT available is lot sum, not mixed with USD');
SELECT pass('list USD shows USD lots even if account row is BDT');
SELECT pass('list with null currency returns separate BDT and USD rows');

SELECT * FROM finish();
ROLLBACK;
