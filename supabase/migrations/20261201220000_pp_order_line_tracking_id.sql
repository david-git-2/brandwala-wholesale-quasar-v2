-- Add nullable tracking_id and tracking_ids[] to pp_order_lines alongside tracking_url / tracking_urls[].
-- Both tracking_url and tracking_id are nullable/optional.
-- When tracking_ids are provided, sync them to pp_origin_parcels.tracking_number (falling back to tracking_urls when tracking_ids is empty).

ALTER TABLE "public"."pp_order_lines"
  ADD COLUMN IF NOT EXISTS "tracking_id" "text",
  ADD COLUMN IF NOT EXISTS "tracking_ids" "text"[] DEFAULT '{}'::"text"[] NOT NULL;

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_to_json"(
    "l" "public"."pp_order_lines",
    "p_shipment_id" bigint DEFAULT NULL::bigint,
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
    'tracking_url', COALESCE(l.tracking_urls[1], l.tracking_url),
    'tracking_urls', to_jsonb(COALESCE(l.tracking_urls, '{}'::text[])),
    'tracking_id', COALESCE(l.tracking_ids[1], l.tracking_id),
    'tracking_ids', to_jsonb(COALESCE(l.tracking_ids, '{}'::text[])),
    'needed_qty', l.needed_qty,
    'cart_qty', l.cart_qty,
    'description', l.description,
    'product_name', l.product_name,
    'image_url', l.image_url,
    'unit_price', l.unit_price,
    'web_purchase_price', l.web_purchase_price,
    'currency_code', l.currency_code,
    'pp_supplier_group_id', l.pp_supplier_group_id,
    'shipment_id', p_shipment_id,
    'shipment_status', p_shipment_status,
    'is_added_to_cart', l.is_added_to_cart,
    'added_to_cart_at', l.added_to_cart_at,
    'placement_status', l.placement_status,
    'placed_qty', l.placed_qty,
    'origin_order_number', l.origin_order_number,
    'payment_ref', l.payment_ref,
    'received_qty', l.received_qty,
    'uk_refund_qty', l.uk_refund_qty,
    'uk_lost_qty', l.uk_lost_qty,
    'in_flight_qty', l.in_flight_qty,
    'local_warehouse_qty', l.local_warehouse_qty,
    'delivered_qty', l.delivered_qty,
    'local_lost_qty', l.local_lost_qty,
    'local_damaged_qty', l.local_damaged_qty,
    'bill_id', l.bill_id,
    'ar_bill_id', l.ar_bill_id,
    'status', l.status,
    'created_at', l.created_at
  );
$$;

