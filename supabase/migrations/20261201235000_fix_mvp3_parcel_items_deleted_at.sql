-- Remove non-existent deleted_at filter on pp_origin_parcel_items in _pp_purchase_batch_uk_ready_qty and get_pp_order_line_stage_breakdown

CREATE OR REPLACE FUNCTION "public"."_pp_purchase_batch_uk_ready_qty"(
    "p_tenant_id" bigint,
    "p_purchase_batch_id" bigint
) RETURNS numeric
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_good_received numeric := 0;
  v_shipped numeric := 0;
BEGIN
  IF p_purchase_batch_id IS NULL THEN
    RETURN 0;
  END IF;

  IF to_regclass('public.pp_origin_parcel_items') IS NOT NULL THEN
    EXECUTE $sql$
      SELECT COALESCE(SUM(pi.received_qty), 0)
      FROM public.pp_origin_parcel_items pi
      WHERE pi.tenant_id = $1
        AND pi.purchase_batch_id = $2
        AND pi.item_condition = 'good'
    $sql$ INTO v_good_received USING p_tenant_id, p_purchase_batch_id;
  ELSE
    SELECT COALESCE(b.placed_qty, 0) INTO v_good_received
    FROM public.pp_purchase_batches b
    WHERE b.id = p_purchase_batch_id
      AND b.tenant_id = p_tenant_id
      AND b.deleted_at IS NULL;
  END IF;

  SELECT COALESCE(SUM(GREATEST(0, sl.qty - COALESCE(sl.returned_to_uk_qty, 0))), 0) INTO v_shipped
  FROM public.pp_shipment_line sl
  INNER JOIN public.pp_shipment s
    ON s.id = sl.shipment_id
    AND s.tenant_id = p_tenant_id
    AND s.deleted_at IS NULL
    AND s.status <> 'cancelled'
  WHERE sl.tenant_id = p_tenant_id
    AND sl.purchase_batch_id = p_purchase_batch_id
    AND sl.deleted_at IS NULL;

  RETURN GREATEST(0, COALESCE(v_good_received, 0) - COALESCE(v_shipped, 0));
END;
$$;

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
  v_cargo_lost numeric := 0;
  v_local_damaged numeric := 0;
  v_local_lost numeric := 0;
  v_in_flight numeric := 0;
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
    AND tenant_id = p_tenant_id
    AND deleted_at IS NULL;

  IF v_line.id IS NULL THEN
    RAISE EXCEPTION 'Order line % not found', p_order_line_id USING ERRCODE = 'P0002';
  END IF;

  v_cancelled := v_line.cancelled_qty;

  SELECT
    COALESCE(SUM(b.placed_qty), 0),
    COALESCE(SUM(b.uk_refund_qty), 0),
    COALESCE(SUM(b.uk_lost_qty), 0)
  INTO v_placed_sum, v_uk_refund, v_uk_lost
  FROM public.pp_purchase_batches b
  WHERE b.order_line_id = p_order_line_id
    AND b.tenant_id = p_tenant_id
    AND b.deleted_at IS NULL;

  SELECT COALESCE(SUM(opi.received_qty), 0)
  INTO v_uk_good
  FROM public.pp_origin_parcel_items opi
  JOIN public.pp_purchase_batches b ON b.id = opi.purchase_batch_id
  WHERE b.order_line_id = p_order_line_id
    AND b.tenant_id = p_tenant_id
    AND b.deleted_at IS NULL
    AND opi.tenant_id = p_tenant_id
    AND opi.item_condition = 'good';

  SELECT COALESCE(SUM(c.qty), 0)
  INTO v_open_complaint
  FROM public.pp_uk_complaints c
  JOIN public.pp_purchase_batches b ON b.id = c.purchase_batch_id
  WHERE b.order_line_id = p_order_line_id
    AND b.deleted_at IS NULL
    AND c.tenant_id = p_tenant_id
    AND c.status = 'open';

  SELECT
    COALESCE(SUM(GREATEST(0, sl.qty - COALESCE(sl.returned_to_uk_qty, 0))), 0),
    COALESCE(SUM(COALESCE(sl.cargo_handoff_lost_qty, 0) + COALESCE(sl.flight_lost_qty, 0)), 0),
    COALESCE(SUM(COALESCE(sl.local_damaged_qty, 0)), 0),
    COALESCE(SUM(COALESCE(sl.local_lost_qty, 0)), 0)
  INTO v_cargo_shipped, v_cargo_lost, v_local_damaged, v_local_lost
  FROM public.pp_shipment_line sl
  JOIN public.pp_shipment s
    ON s.id = sl.shipment_id
    AND s.tenant_id = p_tenant_id
    AND s.deleted_at IS NULL
    AND s.status <> 'cancelled'
  WHERE sl.order_line_id = p_order_line_id
    AND sl.tenant_id = p_tenant_id
    AND sl.deleted_at IS NULL;

  v_in_flight := GREATEST(0, v_cargo_shipped - v_cargo_lost - v_local_damaged - v_local_lost);
  v_uk_ready := GREATEST(0, v_uk_good - v_cargo_shipped);
  v_uk_pending := GREATEST(0, v_placed_sum - v_uk_good - v_open_complaint - v_uk_refund - v_uk_lost);
  v_unplaced_open := GREATEST(0, v_line.needed_qty - v_placed_sum - v_cancelled);

  RETURN jsonb_build_object(
    'needed_qty', v_line.needed_qty,
    'delivered', 0,
    'packed', 0,
    'bd_warehouse', 0,
    'in_flight', v_in_flight,
    'cargo_pending', 0,
    'uk_ready', v_uk_ready,
    'uk_pending', v_uk_pending,
    'open_complaint', v_open_complaint,
    'unplaced_open', v_unplaced_open,
    'cancelled', v_cancelled,
    'uk_refund', v_uk_refund,
    'uk_lost', v_uk_lost,
    'cargo_lost', v_cargo_lost,
    'local_damaged', v_local_damaged,
    'local_lost', v_local_lost
  );
END;
$$;
