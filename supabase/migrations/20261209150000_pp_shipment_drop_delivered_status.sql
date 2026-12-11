-- Cargo shipments end at local_warehouse. Delivered is order-line packing/handoff only.

UPDATE public.pp_shipment
SET status = 'local_warehouse',
    updated_at = now()
WHERE status = 'delivered';

UPDATE public.pp_order_lines
SET placement_status = 'local_warehouse',
    status = public.pp_derive_order_line_status_from_placement('local_warehouse'),
    updated_at = now()
WHERE deleted_at IS NULL
  AND placement_status = 'delivered'
  AND COALESCE(delivered_qty, 0) = 0;

ALTER TABLE public.pp_shipment
  DROP CONSTRAINT IF EXISTS pp_shipment_status_check;

ALTER TABLE public.pp_shipment
  ADD CONSTRAINT pp_shipment_status_check
  CHECK (status = ANY (ARRAY[
    'draft'::text,
    'cargo_warehouse'::text,
    'in_flight'::text,
    'local_warehouse'::text,
    'cancelled'::text
  ]));

COMMENT ON COLUMN public.pp_shipment.status IS
  'Cargo flight: draft → cargo_warehouse → in_flight → local_warehouse. Not delivered.';

CREATE OR REPLACE FUNCTION public.pp_recompute_order_line_placement(
    p_tenant_id bigint,
    p_line_id bigint
) RETURNS void
    LANGUAGE plpgsql
    SECURITY DEFINER
    SET search_path TO public
    AS $$
