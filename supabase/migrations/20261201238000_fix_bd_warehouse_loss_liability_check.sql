-- Preserve cargo_company liability_party when cargo_handoff_lost_qty > 0 in record_pp_bd_warehouse_loss

CREATE OR REPLACE FUNCTION "public"."record_pp_bd_warehouse_loss"(
    "p_tenant_id" bigint,
    "p_shipment_line_id" bigint,
    "p_delta_qty" numeric
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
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

  SELECT COALESCE(SUM(bbsl.packed_qty), 0) INTO v_packed
  FROM public.bill_bundle_shipment_lines bbsl
  WHERE bbsl.tenant_id = p_tenant_id
    AND bbsl.shipment_line_id = p_shipment_line_id
    AND bbsl.deleted_at IS NULL;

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
$$;
