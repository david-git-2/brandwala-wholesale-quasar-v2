-- Staff customer group member RPCs: tenant + group scope; cross-tenant blocked.

BEGIN;

SELECT plan(3);

CREATE TEMP TABLE _cgm_staff_ctx (
  tenant_a bigint,
  tenant_b bigint,
  cg_a bigint,
  cg_b bigint,
  member_b bigint
);

DO $$
DECLARE
  v_ctx_a jsonb;
  v_ctx_b jsonb;
  v_tenant_a bigint;
  v_tenant_b bigint;
  v_cg_a bigint;
  v_cg_b bigint;
  v_member_b bigint;
  v_suffix text := substr(md5(random()::text), 1, 8);
BEGIN
  v_ctx_a := public._test_money_kernel_bootstrap();
  PERFORM public._test_pgtap_auth();
  v_tenant_a := (v_ctx_a ->> 'tenant_id')::bigint;

  v_ctx_b := public._test_money_kernel_bootstrap();
  v_tenant_b := (v_ctx_b ->> 'tenant_id')::bigint;

  INSERT INTO public.customer_groups (tenant_id, name, is_active)
  VALUES (v_tenant_a, 'pgTAP CG A ' || v_suffix, true)
  RETURNING id INTO v_cg_a;

  INSERT INTO public.customer_groups (tenant_id, name, is_active)
  VALUES (v_tenant_b, 'pgTAP CG B ' || v_suffix, true)
  RETURNING id INTO v_cg_b;

  INSERT INTO public.customer_group_members (customer_group_id, name, email, role, is_active)
  VALUES (v_cg_b, 'Bob B', 'bob-b-' || v_suffix || '@pgtap.test', 'staff'::public.customer_group_role, true)
  RETURNING id INTO v_member_b;

  INSERT INTO _cgm_staff_ctx (tenant_a, tenant_b, cg_a, cg_b, member_b)
  VALUES (v_tenant_a, v_tenant_b, v_cg_a, v_cg_b, v_member_b);
END $$;

-- Owner on tenant A can add a member to group A
DO $$
DECLARE
  v_ctx _cgm_staff_ctx%rowtype;
  v_res jsonb;
BEGIN
  SELECT * INTO v_ctx FROM _cgm_staff_ctx;

  v_res := public.create_customer_group_member_for_staff(
    v_ctx.tenant_a,
    v_ctx.cg_a,
    'Alice Staff',
    'alice-' || v_ctx.cg_a || '@pgtap.test',
    'staff'::public.customer_group_role,
    true,
    NULL
  );

  IF (v_res ->> 'customer_group_id')::bigint IS DISTINCT FROM v_ctx.cg_a THEN
    RAISE EXCEPTION 'Expected member on group A, got %', v_res;
  END IF;
END $$;
SELECT pass('create_customer_group_member_for_staff adds member in scoped group');

-- Cannot add to another tenant group while authenticated as tenant A owner
SELECT throws_ok(
  $t$
  DO $b$
  DECLARE
    v_ctx _cgm_staff_ctx%rowtype;
  BEGIN
    SELECT * INTO v_ctx FROM _cgm_staff_ctx;
    PERFORM public.create_customer_group_member_for_staff(
      v_ctx.tenant_a,
      v_ctx.cg_b,
      'Intruder',
      'intruder@pgtap.test',
      'staff'::public.customer_group_role,
      true,
      NULL
    );
  END $b$;
  $t$,
  NULL,
  'customer group not in tenant scope',
  'create_customer_group_member_for_staff rejects cross-tenant customer group'
);

-- Delete with wrong group id for a member id fails
DO $$
DECLARE
  v_ctx _cgm_staff_ctx%rowtype;
  v_err text;
BEGIN
  SELECT * INTO v_ctx FROM _cgm_staff_ctx;

  PERFORM public._test_pgtap_auth();

  BEGIN
    PERFORM public.delete_customer_group_member_for_staff(v_ctx.tenant_a, v_ctx.cg_a, v_ctx.member_b);
    RAISE EXCEPTION 'Expected delete of foreign member to fail';
  EXCEPTION
    WHEN OTHERS THEN
      v_err := SQLERRM;
      IF v_err NOT LIKE '%member not found in customer group%' THEN
        RAISE EXCEPTION 'unexpected: %', v_err;
      END IF;
  END;
END $$;
SELECT pass('delete_customer_group_member_for_staff rejects guessed member id from another group');

SELECT * FROM finish();
ROLLBACK;