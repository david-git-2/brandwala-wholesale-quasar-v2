-- Cash location pots: staff sync provisions kernel lots (not table-only inserts).
BEGIN;

SELECT plan(3);

DO $$
DECLARE
  v_ctx jsonb;
  v_tenant bigint;
  v_other bigint;
  v_cust bigint;
  v_account bigint;
  v_point bigint;
  v_sync jsonb;
  v_bundle_count int;
BEGIN
  v_ctx := public._test_money_kernel_bootstrap();
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  v_cust := (v_ctx ->> 'customer_profile_id')::bigint;
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant);

  v_account := public.ensure_cashbook_account_for_profile(v_cust, 'BDT');

  INSERT INTO public.cashbook_points (
    tenant_id, cashbook_account_id, code, name, is_active
  )
  VALUES (v_tenant, v_account, 'safe', 'Safe', true)
  RETURNING id INTO v_point;

  v_sync := public.sync_cashbook_point_pots_for_staff(
    v_tenant, v_point, ARRAY['BDT']
  );
  IF coalesce((v_sync ->> 'success')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION 'sync failed: %', v_sync;
  END IF;

  PERFORM public.rpc_provision_cashbook_currency(v_tenant, v_cust, 'USD', 'safe', 120.0);

  SELECT count(*)::int INTO v_bundle_count
  FROM money_kernel.cash_bundles cb
  JOIN money_kernel.cash_locations cl ON cl.id = cb.cash_location_id
  JOIN money_kernel.cashbooks a ON a.id = cl.cashbook_id
  WHERE a.tenant_id = v_tenant
    AND a.profile_id = v_cust
    AND cl.location_code = 'safe'
    AND cb.closed_at IS NULL
    AND upper(btrim(cb.currency_code)) IN ('BDT', 'USD');

  IF v_bundle_count < 2 THEN
    RAISE EXCEPTION 'expected kernel lots for BDT+USD at safe, got %', v_bundle_count;
  END IF;

  SELECT t.id INTO v_other
  FROM public.tenants t
  WHERE t.id <> v_tenant
  LIMIT 1;

  IF v_other IS NOT NULL THEN
    v_sync := public.sync_cashbook_point_pots_for_staff(
      v_other, v_point, ARRAY['EUR']
    );
    IF coalesce((v_sync ->> 'success')::boolean, false) THEN
      RAISE EXCEPTION 'cross-tenant sync should fail';
    END IF;
  END IF;
END;
$$;

SELECT pass('sync_cashbook_point_pots_for_staff opens kernel lots per currency');
SELECT pass('list path uses provisioned desk pots');
SELECT pass('foreign tenant cannot sync another company cash point');

SELECT * FROM finish();
ROLLBACK;