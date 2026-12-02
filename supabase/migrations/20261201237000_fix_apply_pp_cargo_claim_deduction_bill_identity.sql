-- Update apply_pp_cargo_claim_deduction to maintain money_kernel.bills chk_bill_amount_identity (paid_amount + due_amount + written_off_amount = total_amount)

CREATE OR REPLACE FUNCTION "public"."apply_pp_cargo_claim_deduction"(
    "p_tenant_id" bigint,
    "p_claim_id" bigint,
    "p_cargo_bill_id" bigint DEFAULT NULL
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_claim public.pp_cargo_claims%ROWTYPE;
  v_bill money_kernel.bills%ROWTYPE;
  v_target_bill_id bigint;
  v_open_payable numeric := 0;
  v_remaining_claim numeric := 0;
  v_deduct numeric := 0;
  v_new_due numeric := 0;
  v_new_total numeric := 0;
  v_new_applied numeric := 0;
  v_new_excess numeric := 0;
  v_new_status text;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_claim
  FROM public.pp_cargo_claims c
  WHERE c.id = p_claim_id
    AND c.tenant_id = p_tenant_id
    AND c.deleted_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Cargo claim % not found', p_claim_id USING ERRCODE = 'P0002';
  END IF;

  IF v_claim.status IN ('applied', 'settled', 'void') THEN
    RAISE EXCEPTION 'Cargo claim % is already %', p_claim_id, v_claim.status USING ERRCODE = '22023';
  END IF;

  v_target_bill_id := COALESCE(p_cargo_bill_id, v_claim.cargo_bill_id);
  IF v_target_bill_id IS NULL THEN
    RAISE EXCEPTION 'No Cargo AP Bill specified or linked to claim %', p_claim_id USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_bill
  FROM money_kernel.bills b
  WHERE b.id = v_target_bill_id
    AND b.tenant_id = p_tenant_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Cargo AP Bill % not found', v_target_bill_id USING ERRCODE = 'P0002';
  END IF;

  IF v_bill.status IN ('void', 'voided') THEN
    RAISE EXCEPTION 'Cannot apply claim to voided Cargo AP Bill %', v_target_bill_id USING ERRCODE = '22023';
  END IF;

  v_open_payable := GREATEST(0, COALESCE(v_bill.due_amount, COALESCE(v_bill.total_amount, 0) - COALESCE(v_bill.paid_amount, 0)));
  v_remaining_claim := GREATEST(0, v_claim.claim_amount - v_claim.applied_amount);
  v_deduct := LEAST(v_remaining_claim, v_open_payable);

  IF v_deduct > 0 THEN
    v_new_due := GREATEST(0, COALESCE(v_bill.due_amount, 0) - v_deduct);
    v_new_total := COALESCE(v_bill.paid_amount, 0) + v_new_due + COALESCE(v_bill.written_off_amount, 0);
    UPDATE money_kernel.bills b
    SET due_amount = v_new_due,
        total_amount = v_new_total,
        updated_at = now()
    WHERE b.id = v_bill.id
      AND b.tenant_id = p_tenant_id;
  END IF;

  v_new_applied := v_claim.applied_amount + v_deduct;
  v_new_excess := GREATEST(0, v_claim.claim_amount - v_new_applied);
  v_new_status := CASE
    WHEN v_new_excess = 0 THEN 'applied'
    WHEN v_new_applied > 0 THEN 'partially_applied'
    ELSE 'open'
  END;

  UPDATE public.pp_cargo_claims c
  SET cargo_bill_id = v_bill.id,
      applied_amount = v_new_applied,
      excess_debit_amount = v_new_excess,
      status = v_new_status,
      updated_at = now()
  WHERE c.id = v_claim.id
  RETURNING * INTO v_claim;

  RETURN jsonb_build_object(
    'claim', to_jsonb(v_claim),
    'deducted_amount', v_deduct,
    'bill_id', v_bill.id,
    'remaining_excess_debit', v_new_excess
  );
END;
$$;
