-- Proxy purchase: cargo people, shipment lines, bills (RPCs)

DROP FUNCTION IF EXISTS public.create_pp_shipment(bigint, text);


CREATE OR REPLACE FUNCTION "public"."_pp_shipment_to_json"("s" "public"."pp_shipment")
RETURNS "jsonb"
    LANGUAGE "sql"
    IMMUTABLE
    AS $$
  SELECT jsonb_build_object(
    'id', s.id,
    'tenant_id', s.tenant_id,
    'name', s.name,
    'shipment_code', s.shipment_code,
    'status', s.status,
    'pp_cargo_group_id', s.pp_cargo_group_id,
    'cargo_bill_id', s.cargo_bill_id,
    'created_at', s.created_at
  );
$$;

ALTER FUNCTION "public"."_pp_shipment_to_json"("public"."pp_shipment") OWNER TO "postgres";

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
        'qty', sl.qty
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

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_shipped_qty"(
    "p_tenant_id" bigint,
    "p_line_id" bigint
) RETURNS numeric
    LANGUAGE "sql"
    STABLE
    AS $$
  SELECT COALESCE(sum(sl.qty), 0)
  FROM public.pp_shipment_line sl
  WHERE sl.tenant_id = p_tenant_id
    AND sl.order_line_id = p_line_id
    AND sl.deleted_at IS NULL;
$$;

ALTER FUNCTION "public"."_pp_order_line_shipped_qty"(bigint, bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_billed_qty"(
    "p_tenant_id" bigint,
    "p_line_id" bigint,
    "p_kind" text
) RETURNS numeric
    LANGUAGE "sql"
    STABLE
    AS $$
  SELECT COALESCE(sum(bl.quantity), 0)
  FROM money_kernel.bill_lines bl
  INNER JOIN money_kernel.bills b
    ON b.tenant_id = bl.tenant_id
    AND b.id = bl.bill_id
  WHERE bl.tenant_id = p_tenant_id
    AND bl.source_entity = 'public.pp_order_lines'
    AND bl.source_id = p_line_id::text
    AND b.kind = p_kind
    AND b.status <> 'voided';
$$;

