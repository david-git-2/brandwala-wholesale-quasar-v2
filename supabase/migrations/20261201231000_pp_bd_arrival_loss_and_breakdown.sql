-- MVP 1.2: In-Flight & BD Arrival Loss/Damage & BD Warehouse Loss (Cases 19, 24, 25, 34)

-- 1. Extend pp_shipment_line with flight_lost_qty and local_lost_qty
ALTER TABLE "public"."pp_shipment_line"
    ADD COLUMN IF NOT EXISTS "flight_lost_qty" numeric DEFAULT 0 NOT NULL,
    ADD COLUMN IF NOT EXISTS "local_lost_qty" numeric DEFAULT 0 NOT NULL;

ALTER TABLE "public"."pp_shipment_line"
    DROP CONSTRAINT IF EXISTS "pp_shipment_line_flight_lost_qty_nonneg",
    ADD CONSTRAINT "pp_shipment_line_flight_lost_qty_nonneg" CHECK (("flight_lost_qty" >= (0)::numeric));

ALTER TABLE "public"."pp_shipment_line"
    DROP CONSTRAINT IF EXISTS "pp_shipment_line_local_lost_qty_nonneg",
    ADD CONSTRAINT "pp_shipment_line_local_lost_qty_nonneg" CHECK (("local_lost_qty" >= (0)::numeric));

ALTER TABLE "public"."pp_shipment_line"
    DROP CONSTRAINT IF EXISTS "pp_shipment_line_receive_ladder",
    ADD CONSTRAINT "pp_shipment_line_receive_ladder" CHECK (
      ("local_received_qty" + "local_damaged_qty" + "flight_lost_qty" <= "cargo_received_qty")
      AND ("local_lost_qty" <= "local_received_qty")
      AND ("cargo_received_qty" + "returned_to_uk_qty" + "cargo_handoff_lost_qty" <= "qty")
    );

-- 2. Update set_pp_shipment_line_receive to support p_flight_lost_qty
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
    "p_claim_amount" numeric DEFAULT NULL::numeric,
    "p_flight_lost_qty" numeric DEFAULT NULL::numeric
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
  v_flight_lost numeric;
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
      OR (p_local_damaged_qty IS NOT NULL AND p_local_damaged_qty IS DISTINCT FROM v_row.local_damaged_qty)
      OR (p_flight_lost_qty IS NOT NULL AND p_flight_lost_qty IS DISTINCT FROM v_row.flight_lost_qty))
     AND v_shipment_status <> 'local_warehouse' THEN
    RAISE EXCEPTION 'Local receive, damaged, and flight lost quantities can only be edited in local_warehouse status' USING ERRCODE = '22023';
  END IF;

  v_cargo := COALESCE(p_cargo_received_qty, v_row.cargo_received_qty);
  v_local := COALESCE(p_local_received_qty, v_row.local_received_qty);
  v_damaged := COALESCE(p_local_damaged_qty, v_row.local_damaged_qty);
  v_flight_lost := COALESCE(p_flight_lost_qty, v_row.flight_lost_qty);
  v_returned_uk := COALESCE(p_returned_to_uk_qty, v_row.returned_to_uk_qty);
  v_cargo_lost := COALESCE(p_cargo_handoff_lost_qty, v_row.cargo_handoff_lost_qty);
  v_liability := COALESCE(p_liability_party, v_row.liability_party);
  v_claim := COALESCE(p_claim_amount, v_row.claim_amount);

  IF v_cargo < 0 OR v_local < 0 OR v_damaged < 0 OR v_flight_lost < 0 OR v_returned_uk < 0 OR v_cargo_lost < 0 THEN
    RAISE EXCEPTION 'Receive quantities cannot be negative' USING ERRCODE = '22023';
  END IF;

  IF v_cargo + v_returned_uk + v_cargo_lost > v_row.qty THEN
    RAISE EXCEPTION 'cargo_received_qty + returned_to_uk_qty + cargo_handoff_lost_qty (% + % + %) cannot exceed manifested qty (%)',
      v_cargo, v_returned_uk, v_cargo_lost, v_row.qty USING ERRCODE = '22023';
  END IF;

  IF v_local + v_damaged + v_flight_lost > v_cargo THEN
    RAISE EXCEPTION 'local_received_qty + local_damaged_qty + flight_lost_qty (%) cannot exceed cargo_received_qty (%)',
      v_local + v_damaged + v_flight_lost, v_cargo USING ERRCODE = '22023';
  END IF;

  IF v_cargo_lost > 0 AND (v_liability IS DISTINCT FROM 'cargo_company' OR v_claim IS NULL OR v_claim <= 0) THEN
    RAISE EXCEPTION 'liability_party = cargo_company and positive claim_amount are required when cargo_handoff_lost_qty > 0'
      USING ERRCODE = '22023';
  END IF;

  IF v_cargo_lost = 0 AND v_row.local_lost_qty = 0 THEN
    v_liability := NULL;
    v_claim := NULL;
  END IF;

  UPDATE public.pp_shipment_line sl
  SET cargo_received_qty = v_cargo,
      local_received_qty = v_local,
      local_damaged_qty = v_damaged,
      flight_lost_qty = v_flight_lost,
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
    'local_damaged_qty', v_row.local_damaged_qty,
    'flight_lost_qty', v_row.flight_lost_qty,
    'local_lost_qty', v_row.local_lost_qty
  );