DECLARE
  v_line public.pp_order_lines%ROWTYPE;
  v_needed numeric;
  v_refund numeric;
  v_uk_lost numeric;
  v_local numeric;
  v_damaged numeric;
  v_accounted numeric;
  v_has_open_flight boolean;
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

  IF v_line.placement_status IN ('cancelled', 'draft', 'delivered')
     OR v_line.status IN ('draft', 'cancelled', 'done') THEN
    RETURN;
  END IF;

  v_needed := v_line.needed_qty;
  v_refund := public._pp_order_line_batch_refund_sum(p_tenant_id, p_line_id);
  v_uk_lost := public._pp_order_line_batch_lost_sum(p_tenant_id, p_line_id);
  v_local := public._pp_order_line_local_received_sum(p_tenant_id, p_line_id);

  SELECT COALESCE(sum(sl.local_damaged_qty), 0),
         COALESCE(bool_or(s.status IN ('draft', 'cargo_warehouse', 'in_flight')), false)
  INTO v_damaged, v_has_open_flight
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
           CASE WHEN s.status IN ('cargo_warehouse', 'in_flight', 'local_warehouse')
             THEN GREATEST(0, sl.qty - sl.cargo_received_qty)
             ELSE 0
           END
         ), 0)
         + COALESCE(sum(
           CASE WHEN s.status = 'local_warehouse'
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

  IF NOT v_has_open_flight
     AND v_refund + v_uk_lost + v_local + v_damaged + v_accounted >= v_needed THEN
    v_placement := 'local_warehouse';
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

CREATE OR REPLACE FUNCTION public.update_pp_shipment(
    p_tenant_id bigint,
    p_shipment_id bigint,
    p_name text DEFAULT NULL,
    p_status text DEFAULT NULL,
    p_pp_cargo_group_id bigint DEFAULT NULL,
    p_clear_cargo_group boolean DEFAULT false,
    p_total_weight_kg numeric DEFAULT NULL
) RETURNS jsonb
    LANGUAGE plpgsql
    SECURITY DEFINER
    SET search_path TO public
    AS $$
DECLARE
  v_row public.pp_shipment%ROWTYPE;
  v_old_status text;
  v_new_status text;
  v_line_id bigint;
  v_receive_touched boolean := false;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  IF p_name IS NOT NULL AND length(trim(coalesce(p_name, ''))) = 0 THEN
    RAISE EXCEPTION 'Shipment name cannot be blank' USING ERRCODE = '22023';
  END IF;

  IF p_status IS NOT NULL AND p_status NOT IN (
    'draft', 'cargo_warehouse', 'in_flight', 'local_warehouse', 'cancelled'
  ) THEN
    RAISE EXCEPTION 'Invalid shipment status: % (cargo flight ends at local_warehouse)', p_status USING ERRCODE = '22023';
  END IF;

  IF p_pp_cargo_group_id IS NOT NULL THEN
    PERFORM 1
    FROM public.pp_people_group g
    WHERE g.id = p_pp_cargo_group_id
      AND g.tenant_id = p_tenant_id
      AND g.type = 'cargo'
      AND g.deleted_at IS NULL;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Invalid cargo group' USING ERRCODE = '22023';
    END IF;
  END IF;

  SELECT s.status INTO v_old_status
  FROM public.pp_shipment s
  WHERE s.id = p_shipment_id
    AND s.tenant_id = p_tenant_id
    AND s.deleted_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Shipment not found' USING ERRCODE = 'P0002';
  END IF;

  IF v_old_status = 'draft'
     AND p_status IS NOT NULL
     AND p_status IN ('in_flight', 'local_warehouse') THEN
    RAISE EXCEPTION 'Cannot skip cargo_warehouse from draft' USING ERRCODE = '22023';
  END IF;

  UPDATE public.pp_shipment s
  SET name = COALESCE(nullif(trim(p_name), ''), s.name),
      status = COALESCE(p_status, s.status),
      pp_cargo_group_id = CASE
        WHEN p_clear_cargo_group THEN NULL
        WHEN p_pp_cargo_group_id IS NOT NULL THEN p_pp_cargo_group_id
        ELSE s.pp_cargo_group_id
      END,
      total_weight_kg = COALESCE(p_total_weight_kg, s.total_weight_kg),
      updated_at = now()
  WHERE s.id = p_shipment_id
    AND s.tenant_id = p_tenant_id
    AND s.deleted_at IS NULL
  RETURNING * INTO v_row;

  v_new_status := v_row.status;

  IF v_new_status = 'cargo_warehouse'
     AND v_old_status IS DISTINCT FROM 'cargo_warehouse' THEN
    UPDATE public.pp_shipment_line sl
    SET cargo_received_qty = sl.qty,
        updated_at = now()
    WHERE sl.tenant_id = p_tenant_id
      AND sl.shipment_id = p_shipment_id
      AND sl.deleted_at IS NULL
      AND sl.cargo_received_qty = 0
      AND sl.qty > 0;
    IF FOUND THEN
      v_receive_touched := true;
    END IF;
  END IF;

  IF v_new_status = 'local_warehouse'
     AND v_old_status IS DISTINCT FROM 'local_warehouse' THEN
    UPDATE public.pp_shipment_line sl
    SET local_received_qty = sl.cargo_received_qty,
        updated_at = now()
    WHERE sl.tenant_id = p_tenant_id
      AND sl.shipment_id = p_shipment_id
      AND sl.deleted_at IS NULL
      AND sl.local_received_qty = 0
      AND sl.cargo_received_qty > 0;
    IF FOUND THEN
      v_receive_touched := true;
    END IF;
  END IF;

  IF v_receive_touched THEN
    FOR v_line_id IN
      SELECT DISTINCT sl.order_line_id
      FROM public.pp_shipment_line sl
      WHERE sl.tenant_id = p_tenant_id
        AND sl.shipment_id = p_shipment_id
        AND sl.deleted_at IS NULL
    LOOP
      PERFORM public.pp_recompute_order_line_placement(p_tenant_id, v_line_id);
    END LOOP;
  END IF;

  RETURN public._pp_shipment_to_json(v_row);
END;
$$;

GRANT ALL ON FUNCTION public.pp_recompute_order_line_placement(bigint, bigint)
  TO anon, authenticated, service_role;
GRANT ALL ON FUNCTION public.update_pp_shipment(bigint, bigint, text, text, bigint, boolean, numeric)
  TO anon, authenticated, service_role;