ALTER FUNCTION "public"."_pp_order_line_billed_qty"(bigint, bigint, text) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."list_pp_shipments"(
    "p_tenant_id" bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  RETURN (
    SELECT COALESCE(
      jsonb_agg(
        public._pp_shipment_to_json(s)
        ORDER BY s.created_at DESC, s.id DESC
      ),
      '[]'::jsonb
    )
    FROM public.pp_shipment s
    WHERE s.tenant_id = p_tenant_id
      AND s.deleted_at IS NULL
  );
END;
$$;

ALTER FUNCTION "public"."list_pp_shipments"("p_tenant_id" bigint) OWNER TO "postgres";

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

  IF p_status IS NOT NULL AND p_status NOT IN ('draft', 'in_transit', 'received', 'cancelled') THEN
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

    SELECT COALESCE(l.placed_qty, l.needed_qty) INTO v_cap
    FROM public.pp_order_lines l
    WHERE l.id = v_line_id
      AND l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL
    FOR UPDATE;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Order line % not found', v_line_id USING ERRCODE = 'P0002';
    END IF;

    SELECT COALESCE(sum(sl.qty), 0) INTO v_allocated
    FROM public.pp_shipment_line sl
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
      RAISE EXCEPTION 'Line % would exceed shippable qty %', v_line_id, v_cap USING ERRCODE = '22023';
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
        updated_at = now()
    WHERE sl.id = v_row.id;
  END IF;

  RETURN jsonb_build_object(
    'shipment_id', p_shipment_id,
    'order_line_id', p_order_line_id
  );
END;
$$;

ALTER FUNCTION "public"."remove_pp_shipment_line"(bigint, bigint, bigint, numeric) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."create_pp_shipment"(
    "p_tenant_id" bigint,
    "p_name" "text",
    "p_pp_cargo_group_id" bigint DEFAULT NULL::bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_name text := trim(coalesce(p_name, ''));
  v_code text;
  v_row public.pp_shipment%ROWTYPE;
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  IF length(v_name) = 0 THEN
    RAISE EXCEPTION 'Shipment name is required' USING ERRCODE = '22023';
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

  v_code := public.next_document_number(p_tenant_id, 'proxy_shipment');

  INSERT INTO public.pp_shipment (tenant_id, name, shipment_code, status, pp_cargo_group_id)
  VALUES (p_tenant_id, v_name, v_code, 'draft', p_pp_cargo_group_id)
  RETURNING * INTO v_row;

  RETURN public._pp_shipment_to_json(v_row);
END;
$$;

ALTER FUNCTION "public"."create_pp_shipment"("p_tenant_id" bigint, "p_name" "text", "p_pp_cargo_group_id" bigint) OWNER TO "postgres";
CREATE OR REPLACE FUNCTION "public"."create_pp_people_group"(
    "p_tenant_id" bigint,
    "p_name" "text",
    "p_type" "text"
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_name text := trim(coalesce(p_name, ''));
  v_type text := lower(trim(coalesce(p_type, '')));
  v_row public.pp_people_group%ROWTYPE;
  v_ptype public.profile_party_type;
  v_profile_id bigint;
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  IF length(v_name) = 0 THEN
    RAISE EXCEPTION 'Group name is required' USING ERRCODE = '22023';
  END IF;

  IF v_type NOT IN ('customer', 'supplier', 'cargo') THEN
    RAISE EXCEPTION 'Invalid people group type: %', p_type USING ERRCODE = '22023';
  END IF;

  v_ptype := CASE v_type
    WHEN 'customer' THEN 'pp_customer'::public.profile_party_type
    WHEN 'supplier' THEN 'pp_supplier'::public.profile_party_type
    ELSE 'pp_cargo'::public.profile_party_type
  END;

  INSERT INTO public.pp_people_group (tenant_id, name, type)
  VALUES (p_tenant_id, v_name, v_type)
  RETURNING * INTO v_row;

  v_profile_id := public.upsert_profile_for_party(
    p_tenant_id,
    v_ptype,
    v_row.id,
    v_name
  );
  IF v_profile_id IS NULL THEN
    RAISE EXCEPTION 'profile creation failed for people group %', v_row.id USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.pp_people_group
    SET profile_id = v_profile_id
    WHERE id = v_row.id
    RETURNING * INTO v_row;

  RETURN jsonb_build_object(
    'id', v_row.id,
    'tenant_id', v_row.tenant_id,
    'name', v_row.name,
    'type', v_row.type,
    'profile_id', v_row.profile_id,
    'member_count', 0::bigint,
    'created_at', v_row.created_at
  );
END;
$$;

CREATE OR REPLACE FUNCTION "public"."list_pp_order_lines"(
    "p_tenant_id" bigint,
    "p_pp_customer_group_id" bigint DEFAULT NULL::bigint,
    "p_pp_supplier_group_id" bigint DEFAULT NULL::bigint,
    "p_shipment_id" bigint DEFAULT NULL::bigint,
    "p_purchase_request_id" bigint DEFAULT NULL::bigint,
    "p_placement_statuses" "text"[] DEFAULT NULL::"text"[],
    "p_url_hosts" "text"[] DEFAULT NULL::"text"[]
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  RETURN (
    SELECT COALESCE(
      jsonb_agg(
        public._pp_order_line_to_json(l, s.status)
        || jsonb_build_object(
          'customer_group_name', cg.name,
          'supplier_group_name', sg.name,
          'request_number', req.request_number,
          'request_bucket_instructions', req.bucket_instructions,
          'invoice_no', b.invoice_no,
          'ar_invoice_no', arb.invoice_no,
          'ap_bills', public._pp_order_line_linked_bills_json(p_tenant_id, l.id, 'proxy_purchase_ap'),
          'ar_bills', public._pp_order_line_linked_bills_json(p_tenant_id, l.id, 'proxy_purchase_ar'),
          'shipment_allocations', public._pp_order_line_shipments_json(p_tenant_id, l.id),
          'shipped_qty', public._pp_order_line_shipped_qty(p_tenant_id, l.id),
          'ap_billed_qty', public._pp_order_line_billed_qty(p_tenant_id, l.id, 'proxy_purchase_ap'),
          'ar_billed_qty', public._pp_order_line_billed_qty(p_tenant_id, l.id, 'proxy_purchase_ar')
        )
        ORDER BY l.created_at DESC, l.id DESC
      ),
      '[]'::jsonb
    )
    FROM public.pp_order_lines l
    LEFT JOIN public.pp_shipment s ON s.id = l.shipment_id AND s.deleted_at IS NULL
    LEFT JOIN public.pp_people_group cg ON cg.id = l.pp_customer_group_id AND cg.deleted_at IS NULL
    LEFT JOIN public.pp_people_group sg ON sg.id = l.pp_supplier_group_id AND sg.deleted_at IS NULL
    LEFT JOIN public.pp_purchase_requests req
      ON req.id = l.purchase_request_id
      AND req.tenant_id = p_tenant_id
      AND req.deleted_at IS NULL
    LEFT JOIN money_kernel.bills b
      ON b.id = l.bill_id
      AND b.tenant_id = p_tenant_id
    LEFT JOIN money_kernel.bills arb
      ON arb.id = l.ar_bill_id
      AND arb.tenant_id = p_tenant_id
    WHERE l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL
      AND (p_pp_customer_group_id IS NULL OR l.pp_customer_group_id = p_pp_customer_group_id)
      AND (p_pp_supplier_group_id IS NULL OR l.pp_supplier_group_id = p_pp_supplier_group_id)
      AND (
        p_shipment_id IS NULL
        OR EXISTS (
          SELECT 1
          FROM public.pp_shipment_line slf
          WHERE slf.tenant_id = p_tenant_id
            AND slf.order_line_id = l.id
            AND slf.shipment_id = p_shipment_id
            AND slf.deleted_at IS NULL
        )
      )
      AND (p_purchase_request_id IS NULL OR l.purchase_request_id = p_purchase_request_id)
      AND (
        p_placement_statuses IS NULL
        OR cardinality(p_placement_statuses) = 0
        OR l.placement_status = ANY(p_placement_statuses)
      )
      AND (
        p_url_hosts IS NULL
        OR cardinality(p_url_hosts) = 0
        OR public._pp_order_line_url_host(l.url) = ANY(p_url_hosts)
      )
  );
END;
$$;

ALTER FUNCTION "public"."list_pp_order_lines"(
  "p_tenant_id" bigint,
  "p_pp_customer_group_id" bigint,
  "p_pp_supplier_group_id" bigint,
  "p_shipment_id" bigint,
  "p_purchase_request_id" bigint,
  "p_placement_statuses" "text"[],
  "p_url_hosts" "text"[]
) OWNER TO "postgres";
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
    "p_currency_code" "text" DEFAULT NULL::"text"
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

  SELECT s.status INTO v_shipment_status
  FROM public.pp_shipment s
  WHERE s.id = v_row.shipment_id
    AND s.deleted_at IS NULL;

  RETURN public._pp_order_line_to_json(v_row, v_shipment_status);
END;
$$;

ALTER FUNCTION "public"."update_pp_order_line_staff"("p_tenant_id" bigint, "p_line_id" bigint, "p_url" "text", "p_needed_qty" numeric, "p_tracking_url" "text", "p_description" "text", "p_product_name" "text", "p_image_url" "text", "p_unit_price" numeric, "p_pp_supplier_group_id" bigint, "p_shipment_id" bigint, "p_is_added_to_cart" boolean, "p_placement_status" "text", "p_placed_qty" numeric, "p_received_qty" numeric, "p_currency_code" "text") OWNER TO "postgres";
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
      GREATEST(
        COALESCE(v_line.placed_qty, v_line.needed_qty, 0)
        - public._pp_order_line_billed_qty(p_tenant_id, v_line.id, 'proxy_purchase_ap'),
        0
      )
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

    IF v_line.placement_status IS DISTINCT FROM 'local_warehouse' THEN
      RAISE EXCEPTION 'invalid_state: line % must be in local warehouse', v_line.id;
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
      GREATEST(
        COALESCE(v_line.received_qty, v_line.placed_qty, v_line.needed_qty, 0)
        - public._pp_order_line_billed_qty(p_tenant_id, v_line.id, 'proxy_purchase_ar'),
        0
      )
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

CREATE OR REPLACE FUNCTION "public"."create_pp_cargo_bill_from_shipment"(
    "p_tenant_id" bigint,
    "p_shipment_id" bigint,
    "p_amount" numeric,
    "p_currency_code" "text",
    "p_note" "text" DEFAULT NULL::"text"
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_ship            public.pp_shipment%ROWTYPE;
  v_cargo_group_id  bigint;
  v_to_profile      bigint;
  v_from_profile    bigint;
  v_currency        text;
  v_amount          numeric;
  v_payload         jsonb;
  v_result          jsonb;
  v_bill_id         bigint;
  v_idem            text;
  v_note            text;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  v_amount := coalesce(p_amount, 0);
  IF v_amount <= 0 THEN
    RAISE EXCEPTION 'invalid_arguments: amount must be positive';
  END IF;

  v_currency := upper(btrim(coalesce(p_currency_code, 'BDT')));
  IF NOT EXISTS (SELECT 1 FROM public.global_currencies c WHERE c.code = v_currency) THEN
    RAISE EXCEPTION 'invalid_arguments: currency % not in global_currencies', v_currency;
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

  IF v_ship.cargo_bill_id IS NOT NULL THEN
    RAISE EXCEPTION 'invalid_state: shipment % already has cargo bill %', p_shipment_id, v_ship.cargo_bill_id;
  END IF;

  v_cargo_group_id := v_ship.pp_cargo_group_id;
  IF v_cargo_group_id IS NULL THEN
    RAISE EXCEPTION 'invalid_state: shipment has no cargo group';
  END IF;

  SELECT g.profile_id INTO v_to_profile
  FROM public.pp_people_group g
  WHERE g.id = v_cargo_group_id
    AND g.tenant_id = p_tenant_id
    AND g.type = 'cargo'
    AND g.deleted_at IS NULL;

  IF v_to_profile IS NULL THEN
    RAISE EXCEPTION 'invalid_state: cargo group % has no profile', v_cargo_group_id;
  END IF;

  v_from_profile := public._shipment_cost_ap_ensure_public_from_profile(p_tenant_id);
  IF v_from_profile IS NULL THEN
    RAISE EXCEPTION 'invalid_state: tenant self profile missing';
  END IF;

  v_note := nullif(btrim(coalesce(p_note, '')), '');
  v_idem := 'pp-cargo-ship-' || p_tenant_id::text || '-' || p_shipment_id::text;

  v_payload := jsonb_build_object(
    'tenant_id', p_tenant_id,
    'kind', 'proxy_purchase_cargo',
    'currency_code', v_currency,
    'from_profile_id', v_from_profile,
    'to_profile_id', v_to_profile,
    'counterparty_profile_id', v_to_profile,
    'source_type', 'proxy_purchase',
    'note', v_note,
    'idempotency_key', v_idem,
    'meta', jsonb_build_object(
      'pp_shipment_id', p_shipment_id,
      'shipment_code', v_ship.shipment_code,
      'pp_cargo_group_id', v_cargo_group_id
    ),
    'lines', jsonb_build_array(
      jsonb_build_object(
        'item_kind', 'charge',
        'description', coalesce(v_ship.name, v_ship.shipment_code, 'Cargo'),
        'quantity', 1,
        'unit_price', round(v_amount, 2),
        'line_total', round(v_amount, 2),
        'source_entity', 'public.pp_shipment',
        'source_id', p_shipment_id::text,
        'meta', jsonb_build_object('pp_shipment_id', p_shipment_id)
      )
    )
  );

  v_result := public.rpc_create_bill(v_payload);
  v_bill_id := nullif(v_result->>'bill_id', '')::bigint;

  IF v_bill_id IS NULL THEN
    RAISE EXCEPTION 'create_bill_failed: missing bill_id';
  END IF;

  UPDATE public.pp_shipment s
  SET cargo_bill_id = v_bill_id,
      updated_at = now()
  WHERE s.id = p_shipment_id
    AND s.tenant_id = p_tenant_id;

  RETURN v_result || jsonb_build_object(
    'pp_shipment_id', p_shipment_id,
    'pp_cargo_group_id', v_cargo_group_id
  );
END;
$$;

ALTER FUNCTION "public"."create_pp_cargo_bill_from_shipment"(
  bigint, bigint, numeric, text, text
) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."list_pp_ap_bills"(
    "p_tenant_id" bigint,
    "p_limit" integer DEFAULT 100,
    "p_status_bucket" "text" DEFAULT NULL::"text",
    "p_side" "text" DEFAULT 'all'::"text"
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_limit integer;
  v_bucket text;
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  v_limit := greatest(1, least(COALESCE(p_limit, 100), 500));
  v_bucket := nullif(lower(btrim(COALESCE(p_status_bucket, ''))), '');

  IF v_bucket IS NOT NULL AND v_bucket NOT IN ('draft', 'issued', 'paid') THEN
    RAISE EXCEPTION 'invalid_arguments: status_bucket must be draft, issued, paid, or null';
  END IF;

  IF lower(btrim(coalesce(p_side, 'all'))) NOT IN ('all', 'ap', 'ar', 'cargo') THEN
    RAISE EXCEPTION 'invalid_arguments: p_side must be all, ap, ar, or cargo';
  END IF;

  RETURN (
    SELECT COALESCE(jsonb_agg(q.row_json ORDER BY q.bill_id DESC), '[]'::jsonb)
    FROM (
      SELECT
        b.id AS bill_id,
        jsonb_build_object(
          'bill_id', b.id,
          'kind', b.kind,
          'status', b.status,
          'invoice_no', b.invoice_no,
          'invoice_date', b.invoice_date,
          'currency_code', b.currency_code,
          'total_amount', b.total_amount,
          'paid_amount', b.paid_amount,
          'due_amount', b.due_amount,
          'note', b.note,
          'created_at', b.created_at,
          'updated_at', b.updated_at
        ) AS row_json
      FROM money_kernel.bills b
      WHERE b.tenant_id = p_tenant_id
        AND (
          (
            lower(btrim(coalesce(p_side, 'all'))) = 'all'
            AND b.kind IN ('proxy_purchase_ap', 'proxy_purchase_ar', 'proxy_purchase_cargo')
          )
          OR (
            lower(btrim(coalesce(p_side, 'all'))) = 'ap'
            AND b.kind = 'proxy_purchase_ap'
          )
          OR (
            lower(btrim(coalesce(p_side, 'all'))) = 'ar'
            AND b.kind = 'proxy_purchase_ar'
          )
          OR (
            lower(btrim(coalesce(p_side, 'all'))) = 'cargo'
            AND b.kind = 'proxy_purchase_cargo'
          )
        )
        AND b.status <> 'voided'
        AND (
          v_bucket IS NULL
          OR (v_bucket = 'draft' AND b.status = 'draft')
          OR (v_bucket = 'issued' AND b.status IN ('issued', 'partial'))
          OR (v_bucket = 'paid' AND b.status IN ('paid', 'written_off'))
        )
      ORDER BY b.id DESC
      LIMIT v_limit
    ) q
  );
END;
$$;

ALTER FUNCTION "public"."list_pp_ap_bills"(
  "p_tenant_id" bigint,
  "p_limit" integer,
  "p_status_bucket" text,
  "p_side" text
) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION public._desk_kernel_kind_invoice_type(p_kind text)
RETURNS text
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT CASE
    WHEN p_kind IN ('shipment_cost_ap', 'dropship_courier_ap', 'proxy_purchase_ap', 'proxy_purchase_cargo') THEN 'ap'
    WHEN p_kind = 'proxy_purchase_ar' THEN 'ar'
    WHEN p_kind = 'sales_invoice_wholesale' THEN 'wholesale'
    WHEN p_kind = 'sales_invoice_retail' THEN 'retail'
    WHEN p_kind = 'sales_invoice_dropship' THEN 'dropship'
    WHEN p_kind = 'dropship_courier_ar' THEN 'dropship'
    WHEN p_kind LIKE 'sales_invoice_%' THEN 'wholesale'
    WHEN p_kind IN ('credit_note', 'debit_note') THEN 'ar'
    ELSE 'ap'
  END;
$$;
