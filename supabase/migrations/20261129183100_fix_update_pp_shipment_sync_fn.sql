CREATE OR REPLACE FUNCTION "public"."update_pp_shipment"(
    "p_tenant_id" bigint,
    "p_shipment_id" bigint,
    "p_name" "text" DEFAULT NULL::"text",
    "p_status" "text" DEFAULT NULL::"text",
    "p_pp_cargo_group_id" bigint DEFAULT NULL::bigint,
    "p_clear_cargo_group" boolean DEFAULT false,
    "p_total_weight_kg" numeric DEFAULT NULL::numeric
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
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
    'draft', 'cargo_warehouse', 'in_flight', 'local_warehouse', 'delivered', 'cancelled'
  ) THEN
    RAISE EXCEPTION 'Invalid shipment status: %', p_status USING ERRCODE = '22023';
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
     AND p_status IN ('in_flight', 'local_warehouse', 'delivered') THEN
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
