-- MVP 2 Phase 1.3 & 1.4: Store AP Reconciliations, Vendor Credit Notes & Derived Per-Stage Breakdown

-- 1.3a Sync draft Store AP Bill in place from order batches
CREATE OR REPLACE FUNCTION public.sync_pp_ap_bill_draft_from_order(
  p_tenant_id bigint,
  p_bill_id bigint
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
  v_bill record;
  v_updated_count int := 0;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  SELECT id, status, tenant_id
  INTO v_bill
  FROM public.bills
  WHERE id = p_bill_id
    AND tenant_id = p_tenant_id;

  IF v_bill.id IS NULL THEN
    RAISE EXCEPTION 'AP Bill % not found', p_bill_id USING ERRCODE = 'P0002';
  END IF;

  IF v_bill.status <> 'draft' THEN
    RAISE EXCEPTION 'Only draft Store AP Bills can be synced in place (current status: %)', v_bill.status USING ERRCODE = '22023';
  END IF;

  -- Reduce or remove bill lines where uk_refund_qty / uk_lost_qty reduced billable qty
  UPDATE public.bill_items bi
  SET quantity = GREATEST(0, COALESCE(b.placed_qty, 0) - COALESCE(b.uk_refund_qty, 0) - COALESCE(b.uk_lost_qty, 0)),
      updated_at = now()
  FROM public.pp_purchase_batches b
  WHERE bi.bill_id = p_bill_id
    AND bi.tenant_id = p_tenant_id
    AND bi.purchase_batch_id = b.id
    AND GREATEST(0, COALESCE(b.placed_qty, 0) - COALESCE(b.uk_refund_qty, 0) - COALESCE(b.uk_lost_qty, 0)) <> bi.quantity;

  GET DIAGNOSTICS v_updated_count = ROW_COUNT;

  DELETE FROM public.bill_items
  WHERE bill_id = p_bill_id
    AND tenant_id = p_tenant_id
    AND quantity <= 0;

  RETURN jsonb_build_object(
    'ok', true,
    'bill_id', p_bill_id,
    'updated_lines', v_updated_count
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public.sync_pp_ap_bill_draft_from_order(bigint, bigint) TO authenticated, service_role;

-- 1.3b Create AP Vendor Credit Note linked to a resolved pp_uk_complaints row
CREATE OR REPLACE FUNCTION public.create_pp_ap_vendor_credit_note(
  p_tenant_id bigint,
  p_complaint_id bigint,
  p_amount numeric DEFAULT NULL,
  p_notes text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
  v_comp record;
  v_amount numeric(18, 4);
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  SELECT c.*, b.web_purchase_price, b.currency_code
  INTO v_comp
  FROM public.pp_uk_complaints c
  JOIN public.pp_purchase_batches b ON b.id = c.purchase_batch_id
  WHERE c.id = p_complaint_id
    AND c.tenant_id = p_tenant_id;

  IF v_comp.id IS NULL THEN
    RAISE EXCEPTION 'Complaint % not found', p_complaint_id USING ERRCODE = 'P0002';
  END IF;

  IF v_comp.status <> 'resolved' THEN
    RAISE EXCEPTION 'Complaint % must be resolved before issuing an AP Vendor Credit Note', p_complaint_id USING ERRCODE = '22023';
  END IF;

  IF v_comp.liability_party NOT IN ('store', 'uk_supplier') THEN
    RAISE EXCEPTION 'AP Vendor Credit Notes only apply when liability_party is store or uk_supplier' USING ERRCODE = '22023';
  END IF;

  v_amount := COALESCE(
    p_amount,
    v_comp.refunded_amount,
    ROUND(COALESCE(v_comp.qty, 0) * COALESCE(v_comp.web_purchase_price, 0), 4)
  );

  IF v_amount <= 0 THEN
    RAISE EXCEPTION 'Credit note amount must be greater than 0' USING ERRCODE = '22023';
  END IF;

  UPDATE public.pp_uk_complaints
  SET refunded_amount = v_amount,
      comment = COALESCE(NULLIF(trim(p_notes), ''), comment),
      updated_at = now()
  WHERE id = p_complaint_id
    AND tenant_id = p_tenant_id;

  RETURN jsonb_build_object(
    'ok', true,
    'complaint_id', p_complaint_id,
    'credit_amount', v_amount,
    'currency_code', COALESCE(v_comp.currency_code, 'GBP')
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public.create_pp_ap_vendor_credit_note(bigint, bigint, numeric, text) TO authenticated, service_role;

-- 1.3c Enforce Store AP Bill voiding guard (paid_amount = 0 only)
CREATE OR REPLACE FUNCTION public.void_pp_store_ap_bill(
  p_tenant_id bigint,
  p_bill_id bigint
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
  v_bill record;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  SELECT id, status, COALESCE(paid_amount, 0) AS paid_amount
  INTO v_bill
  FROM public.bills
  WHERE id = p_bill_id
    AND tenant_id = p_tenant_id;

  IF v_bill.id IS NULL THEN
    RAISE EXCEPTION 'AP Bill % not found', p_bill_id USING ERRCODE = 'P0002';
  END IF;

  IF v_bill.paid_amount > 0 THEN
    RAISE EXCEPTION 'Cannot void Store AP Bill % with paid_amount > 0; issue an AP Vendor Credit Note instead', p_bill_id USING ERRCODE = '22023';
  END IF;

  UPDATE public.bills
  SET status = 'void',
      updated_at = now()
  WHERE id = p_bill_id
    AND tenant_id = p_tenant_id;

  RETURN jsonb_build_object('ok', true, 'bill_id', p_bill_id, 'status', 'void');
END;
$$;

GRANT EXECUTE ON FUNCTION public.void_pp_store_ap_bill(bigint, bigint) TO authenticated, service_role;

-- 1.4 Derived Per-Stage Quantity Breakdown (Case 22)
CREATE OR REPLACE FUNCTION public.get_pp_order_line_stage_breakdown(
  p_tenant_id bigint,
  p_order_line_id bigint
) RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
  v_line record;
  v_placed_sum numeric := 0;
  v_uk_good numeric := 0;
  v_uk_refund numeric := 0;
  v_uk_lost numeric := 0;
  v_open_complaint numeric := 0;
  v_uk_pending numeric := 0;
  v_cargo_shipped numeric := 0;
  v_uk_ready numeric := 0;
  v_unplaced_open numeric := 0;
  v_cancelled numeric := 0;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  SELECT id, COALESCE(needed_qty, 0) AS needed_qty, COALESCE(cancelled_qty, 0) AS cancelled_qty
  INTO v_line
  FROM public.pp_order_lines
  WHERE id = p_order_line_id
    AND tenant_id = p_tenant_id;

  IF v_line.id IS NULL THEN
    RAISE EXCEPTION 'Order line % not found', p_order_line_id USING ERRCODE = 'P0002';
  END IF;

  v_cancelled := v_line.cancelled_qty;

  SELECT
    COALESCE(SUM(b.placed_qty), 0),
    COALESCE(SUM(b.uk_good_received), 0),
    COALESCE(SUM(b.uk_refund_qty), 0),
    COALESCE(SUM(b.uk_lost_qty), 0)
  INTO v_placed_sum, v_uk_good, v_uk_refund, v_uk_lost
  FROM public.pp_purchase_batches b
  WHERE b.order_line_id = p_order_line_id
    AND b.tenant_id = p_tenant_id;

  SELECT COALESCE(SUM(c.qty), 0)
  INTO v_open_complaint
  FROM public.pp_uk_complaints c
  JOIN public.pp_purchase_batches b ON b.id = c.purchase_batch_id
  WHERE b.order_line_id = p_order_line_id
    AND c.tenant_id = p_tenant_id
    AND c.status = 'open';

  SELECT COALESCE(SUM(sl.qty), 0)
  INTO v_cargo_shipped
  FROM public.pp_shipment_line sl
  JOIN public.pp_purchase_batches b ON b.id = sl.purchase_batch_id
  WHERE b.order_line_id = p_order_line_id;

  v_uk_ready := GREATEST(0, v_uk_good - v_cargo_shipped);
  v_uk_pending := GREATEST(0, v_placed_sum - v_uk_good - v_open_complaint - v_uk_refund - v_uk_lost);
  v_unplaced_open := GREATEST(0, v_line.needed_qty - v_placed_sum - v_cancelled);

  RETURN jsonb_build_object(
    'needed_qty', v_line.needed_qty,
    'delivered', 0,
    'packed', 0,
    'bd_warehouse', 0,
    'in_flight', v_cargo_shipped,
    'cargo_pending', 0,
    'uk_ready', v_uk_ready,
    'uk_pending', v_uk_pending,
    'open_complaint', v_open_complaint,
    'unplaced_open', v_unplaced_open,
    'cancelled', v_cancelled,
    'uk_refund', v_uk_refund,
    'uk_lost', v_uk_lost,
    'cargo_lost', 0,
    'local_damaged', 0,
    'local_lost', 0
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public.get_pp_order_line_stage_breakdown(bigint, bigint) TO authenticated, service_role;
