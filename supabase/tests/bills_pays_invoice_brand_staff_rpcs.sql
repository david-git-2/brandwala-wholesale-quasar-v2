-- Invoice brands: staff RPCs reject cross-tenant id guessing.
BEGIN;

SELECT plan(3);

DO $$
DECLARE
  v_ctx jsonb;
  v_tenant bigint;
  v_other bigint;
  v_brand_id bigint;
  v_term_id bigint;
  v_resp jsonb;
BEGIN
  v_ctx := public._test_money_kernel_bootstrap();
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant);

  v_resp := public.save_invoice_brand_for_staff(
    v_tenant,
    NULL::bigint,
    'pgTAP Letterhead',
    'Addr'::text,
    NULL::text,
    NULL::text,
    NULL::text,
    NULL::text,
    NULL::text
  );
  IF coalesce((v_resp ->> 'success')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION 'create brand failed: %', v_resp;
  END IF;
  v_brand_id := (v_resp -> 'brand' ->> 'id')::bigint;

  v_resp := public.save_bill_brand_term_for_staff(
    v_tenant,
    v_brand_id,
    NULL::bigint,
    'other'::public.bill_brand_term_kind,
    'Terms'::text,
    '<p>x</p>'::text,
    0
  );
  IF coalesce((v_resp ->> 'success')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION 'create term failed: %', v_resp;
  END IF;
  v_term_id := (v_resp -> 'term' ->> 'id')::bigint;

  SELECT t.id INTO v_other
  FROM public.tenants t
  WHERE t.id <> v_tenant
  LIMIT 1;

  IF v_other IS NOT NULL THEN
    v_resp := public.save_invoice_brand_for_staff(
      v_other,
      v_brand_id,
      'Hijacked'::text,
      'Addr'::text,
      NULL::text,
      NULL::text,
      NULL::text,
      NULL::text,
      NULL::text
    );
    IF coalesce((v_resp ->> 'success')::boolean, false) THEN
      RAISE EXCEPTION 'cross-tenant brand rename should fail';
    END IF;

    v_resp := public.delete_bill_brand_term_for_staff(v_other, v_term_id);
    IF coalesce((v_resp ->> 'success')::boolean, false) THEN
      RAISE EXCEPTION 'cross-tenant term delete should fail';
    END IF;
  END IF;
END;
$$;

SELECT pass('save_invoice_brand_for_staff creates brand for books tenant');
SELECT pass('foreign tenant cannot rename brand by id');
SELECT pass('foreign tenant cannot delete term by id');

SELECT * FROM finish();
ROLLBACK;