END;
$$;

-- 3. Update update_pp_shipment to require local_received_qty + local_damaged_qty + flight_lost_qty = cargo_received_qty before moving to delivered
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

  IF p_status = 'delivered' AND v_old_status IS DISTINCT FROM 'delivered' THEN
    SELECT COUNT(*) INTO v_unaccounted_count
    FROM public.pp_shipment_line sl
    WHERE sl.tenant_id = p_tenant_id
      AND sl.shipment_id = p_shipment_id
      AND sl.deleted_at IS NULL
      AND (sl.local_received_qty + sl.local_damaged_qty + sl.flight_lost_qty) <> sl.cargo_received_qty;

    IF v_unaccounted_count > 0 THEN
      RAISE EXCEPTION 'All manifest lines must be fully accounted for (local_received_qty + local_damaged_qty + flight_lost_qty = cargo_received_qty) before transitioning to delivered'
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

-- 4. Cap packed_qty by (local_received_qty - local_lost_qty)
CREATE OR REPLACE FUNCTION "public"."_pp_enforce_bundle_packed_qty_conservation"()
RETURNS trigger
LANGUAGE "plpgsql"
SECURITY DEFINER
SET "search_path" TO 'public'
AS $$
DECLARE
  v_packable numeric;
  v_other_packed numeric;
  v_total_packed numeric;
BEGIN
  IF NEW.deleted_at IS NOT NULL THEN
    RETURN NEW;
  END IF;

  SELECT GREATEST(0, sl.local_received_qty - sl.local_lost_qty) INTO v_packable
  FROM public.pp_shipment_line sl
  WHERE sl.id = NEW.shipment_line_id
    AND sl.tenant_id = NEW.tenant_id
    AND sl.deleted_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Shipment line % not found', NEW.shipment_line_id USING ERRCODE = 'P0002';
  END IF;

  SELECT COALESCE(SUM(bbsl.packed_qty), 0) INTO v_other_packed
  FROM public.bill_bundle_shipment_lines bbsl
  WHERE bbsl.tenant_id = NEW.tenant_id
    AND bbsl.shipment_line_id = NEW.shipment_line_id
    AND bbsl.deleted_at IS NULL
    AND bbsl.id IS DISTINCT FROM NEW.id;

  v_total_packed := v_other_packed + NEW.packed_qty;

  IF v_total_packed > v_packable THEN
    RAISE EXCEPTION 'Total packed_qty (%) exceeds packable qty (local_received_qty - local_lost_qty = %) for shipment line %',
      v_total_packed, v_packable, NEW.shipment_line_id
      USING ERRCODE = '22023';
  END IF;

  RETURN NEW;
