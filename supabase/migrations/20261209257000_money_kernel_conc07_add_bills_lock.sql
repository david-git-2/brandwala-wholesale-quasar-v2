-- MK-CONC-07 fix: lock target bills FOR UPDATE in rpc_add_bills_to_bundle to enforce exclusivity under concurrency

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

  -- Lock target bills in ascending id order to serialize concurrent bundle stapling (MK-CONC-07)
  PERFORM 1
  FROM money_kernel.bills b
  WHERE b.tenant_id = p_tenant_id
    AND b.id = ANY(p_bill_ids)
  ORDER BY b.id
  FOR UPDATE;

  FOREACH v_bill_id IN ARRAY p_bill_ids
  LOOP
    SELECT * INTO v_bill
    FROM money_kernel.bills b
    WHERE b.id = v_bill_id AND b.tenant_id = p_tenant_id
    FOR UPDATE;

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
