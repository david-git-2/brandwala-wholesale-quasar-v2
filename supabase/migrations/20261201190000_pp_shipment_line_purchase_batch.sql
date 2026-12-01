-- MVP 2.3: Cargo Manifest & Flight Lifecycle (pp_shipment & pp_shipment_line)
-- Links pp_shipment_line to pp_purchase_batches, enforces uk_ready_qty,
-- and preserves pp_supplier_group_id isolation on manifest RPCs.

-- 1. Add purchase_batch_id to pp_shipment_line
ALTER TABLE "public"."pp_shipment_line"
    ADD COLUMN IF NOT EXISTS "purchase_batch_id" bigint REFERENCES "public"."pp_purchase_batches"("id") ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS "pp_shipment_line_purchase_batch_idx"
    ON "public"."pp_shipment_line" ("purchase_batch_id")
    WHERE ("deleted_at" IS NULL AND "purchase_batch_id" IS NOT NULL);

-- 2. Helper: compute uk_ready_qty for a purchase batch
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
        AND pi.deleted_at IS NULL
    $sql$ INTO v_good_received USING p_tenant_id, p_purchase_batch_id;
  ELSE
    SELECT COALESCE(b.placed_qty, 0) INTO v_good_received
    FROM public.pp_purchase_batches b
    WHERE b.id = p_purchase_batch_id
      AND b.tenant_id = p_tenant_id
      AND b.deleted_at IS NULL;
  END IF;

  SELECT COALESCE(SUM(sl.qty), 0) INTO v_shipped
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

-- 3. Update add_pp_shipment_lines to support purchase_batch_id & uk_ready_qty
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
  v_existing numeric;
  v_line_supplier_id bigint;
  v_batch_supplier_id bigint;
  v_batch_line_id bigint;
  v_uk_ready numeric;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM 1
  FROM public.pp_shipment sh
  WHERE sh.id = p_shipment_id
    AND sh.tenant_id = p_tenant_id
    AND sh.deleted_at IS NULL;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Shipment not found' USING ERRCODE = 'P0002';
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

      IF v_batch_line_id IS DISTINCT FROM v_line_id THEN
        RAISE EXCEPTION 'Purchase batch % does not belong to order line %', v_batch_id, v_line_id USING ERRCODE = '22023';
      END IF;

      IF v_line_supplier_id IS NOT NULL AND v_batch_supplier_id IS DISTINCT FROM v_line_supplier_id THEN
        RAISE EXCEPTION 'Supplier group mismatch for purchase batch %', v_batch_id USING ERRCODE = '42501';
      END IF;

      v_uk_ready := public._pp_purchase_batch_uk_ready_qty(p_tenant_id, v_batch_id);
      IF v_qty > v_uk_ready THEN
        RAISE EXCEPTION 'Batch % would exceed UK ready qty %', v_batch_id, v_uk_ready USING ERRCODE = '22023';
      END IF;
    END IF;

    v_cap := public._pp_order_line_allocatable_qty(p_tenant_id, v_line_id);

    SELECT COALESCE(sum(sl.qty), 0) INTO v_allocated
    FROM public.pp_shipment_line sl
    INNER JOIN public.pp_shipment s
      ON s.id = sl.shipment_id
      AND s.tenant_id = p_tenant_id
      AND s.deleted_at IS NULL
      AND s.status <> 'cancelled'
    WHERE sl.tenant_id = p_tenant_id
      AND sl.order_line_id = v_line_id
      AND sl.deleted_at IS NULL;

    IF v_allocated + v_qty > v_cap THEN
      RAISE EXCEPTION 'Line % would exceed allocatable qty %', v_line_id, v_cap USING ERRCODE = '22023';
    END IF;
  END LOOP;

  FOR v_item IN SELECT value FROM jsonb_array_elements(p_allocations)
  LOOP
    v_line_id := NULLIF(v_item->>'order_line_id', '')::bigint;
    v_batch_id := NULLIF(v_item->>'purchase_batch_id', '')::bigint;
    v_qty := NULLIF(v_item->>'qty', '')::numeric;

    SELECT sl.qty INTO v_existing
    FROM public.pp_shipment_line sl
    WHERE sl.tenant_id = p_tenant_id
      AND sl.shipment_id = p_shipment_id
      AND sl.order_line_id = v_line_id
      AND sl.deleted_at IS NULL;

    IF v_existing IS NOT NULL THEN
      UPDATE public.pp_shipment_line sl
      SET qty = sl.qty + v_qty,
          purchase_batch_id = COALESCE(v_batch_id, sl.purchase_batch_id),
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

  RETURN jsonb_build_object(
    'shipment_id', p_shipment_id,
    'allocations', p_allocations
  );
END;
$$;