END;
$$;

-- 5. Add record_pp_bd_warehouse_loss RPC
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
      liability_party = 'brandwala',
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

ALTER FUNCTION "public"."record_pp_bd_warehouse_loss"(bigint, bigint, numeric) OWNER TO "postgres";
GRANT EXECUTE ON FUNCTION "public"."record_pp_bd_warehouse_loss"(bigint, bigint, numeric) TO authenticated;
GRANT EXECUTE ON FUNCTION "public"."record_pp_bd_warehouse_loss"(bigint, bigint, numeric) TO service_role;

-- 6. Replace 0 placeholders for cargo_lost, local_damaged, local_lost in get_pp_order_line_stage_breakdown
CREATE OR REPLACE FUNCTION public.get_pp_order_line_stage_breakdown(
  p_tenant_id bigint,
  p_order_line_id bigint
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_line record;
  v_placed_sum numeric := 0;
  v_uk_good numeric := 0;
  v_uk_refund numeric := 0;
  v_uk_lost numeric := 0;
  v_open_complaint numeric := 0;
  v_cargo_shipped numeric := 0;
  v_cargo_lost numeric := 0;
  v_local_damaged numeric := 0;
  v_local_lost numeric := 0;
  v_in_flight numeric := 0;
  v_uk_ready numeric := 0;
  v_uk_pending numeric := 0;
  v_cancelled numeric := 0;
  v_unplaced_open numeric := 0;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  SELECT id, COALESCE(qty, 0) AS needed_qty, status
  INTO v_line
  FROM public.pp_order_lines
  WHERE id = p_order_line_id
    AND tenant_id = p_tenant_id
    AND deleted_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Order line % not found', p_order_line_id USING ERRCODE = 'P0002';
  END IF;

  SELECT COALESCE(SUM(placed_qty), 0)
  INTO v_placed_sum
  FROM public.pp_purchase_batches
  WHERE order_line_id = p_order_line_id
    AND tenant_id = p_tenant_id
    AND deleted_at IS NULL;

  SELECT COALESCE(SUM(cancelled_qty), 0)
  INTO v_cancelled
  FROM public.pp_order_line_cancellations
  WHERE order_line_id = p_order_line_id
    AND tenant_id = p_tenant_id;

  SELECT COALESCE(SUM(opi.received_qty), 0)
  INTO v_uk_good
  FROM public.pp_origin_parcel_items opi
  JOIN public.pp_purchase_batches b ON b.id = opi.purchase_batch_id
  WHERE b.order_line_id = p_order_line_id
    AND opi.tenant_id = p_tenant_id
    AND opi.item_condition = 'good'
    AND opi.deleted_at IS NULL;

  SELECT
    COALESCE(SUM(CASE WHEN c.resolution_type IN ('refund_ap_credit', 'refund_cash') THEN c.qty ELSE 0 END), 0),
    COALESCE(SUM(CASE WHEN c.resolution_type = 'write_off_lost' THEN c.qty ELSE 0 END), 0)
  INTO v_uk_refund, v_uk_lost
  FROM public.pp_uk_complaints c
  JOIN public.pp_purchase_batches b ON b.id = c.purchase_batch_id
  WHERE b.order_line_id = p_order_line_id
    AND c.tenant_id = p_tenant_id
    AND c.status = 'resolved';

  SELECT COALESCE(SUM(c.qty), 0)
  INTO v_open_complaint
  FROM public.pp_uk_complaints c
  JOIN public.pp_purchase_batches b ON b.id = c.purchase_batch_id
  WHERE b.order_line_id = p_order_line_id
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
