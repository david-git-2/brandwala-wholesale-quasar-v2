-- Proxy purchase: qty bucket RPCs (from schemas/proxy_purchase/03_rpcs.sql)
DROP FUNCTION IF EXISTS public.update_pp_order_line_staff(bigint, bigint, text, numeric, text, text, text, text, text, numeric, bigint, bigint, boolean, text, numeric, numeric, text);
CREATE OR REPLACE FUNCTION "public"."_pp_order_line_shipments_json"(
    "p_tenant_id" bigint,
    "p_line_id" bigint
) RETURNS "jsonb"
    LANGUAGE "sql"
    STABLE
    AS $$
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'shipment_id', s.id,
        'shipment_code', s.shipment_code,
        'name', s.name,
        'status', s.status,
        'qty', sl.qty,
        'cargo_received_qty', sl.cargo_received_qty,
        'local_received_qty', sl.local_received_qty,
        'local_damaged_qty', sl.local_damaged_qty
      )
      ORDER BY s.created_at DESC, s.id DESC
    ),
    '[]'::jsonb
  )
  FROM public.pp_shipment_line sl
  INNER JOIN public.pp_shipment s
    ON s.id = sl.shipment_id
    AND s.tenant_id = p_tenant_id
    AND s.deleted_at IS NULL
  WHERE sl.tenant_id = p_tenant_id
    AND sl.order_line_id = p_line_id
    AND sl.deleted_at IS NULL;
$$;

ALTER FUNCTION "public"."_pp_order_line_shipments_json"(bigint, bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_allocatable_qty"(
    "p_tenant_id" bigint,
    "p_line_id" bigint
) RETURNS numeric
    LANGUAGE "sql"
    STABLE
    AS $$
  SELECT GREATEST(
    l.needed_qty
      - COALESCE(l.uk_refund_qty, 0)
      - COALESCE(l.uk_lost_qty, 0),
    0
  )
  FROM public.pp_order_lines l
  WHERE l.tenant_id = p_tenant_id
    AND l.id = p_line_id
    AND l.deleted_at IS NULL;
$$;

ALTER FUNCTION "public"."_pp_order_line_allocatable_qty"(bigint, bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_local_received_sum"(
    "p_tenant_id" bigint,
    "p_line_id" bigint
) RETURNS numeric
    LANGUAGE "sql"
    STABLE
    AS $$
  SELECT COALESCE(sum(sl.local_received_qty), 0)
  FROM public.pp_shipment_line sl
  INNER JOIN public.pp_shipment s
    ON s.id = sl.shipment_id
    AND s.tenant_id = p_tenant_id
    AND s.deleted_at IS NULL
    AND s.status <> 'cancelled'
  WHERE sl.tenant_id = p_tenant_id
    AND sl.order_line_id = p_line_id
    AND sl.deleted_at IS NULL;
$$;

ALTER FUNCTION "public"."_pp_order_line_local_received_sum"(bigint, bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_ap_billable_qty"(
    "p_tenant_id" bigint,
    "p_line_id" bigint
) RETURNS numeric
    LANGUAGE "sql"
    STABLE
    AS $$
  SELECT GREATEST(
    COALESCE(l.placed_qty, l.needed_qty, 0)
      - COALESCE(l.uk_refund_qty, 0)
      - public._pp_order_line_billed_qty(p_tenant_id, p_line_id, 'proxy_purchase_ap'),
    0
  )
  FROM public.pp_order_lines l
  WHERE l.tenant_id = p_tenant_id
    AND l.id = p_line_id
    AND l.deleted_at IS NULL;
$$;

ALTER FUNCTION "public"."_pp_order_line_ap_billable_qty"(bigint, bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_ar_billable_qty"(
    "p_tenant_id" bigint,
    "p_line_id" bigint
) RETURNS numeric
    LANGUAGE "sql"
    STABLE
    AS $$
  SELECT GREATEST(
    public._pp_order_line_local_received_sum(p_tenant_id, p_line_id)
      - public._pp_order_line_billed_qty(p_tenant_id, p_line_id, 'proxy_purchase_ar'),
    0
  );
$$;

