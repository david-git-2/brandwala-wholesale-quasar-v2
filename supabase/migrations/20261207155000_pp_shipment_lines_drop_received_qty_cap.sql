-- Drop l.received_qty caps on shipment line add/set (column removed 20261207150100).
-- Keep draft immutability, optional purchase_batch_id, UK warehouse qty check.

CREATE OR REPLACE FUNCTION "public"."set_pp_shipment_line_qty"(
    "p_tenant_id" bigint,
    "p_shipment_id" bigint,
    "p_order_line_id" bigint,
    "p_qty" numeric
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_cap numeric;
  v_other numeric;
  v_status text;
  v_row public.pp_shipment_line%ROWTYPE;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  SELECT sh.status INTO v_status
  FROM public.pp_shipment sh
  WHERE sh.id = p_shipment_id
    AND sh.tenant_id = p_tenant_id
    AND sh.deleted_at IS NULL;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Shipment not found' USING ERRCODE = 'P0002';
  END IF;

  IF v_status <> 'draft' THEN
    RAISE EXCEPTION 'Manifest lines are immutable once shipment is no longer in draft (status: %)', v_status USING ERRCODE = '22023';
  END IF;

  IF p_qty IS NULL OR p_qty <= 0 THEN
    UPDATE public.pp_shipment_line sl
    SET deleted_at = now(),
        updated_at = now()
    WHERE sl.tenant_id = p_tenant_id
      AND sl.shipment_id = p_shipment_id
      AND sl.order_line_id = p_order_line_id
      AND sl.deleted_at IS NULL;

    PERFORM public.pp_recompute_order_line_placement(p_tenant_id, p_order_line_id);

    RETURN jsonb_build_object(
      'shipment_id', p_shipment_id,
      'order_line_id', p_order_line_id,
      'qty', 0
    );
  END IF;

  PERFORM 1
  FROM public.pp_order_lines l
  WHERE l.id = p_order_line_id
    AND l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Order line % not found', p_order_line_id USING ERRCODE = 'P0002';
  END IF;

  v_cap := public._pp_order_line_allocatable_qty(p_tenant_id, p_order_line_id);

  SELECT COALESCE(sum(sl.qty), 0) INTO v_other
  FROM public.pp_shipment_line sl
  INNER JOIN public.pp_shipment s
    ON s.id = sl.shipment_id
    AND s.tenant_id = p_tenant_id
    AND s.deleted_at IS NULL
    AND s.status <> 'cancelled'
  WHERE sl.tenant_id = p_tenant_id
    AND sl.order_line_id = p_order_line_id
    AND sl.shipment_id IS DISTINCT FROM p_shipment_id
    AND sl.deleted_at IS NULL;

  IF v_other + p_qty > v_cap THEN
    RAISE EXCEPTION 'Line % would exceed allocatable qty %', p_order_line_id, v_cap USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_row
  FROM public.pp_shipment_line sl
  WHERE sl.tenant_id = p_tenant_id
    AND sl.shipment_id = p_shipment_id
    AND sl.order_line_id = p_order_line_id
    AND sl.deleted_at IS NULL
  FOR UPDATE;

  IF FOUND THEN
    UPDATE public.pp_shipment_line sl
    SET qty = p_qty,
        cargo_received_qty = LEAST(sl.cargo_received_qty, p_qty),
        local_received_qty = LEAST(sl.local_received_qty, LEAST(sl.cargo_received_qty, p_qty)),
        local_damaged_qty = LEAST(
          sl.local_damaged_qty,
          LEAST(sl.cargo_received_qty, p_qty) - LEAST(sl.local_received_qty, LEAST(sl.cargo_received_qty, p_qty))
        ),
        updated_at = now()
    WHERE sl.id = v_row.id;
  ELSE
    INSERT INTO public.pp_shipment_line (tenant_id, shipment_id, order_line_id, qty)
    VALUES (p_tenant_id, p_shipment_id, p_order_line_id, p_qty);
  END IF;

  PERFORM public.pp_recompute_order_line_placement(p_tenant_id, p_order_line_id);

  RETURN jsonb_build_object(
    'shipment_id', p_shipment_id,
    'order_line_id', p_order_line_id,
    'qty', p_qty
  );
END;
$$;

ALTER FUNCTION "public"."set_pp_shipment_line_qty"(bigint, bigint, bigint, numeric) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."add_pp_shipment_lines"(
    "p_tenant_id" bigint,
    "p_shipment_id" bigint,
    "p_allocations" jsonb
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_item jsonb;
  v_line_id bigint;
  v_batch_id bigint;
  v_qty numeric;
  v_cap numeric;
  v_allocated numeric;
  v_line_supplier_id bigint;
  v_batch_supplier_id bigint;
  v_batch_line_id bigint;
  v_uk_ready numeric;
  v_status text;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  SELECT sh.status INTO v_status
  FROM public.pp_shipment sh
  WHERE sh.id = p_shipment_id
    AND sh.tenant_id = p_tenant_id
    AND sh.deleted_at IS NULL;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Shipment not found' USING ERRCODE = 'P0002';
  END IF;

  IF v_status <> 'draft' THEN
    RAISE EXCEPTION 'Manifest lines are immutable once shipment is no longer in draft (status: %)', v_status USING ERRCODE = '22023';
  END IF;

  IF p_allocations IS NULL OR jsonb_typeof(p_allocations) <> 'array' OR jsonb_array_length(p_allocations) = 0 THEN
    RAISE EXCEPTION 'At least one allocation required' USING ERRCODE = '22023';
  END IF;

  FOR v_item IN SELECT value FROM jsonb_array_elements(p_allocations)
  LOOP
    v_line_id := NULLIF(v_item->>'order_line_id', '')::bigint;
    v_batch_id := NULLIF(v_item->>'purchase_batch_id', '')::bigint;
    v_qty := NULLIF(v_item->>'qty', '')::numeric;

    IF v_line_id IS NULL OR v_qty IS NULL OR v_qty <= 0 THEN
      RAISE EXCEPTION 'Each allocation needs order_line_id and positive qty' USING ERRCODE = '22023';
    END IF;

    SELECT l.pp_supplier_group_id INTO v_line_supplier_id
    FROM public.pp_order_lines l
    WHERE l.id = v_line_id
      AND l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL
    FOR UPDATE;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Order line % not found', v_line_id USING ERRCODE = 'P0002';
    END IF;

    IF v_batch_id IS NOT NULL THEN
      SELECT b.order_line_id, b.pp_supplier_group_id
      INTO v_batch_line_id, v_batch_supplier_id
      FROM public.pp_purchase_batches b
      WHERE b.id = v_batch_id
        AND b.tenant_id = p_tenant_id
        AND b.deleted_at IS NULL
      FOR UPDATE;

      IF NOT FOUND THEN
        RAISE EXCEPTION 'Purchase batch % not found', v_batch_id USING ERRCODE = 'P0002';
      END IF;

      IF v_batch_line_id <> v_line_id THEN
        RAISE EXCEPTION 'Purchase batch % does not belong to order line %', v_batch_id, v_line_id USING ERRCODE = '22023';
      END IF;

      IF v_batch_supplier_id IS DISTINCT FROM v_line_supplier_id THEN
        RAISE EXCEPTION 'Supplier mismatch between purchase batch % and order line %', v_batch_id, v_line_id USING ERRCODE = '22023';
      END IF;

      v_uk_ready := public._pp_purchase_batch_uk_ready_qty(p_tenant_id, v_batch_id);
      IF v_qty > v_uk_ready THEN
        RAISE EXCEPTION 'Cannot allocate % from batch %: only % uk_ready_qty available', v_qty, v_batch_id, v_uk_ready
          USING ERRCODE = '22023';
      END IF;
    ELSE
      v_uk_ready := public._pp_order_line_uk_ready_qty(p_tenant_id, v_line_id);
      IF v_qty > v_uk_ready THEN
        RAISE EXCEPTION 'Cannot allocate % from line %: only % UK warehouse qty available', v_qty, v_line_id, v_uk_ready
          USING ERRCODE = '22023';
      END IF;
    END IF;

    v_cap := public._pp_order_line_allocatable_qty(p_tenant_id, v_line_id);

    SELECT COALESCE(SUM(sl.qty), 0) INTO v_allocated
    FROM public.pp_shipment_line sl
    INNER JOIN public.pp_shipment sh
      ON sh.id = sl.shipment_id
      AND sh.tenant_id = p_tenant_id
      AND sh.deleted_at IS NULL
      AND sh.status <> 'cancelled'
    WHERE sl.tenant_id = p_tenant_id
      AND sl.order_line_id = v_line_id
      AND sl.deleted_at IS NULL;

    IF v_allocated + v_qty > v_cap THEN
      RAISE EXCEPTION 'Line % would exceed allocatable qty %', v_line_id, v_cap USING ERRCODE = '22023';
    END IF;

    IF EXISTS (
      SELECT 1
      FROM public.pp_shipment_line sl
      WHERE sl.tenant_id = p_tenant_id
        AND sl.shipment_id = p_shipment_id
        AND sl.order_line_id = v_line_id
        AND sl.deleted_at IS NULL
    ) THEN
      UPDATE public.pp_shipment_line sl
      SET qty = sl.qty + v_qty,
          purchase_batch_id = COALESCE(sl.purchase_batch_id, v_batch_id),
          updated_at = now()
      WHERE sl.tenant_id = p_tenant_id
        AND sl.shipment_id = p_shipment_id
        AND sl.order_line_id = v_line_id
        AND sl.deleted_at IS NULL;
    ELSE
      INSERT INTO public.pp_shipment_line (tenant_id, shipment_id, order_line_id, purchase_batch_id, qty)
      VALUES (p_tenant_id, p_shipment_id, v_line_id, v_batch_id, v_qty);
    END IF;

    PERFORM public.pp_recompute_order_line_placement(p_tenant_id, v_line_id);
  END LOOP;

  RETURN public.get_pp_shipment(p_tenant_id, p_shipment_id);
END;
$$;

ALTER FUNCTION "public"."add_pp_shipment_lines"(bigint, bigint, jsonb) OWNER TO "postgres";
