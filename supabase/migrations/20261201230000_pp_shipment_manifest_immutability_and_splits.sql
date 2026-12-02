-- MVP 1.1: Flight Manifest Immutability, Cancellation & Airport Short-Receive Splits (Cases 17, 18, 20)

-- 1. Extend pp_shipment_line with airport short-receive split columns & cargo liability
ALTER TABLE "public"."pp_shipment_line"
    ADD COLUMN IF NOT EXISTS "returned_to_uk_qty" numeric DEFAULT 0 NOT NULL,
    ADD COLUMN IF NOT EXISTS "cargo_handoff_lost_qty" numeric DEFAULT 0 NOT NULL,
    ADD COLUMN IF NOT EXISTS "liability_party" text,
    ADD COLUMN IF NOT EXISTS "claim_amount" numeric;

ALTER TABLE "public"."pp_shipment_line"
    DROP CONSTRAINT IF EXISTS "pp_shipment_line_returned_to_uk_qty_nonneg",
    ADD CONSTRAINT "pp_shipment_line_returned_to_uk_qty_nonneg" CHECK (("returned_to_uk_qty" >= (0)::numeric));

ALTER TABLE "public"."pp_shipment_line"
    DROP CONSTRAINT IF EXISTS "pp_shipment_line_cargo_handoff_lost_qty_nonneg",
    ADD CONSTRAINT "pp_shipment_line_cargo_handoff_lost_qty_nonneg" CHECK (("cargo_handoff_lost_qty" >= (0)::numeric));

ALTER TABLE "public"."pp_shipment_line"
    DROP CONSTRAINT IF EXISTS "pp_shipment_line_cargo_lost_liability_check",
    ADD CONSTRAINT "pp_shipment_line_cargo_lost_liability_check" CHECK (
      ("cargo_handoff_lost_qty" = (0)::numeric)
      OR ("liability_party" = 'cargo_company' AND "claim_amount" IS NOT NULL AND "claim_amount" > (0)::numeric)
    );

ALTER TABLE "public"."pp_shipment_line"
    DROP CONSTRAINT IF EXISTS "pp_shipment_line_receive_ladder",
    ADD CONSTRAINT "pp_shipment_line_receive_ladder" CHECK (
      ("local_received_qty" + "local_damaged_qty" <= "cargo_received_qty")
      AND ("cargo_received_qty" + "returned_to_uk_qty" + "cargo_handoff_lost_qty" <= "qty")
    );

-- 2. Feed returned_to_uk_qty back into _pp_purchase_batch_uk_ready_qty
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

-- 3. Manifest immutability: block set_pp_shipment_line_qty, add_pp_shipment_lines, remove_pp_shipment_line after draft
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

    RETURN jsonb_build_object(
      'shipment_id', p_shipment_id,
      'order_line_id', p_order_line_id,
      'qty', 0
    );
  END IF;

  SELECT COALESCE(l.received_qty, l.purchased_qty, l.qty, 0) INTO v_cap
  FROM public.pp_order_lines l
  WHERE l.id = p_order_line_id
    AND l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Order line not found' USING ERRCODE = 'P0002';
  END IF;

  SELECT COALESCE(SUM(sl.qty), 0) INTO v_other
  FROM public.pp_shipment_line sl
  INNER JOIN public.pp_shipment sh
    ON sh.id = sl.shipment_id
    AND sh.tenant_id = p_tenant_id
    AND sh.deleted_at IS NULL
    AND sh.status <> 'cancelled'
  WHERE sl.tenant_id = p_tenant_id
    AND sl.order_line_id = p_order_line_id
    AND sl.shipment_id <> p_shipment_id
    AND sl.deleted_at IS NULL;

  IF v_other + p_qty > v_cap THEN
    RAISE EXCEPTION 'Allocated qty (% + %) exceeds order line capacity (%)', v_other, p_qty, v_cap
      USING ERRCODE = '22023';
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
        updated_at = now()
    WHERE sl.id = v_row.id
    RETURNING * INTO v_row;
  ELSE
    INSERT INTO public.pp_shipment_line (tenant_id, shipment_id, order_line_id, qty)
    VALUES (p_tenant_id, p_shipment_id, p_order_line_id, p_qty)
    RETURNING * INTO v_row;
  END IF;

  RETURN jsonb_build_object(
    'id', v_row.id,
    'shipment_id', v_row.shipment_id,
    'order_line_id', v_row.order_line_id,
    'qty', v_row.qty
  );
