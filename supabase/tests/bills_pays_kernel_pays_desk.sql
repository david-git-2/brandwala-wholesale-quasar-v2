-- Payments desk lists kernel pays without a public.pays shadow row.
BEGIN;

SELECT plan(3);

DO $$
DECLARE
  v_ctx jsonb;
  v_tenant bigint;
  v_cust bigint;
  v_lot bigint;
  v_pays_id bigint;
  v_desk jsonb;
  v_found boolean := false;
  v_row jsonb;
BEGIN
  v_ctx := public._test_money_kernel_bootstrap();
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  v_cust := (v_ctx ->> 'customer_profile_id')::bigint;
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant);

  v_lot := public.fn_provision_kernel_cashbook_currency(v_tenant, v_cust, 'BDT', 'main', 1);
  v_pays_id := (public.rpc_deposit(
    v_tenant, v_cust, 40.0000, 'BDT', v_lot, '{}'::jsonb, 'desk-dep-1'
  ) ->> 'pays_id')::bigint;
  PERFORM money_kernel.flush_deferred_pays();

  IF EXISTS (SELECT 1 FROM public.pays WHERE id = v_pays_id) THEN
    RAISE EXCEPTION 'kernel deposit % leaked into public.pays', v_pays_id;
  END IF;

  v_desk := public.list_kernel_pays_desk(v_tenant, 'in', NULL, 50, 0);
  IF coalesce((v_desk ->> 'success')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION 'desk rpc failed: %', v_desk;
  END IF;

  FOR v_row IN SELECT * FROM jsonb_array_elements(v_desk -> 'rows') LOOP
    IF (v_row ->> 'id')::bigint = v_pays_id THEN
      v_found := true;
      IF v_row ->> 'source' <> 'kernel_deposit' THEN
        RAISE EXCEPTION 'expected kernel_deposit, got %', v_row;
      END IF;
    END IF;
  END LOOP;
  IF NOT v_found THEN
    RAISE EXCEPTION 'kernel deposit % missing from desk list %', v_pays_id, v_desk;
  END IF;

  PERFORM public.rpc_void_pays(v_tenant, v_pays_id, 'desk void');
  v_desk := public.list_kernel_pays_desk(v_tenant, 'in', NULL, 50, 0);
  v_found := false;
  FOR v_row IN SELECT * FROM jsonb_array_elements(v_desk -> 'rows') LOOP
    IF (v_row ->> 'id')::bigint = v_pays_id THEN
      v_found := true;
      IF v_row ->> 'voided_at' IS NULL THEN
        RAISE EXCEPTION 'voided kernel pay missing voided_at: %', v_row;
      END IF;
    END IF;
  END LOOP;
  IF NOT v_found THEN
    RAISE EXCEPTION 'voided kernel deposit disappeared from desk';
  END IF;
END;
$$;

SELECT pass('kernel deposit appears on desk without public.pays');
SELECT pass('voided kernel pay still listed with voided_at');
SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = 'list_kernel_pays_desk'
  ),
  'list_kernel_pays_desk exists'
);

SELECT * FROM finish();
ROLLBACK;