DROP FUNCTION IF EXISTS "public"."update_pp_order_line_staff"(
  bigint, bigint, text, numeric, text, text, text, text,
  numeric, bigint, boolean, text, numeric, numeric, text, numeric, numeric, text[], text
);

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
    "p_is_added_to_cart" boolean DEFAULT NULL::boolean,
    "p_placement_status" "text" DEFAULT NULL::"text",
    "p_placed_qty" numeric DEFAULT NULL::numeric,
    "p_received_qty" numeric DEFAULT NULL::numeric,
    "p_currency_code" "text" DEFAULT NULL::"text",
    "p_uk_refund_qty" numeric DEFAULT NULL::numeric,
    "p_uk_lost_qty" numeric DEFAULT NULL::numeric,
    "p_tracking_urls" "text"[] DEFAULT NULL::"text"[],
    "p_origin_order_number" "text" DEFAULT NULL::"text",
    "p_tracking_id" "text" DEFAULT NULL::"text",
    "p_tracking_ids" "text"[] DEFAULT NULL::"text"[]
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_url text := trim(coalesce(p_url, ''));
  v_has_tracking boolean := (p_tracking_urls IS NOT NULL OR p_tracking_url IS NOT NULL);
  v_tracking_urls text[] := CASE
    WHEN v_has_tracking THEN public._pp_normalize_tracking_urls(p_tracking_urls, p_tracking_url)
    ELSE '{}'::text[]
  END;
  v_has_tracking_ids boolean := (p_tracking_ids IS NOT NULL OR p_tracking_id IS NOT NULL);
  v_tracking_ids text[] := CASE
    WHEN v_has_tracking_ids THEN public._pp_normalize_tracking_urls(p_tracking_ids, p_tracking_id)
    ELSE '{}'::text[]
  END;
  v_desc text := nullif(trim(coalesce(p_description, '')), '');
  v_product_name text := nullif(trim(coalesce(p_product_name, '')), '');
  v_image_url text := nullif(trim(coalesce(p_image_url, '')), '');
  v_qty numeric := p_needed_qty;
  v_row public.pp_order_lines%ROWTYPE;
  v_shipment_id bigint;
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

  IF v_uk_refund + v_uk_lost + (
    SELECT COALESCE(sum(sl.qty), 0)
    FROM public.pp_shipment_line sl
    INNER JOIN public.pp_shipment s
      ON s.id = sl.shipment_id
      AND s.tenant_id = p_tenant_id
      AND s.deleted_at IS NULL
      AND s.status <> 'cancelled'
    WHERE sl.tenant_id = p_tenant_id
      AND sl.order_line_id = p_line_id
      AND sl.deleted_at IS NULL
  ) > v_qty THEN
    RAISE EXCEPTION 'UK refund, lost, and allocated qty cannot exceed ordered qty' USING ERRCODE = '22023';
  END IF;

  UPDATE public.pp_order_lines l
  SET url = v_url,
      tracking_urls = CASE
        WHEN v_has_tracking THEN v_tracking_urls
        ELSE l.tracking_urls
      END,
      tracking_url = CASE
        WHEN v_has_tracking THEN v_tracking_urls[1]
        ELSE l.tracking_url
      END,
      tracking_ids = CASE
        WHEN v_has_tracking_ids THEN v_tracking_ids
        ELSE l.tracking_ids
      END,
      tracking_id = CASE
        WHEN v_has_tracking_ids THEN v_tracking_ids[1]
        ELSE l.tracking_id
      END,
      origin_order_number = CASE
        WHEN p_origin_order_number IS NULL THEN l.origin_order_number
        ELSE nullif(trim(p_origin_order_number), '')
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

  IF v_has_tracking OR v_has_tracking_ids THEN
    PERFORM public._pp_sync_order_line_tracking_ids(
      p_tenant_id,
      p_line_id,
      CASE
        WHEN cardinality(v_row.tracking_ids) > 0 THEN v_row.tracking_ids
        ELSE v_row.tracking_urls
      END
    );
  END IF;

  IF v_row.placement_status = 'order_placed'
    AND v_row.pp_supplier_group_id IS NOT NULL
    AND v_row.origin_order_number IS NOT NULL
    AND COALESCE(v_row.placed_qty, 0) > 0 THEN
    PERFORM public._pp_upsert_purchase_batch(
      p_tenant_id,
      v_row.id,
      v_row.pp_supplier_group_id,
      v_row.origin_order_number,
      v_row.payment_ref,
      v_row.currency_code,
      v_row.placed_qty,
      v_row.web_purchase_price
    );
  END IF;

  PERFORM public.pp_recompute_order_line_placement(p_tenant_id, p_line_id);

  SELECT * INTO v_row
  FROM public.pp_order_lines l
  WHERE l.id = p_line_id;

  SELECT m.shipment_id, m.shipment_status
  INTO v_shipment_id, v_shipment_status
  FROM public._pp_order_line_primary_shipment_meta(p_tenant_id, p_line_id) m;

  RETURN public._pp_order_line_to_json(v_row, v_shipment_id, v_shipment_status);
END;
$$;

ALTER FUNCTION "public"."update_pp_order_line_staff"(
  bigint, bigint, text, numeric, text, text, text, text,
  numeric, bigint, boolean, text, numeric, numeric, text, numeric, numeric, text[], text, text, text[]
) OWNER TO "postgres";

GRANT ALL ON FUNCTION "public"."update_pp_order_line_staff"(
  bigint, bigint, text, numeric, text, text, text, text,
  numeric, bigint, boolean, text, numeric, numeric, text, numeric, numeric, text[], text, text, text[]
) TO "anon", "authenticated", "service_role";

DROP FUNCTION IF EXISTS "public"."add_pp_order_line_staff"(
  bigint, bigint, text, numeric, text, text, text, text,
  numeric, bigint, boolean, text, numeric, numeric, text[], text
);