ALTER FUNCTION "public"."_pp_order_line_ar_billable_qty"(bigint, bigint) OWNER TO "postgres";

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
  v_allocated numeric;
  v_accounted numeric;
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

  IF v_line.placement_status IN ('cancelled', 'draft', 'requested', 'none')
     OR v_line.status IN ('draft', 'requested', 'cancelled') THEN
    RETURN;
  END IF;

  v_needed := v_line.needed_qty;
  v_refund := COALESCE(v_line.uk_refund_qty, 0);
  v_uk_lost := COALESCE(v_line.uk_lost_qty, 0);
  v_local := public._pp_order_line_local_received_sum(p_tenant_id, p_line_id);

  SELECT COALESCE(sum(sl.local_damaged_qty), 0),
         COALESCE(sum(sl.qty), 0)
  INTO v_damaged, v_allocated
  FROM public.pp_shipment_line sl
  INNER JOIN public.pp_shipment s
    ON s.id = sl.shipment_id
    AND s.tenant_id = p_tenant_id
    AND s.deleted_at IS NULL
    AND s.status <> 'cancelled'
  WHERE sl.tenant_id = p_tenant_id
    AND sl.order_line_id = p_line_id
    AND sl.deleted_at IS NULL;

  SELECT COALESCE(sum(sl.qty - sl.cargo_received_qty), 0)
         + COALESCE(sum(sl.cargo_received_qty - sl.local_received_qty - sl.local_damaged_qty), 0)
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

  IF v_refund + v_uk_lost + v_local + v_damaged + v_accounted >= v_needed THEN
    v_placement := 'delivered';
  ELSIF v_local > 0 OR v_allocated > 0 THEN
    v_placement := 'order_placed';
  ELSE
    v_placement := v_line.placement_status;
  END IF;

  IF v_placement IN (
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

ALTER FUNCTION "public"."pp_recompute_order_line_placement"(bigint, bigint) OWNER TO "postgres";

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
  v_row public.pp_shipment_line%ROWTYPE;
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

CREATE OR REPLACE FUNCTION "public"."set_pp_shipment_line_receive"(
    "p_tenant_id" bigint,
    "p_shipment_id" bigint,
    "p_order_line_id" bigint,
    "p_cargo_received_qty" numeric DEFAULT NULL::numeric,
    "p_local_received_qty" numeric DEFAULT NULL::numeric,
    "p_local_damaged_qty" numeric DEFAULT NULL::numeric
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_row public.pp_shipment_line%ROWTYPE;
  v_cargo numeric;
  v_local numeric;
  v_damaged numeric;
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

  v_cargo := COALESCE(p_cargo_received_qty, v_row.cargo_received_qty);
  v_local := COALESCE(p_local_received_qty, v_row.local_received_qty);
  v_damaged := COALESCE(p_local_damaged_qty, v_row.local_damaged_qty);

  IF v_cargo < 0 OR v_local < 0 OR v_damaged < 0 THEN
    RAISE EXCEPTION 'Receive quantities cannot be negative' USING ERRCODE = '22023';
  END IF;

  IF v_cargo > v_row.qty OR v_local + v_damaged > v_cargo THEN
    RAISE EXCEPTION 'Receive quantities exceed allocation' USING ERRCODE = '22023';
  END IF;

  UPDATE public.pp_shipment_line sl
  SET cargo_received_qty = v_cargo,
      local_received_qty = v_local,
      local_damaged_qty = v_damaged,
      updated_at = now()
  WHERE sl.id = v_row.id;

  PERFORM public.pp_recompute_order_line_placement(p_tenant_id, p_order_line_id);

  RETURN jsonb_build_object(
    'shipment_id', p_shipment_id,
    'order_line_id', p_order_line_id,
    'cargo_received_qty', v_cargo,
    'local_received_qty', v_local,
    'local_damaged_qty', v_damaged
  );
END;
$$;

ALTER FUNCTION "public"."set_pp_shipment_line_receive"(
  bigint, bigint, bigint, numeric, numeric, numeric
) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."update_pp_shipment"(
    "p_tenant_id" bigint,
    "p_shipment_id" bigint,
    "p_name" "text" DEFAULT NULL::"text",
    "p_status" "text" DEFAULT NULL::"text",
    "p_pp_cargo_group_id" bigint DEFAULT NULL::bigint,
    "p_clear_cargo_group" boolean DEFAULT false
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_row public.pp_shipment%ROWTYPE;
  v_name text;
  v_status text;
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

  UPDATE public.pp_shipment s
  SET name = COALESCE(nullif(trim(p_name), ''), s.name),
      status = COALESCE(p_status, s.status),
      pp_cargo_group_id = CASE
        WHEN p_clear_cargo_group THEN NULL
        WHEN p_pp_cargo_group_id IS NOT NULL THEN p_pp_cargo_group_id
        ELSE s.pp_cargo_group_id
      END,
      updated_at = now()
  WHERE s.id = p_shipment_id
    AND s.tenant_id = p_tenant_id
    AND s.deleted_at IS NULL
  RETURNING * INTO v_row;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Shipment not found' USING ERRCODE = 'P0002';
  END IF;

  RETURN public._pp_shipment_to_json(v_row);
END;
$$;

ALTER FUNCTION "public"."update_pp_shipment"(
  bigint, bigint, text, text, bigint, boolean
) OWNER TO "postgres";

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
  v_qty numeric;
  v_cap numeric;
  v_allocated numeric;
  v_existing numeric;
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
    v_qty := NULLIF(v_item->>'qty', '')::numeric;

    IF v_line_id IS NULL OR v_qty IS NULL OR v_qty <= 0 THEN
      RAISE EXCEPTION 'Each allocation needs order_line_id and positive qty' USING ERRCODE = '22023';
    END IF;

    PERFORM 1
    FROM public.pp_order_lines l
    WHERE l.id = v_line_id
      AND l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL
    FOR UPDATE;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Order line % not found', v_line_id USING ERRCODE = 'P0002';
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

    SELECT sl.qty INTO v_existing
    FROM public.pp_shipment_line sl
    WHERE sl.tenant_id = p_tenant_id
      AND sl.shipment_id = p_shipment_id
      AND sl.order_line_id = v_line_id
      AND sl.deleted_at IS NULL
    FOR UPDATE;

    IF v_allocated + v_qty > v_cap THEN
      RAISE EXCEPTION 'Line % would exceed allocatable qty %', v_line_id, v_cap USING ERRCODE = '22023';
    END IF;

  END LOOP;

  FOR v_item IN SELECT value FROM jsonb_array_elements(p_allocations)
  LOOP
    v_line_id := NULLIF(v_item->>'order_line_id', '')::bigint;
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
          updated_at = now()
      WHERE sl.tenant_id = p_tenant_id
        AND sl.shipment_id = p_shipment_id
        AND sl.order_line_id = v_line_id
        AND sl.deleted_at IS NULL;
    ELSE
      INSERT INTO public.pp_shipment_line (tenant_id, shipment_id, order_line_id, qty)
      VALUES (p_tenant_id, p_shipment_id, v_line_id, v_qty);
    END IF;

    PERFORM public.pp_recompute_order_line_placement(p_tenant_id, v_line_id);
  END LOOP;

  RETURN jsonb_build_object(
    'shipment_id', p_shipment_id,
    'allocations', p_allocations
  );
END;
$$;

ALTER FUNCTION "public"."add_pp_shipment_lines"(bigint, bigint, jsonb) OWNER TO "postgres";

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
  v_next numeric;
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
        updated_at = now()
    WHERE sl.id = v_row.id;
  END IF;

  PERFORM public.pp_recompute_order_line_placement(p_tenant_id, p_order_line_id);

  RETURN jsonb_build_object(
    'shipment_id', p_shipment_id,
    'order_line_id', p_order_line_id
  );
END;
$$;

ALTER FUNCTION "public"."remove_pp_shipment_line"(bigint, bigint, bigint, numeric) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_to_json"(
    "l" "public"."pp_order_lines",
    "p_shipment_status" "text" DEFAULT NULL::"text"
) RETURNS "jsonb"
    LANGUAGE "sql"
    IMMUTABLE
    AS $$
  SELECT jsonb_build_object(
    'id', l.id,
    'purchase_request_id', l.purchase_request_id,
    'pp_customer_group_id', l.pp_customer_group_id,
    'url', l.url,
    'tracking_url', l.tracking_url,
    'needed_qty', l.needed_qty,
    'description', l.description,
    'product_name', l.product_name,
    'image_url', l.image_url,
    'unit_price', l.unit_price,
    'currency_code', l.currency_code,
    'pp_supplier_group_id', l.pp_supplier_group_id,
    'shipment_id', l.shipment_id,
    'shipment_status', p_shipment_status,
    'is_added_to_cart', l.is_added_to_cart,
    'added_to_cart_at', l.added_to_cart_at,
    'placement_status', l.placement_status,
    'placed_qty', l.placed_qty,
    'received_qty', l.received_qty,
    'uk_refund_qty', l.uk_refund_qty,
    'uk_lost_qty', l.uk_lost_qty,
    'bill_id', l.bill_id,
    'ar_bill_id', l.ar_bill_id,
    'status', l.status,
    'created_at', l.created_at
  );
$$;

ALTER FUNCTION "public"."_pp_order_line_to_json"("public"."pp_order_lines", "text") OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."update_pp_order_line_staff"(
    "p_tenant_id" bigint,
    "p_line_id" bigint,
    "p_url" "text",
    "p_needed_qty" numeric,
    "p_tracking_url" "text" DEFAULT NULL::"text",
    "p_description" "text" DEFAULT NULL::"text",
    "p_product_name" "text" DEFAULT NULL::"text",
    "p_image_url" "text" DEFAULT NULL::"text",
    "p_unit_price" numeric DEFAULT NULL::numeric,
    "p_pp_supplier_group_id" bigint DEFAULT NULL::bigint,
    "p_shipment_id" bigint DEFAULT NULL::bigint,
    "p_is_added_to_cart" boolean DEFAULT NULL::boolean,
    "p_placement_status" "text" DEFAULT NULL::"text",
    "p_placed_qty" numeric DEFAULT NULL::numeric,
    "p_received_qty" numeric DEFAULT NULL::numeric,
    "p_currency_code" "text" DEFAULT NULL::"text",
    "p_uk_refund_qty" numeric DEFAULT NULL::numeric,
    "p_uk_lost_qty" numeric DEFAULT NULL::numeric
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_url text := trim(coalesce(p_url, ''));
  v_tracking text := nullif(trim(coalesce(p_tracking_url, '')), '');
  v_desc text := nullif(trim(coalesce(p_description, '')), '');
  v_product_name text := nullif(trim(coalesce(p_product_name, '')), '');
  v_image_url text := nullif(trim(coalesce(p_image_url, '')), '');
  v_qty numeric := p_needed_qty;
  v_row public.pp_order_lines%ROWTYPE;
  v_shipment_status text;
  v_placement text := lower(trim(coalesce(p_placement_status, '')));
  v_final_placement text;
  v_not_in_cart boolean;
  v_currency text;
  v_uk_refund numeric;
  v_uk_lost numeric;
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  IF length(v_url) = 0 THEN
    RAISE EXCEPTION 'URL is required' USING ERRCODE = '22023';
  END IF;

  IF v_qty IS NULL OR v_qty <= 0 THEN
    RAISE EXCEPTION 'Quantity must be positive' USING ERRCODE = '22023';
  END IF;

  IF p_received_qty IS NOT NULL AND p_received_qty < 0 THEN
    RAISE EXCEPTION 'Received quantity cannot be negative' USING ERRCODE = '22023';
  END IF;

  IF p_uk_refund_qty IS NOT NULL AND p_uk_refund_qty < 0 THEN
    RAISE EXCEPTION 'UK refund qty cannot be negative' USING ERRCODE = '22023';
  END IF;

  IF p_uk_lost_qty IS NOT NULL AND p_uk_lost_qty < 0 THEN
    RAISE EXCEPTION 'UK lost qty cannot be negative' USING ERRCODE = '22023';
  END IF;

  IF p_currency_code IS NOT NULL THEN
    v_currency := upper(btrim(p_currency_code));
    IF length(v_currency) = 0 THEN
      RAISE EXCEPTION 'Currency code cannot be blank' USING ERRCODE = '22023';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM public.global_currencies c WHERE c.code = v_currency) THEN
      RAISE EXCEPTION 'Invalid currency code: %', v_currency USING ERRCODE = '22023';
    END IF;
  END IF;

  IF v_placement <> '' AND v_placement NOT IN (
    'none', 'draft', 'requested', 'processing', 'cancelled',
    'added_to_cart', 'order_placed', 'cargo_warehouse',
    'in_flight', 'local_warehouse', 'delivered', 'lost'
  ) THEN
    RAISE EXCEPTION 'Invalid placement status: %', p_placement_status USING ERRCODE = '22023';
  END IF;

  IF v_placement IN ('cargo_warehouse', 'in_flight', 'local_warehouse', 'delivered', 'lost') THEN
    RAISE EXCEPTION 'Transit fulfillment is derived from shipments' USING ERRCODE = '22023';
  END IF;

  IF p_pp_supplier_group_id IS NOT NULL THEN
    PERFORM 1
    FROM public.pp_people_group g
    WHERE g.id = p_pp_supplier_group_id
      AND g.tenant_id = p_tenant_id
      AND g.type = 'supplier'
      AND g.deleted_at IS NULL;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Invalid supplier group' USING ERRCODE = '22023';
    END IF;
  END IF;

  SELECT CASE WHEN v_placement = '' THEN l.placement_status ELSE v_placement END
  INTO v_final_placement
  FROM public.pp_order_lines l
  WHERE l.id = p_line_id
    AND l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Order line not found' USING ERRCODE = 'P0002';
  END IF;

  v_not_in_cart := v_final_placement IN ('none', 'draft', 'requested', 'processing', 'cancelled');

  SELECT COALESCE(p_uk_refund_qty, l.uk_refund_qty),
         COALESCE(p_uk_lost_qty, l.uk_lost_qty)
  INTO v_uk_refund, v_uk_lost
  FROM public.pp_order_lines l
  WHERE l.id = p_line_id
    AND l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL;

  IF v_uk_refund + v_uk_lost > v_qty THEN
    RAISE EXCEPTION 'UK refund and lost cannot exceed ordered qty' USING ERRCODE = '22023';
  END IF;

  UPDATE public.pp_order_lines l
  SET url = v_url,
      tracking_url = CASE
        WHEN p_tracking_url IS NULL THEN l.tracking_url
        ELSE v_tracking
      END,
      needed_qty = v_qty,
      description = v_desc,
      product_name = v_product_name,
      image_url = v_image_url,
      unit_price = p_unit_price,
      pp_supplier_group_id = p_pp_supplier_group_id,
      placement_status = v_final_placement,
      is_added_to_cart = CASE
        WHEN v_placement <> '' THEN NOT v_not_in_cart
        ELSE coalesce(p_is_added_to_cart, l.is_added_to_cart)
      END,
      added_to_cart_at = CASE
        WHEN v_not_in_cart THEN NULL
        WHEN v_placement <> '' AND NOT v_not_in_cart AND NOT l.is_added_to_cart THEN now()
        WHEN v_placement <> '' AND NOT v_not_in_cart THEN l.added_to_cart_at
        WHEN p_is_added_to_cart IS TRUE AND NOT l.is_added_to_cart THEN now()
        WHEN p_is_added_to_cart IS FALSE THEN NULL
        ELSE l.added_to_cart_at
      END,
      placed_qty = p_placed_qty,
      received_qty = p_received_qty,
      uk_refund_qty = v_uk_refund,
      uk_lost_qty = v_uk_lost,
      currency_code = CASE
        WHEN p_currency_code IS NULL THEN l.currency_code
        ELSE v_currency
      END,
      status = public.pp_derive_order_line_status_from_placement(v_final_placement),
      updated_at = now()
  WHERE l.id = p_line_id
    AND l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
  RETURNING * INTO v_row;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Order line not found' USING ERRCODE = 'P0002';
  END IF;

  PERFORM public.pp_recompute_order_line_placement(p_tenant_id, p_line_id);

  SELECT * INTO v_row
  FROM public.pp_order_lines l
  WHERE l.id = p_line_id;

  SELECT s.status INTO v_shipment_status
  FROM public.pp_shipment s
  WHERE s.id = v_row.shipment_id
    AND s.deleted_at IS NULL;

  RETURN public._pp_order_line_to_json(v_row, v_shipment_status);
END;
$$;

ALTER FUNCTION "public"."update_pp_order_line_staff"(
  "p_tenant_id" bigint, "p_line_id" bigint, "p_url" "text", "p_needed_qty" numeric,
  "p_tracking_url" "text", "p_description" "text", "p_product_name" "text", "p_image_url" "text",
  "p_unit_price" numeric, "p_pp_supplier_group_id" bigint, "p_shipment_id" bigint,
  "p_is_added_to_cart" boolean, "p_placement_status" "text", "p_placed_qty" numeric,
  "p_received_qty" numeric, "p_currency_code" "text", "p_uk_refund_qty" numeric, "p_uk_lost_qty" numeric
) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."bulk_update_pp_order_lines_staff"(
    "p_tenant_id" bigint,
    "p_line_ids" bigint[],
    "p_patch" "jsonb"
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_line_id bigint;
  v_line public.pp_order_lines%ROWTYPE;
  v_placement text;
  v_supplier bigint;
  v_shipment bigint;
  v_placed numeric;
  v_received numeric;
  v_cart boolean;
  v_currency text;
  v_updated integer := 0;
  v_supplier_id_text text;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  IF p_line_ids IS NULL OR cardinality(p_line_ids) = 0 THEN
    RETURN jsonb_build_object('updated_count', 0);
  END IF;

  IF p_patch IS NULL OR p_patch = '{}'::jsonb THEN
    RAISE EXCEPTION 'Bulk patch is required' USING ERRCODE = '22023';
  END IF;

  IF p_patch ? 'placement_status' THEN
    v_placement := lower(trim(coalesce(p_patch->>'placement_status', '')));
    IF v_placement = '' OR v_placement NOT IN (
      'none', 'draft', 'requested', 'processing', 'cancelled',
      'added_to_cart', 'order_placed', 'cargo_warehouse',
      'in_flight', 'local_warehouse', 'delivered', 'lost'
    ) THEN
      RAISE EXCEPTION 'Invalid placement status: %', p_patch->>'placement_status' USING ERRCODE = '22023';
    END IF;
    IF v_placement IN ('cargo_warehouse', 'in_flight', 'local_warehouse', 'delivered', 'lost') THEN
      RAISE EXCEPTION 'Transit fulfillment is derived from shipments' USING ERRCODE = '22023';
    END IF;
  END IF;

  IF p_patch ? 'currency_code' THEN
    v_currency := upper(btrim(p_patch->>'currency_code'));
    IF length(v_currency) = 0 THEN
      RAISE EXCEPTION 'Currency code cannot be blank' USING ERRCODE = '22023';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM public.global_currencies c WHERE c.code = v_currency) THEN
      RAISE EXCEPTION 'Invalid currency code: %', v_currency USING ERRCODE = '22023';
    END IF;
  END IF;

  IF p_patch ? 'pp_supplier_group_id' THEN
    IF jsonb_typeof(p_patch->'pp_supplier_group_id') = 'null' THEN
      NULL;
    ELSE
      v_supplier_id_text := nullif(trim(p_patch->>'pp_supplier_group_id'), '');
      v_supplier := v_supplier_id_text::bigint;
      PERFORM 1
      FROM public.pp_people_group g
      WHERE g.id = v_supplier
        AND g.tenant_id = p_tenant_id
        AND g.type = 'supplier'
        AND g.deleted_at IS NULL;
      IF NOT FOUND THEN
        RAISE EXCEPTION 'Invalid supplier group' USING ERRCODE = '22023';
      END IF;
    END IF;
  END IF;

  IF p_patch ? 'shipment_id' THEN
    IF jsonb_typeof(p_patch->'shipment_id') = 'null' THEN
      NULL;
    ELSE
      v_shipment := nullif(trim(p_patch->>'shipment_id'), '')::bigint;
      PERFORM 1
      FROM public.pp_shipment sh
      WHERE sh.id = v_shipment
        AND sh.tenant_id = p_tenant_id
        AND sh.deleted_at IS NULL;
      IF NOT FOUND THEN
        RAISE EXCEPTION 'Invalid shipment' USING ERRCODE = '22023';
      END IF;
    END IF;
  END IF;

  FOREACH v_line_id IN ARRAY p_line_ids
  LOOP
    SELECT * INTO v_line
    FROM public.pp_order_lines l
    WHERE l.id = v_line_id
      AND l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Order line % not found', v_line_id USING ERRCODE = 'P0002';
    END IF;

    v_placement := CASE
      WHEN p_patch ? 'placement_status' THEN lower(trim(p_patch->>'placement_status'))
      ELSE ''
    END;

    v_supplier := CASE
      WHEN NOT (p_patch ? 'pp_supplier_group_id') THEN v_line.pp_supplier_group_id
      WHEN jsonb_typeof(p_patch->'pp_supplier_group_id') = 'null' THEN NULL::bigint
      ELSE nullif(trim(p_patch->>'pp_supplier_group_id'), '')::bigint
    END;

    v_shipment := CASE
      WHEN NOT (p_patch ? 'shipment_id') THEN v_line.shipment_id
      WHEN jsonb_typeof(p_patch->'shipment_id') = 'null' THEN NULL::bigint
      ELSE nullif(trim(p_patch->>'shipment_id'), '')::bigint
    END;

    v_placed := v_line.placed_qty;
    IF coalesce((p_patch->>'set_placed_qty_from_needed')::boolean, false) THEN
      v_placed := v_line.needed_qty;
    END IF;

    v_received := v_line.received_qty;
    IF coalesce((p_patch->>'set_received_qty_from_placed')::boolean, false) THEN
      v_received := coalesce(v_placed, v_line.placed_qty, v_line.needed_qty);
    END IF;

    v_cart := CASE
      WHEN p_patch ? 'placement_status' THEN NULL::boolean
      ELSE v_line.is_added_to_cart
    END;

  v_currency := CASE
    WHEN p_patch ? 'currency_code' THEN upper(btrim(p_patch->>'currency_code'))
    ELSE NULL::text
  END;

    PERFORM public.update_pp_order_line_staff(
      p_tenant_id,
      v_line_id,
      v_line.url,
      v_line.needed_qty,
      v_line.tracking_url,
      v_line.description,
      v_line.product_name,
      v_line.image_url,
      v_line.unit_price,
      v_supplier,
      v_shipment,
      v_cart,
      v_placement,
      v_placed,
      v_received,
      v_currency,
      CASE
        WHEN p_patch ? 'uk_refund_qty' THEN nullif(p_patch->>'uk_refund_qty', '')::numeric
        ELSE NULL::numeric
      END,
      CASE
        WHEN p_patch ? 'uk_lost_qty' THEN nullif(p_patch->>'uk_lost_qty', '')::numeric
        ELSE NULL::numeric
      END
    );

    v_updated := v_updated + 1;
  END LOOP;

  RETURN jsonb_build_object('updated_count', v_updated);
END;
$$;

ALTER FUNCTION "public"."bulk_update_pp_order_lines_staff"("p_tenant_id" bigint, "p_line_ids" bigint[], "p_patch" "jsonb") OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."create_pp_ap_bill_from_lines"(
    "p_tenant_id" bigint,
    "p_line_ids" bigint[],
    "p_currency_code" "text",
    "p_note" "text" DEFAULT NULL::"text",
    "p_quantities" jsonb DEFAULT NULL::jsonb
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_line          public.pp_order_lines%ROWTYPE;
  v_supplier_id   bigint;
  v_url_host      text;
  v_from_profile  bigint;
  v_to_profile    bigint;
  v_currency      text;
  v_lines_json    jsonb := '[]'::jsonb;
  v_qty           numeric;
  v_price         numeric;
  v_line_total    numeric;
  v_desc          text;
  v_note          text;
  v_payload       jsonb;
  v_result        jsonb;
  v_bill_id       bigint;
  v_idem          text;
  v_seen          int := 0;
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  IF p_line_ids IS NULL OR cardinality(p_line_ids) = 0 THEN
    RAISE EXCEPTION 'invalid_arguments: at least one line id required';
  END IF;

  v_currency := upper(btrim(COALESCE(p_currency_code, 'BDT')));
  IF NOT EXISTS (SELECT 1 FROM public.global_currencies c WHERE c.code = v_currency) THEN
    RAISE EXCEPTION 'invalid_arguments: currency % not in global_currencies', v_currency;
  END IF;

  v_supplier_id := NULL;
  v_url_host := NULL;

  FOR v_line IN
    SELECT l.*
    FROM public.pp_order_lines l
    WHERE l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL
      AND l.id = ANY(p_line_ids)
    ORDER BY l.id
    FOR UPDATE
  LOOP
    v_seen := v_seen + 1;

    IF v_line.pp_supplier_group_id IS NULL THEN
      RAISE EXCEPTION 'invalid_state: line % has no supplier group', v_line.id;
    END IF;

    IF v_supplier_id IS NULL THEN
      v_supplier_id := v_line.pp_supplier_group_id;
    ELSIF v_supplier_id IS DISTINCT FROM v_line.pp_supplier_group_id THEN
      RAISE EXCEPTION 'invalid_arguments: all lines must share the same supplier group';
    END IF;

    IF v_url_host IS NULL THEN
      v_url_host := public._pp_order_line_url_host(v_line.url);
    ELSIF v_url_host IS DISTINCT FROM public._pp_order_line_url_host(v_line.url) THEN
      RAISE EXCEPTION 'invalid_arguments: all lines must share the same store URL host';
    END IF;

    v_qty := COALESCE(
      NULLIF((p_quantities->>v_line.id::text)::numeric, NULL),
      public._pp_order_line_ap_billable_qty(p_tenant_id, v_line.id)
    );
    IF v_qty IS NULL OR v_qty <= 0 THEN
      RAISE EXCEPTION 'invalid_state: line % has no remaining billable quantity', v_line.id;
    END IF;

    v_price := COALESCE(v_line.unit_price, 0);
    IF v_price <= 0 THEN
      RAISE EXCEPTION 'invalid_state: line % has no unit price', v_line.id;
    END IF;

    v_line_total := round(v_qty * v_price, 2);
    v_desc := COALESCE(
      NULLIF(btrim(v_line.product_name), ''),
      NULLIF(btrim(v_line.description), ''),
      NULLIF(btrim(v_line.url), ''),
      'Proxy purchase line'
    );

    v_lines_json := v_lines_json || jsonb_build_array(
      jsonb_build_object(
        'item_kind', 'charge',
        'description', v_desc,
        'quantity', v_qty,
        'unit_price', v_price,
        'line_total', v_line_total,
        'source_entity', 'public.pp_order_lines',
        'source_id', v_line.id::text,
        'meta', jsonb_build_object(
          'pp_order_line_id', v_line.id,
          'url', v_line.url
        )
      )
    );
  END LOOP;

  IF v_seen <> cardinality(p_line_ids) THEN
    RAISE EXCEPTION 'invalid_arguments: one or more line ids not found';
  END IF;

  SELECT g.profile_id INTO v_to_profile
  FROM public.pp_people_group g
  WHERE g.id = v_supplier_id
    AND g.tenant_id = p_tenant_id
    AND g.deleted_at IS NULL
    AND g.type = 'supplier';

  IF v_to_profile IS NULL THEN
    RAISE EXCEPTION 'invalid_state: supplier group % has no profile', v_supplier_id;
  END IF;

  v_from_profile := public._shipment_cost_ap_ensure_public_from_profile(p_tenant_id);
  IF v_from_profile IS NULL THEN
    RAISE EXCEPTION 'invalid_state: tenant self profile missing';
  END IF;

  v_note := COALESCE(
    NULLIF(btrim(p_note), ''),
    NULLIF(btrim(v_url_host), '')
  )::text;

  v_idem := 'pp-ap-lines-' || p_tenant_id::text || '-'
    || md5(array_to_string(ARRAY(SELECT unnest(p_line_ids) ORDER BY 1), ','));

  v_payload := jsonb_build_object(
    'tenant_id', p_tenant_id,
    'kind', 'proxy_purchase_ap',
    'currency_code', v_currency,
    'from_profile_id', v_from_profile,
    'to_profile_id', v_to_profile,
    'counterparty_profile_id', v_to_profile,
    'source_type', 'proxy_purchase',
    'note', v_note,
    'idempotency_key', v_idem,
    'meta', jsonb_build_object(
      'pp_supplier_group_id', v_supplier_id,
      'pp_store_host', v_url_host
    ),
    'lines', v_lines_json
  );

  v_result := public.rpc_create_bill(v_payload);
  v_bill_id := NULLIF(v_result->>'bill_id', '')::bigint;

  IF v_bill_id IS NULL THEN
    RAISE EXCEPTION 'create_bill_failed: missing bill_id';
  END IF;

  UPDATE public.pp_order_lines l
  SET bill_id = v_bill_id,
      placed_qty = COALESCE(
        NULLIF((p_quantities->>l.id::text)::numeric, NULL),
        COALESCE(l.placed_qty, l.needed_qty)
      ),
      updated_at = now()
  WHERE l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
    AND l.id = ANY(p_line_ids);

  RETURN v_result || jsonb_build_object(
    'line_ids', to_jsonb(p_line_ids),
    'pp_supplier_group_id', v_supplier_id,
    'store_host', v_url_host
  );
END;
$$;

ALTER FUNCTION "public"."create_pp_ap_bill_from_lines"(
  "p_tenant_id" bigint,
  "p_line_ids" bigint[],
  "p_currency_code" "text",
  "p_note" "text",
  "p_quantities" jsonb
) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."create_pp_ar_bill_from_lines"(
    "p_tenant_id" bigint,
    "p_line_ids" bigint[],
    "p_profit_pct" numeric,
    "p_books_exchange_rate" numeric,
    "p_note" "text" DEFAULT NULL::"text",
    "p_quantities" jsonb DEFAULT NULL::jsonb
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_line            public.pp_order_lines%ROWTYPE;
  v_customer_id     bigint;
  v_txn_ccy         text;
  v_from_profile    bigint;
  v_to_profile      bigint;
  v_customer_prof   bigint;
  v_profit          numeric;
  v_rate            numeric;
  v_lines_json      jsonb := '[]'::jsonb;
  v_qty             numeric;
  v_source_price    numeric;
  v_billed_src      numeric;
  v_unit_bdt        numeric;
  v_line_total      numeric;
  v_desc            text;
  v_note            text;
  v_payload         jsonb;
  v_result          jsonb;
  v_bill_id         bigint;
  v_idem            text;
  v_seen            int := 0;
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  IF p_line_ids IS NULL OR cardinality(p_line_ids) = 0 THEN
    RAISE EXCEPTION 'invalid_arguments: at least one line id required';
  END IF;

  v_profit := coalesce(p_profit_pct, 0);
  IF v_profit < 0 OR v_profit > 1000 THEN
    RAISE EXCEPTION 'invalid_arguments: profit_pct out of range';
  END IF;

  v_rate := coalesce(p_books_exchange_rate, 1);
  IF v_rate <= 0 THEN
    RAISE EXCEPTION 'invalid_arguments: books_exchange_rate must be positive';
  END IF;

  v_customer_id := NULL;
  v_txn_ccy := NULL;

  FOR v_line IN
    SELECT l.*
    FROM public.pp_order_lines l
    WHERE l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL
      AND l.id = ANY(p_line_ids)
    ORDER BY l.id
    FOR UPDATE
  LOOP
    v_seen := v_seen + 1;

    IF public._pp_order_line_ar_billable_qty(p_tenant_id, v_line.id) <= 0 THEN
      RAISE EXCEPTION 'invalid_state: line % has no local received quantity to bill', v_line.id;
    END IF;

    IF v_customer_id IS NULL THEN
      v_customer_id := v_line.pp_customer_group_id;
    ELSIF v_customer_id IS DISTINCT FROM v_line.pp_customer_group_id THEN
      RAISE EXCEPTION 'invalid_arguments: all lines must share the same customer group';
    END IF;

    IF v_line.currency_code IS NULL OR btrim(v_line.currency_code) = '' THEN
      RAISE EXCEPTION 'invalid_state: line % has no currency_code', v_line.id;
    END IF;

    IF v_txn_ccy IS NULL THEN
      v_txn_ccy := upper(btrim(v_line.currency_code));
    ELSIF v_txn_ccy IS DISTINCT FROM upper(btrim(v_line.currency_code)) THEN
      RAISE EXCEPTION 'invalid_arguments: all lines must share the same currency';
    END IF;

    v_qty := COALESCE(
      NULLIF((p_quantities->>v_line.id::text)::numeric, NULL),
      public._pp_order_line_ar_billable_qty(p_tenant_id, v_line.id)
    );
    IF v_qty IS NULL OR v_qty <= 0 THEN
      RAISE EXCEPTION 'invalid_state: line % has no remaining billable quantity', v_line.id;
    END IF;

    v_source_price := coalesce(v_line.unit_price, 0);
    IF v_source_price <= 0 THEN
      RAISE EXCEPTION 'invalid_state: line % has no unit price', v_line.id;
    END IF;

    v_billed_src := round(v_source_price * (1 + v_profit / 100), 4);
    v_unit_bdt := round(v_billed_src * v_rate, 4);
    v_line_total := round(v_unit_bdt * v_qty, 2);

    v_desc := coalesce(
      nullif(btrim(v_line.product_name), ''),
      nullif(btrim(v_line.description), ''),
      nullif(btrim(v_line.url), ''),
      'Proxy purchase line'
    );

    v_lines_json := v_lines_json || jsonb_build_array(
      jsonb_build_object(
        'item_kind', 'charge',
        'description', v_desc,
        'quantity', v_qty,
        'unit_price', v_unit_bdt,
        'line_total', v_line_total,
        'source_entity', 'public.pp_order_lines',
        'source_id', v_line.id::text,
        'meta', jsonb_build_object(
          'pp_order_line_id', v_line.id,
          'url', v_line.url,
          'source_unit_price', v_source_price,
          'source_currency', v_txn_ccy,
          'billed_unit_source', v_billed_src,
          'profit_pct', v_profit,
          'books_exchange_rate', v_rate
        )
      )
    );
  END LOOP;

  IF v_seen <> cardinality(p_line_ids) THEN
    RAISE EXCEPTION 'invalid_arguments: one or more line ids not found';
  END IF;

  SELECT g.profile_id INTO v_from_profile
  FROM public.pp_people_group g
  WHERE g.id = v_customer_id
    AND g.tenant_id = p_tenant_id
    AND g.deleted_at IS NULL
    AND g.type = 'customer';

  IF v_from_profile IS NULL THEN
    RAISE EXCEPTION 'invalid_state: customer group % has no profile', v_customer_id;
  END IF;

  v_to_profile := public._kernel_tenant_mirror_profile_id(p_tenant_id);
  IF v_to_profile IS NULL THEN
    RAISE EXCEPTION 'invalid_state: tenant self profile missing';
  END IF;

  v_customer_prof := v_from_profile;

  IF upper(v_txn_ccy) = 'BDT' AND v_rate <> 1 THEN
    v_rate := 1;
  END IF;

  v_note := nullif(btrim(coalesce(p_note, '')), '');

  v_idem := 'pp-ar-lines-' || p_tenant_id::text || '-'
    || md5(array_to_string(ARRAY(SELECT unnest(p_line_ids) ORDER BY 1), ',') || '-' || v_profit::text || '-' || v_rate::text);

  v_payload := jsonb_build_object(
    'tenant_id', p_tenant_id,
    'kind', 'proxy_purchase_ar',
    'currency_code', 'BDT',
    'from_profile_id', v_from_profile,
    'to_profile_id', v_to_profile,
    'counterparty_profile_id', v_customer_prof,
    'source_type', 'proxy_purchase',
    'note', v_note,
    'idempotency_key', v_idem,
    'meta', jsonb_build_object(
      'profit_pct', v_profit,
      'books_exchange_rate', v_rate,
      'txn_currency_code', v_txn_ccy,
      'pp_customer_group_id', v_customer_id
    ),
    'lines', v_lines_json
  );

  v_result := public.rpc_create_bill(v_payload);
  v_bill_id := nullif(v_result->>'bill_id', '')::bigint;

  IF v_bill_id IS NULL THEN
    RAISE EXCEPTION 'create_bill_failed: missing bill_id';
  END IF;

  UPDATE public.pp_order_lines l
  SET ar_bill_id = v_bill_id,
      received_qty = COALESCE(
        NULLIF((p_quantities->>l.id::text)::numeric, NULL),
        COALESCE(l.received_qty, l.placed_qty, l.needed_qty)
      ),
      updated_at = now()
  WHERE l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
    AND l.id = ANY(p_line_ids);

  RETURN v_result || jsonb_build_object(
    'line_ids', to_jsonb(p_line_ids),
    'pp_customer_group_id', v_customer_id,
    'profit_pct', v_profit,
    'books_exchange_rate', v_rate,
    'txn_currency_code', v_txn_ccy
  );
END;
$$;

ALTER FUNCTION "public"."create_pp_ar_bill_from_lines"(
  "p_tenant_id" bigint,
  "p_line_ids" bigint[],
  "p_profit_pct" numeric,
  "p_books_exchange_rate" numeric,
  "p_note" text,
  "p_quantities" jsonb
) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."get_pp_ar_bill"(
    "p_tenant_id" bigint,
    "p_bill_id" bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_bill          money_kernel.bills;
  v_customer_id   bigint;
  v_txn_ccy       text;
  v_lines         jsonb;
  v_candidates    jsonb;
  v_meta          jsonb;
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_bill
  FROM money_kernel.bills b
  WHERE b.id = p_bill_id
    AND b.tenant_id = p_tenant_id
    AND b.kind = 'proxy_purchase_ar';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: proxy purchase bill %', p_bill_id USING ERRCODE = 'P0002';
  END IF;

  v_meta := COALESCE(v_bill.meta, '{}'::jsonb);

  SELECT COALESCE(
    jsonb_agg(
      public._pp_order_line_to_json(l, s.status)
      || jsonb_build_object(
        'customer_group_name', cg.name,
        'supplier_group_name', sg.name,
        'request_number', req.request_number,
        'request_bucket_instructions', req.bucket_instructions,
        'ar_invoice_no', b2.invoice_no
      )
      ORDER BY l.id ASC
    ),
    '[]'::jsonb
  )
  INTO v_lines
  FROM public.pp_order_lines l
  LEFT JOIN public.pp_shipment s ON s.id = l.shipment_id AND s.deleted_at IS NULL
  LEFT JOIN public.pp_people_group cg ON cg.id = l.pp_customer_group_id AND cg.deleted_at IS NULL
  LEFT JOIN public.pp_people_group sg ON sg.id = l.pp_supplier_group_id AND sg.deleted_at IS NULL
  LEFT JOIN public.pp_purchase_requests req
    ON req.id = l.purchase_request_id
    AND req.tenant_id = p_tenant_id
    AND req.deleted_at IS NULL
  LEFT JOIN money_kernel.bills b2
    ON b2.id = l.ar_bill_id
    AND b2.tenant_id = p_tenant_id
  WHERE l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
    AND l.ar_bill_id = p_bill_id;

  SELECT l.pp_customer_group_id, upper(btrim(l.currency_code))
  INTO v_customer_id, v_txn_ccy
  FROM public.pp_order_lines l
  WHERE l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
    AND l.ar_bill_id = p_bill_id
  ORDER BY l.id
  LIMIT 1;

  IF v_customer_id IS NULL THEN
    v_customer_id := nullif(v_meta->>'pp_customer_group_id', '')::bigint;
  END IF;
  IF v_txn_ccy IS NULL OR btrim(v_txn_ccy) = '' THEN
    v_txn_ccy := upper(btrim(v_meta->>'txn_currency_code'));
  END IF;

  IF v_customer_id IS NOT NULL AND v_txn_ccy IS NOT NULL AND btrim(v_txn_ccy) <> '' THEN
    SELECT COALESCE(
      jsonb_agg(
        public._pp_order_line_to_json(l, s.status)
        || jsonb_build_object(
          'customer_group_name', cg.name,
          'supplier_group_name', sg.name,
          'request_number', req.request_number,
          'request_bucket_instructions', req.bucket_instructions,
          'ar_invoice_no', NULL
        )
        ORDER BY l.id ASC
      ),
      '[]'::jsonb
    )
    INTO v_candidates
    FROM public.pp_order_lines l
    LEFT JOIN public.pp_shipment s ON s.id = l.shipment_id AND s.deleted_at IS NULL
    LEFT JOIN public.pp_people_group cg ON cg.id = l.pp_customer_group_id AND cg.deleted_at IS NULL
    LEFT JOIN public.pp_people_group sg ON sg.id = l.pp_supplier_group_id AND sg.deleted_at IS NULL
    LEFT JOIN public.pp_purchase_requests req
      ON req.id = l.purchase_request_id
      AND req.tenant_id = p_tenant_id
      AND req.deleted_at IS NULL
    WHERE l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL
      AND l.ar_bill_id IS NULL
      AND public._pp_order_line_ar_billable_qty(p_tenant_id, l.id) > 0
      AND l.pp_customer_group_id = v_customer_id
      AND upper(btrim(l.currency_code)) = v_txn_ccy;
  ELSE
    v_candidates := '[]'::jsonb;
  END IF;

  RETURN jsonb_build_object(
    'bill', jsonb_build_object(
      'bill_id', v_bill.id,
      'invoice_no', v_bill.invoice_no,
      'status', v_bill.status,
      'currency_code', v_bill.currency_code,
      'note', v_bill.note,
      'invoice_date', v_bill.invoice_date,
      'due_date', v_bill.due_date,
      'total_amount', v_bill.total_amount,
      'due_amount', v_bill.due_amount,
      'profit_pct', (v_meta->>'profit_pct')::numeric,
      'books_exchange_rate', (v_meta->>'books_exchange_rate')::numeric,
      'txn_currency_code', v_meta->>'txn_currency_code'
    ),
    'lines', v_lines,
    'candidates', v_candidates
  );
END;
$$;

ALTER FUNCTION "public"."get_pp_ar_bill"("p_tenant_id" bigint, "p_bill_id" bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."update_pp_ar_bill_draft"(
    "p_tenant_id" bigint,
    "p_bill_id" bigint,
    "p_line_ids" bigint[],
    "p_profit_pct" numeric,
    "p_books_exchange_rate" numeric,
    "p_note" "text" DEFAULT NULL::"text",
    "p_invoice_date" "date" DEFAULT NULL::"date",
    "p_quantities" jsonb DEFAULT NULL::jsonb
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_bill            money_kernel.bills;
  v_line            public.pp_order_lines%ROWTYPE;
  v_customer_id     bigint;
  v_txn_ccy         text;
  v_profit          numeric;
  v_rate            numeric;
  v_lines_json      jsonb := '[]'::jsonb;
  v_qty             numeric;
  v_source_price    numeric;
  v_billed_src      numeric;
  v_unit_bdt        numeric;
  v_line_total      numeric;
  v_desc            text;
  v_note            text;
  v_payload         jsonb;
  v_result          jsonb;
  v_seen            int := 0;
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  IF p_line_ids IS NULL OR cardinality(p_line_ids) = 0 THEN
    RAISE EXCEPTION 'invalid_arguments: at least one line id required';
  END IF;

  v_profit := coalesce(p_profit_pct, 0);
  IF v_profit < 0 OR v_profit > 1000 THEN
    RAISE EXCEPTION 'invalid_arguments: profit_pct out of range';
  END IF;

  v_rate := coalesce(p_books_exchange_rate, 1);
  IF v_rate <= 0 THEN
    RAISE EXCEPTION 'invalid_arguments: books_exchange_rate must be positive';
  END IF;

  SELECT * INTO v_bill
  FROM money_kernel.bills b
  WHERE b.id = p_bill_id
    AND b.tenant_id = p_tenant_id
    AND b.kind = 'proxy_purchase_ar'
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: proxy purchase bill %', p_bill_id USING ERRCODE = 'P0002';
  END IF;

  IF v_bill.status <> 'draft' THEN
    RAISE EXCEPTION 'invalid_state: only draft bills can be updated (got %)', v_bill.status;
  END IF;

  v_customer_id := NULL;
  v_txn_ccy := NULL;

  FOR v_line IN
    SELECT l.*
    FROM public.pp_order_lines l
    WHERE l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL
      AND l.id = ANY(p_line_ids)
    ORDER BY l.id
    FOR UPDATE
  LOOP
    v_seen := v_seen + 1;

    IF v_line.ar_bill_id IS NOT NULL AND v_line.ar_bill_id IS DISTINCT FROM p_bill_id THEN
      RAISE EXCEPTION 'invalid_state: line % already has AR bill %', v_line.id, v_line.ar_bill_id;
    END IF;

    IF public._pp_order_line_ar_billable_qty(p_tenant_id, v_line.id) <= 0 THEN
      RAISE EXCEPTION 'invalid_state: line % has no local received quantity to bill', v_line.id;
    END IF;

    IF v_customer_id IS NULL THEN
      v_customer_id := v_line.pp_customer_group_id;
    ELSIF v_customer_id IS DISTINCT FROM v_line.pp_customer_group_id THEN
      RAISE EXCEPTION 'invalid_arguments: all lines must share the same customer group';
    END IF;

    IF v_line.currency_code IS NULL OR btrim(v_line.currency_code) = '' THEN
      RAISE EXCEPTION 'invalid_state: line % has no currency_code', v_line.id;
    END IF;

    IF v_txn_ccy IS NULL THEN
      v_txn_ccy := upper(btrim(v_line.currency_code));
    ELSIF v_txn_ccy IS DISTINCT FROM upper(btrim(v_line.currency_code)) THEN
      RAISE EXCEPTION 'invalid_arguments: all lines must share the same currency';
    END IF;

    v_qty := COALESCE(
      NULLIF((p_quantities->>v_line.id::text)::numeric, NULL),
      public._pp_order_line_ar_billable_qty(p_tenant_id, v_line.id)
    );
    IF v_qty IS NULL OR v_qty <= 0 THEN
      RAISE EXCEPTION 'invalid_state: line % has no billable quantity', v_line.id;
    END IF;

    v_source_price := coalesce(v_line.unit_price, 0);
    IF v_source_price <= 0 THEN
      RAISE EXCEPTION 'invalid_state: line % has no unit price', v_line.id;
    END IF;

    IF upper(v_txn_ccy) = 'BDT' AND v_rate <> 1 THEN
      v_rate := 1;
    END IF;

    v_billed_src := round(v_source_price * (1 + v_profit / 100), 4);
    v_unit_bdt := round(v_billed_src * v_rate, 4);
    v_line_total := round(v_unit_bdt * v_qty, 2);

    v_desc := coalesce(
      nullif(btrim(v_line.product_name), ''),
      nullif(btrim(v_line.description), ''),
      nullif(btrim(v_line.url), ''),
      'Proxy purchase line'
    );

    v_lines_json := v_lines_json || jsonb_build_array(
      jsonb_build_object(
        'item_kind', 'charge',
        'description', v_desc,
        'quantity', v_qty,
        'unit_price', v_unit_bdt,
        'line_total', v_line_total,
        'source_entity', 'public.pp_order_lines',
        'source_id', v_line.id::text,
        'meta', jsonb_build_object(
          'pp_order_line_id', v_line.id,
          'url', v_line.url,
          'source_unit_price', v_source_price,
          'source_currency', v_txn_ccy,
          'billed_unit_source', v_billed_src,
          'profit_pct', v_profit,
          'books_exchange_rate', v_rate
        )
      )
    );
  END LOOP;

  IF v_seen <> cardinality(p_line_ids) THEN
    RAISE EXCEPTION 'invalid_arguments: one or more line ids not found';
  END IF;

  UPDATE public.pp_order_lines l
  SET ar_bill_id = NULL,
      updated_at = now()
  WHERE l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
    AND l.ar_bill_id = p_bill_id
    AND NOT (l.id = ANY(p_line_ids));

  UPDATE public.pp_order_lines l
  SET ar_bill_id = p_bill_id,
      received_qty = COALESCE(
        NULLIF((p_quantities->>l.id::text)::numeric, NULL),
        COALESCE(l.received_qty, l.placed_qty, l.needed_qty)
      ),
      updated_at = now()
  WHERE l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
    AND l.id = ANY(p_line_ids);

  v_note := nullif(btrim(coalesce(p_note, '')), '');

  v_payload := jsonb_build_object(
    'currency_code', 'BDT',
    'note', COALESCE(v_note, v_bill.note),
    'invoice_date', COALESCE(p_invoice_date, v_bill.invoice_date),
    'meta', COALESCE(v_bill.meta, '{}'::jsonb) || jsonb_build_object(
      'profit_pct', v_profit,
      'books_exchange_rate', v_rate,
      'txn_currency_code', v_txn_ccy,
      'pp_customer_group_id', v_customer_id
    ),
    'lines', v_lines_json
  );

  v_result := public.rpc_update_draft_bill_v2(p_tenant_id, p_bill_id, v_payload);

  RETURN v_result || jsonb_build_object(
    'line_ids', to_jsonb(p_line_ids),
    'pp_customer_group_id', v_customer_id,
    'profit_pct', v_profit,
    'books_exchange_rate', v_rate,
    'txn_currency_code', v_txn_ccy
  );
END;
$$;

ALTER FUNCTION "public"."update_pp_ar_bill_draft"(
  "p_tenant_id" bigint,
  "p_bill_id" bigint,
  "p_line_ids" bigint[],
  "p_profit_pct" numeric,
  "p_books_exchange_rate" numeric,
  "p_note" text,
  "p_invoice_date" date,
  "p_quantities" jsonb
) OWNER TO "postgres";


GRANT EXECUTE ON FUNCTION public.set_pp_shipment_line_receive(bigint, bigint, bigint, numeric, numeric, numeric) TO authenticated;
GRANT EXECUTE ON FUNCTION public.set_pp_shipment_line_receive(bigint, bigint, bigint, numeric, numeric, numeric) TO service_role;
GRANT EXECUTE ON FUNCTION public.pp_recompute_order_line_placement(bigint, bigint) TO authenticated;
GRANT EXECUTE ON FUNCTION public.pp_recompute_order_line_placement(bigint, bigint) TO service_role;
