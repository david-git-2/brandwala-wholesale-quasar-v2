-- Fix two runtime SQL bugs surfaced by pgTAP tests:
-- 1) delete_pp_order_line_purchase_batch referenced non-existent money_kernel.bill_lines.deleted_at
-- 2) record_pp_bd_warehouse_loss referenced legacy table public.bill_bundle_shipment_lines (replaced by pp_bundle_box_lines)

CREATE OR REPLACE FUNCTION public.delete_pp_order_line_purchase_batch(
  p_tenant_id bigint,
  p_batch_id bigint,
  p_people_group_member_id bigint DEFAULT NULL::bigint
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_batch public.pp_purchase_batches%ROWTYPE;
  v_line public.pp_order_lines%ROWTYPE;
  v_supplier_group_id bigint;
BEGIN
  SELECT * INTO v_batch
  FROM public.pp_purchase_batches b
  WHERE b.id = p_batch_id
    AND b.tenant_id = p_tenant_id
    AND b.deleted_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Purchase batch not found' USING ERRCODE = 'P0002';
  END IF;

  SELECT * INTO v_line
  FROM public.pp_order_lines l
  WHERE l.id = v_batch.order_line_id
    AND l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
  FOR UPDATE;

  IF p_people_group_member_id IS NOT NULL THEN
    SELECT r.people_group_id INTO v_supplier_group_id
    FROM public._pp_resolve_proxy_supplier_member(p_tenant_id, p_people_group_member_id) r
    LIMIT 1;

    IF v_supplier_group_id IS NULL OR v_line.pp_supplier_group_id IS DISTINCT FROM v_supplier_group_id THEN
      RAISE EXCEPTION 'Not allowed for this order line' USING ERRCODE = '42501';
    END IF;
  ELSIF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  IF EXISTS (
       SELECT 1 FROM public.pp_origin_parcel_items opi
       WHERE opi.purchase_batch_id = p_batch_id
     )
     OR EXISTS (
       SELECT 1 FROM public.pp_shipment_line sl
       WHERE sl.purchase_batch_id = p_batch_id AND sl.deleted_at IS NULL
     )
     OR EXISTS (
       SELECT 1 FROM public.pp_uk_complaints c
       WHERE c.purchase_batch_id = p_batch_id AND c.status = 'open'
     )
     OR EXISTS (
       SELECT 1
       FROM money_kernel.bill_lines bl
       INNER JOIN money_kernel.bills b
         ON b.id = bl.bill_id
        AND b.tenant_id = bl.tenant_id
       WHERE bl.tenant_id = p_tenant_id
         AND bl.source_entity IN ('public.pp_purchase_batches', 'pp_purchase_batches')
         AND bl.source_id = p_batch_id::text
         AND b.status IS DISTINCT FROM 'void'
     ) THEN
    RAISE EXCEPTION 'Cannot remove a batch that already has receipts, shipments, complaints, or bills' USING ERRCODE = '22023';
  END IF;

  UPDATE public.pp_purchase_batches
  SET deleted_at = now(),
      updated_at = now()
  WHERE id = p_batch_id
    AND tenant_id = p_tenant_id;

  PERFORM public._pp_sync_order_line_from_batches(p_tenant_id, v_batch.order_line_id);

  RETURN public._pp_order_line_purchase_batches_json(p_tenant_id, v_batch.order_line_id);
END;
$function$;

CREATE OR REPLACE FUNCTION public.record_pp_bd_warehouse_loss(
  p_tenant_id bigint,
  p_shipment_line_id bigint,
  p_delta_qty numeric
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_row public.pp_shipment_line%ROWTYPE;
  v_packed numeric := 0;
  v_unpacked numeric := 0;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  IF p_delta_qty IS NULL OR p_delta_qty <= 0 THEN
    RAISE EXCEPTION 'delta_qty must be positive' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_row
  FROM public.pp_shipment_line sl
  WHERE sl.id = p_shipment_line_id
    AND sl.tenant_id = p_tenant_id
    AND sl.deleted_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Shipment line % not found', p_shipment_line_id USING ERRCODE = 'P0002';
  END IF;

  SELECT COALESCE(SUM(bbl.packed_qty), 0) INTO v_packed
  FROM public.pp_bundle_box_lines bbl
  WHERE bbl.tenant_id = p_tenant_id
    AND bbl.order_line_id = v_row.order_line_id
    AND bbl.deleted_at IS NULL;

  v_unpacked := v_row.local_received_qty - v_packed;

  IF v_row.local_lost_qty + p_delta_qty > v_unpacked THEN
    RAISE EXCEPTION 'Cannot record BD warehouse loss (% + %): exceeds unpacked stock (%)',
      v_row.local_lost_qty, p_delta_qty, v_unpacked USING ERRCODE = '22023';
  END IF;

  UPDATE public.pp_shipment_line sl
  SET local_lost_qty = sl.local_lost_qty + p_delta_qty,
      liability_party = CASE
        WHEN COALESCE(sl.cargo_handoff_lost_qty, 0) > 0 THEN sl.liability_party
        ELSE 'brandwala'
      END,
      updated_at = now()
  WHERE sl.id = v_row.id
  RETURNING * INTO v_row;

  PERFORM public.pp_recompute_order_line_placement(p_tenant_id, v_row.order_line_id);

  RETURN jsonb_build_object(
    'id', v_row.id,
    'shipment_id', v_row.shipment_id,
    'order_line_id', v_row.order_line_id,
    'local_received_qty', v_row.local_received_qty,
    'local_lost_qty', v_row.local_lost_qty,
    'liability_party', v_row.liability_party
  );
END;
$function$;
