-- Task #143: a USD-only party stays visible on USD/all lists; BDT total is not USD.
-- list_cashbook_entities_for_staff already returns per-currency lot sums when asked.
BEGIN;

SELECT plan(4);

DO $$
DECLARE
  v_ctx jsonb;
  v_tenant bigint;
  v_usd_only bigint;
  v_usd_lot bigint;
  v_bdt_avail numeric;
  v_usd_avail numeric;
  v_usd_ccy text;
  v_all_cnt bigint;
  v_all_usd numeric;
  v_lot_usd numeric;
BEGIN
  v_ctx := public._test_money_kernel_bootstrap();
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant);

  v_usd_only := public.upsert_profile_for_party(
    v_tenant, 'customer'::public.profile_party_type, v_tenant * 1000 + 143,
    'USD Only Party', NULL, NULL, '+880', NULL, false, NULL, true, NULL
  );

  v_usd_lot := public.fn_provision_kernel_cashbook_currency(v_tenant, v_usd_only, 'USD', 'main', 1);
  PERFORM public.rpc_deposit(v_tenant, v_usd_only, 40.0000, 'USD', v_usd_lot, '{}'::jsonb, 'usd-only-143');
  PERFORM money_kernel.flush_deferred_pays();

  SELECT coalesce(sum(cb.amount), 0) INTO v_lot_usd
  FROM money_kernel.cash_bundles cb
  JOIN money_kernel.cash_locations cl ON cl.id = cb.cash_location_id
  JOIN money_kernel.cashbooks a ON a.id = cl.cashbook_id
  WHERE a.tenant_id = v_tenant
    AND a.profile_id = v_usd_only
    AND cb.closed_at IS NULL
    AND cb.currency_code = 'USD';

  IF v_lot_usd IS DISTINCT FROM 40.0000 THEN
    RAISE EXCEPTION 'rpc_deposit must credit cash_bundles only; USD lot sum %, expected 40', v_lot_usd;
  END IF;

  SELECT r.available_balance INTO v_bdt_avail
  FROM public.list_cashbook_entities_for_staff(v_tenant, 'customer', 'USD Only Party', 20, 0, 'BDT') r
  WHERE r.entity_id = v_usd_only
  LIMIT 1;

  IF coalesce(v_bdt_avail, 0) IS DISTINCT FROM 0 THEN
    RAISE EXCEPTION 'BDT list available % mixed USD into BDT (expected 0)', v_bdt_avail;
  END IF;

  SELECT r.available_balance, r.currency_code INTO v_usd_avail, v_usd_ccy
  FROM public.list_cashbook_entities_for_staff(v_tenant, 'customer', 'USD Only Party', 20, 0, 'USD') r
  WHERE r.entity_id = v_usd_only;

  IF v_usd_avail IS NULL THEN
    RAISE EXCEPTION 'USD-only party missing from USD list';
  END IF;
  IF v_usd_avail IS DISTINCT FROM 40.0000 OR v_usd_ccy IS DISTINCT FROM 'USD' THEN
    RAISE EXCEPTION 'USD list expected 40 USD, got % %', v_usd_avail, v_usd_ccy;
  END IF;

  SELECT count(*)::bigint, coalesce(sum(r.available_balance) FILTER (WHERE r.currency_code = 'USD'), 0)
    INTO v_all_cnt, v_all_usd
  FROM public.list_cashbook_entities_for_staff(v_tenant, 'customer', 'USD Only Party', 20, 0, NULL) r
  WHERE r.entity_id = v_usd_only;

  IF v_all_cnt < 1 OR v_all_usd IS DISTINCT FROM 40.0000 THEN
    RAISE EXCEPTION 'all-currency list expected USD-only party with 40 USD, rows=% usd=%', v_all_cnt, v_all_usd;
  END IF;
END;
$$;

SELECT pass('USD deposit lands on cash_bundles, not a BDT cashbook total');
SELECT pass('BDT list available_balance does not include USD lots');
SELECT pass('USD list shows the USD-only party with lot amount');
SELECT pass('null currency list still shows the USD-only party');

SELECT * FROM finish();
ROLLBACK;
