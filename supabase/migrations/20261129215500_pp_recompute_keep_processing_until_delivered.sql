-- Keep order line fulfillment status (e.g. processing) unchanged while shipments
-- are in draft, cargo_warehouse, in_flight, or local_warehouse; only mark delivered
-- once all non-cancelled shipments are delivered and quantities are accounted for.

CREATE OR REPLACE FUNCTION "public"."pp_recompute_order_line_placement"(
    "p_tenant_id" bigint,
    "p_line_id" bigint
) RETURNS void
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_line public.pp_order_lines%ROWTYPE;
  v_needed numeric;
  v_refund numeric;
  v_uk_lost numeric;
  v_local numeric;
  v_damaged numeric;
  v_accounted numeric;
  v_has_active_transit boolean;
  v_placement text;
BEGIN
  SELECT * INTO v_line
  FROM public.pp_order_lines l
  WHERE l.id = p_line_id
    AND l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RETURN;
  END IF;

  IF v_line.placement_status IN ('cancelled', 'draft')
     OR v_line.status IN ('draft', 'cancelled') THEN
    RETURN;
  END IF;

  v_needed := v_line.needed_qty;
  v_refund := COALESCE(v_line.uk_refund_qty, 0);
  v_uk_lost := COALESCE(v_line.uk_lost_qty, 0);
  v_local := public._pp_order_line_local_received_sum(p_tenant_id, p_line_id);

  SELECT COALESCE(sum(sl.local_damaged_qty), 0),
         COALESCE(bool_or(s.status <> 'delivered'), false)
  INTO v_damaged, v_has_active_transit
  FROM public.pp_shipment_line sl
  INNER JOIN public.pp_shipment s
    ON s.id = sl.shipment_id
    AND s.tenant_id = p_tenant_id
    AND s.deleted_at IS NULL
    AND s.status <> 'cancelled'
  WHERE sl.tenant_id = p_tenant_id
    AND sl.order_line_id = p_line_id
    AND sl.deleted_at IS NULL;

  SELECT COALESCE(sum(
           CASE WHEN s.status IN ('cargo_warehouse', 'in_flight', 'local_warehouse', 'delivered')
             THEN GREATEST(0, sl.qty - sl.cargo_received_qty)
             ELSE 0
           END
         ), 0)
         + COALESCE(sum(
           CASE WHEN s.status IN ('local_warehouse', 'delivered')
             THEN GREATEST(0, sl.cargo_received_qty - sl.local_received_qty - sl.local_damaged_qty)
             ELSE 0
           END
         ), 0)
  INTO v_accounted
  FROM public.pp_shipment_line sl
  INNER JOIN public.pp_shipment s
    ON s.id = sl.shipment_id
    AND s.tenant_id = p_tenant_id
    AND s.deleted_at IS NULL
    AND s.status <> 'cancelled'
  WHERE sl.tenant_id = p_tenant_id
    AND sl.order_line_id = p_line_id
    AND sl.deleted_at IS NULL;

  IF NOT v_has_active_transit
     AND v_refund + v_uk_lost + v_local + v_damaged + v_accounted >= v_needed THEN
    v_placement := 'delivered';
  ELSE
    v_placement := v_line.placement_status;
  END IF;

  IF v_placement IS DISTINCT FROM v_line.placement_status
     AND v_placement IN (
       'added_to_cart', 'order_placed', 'cargo_warehouse', 'in_flight',
       'local_warehouse', 'delivered', 'lost', 'processing'
     ) THEN
    UPDATE public.pp_order_lines l
    SET placement_status = v_placement,
        status = public.pp_derive_order_line_status_from_placement(v_placement),
        updated_at = now()
    WHERE l.id = p_line_id
      AND l.tenant_id = p_tenant_id;
  END IF;
END;
$$;
