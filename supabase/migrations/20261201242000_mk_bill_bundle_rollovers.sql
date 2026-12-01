-- MVP 4 Task 1.2 (Case 35): Customer Bundle Rollovers ('rolled_over' status & rpc_rollover_bill_bundle)

-- 1. Extend money_kernel.bill_bundles.status check constraint to allow 'rolled_over'
DO $$
DECLARE
  v_con_name text;
BEGIN
  FOR v_con_name IN
    SELECT c.conname
    FROM pg_constraint c
    JOIN pg_class t ON t.oid = c.conrelid
    JOIN pg_namespace n ON n.oid = t.relnamespace
    WHERE n.nspname = 'money_kernel'
      AND t.relname = 'bill_bundles'
      AND c.contype = 'c'
      AND pg_get_constraintdef(c.oid) ILIKE '%status%'
  LOOP
    EXECUTE format('ALTER TABLE money_kernel.bill_bundles DROP CONSTRAINT %I', v_con_name);
  END LOOP;
END $$;

ALTER TABLE money_kernel.bill_bundles
  ADD CONSTRAINT chk_bill_bundles_status
  CHECK (status IN ('open', 'closed', 'voided', 'rolled_over'));

-- 2. Update rpc_add_bills_to_bundle active-bundle guard to exclude 'rolled_over' alongside 'voided'
CREATE OR REPLACE FUNCTION public.rpc_add_bills_to_bundle(
  p_tenant_id bigint,
  p_bundle_id bigint,
  p_bill_ids  bigint[]
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_bundle          money_kernel.bill_bundles%ROWTYPE;
  v_bill            money_kernel.bills%ROWTYPE;
  v_bill_id         bigint;
  v_next_ord        integer;
  v_existing_bnd_no text;
BEGIN
  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  IF p_bill_ids IS NULL OR cardinality(p_bill_ids) = 0 THEN
    RAISE EXCEPTION 'invalid_arguments: at least one bill_id is required';
  END IF;

  SELECT * INTO v_bundle
  FROM money_kernel.bill_bundles bb
  WHERE bb.id = p_bundle_id AND bb.tenant_id = p_tenant_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: bill bundle %', p_bundle_id USING ERRCODE = 'P0002';
  END IF;

  IF v_bundle.status <> 'open' THEN
    RAISE EXCEPTION 'invalid_state: bundle % is % (must be open)', p_bundle_id, v_bundle.status;
  END IF;

  SELECT COALESCE(MAX(bi.sort_order), 0) INTO v_next_ord
  FROM money_kernel.bill_bundle_items bi
  WHERE bi.tenant_id = p_tenant_id AND bi.bundle_id = p_bundle_id;

  FOREACH v_bill_id IN ARRAY p_bill_ids
  LOOP
    SELECT * INTO v_bill
    FROM money_kernel.bills b
    WHERE b.id = v_bill_id AND b.tenant_id = p_tenant_id;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'not_found: bill %', v_bill_id USING ERRCODE = 'P0002';
    END IF;

    IF v_bill.status = 'voided' THEN
      RAISE EXCEPTION 'invalid_state: cannot staple voided bill %', v_bill_id;
    END IF;

    IF v_bundle.counterparty_profile_id IS NOT NULL
       AND v_bill.counterparty_profile_id IS DISTINCT FROM v_bundle.counterparty_profile_id THEN
      RAISE EXCEPTION 'invalid_arguments: bill % counterparty does not match bundle counterparty', v_bill_id;
    END IF;

    IF v_bill.currency_code IS DISTINCT FROM v_bundle.currency_code THEN
      RAISE EXCEPTION 'invalid_arguments: bill % currency (%) does not match bundle currency (%)',
        v_bill_id, v_bill.currency_code, v_bundle.currency_code;
    END IF;

    SELECT bb2.bundle_no INTO v_existing_bnd_no
    FROM money_kernel.bill_bundle_items bi2
    JOIN money_kernel.bill_bundles bb2
      ON bb2.id = bi2.bundle_id
      AND bb2.tenant_id = bi2.tenant_id
    WHERE bi2.tenant_id = p_tenant_id
      AND bi2.bill_id = v_bill_id
      AND bb2.status NOT IN ('voided', 'rolled_over')
      AND bb2.id <> p_bundle_id
    LIMIT 1;

    IF v_existing_bnd_no IS NOT NULL THEN
      RAISE EXCEPTION 'invalid_state: bill % already belongs to active bundle %',
        v_bill_id, v_existing_bnd_no;
    END IF;

    v_next_ord := v_next_ord + 1;
    INSERT INTO money_kernel.bill_bundle_items (tenant_id, bundle_id, bill_id, sort_order)
    VALUES (p_tenant_id, p_bundle_id, v_bill_id, v_next_ord)
    ON CONFLICT (tenant_id, bundle_id, bill_id) DO NOTHING;
  END LOOP;

  UPDATE money_kernel.bill_bundles
  SET updated_at = now()
  WHERE id = p_bundle_id AND tenant_id = p_tenant_id;

  RETURN public.rpc_get_bill_bundle(p_tenant_id, p_bundle_id);
END;
$$;

-- 3. Update rpc_update_bill_bundle to recognize 'rolled_over'
CREATE OR REPLACE FUNCTION public.rpc_update_bill_bundle(
  p_tenant_id bigint,
  p_bundle_id bigint,
  p_title     text DEFAULT NULL,
  p_status    text DEFAULT NULL,
  p_note      text DEFAULT NULL,
  p_meta      jsonb DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_bundle money_kernel.bill_bundles%ROWTYPE;
BEGIN
  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  SELECT * INTO v_bundle
  FROM money_kernel.bill_bundles bb
  WHERE bb.id = p_bundle_id AND bb.tenant_id = p_tenant_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: bill bundle %', p_bundle_id USING ERRCODE = 'P0002';
  END IF;

  IF p_status IS NOT NULL AND p_status NOT IN ('open', 'closed', 'voided', 'rolled_over') THEN
    RAISE EXCEPTION 'invalid_arguments: invalid bundle status %', p_status;
  END IF;

  UPDATE money_kernel.bill_bundles bb
  SET title = COALESCE(NULLIF(btrim(p_title), ''), bb.title),
      status = COALESCE(p_status, bb.status),
      note = CASE WHEN p_note IS NOT NULL THEN NULLIF(btrim(p_note), '') ELSE bb.note END,
      meta = CASE WHEN p_meta IS NOT NULL THEN bb.meta || p_meta ELSE bb.meta END,
      updated_at = now()
  WHERE bb.id = p_bundle_id AND bb.tenant_id = p_tenant_id;

  RETURN public.rpc_get_bill_bundle(p_tenant_id, p_bundle_id);
END;
$$;

-- 4. Add rpc_rollover_bill_bundle: locks paid bills in source 'rolled_over' bundle,
--    and staples only unpaid/partially paid bills (due_amount > 0) into target/new 'open' bundle.
CREATE OR REPLACE FUNCTION public.rpc_rollover_bill_bundle(
  p_tenant_id        bigint,
  p_bundle_id        bigint,
  p_target_bundle_id bigint DEFAULT NULL,
  p_title            text DEFAULT NULL,
  p_note             text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_bundle            money_kernel.bill_bundles%ROWTYPE;
  v_target            money_kernel.bill_bundles%ROWTYPE;
  v_rollover_bill_ids bigint[];
  v_target_res        jsonb;
  v_target_id         bigint;
BEGIN
  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  SELECT * INTO v_bundle
  FROM money_kernel.bill_bundles bb
  WHERE bb.id = p_bundle_id AND bb.tenant_id = p_tenant_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: bill bundle %', p_bundle_id USING ERRCODE = 'P0002';
  END IF;

  IF v_bundle.status NOT IN ('open', 'closed') THEN
    RAISE EXCEPTION 'invalid_state: bundle % is % (must be open or closed to roll over)', p_bundle_id, v_bundle.status;
  END IF;

  SELECT COALESCE(array_agg(b.id ORDER BY bi.sort_order ASC, b.id ASC), ARRAY[]::bigint[])
  INTO v_rollover_bill_ids
  FROM money_kernel.bill_bundle_items bi
  JOIN money_kernel.bills b
    ON b.id = bi.bill_id AND b.tenant_id = bi.tenant_id
  WHERE bi.tenant_id = p_tenant_id
    AND bi.bundle_id = p_bundle_id
    AND b.status <> 'voided'
    AND b.due_amount > 0;

  IF cardinality(v_rollover_bill_ids) = 0 THEN
    RAISE EXCEPTION 'invalid_state: bundle % has no unpaid or partially paid bills to roll over', p_bundle_id;
  END IF;

  -- Mark source bundle rolled_over (paid bills with due_amount = 0 remain locked inside it)
  UPDATE money_kernel.bill_bundles bb
  SET status = 'rolled_over',
      meta = COALESCE(bb.meta, '{}'::jsonb) || jsonb_build_object('rolled_over_at', now()),
      updated_at = now()
  WHERE bb.id = p_bundle_id AND bb.tenant_id = p_tenant_id;

  IF p_target_bundle_id IS NOT NULL THEN
    IF p_target_bundle_id = p_bundle_id THEN
      RAISE EXCEPTION 'invalid_arguments: target_bundle_id cannot equal source bundle_id';
    END IF;

    SELECT * INTO v_target
    FROM money_kernel.bill_bundles bb
    WHERE bb.id = p_target_bundle_id AND bb.tenant_id = p_tenant_id
    FOR UPDATE;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'not_found: target bill bundle %', p_target_bundle_id USING ERRCODE = 'P0002';
    END IF;

    IF v_target.status <> 'open' THEN
      RAISE EXCEPTION 'invalid_state: target bundle % is % (must be open)', p_target_bundle_id, v_target.status;
    END IF;

    v_target_res := public.rpc_add_bills_to_bundle(p_tenant_id, p_target_bundle_id, v_rollover_bill_ids);
    v_target_id := p_target_bundle_id;
  ELSE
    v_target_res := public.rpc_create_bill_bundle(
      p_tenant_id,
      v_bundle.bundle_kind,
      NULLIF(btrim(COALESCE(p_title, '')), ''),
      v_bundle.counterparty_profile_id,
      v_bundle.currency_code,
      v_rollover_bill_ids,
      p_note,
      jsonb_build_object(
        'rolled_over_from_bundle_id', v_bundle.id,
        'rolled_over_from_bundle_no', v_bundle.bundle_no
      )
    );
    v_target_id := (v_target_res->'bundle'->>'id')::bigint;
  END IF;

  UPDATE money_kernel.bill_bundles bb
  SET meta = COALESCE(bb.meta, '{}'::jsonb) || jsonb_build_object(
        'rolled_over_to_bundle_id', v_target_id,
        'rolled_over_to_bundle_no', v_target_res->'bundle'->>'bundle_no'
      ),
      updated_at = now()
  WHERE bb.id = p_bundle_id AND bb.tenant_id = p_tenant_id;

  RETURN jsonb_build_object(
    'source_bundle', public.rpc_get_bill_bundle(p_tenant_id, p_bundle_id),
    'target_bundle', public.rpc_get_bill_bundle(p_tenant_id, v_target_id),
    'rolled_over_bill_ids', to_jsonb(v_rollover_bill_ids)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.rpc_rollover_bill_bundle(bigint, bigint, bigint, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.rpc_rollover_bill_bundle(bigint, bigint, bigint, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_rollover_bill_bundle(bigint, bigint, bigint, text, text) TO service_role;