END;
$$;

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
    END IF;

    SELECT COALESCE(l.received_qty, l.purchased_qty, l.qty, 0) INTO v_cap
    FROM public.pp_order_lines l
    WHERE l.id = v_line_id
      AND l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL;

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
      RAISE EXCEPTION 'Cannot add % to line %: % already allocated of %', v_qty, v_line_id, v_allocated, v_cap
        USING ERRCODE = '22023';
    END IF;

    SELECT sl.qty INTO v_existing
    FROM public.pp_shipment_line sl
    WHERE sl.tenant_id = p_tenant_id
      AND sl.shipment_id = p_shipment_id
      AND sl.order_line_id = v_line_id
      AND sl.deleted_at IS NULL
    FOR UPDATE;

    IF FOUND THEN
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
  END LOOP;

  RETURN public.get_pp_shipment(p_tenant_id, p_shipment_id);
END;
$$;

CREATE OR REPLACE FUNCTION "public"."remove_pp_shipment_line"(
    "p_tenant_id" bigint,
    "p_shipment_id" bigint,
    "p_order_line_id" bigint,
    "p_qty" numeric DEFAULT NULL::numeric
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_row public.pp_shipment_line%ROWTYPE;
  v_status text;
  v_next numeric;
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

  SELECT * INTO v_row
  FROM public.pp_shipment_line sl
  WHERE sl.tenant_id = p_tenant_id
    AND sl.shipment_id = p_shipment_id
    AND sl.order_line_id = p_order_line_id
    AND sl.deleted_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Shipment line allocation not found' USING ERRCODE = 'P0002';
  END IF;

  IF p_qty IS NULL OR p_qty >= v_row.qty THEN
    UPDATE public.pp_shipment_line sl
    SET deleted_at = now(),
        updated_at = now()
    WHERE sl.id = v_row.id;
  ELSE
    IF p_qty <= 0 THEN
      RAISE EXCEPTION 'Quantity must be positive' USING ERRCODE = '22023';
    END IF;
    v_next := v_row.qty - p_qty;
    UPDATE public.pp_shipment_line sl
    SET qty = v_next,
        cargo_received_qty = LEAST(sl.cargo_received_qty, v_next),
        local_received_qty = LEAST(sl.local_received_qty, LEAST(sl.cargo_received_qty, v_next)),
        local_damaged_qty = LEAST(sl.local_damaged_qty, GREATEST(0, LEAST(sl.cargo_received_qty, v_next) - LEAST(sl.local_received_qty, LEAST(sl.cargo_received_qty, v_next)))),
        updated_at = now()
    WHERE sl.id = v_row.id;
  END IF;

  RETURN public.get_pp_shipment(p_tenant_id, p_shipment_id);
END;
$$;

-- 4. Update set_pp_shipment_line_receive to support returned_to_uk_qty, cargo_handoff_lost_qty, liability_party, claim_amount
CREATE OR REPLACE FUNCTION "public"."set_pp_shipment_line_receive"(
    "p_tenant_id" bigint,
    "p_shipment_id" bigint,
    "p_order_line_id" bigint,
    "p_cargo_received_qty" numeric DEFAULT NULL::numeric,
    "p_local_received_qty" numeric DEFAULT NULL::numeric,
    "p_local_damaged_qty" numeric DEFAULT NULL::numeric,
    "p_returned_to_uk_qty" numeric DEFAULT NULL::numeric,
    "p_cargo_handoff_lost_qty" numeric DEFAULT NULL::numeric,
    "p_liability_party" text DEFAULT NULL::text,
    "p_claim_amount" numeric DEFAULT NULL::numeric
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_row public.pp_shipment_line%ROWTYPE;
  v_shipment_status text;
  v_cargo numeric;
  v_local numeric;
  v_damaged numeric;
  v_returned_uk numeric;
  v_cargo_lost numeric;
  v_liability text;
  v_claim numeric;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_row
  FROM public.pp_shipment_line sl
  WHERE sl.tenant_id = p_tenant_id
    AND sl.shipment_id = p_shipment_id
    AND sl.order_line_id = p_order_line_id
    AND sl.deleted_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Shipment line allocation not found' USING ERRCODE = 'P0002';
  END IF;

  SELECT s.status INTO v_shipment_status
  FROM public.pp_shipment s
  WHERE s.id = p_shipment_id
    AND s.tenant_id = p_tenant_id
    AND s.deleted_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Shipment not found' USING ERRCODE = 'P0002';
  END IF;

  IF ((p_cargo_received_qty IS NOT NULL AND p_cargo_received_qty IS DISTINCT FROM v_row.cargo_received_qty)
      OR (p_returned_to_uk_qty IS NOT NULL AND p_returned_to_uk_qty IS DISTINCT FROM v_row.returned_to_uk_qty)
      OR (p_cargo_handoff_lost_qty IS NOT NULL AND p_cargo_handoff_lost_qty IS DISTINCT FROM v_row.cargo_handoff_lost_qty))
     AND v_shipment_status <> 'cargo_warehouse' THEN
    RAISE EXCEPTION 'Cargo receive and short-receive splits can only be edited in cargo_warehouse status' USING ERRCODE = '22023';
  END IF;

  IF ((p_local_received_qty IS NOT NULL AND p_local_received_qty IS DISTINCT FROM v_row.local_received_qty)
      OR (p_local_damaged_qty IS NOT NULL AND p_local_damaged_qty IS DISTINCT FROM v_row.local_damaged_qty))
     AND v_shipment_status <> 'local_warehouse' THEN
    RAISE EXCEPTION 'Local receive and damaged quantities can only be edited in local_warehouse status' USING ERRCODE = '22023';
  END IF;

  v_cargo := COALESCE(p_cargo_received_qty, v_row.cargo_received_qty);
  v_local := COALESCE(p_local_received_qty, v_row.local_received_qty);
  v_damaged := COALESCE(p_local_damaged_qty, v_row.local_damaged_qty);
  v_returned_uk := COALESCE(p_returned_to_uk_qty, v_row.returned_to_uk_qty);
  v_cargo_lost := COALESCE(p_cargo_handoff_lost_qty, v_row.cargo_handoff_lost_qty);
  v_liability := COALESCE(p_liability_party, v_row.liability_party);
  v_claim := COALESCE(p_claim_amount, v_row.claim_amount);

  IF v_cargo < 0 OR v_local < 0 OR v_damaged < 0 OR v_returned_uk < 0 OR v_cargo_lost < 0 THEN
    RAISE EXCEPTION 'Receive quantities cannot be negative' USING ERRCODE = '22023';
  END IF;

  IF v_cargo + v_returned_uk + v_cargo_lost > v_row.qty THEN
    RAISE EXCEPTION 'cargo_received_qty + returned_to_uk_qty + cargo_handoff_lost_qty (% + % + %) cannot exceed manifested qty (%)',
      v_cargo, v_returned_uk, v_cargo_lost, v_row.qty USING ERRCODE = '22023';
  END IF;

  IF v_local + v_damaged > v_cargo THEN
    RAISE EXCEPTION 'local_received_qty + local_damaged_qty (%) cannot exceed cargo_received_qty (%)',
      v_local + v_damaged, v_cargo USING ERRCODE = '22023';
  END IF;

  IF v_cargo_lost > 0 AND (v_liability IS DISTINCT FROM 'cargo_company' OR v_claim IS NULL OR v_claim <= 0) THEN
    RAISE EXCEPTION 'liability_party = cargo_company and positive claim_amount are required when cargo_handoff_lost_qty > 0'
      USING ERRCODE = '22023';
  END IF;

  IF v_cargo_lost = 0 THEN
    v_liability := NULL;
    v_claim := NULL;
  END IF;

  UPDATE public.pp_shipment_line sl
  SET cargo_received_qty = v_cargo,
      local_received_qty = v_local,
      local_damaged_qty = v_damaged,
      returned_to_uk_qty = v_returned_uk,
      cargo_handoff_lost_qty = v_cargo_lost,
      liability_party = v_liability,
      claim_amount = v_claim,
      updated_at = now()
  WHERE sl.id = v_row.id
  RETURNING * INTO v_row;

  PERFORM public.pp_recompute_order_line_placement(p_tenant_id, p_order_line_id);

  RETURN jsonb_build_object(
    'id', v_row.id,
    'shipment_id', v_row.shipment_id,
    'order_line_id', v_row.order_line_id,
    'qty', v_row.qty,
    'cargo_received_qty', v_row.cargo_received_qty,
    'returned_to_uk_qty', v_row.returned_to_uk_qty,
    'cargo_handoff_lost_qty', v_row.cargo_handoff_lost_qty,
    'liability_party', v_row.liability_party,
    'claim_amount', v_row.claim_amount,
    'local_received_qty', v_row.local_received_qty,
    'local_damaged_qty', v_row.local_damaged_qty
  );
END;
$$;

-- 5. Update update_pp_shipment to enforce cargo_received_qty + returned_to_uk_qty + cargo_handoff_lost_qty = qty before cargo_warehouse -> in_flight
CREATE OR REPLACE FUNCTION "public"."update_pp_shipment"(
    "p_tenant_id" bigint,
    "p_shipment_id" bigint,
    "p_name" text DEFAULT NULL::text,
    "p_status" text DEFAULT NULL::text,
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
  v_receive_touched boolean := false;
  v_line_id bigint;
  v_unaccounted_count int;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  IF p_status IS NOT NULL AND p_status NOT IN (
    'draft', 'cargo_warehouse', 'in_flight', 'local_warehouse', 'delivered', 'cancelled'
  ) THEN
    RAISE EXCEPTION 'Invalid shipment status: %', p_status USING ERRCODE = '22023';
  END IF;

  IF p_pp_cargo_group_id IS NOT NULL AND NOT p_clear_cargo_group THEN
    PERFORM 1
    FROM public.pp_people_group g
    WHERE g.id = p_pp_cargo_group_id
      AND g.tenant_id = p_tenant_id
      AND g.group_type = 'cargo'
      AND g.deleted_at IS NULL;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Cargo group not found' USING ERRCODE = 'P0002';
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

  IF v_old_status = 'cargo_warehouse' AND p_status = 'in_flight' THEN
    SELECT COUNT(*) INTO v_unaccounted_count
    FROM public.pp_shipment_line sl
    WHERE sl.tenant_id = p_tenant_id
      AND sl.shipment_id = p_shipment_id
      AND sl.deleted_at IS NULL
      AND (sl.cargo_received_qty + sl.returned_to_uk_qty + sl.cargo_handoff_lost_qty) <> sl.qty;

    IF v_unaccounted_count > 0 THEN
      RAISE EXCEPTION 'All manifest lines must be fully accounted for (cargo_received_qty + returned_to_uk_qty + cargo_handoff_lost_qty = qty) before transitioning to in_flight'
        USING ERRCODE = '22023';
    END IF;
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

-- 6. Add cancel_pp_shipment RPC
CREATE OR REPLACE FUNCTION "public"."cancel_pp_shipment"(
    "p_tenant_id" bigint,
    "p_shipment_id" bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_ship public.pp_shipment%ROWTYPE;
  v_bill_status text;
  v_received_count int;
  v_affected_line_ids bigint[];
  v_line_id bigint;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_ship
  FROM public.pp_shipment s
  WHERE s.id = p_shipment_id
    AND s.tenant_id = p_tenant_id
    AND s.deleted_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Shipment not found' USING ERRCODE = 'P0002';
  END IF;

  IF v_ship.status NOT IN ('draft', 'cargo_warehouse') THEN
    RAISE EXCEPTION 'Shipment can only be cancelled in draft or cargo_warehouse status (current: %)', v_ship.status
      USING ERRCODE = '22023';
  END IF;

  SELECT COUNT(*) INTO v_received_count
  FROM public.pp_shipment_line sl
  WHERE sl.tenant_id = p_tenant_id
    AND sl.shipment_id = p_shipment_id
    AND sl.deleted_at IS NULL
    AND sl.cargo_received_qty > 0;

  IF v_received_count > 0 THEN
    RAISE EXCEPTION 'Cannot cancel shipment: % line(s) already have cargo_received_qty > 0', v_received_count
      USING ERRCODE = '22023';
  END IF;

  IF v_ship.cargo_bill_id IS NOT NULL THEN
    SELECT b.status INTO v_bill_status
    FROM money_kernel.bills b
    WHERE b.id = v_ship.cargo_bill_id
      AND b.tenant_id = p_tenant_id;

    IF FOUND AND v_bill_status NOT IN ('void', 'voided') THEN
      RAISE EXCEPTION 'Cannot cancel shipment: non-voided Cargo AP Bill #% exists (status: %)',
        v_ship.cargo_bill_id, v_bill_status USING ERRCODE = '22023';
    END IF;
  END IF;

  SELECT array_agg(DISTINCT sl.order_line_id) INTO v_affected_line_ids
  FROM public.pp_shipment_line sl
  WHERE sl.tenant_id = p_tenant_id
    AND sl.shipment_id = p_shipment_id
    AND sl.deleted_at IS NULL;

  UPDATE public.pp_shipment s
  SET status = 'cancelled',
      updated_at = now()
  WHERE s.id = p_shipment_id
    AND s.tenant_id = p_tenant_id
  RETURNING * INTO v_ship;

  IF v_affected_line_ids IS NOT NULL THEN
    FOREACH v_line_id IN ARRAY v_affected_line_ids LOOP
      PERFORM public.pp_recompute_order_line_placement(p_tenant_id, v_line_id);
    END LOOP;
  END IF;

  RETURN public._pp_shipment_to_json(v_ship);
END;
$$;

ALTER FUNCTION "public"."cancel_pp_shipment"(bigint, bigint) OWNER TO "postgres";
GRANT EXECUTE ON FUNCTION "public"."cancel_pp_shipment"(bigint, bigint) TO authenticated;
GRANT EXECUTE ON FUNCTION "public"."cancel_pp_shipment"(bigint, bigint) TO service_role;