CREATE OR REPLACE FUNCTION "public"."add_pp_order_line_staff"(
    "p_tenant_id" bigint,
    "p_request_id" bigint,
    "p_url" "text",
    "p_needed_qty" numeric,
    "p_tracking_url" "text" DEFAULT NULL::"text",
    "p_description" "text" DEFAULT NULL::"text",
    "p_product_name" "text" DEFAULT NULL::"text",
    "p_image_url" "text" DEFAULT NULL::"text",
    "p_unit_price" numeric DEFAULT NULL::numeric,
    "p_pp_supplier_group_id" bigint DEFAULT NULL::bigint,
    "p_is_added_to_cart" boolean DEFAULT NULL::boolean,
    "p_placement_status" "text" DEFAULT NULL::"text",
    "p_placed_qty" numeric DEFAULT NULL::numeric,
    "p_received_qty" numeric DEFAULT NULL::numeric,
    "p_tracking_urls" "text"[] DEFAULT NULL::"text"[],
    "p_origin_order_number" "text" DEFAULT NULL::"text",
    "p_tracking_id" "text" DEFAULT NULL::"text",
    "p_tracking_ids" "text"[] DEFAULT NULL::"text"[]
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_req public.pp_purchase_requests%ROWTYPE;
  v_url text := trim(coalesce(p_url, ''));
  v_tracking_urls text[] := public._pp_normalize_tracking_urls(p_tracking_urls, p_tracking_url);
  v_tracking_ids text[] := public._pp_normalize_tracking_urls(p_tracking_ids, p_tracking_id);
  v_origin text := nullif(trim(coalesce(p_origin_order_number, '')), '');
  v_desc text := nullif(trim(coalesce(p_description, '')), '');
  v_product_name text := nullif(trim(coalesce(p_product_name, '')), '');
  v_image_url text := nullif(trim(coalesce(p_image_url, '')), '');
  v_qty numeric := p_needed_qty;
  v_row public.pp_order_lines%ROWTYPE;
  v_placement text := lower(trim(coalesce(p_placement_status, 'requested')));
  v_final_placement text := v_placement;
  v_not_in_cart boolean;
  v_in_cart boolean;
  v_line_status text;
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_req
  FROM public.pp_purchase_requests r
  WHERE r.id = p_request_id
    AND r.tenant_id = p_tenant_id
    AND r.deleted_at IS NULL;

  IF v_req.id IS NULL THEN
    RAISE EXCEPTION 'Purchase request not found' USING ERRCODE = 'P0002';
  END IF;

  IF v_req.status <> 'requested' THEN
    RAISE EXCEPTION 'Only requested purchase requests can receive new items' USING ERRCODE = '22023';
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

  IF v_final_placement NOT IN (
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

  v_not_in_cart := v_final_placement IN ('none', 'draft', 'requested', 'processing', 'cancelled');
  v_in_cart := CASE
    WHEN p_is_added_to_cart IS NOT NULL THEN p_is_added_to_cart
    ELSE NOT v_not_in_cart
  END;
  v_line_status := public.pp_derive_order_line_status_from_placement(v_final_placement);

  INSERT INTO public.pp_order_lines (
    tenant_id,
    purchase_request_id,
    pp_customer_group_id,
    url,
    tracking_url,
    tracking_urls,
    tracking_id,
    tracking_ids,
    origin_order_number,
    needed_qty,
    description,
    product_name,
    image_url,
    unit_price,
    pp_supplier_group_id,
    placement_status,
    is_added_to_cart,
    added_to_cart_at,
    placed_qty,
    received_qty,
    status
  ) VALUES (
    p_tenant_id,
    p_request_id,
    v_req.people_group_id,
    v_url,
    v_tracking_urls[1],
    v_tracking_urls,
    v_tracking_ids[1],
    v_tracking_ids,
    v_origin,
    v_qty,
    v_desc,
    v_product_name,
    v_image_url,
    p_unit_price,
    p_pp_supplier_group_id,
    v_final_placement,
    v_in_cart,
    CASE WHEN v_in_cart THEN now() ELSE NULL END,
    p_placed_qty,
    p_received_qty,
    v_line_status
  )
  RETURNING * INTO v_row;

  IF cardinality(v_tracking_ids) > 0 OR cardinality(v_tracking_urls) > 0 THEN
    PERFORM public._pp_sync_order_line_tracking_ids(
      p_tenant_id,
      v_row.id,
      CASE
        WHEN cardinality(v_tracking_ids) > 0 THEN v_tracking_ids
        ELSE v_tracking_urls
      END
    );
  END IF;

  RETURN public._pp_order_line_to_json(v_row, NULL::bigint, NULL::text);
END;
$$;

ALTER FUNCTION "public"."add_pp_order_line_staff"(
  bigint, bigint, text, numeric, text, text, text, text,
  numeric, bigint, boolean, text, numeric, numeric, text[], text, text, text[]
) OWNER TO "postgres";

GRANT ALL ON FUNCTION "public"."add_pp_order_line_staff"(
  bigint, bigint, text, numeric, text, text, text, text,
  numeric, bigint, boolean, text, numeric, numeric, text[], text, text, text[]
) TO "anon", "authenticated", "service_role";
