-- Phase 4: supplier checkout ref + bulk place (same URL host).

ALTER TABLE public.pp_order_lines
  ADD COLUMN IF NOT EXISTS origin_order_number text,
  ADD COLUMN IF NOT EXISTS payment_ref text;

CREATE OR REPLACE FUNCTION public._pp_order_line_to_json(
    l public.pp_order_lines,
    p_shipment_status text DEFAULT NULL::text
) RETURNS jsonb
    LANGUAGE sql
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
    'origin_order_number', l.origin_order_number,
    'payment_ref', l.payment_ref,
    'received_qty', l.received_qty,
    'uk_refund_qty', l.uk_refund_qty,
    'uk_lost_qty', l.uk_lost_qty,
    'bill_id', l.bill_id,
    'ar_bill_id', l.ar_bill_id,
    'status', l.status,
    'created_at', l.created_at
  );
$$;

DROP FUNCTION IF EXISTS public.update_pp_order_line_supplier(bigint, bigint, bigint, numeric, text);

CREATE OR REPLACE FUNCTION "public"."update_pp_order_line_supplier"(
    "p_tenant_id" bigint,
    "p_people_group_member_id" bigint,
    "p_line_id" bigint,
    "p_placed_qty" numeric DEFAULT NULL::numeric,
    "p_placement_status" "text" DEFAULT NULL::"text",
    "p_origin_order_number" "text" DEFAULT NULL::"text",
    "p_payment_ref" "text" DEFAULT NULL::"text"
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_group_id bigint;
  v_row public.pp_order_lines%ROWTYPE;
  v_placement text := lower(trim(coalesce(p_placement_status, '')));
  v_next_placement text;
  v_not_in_cart boolean;
  v_shipment_status text;
  v_origin text;
  v_payment text;
BEGIN
  SELECT r.people_group_id INTO v_group_id
  FROM public._pp_resolve_proxy_supplier_member(p_tenant_id, p_people_group_member_id) r
  LIMIT 1;

  IF v_group_id IS NULL THEN
    RAISE EXCEPTION 'Proxy supplier membership required' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_row
  FROM public.pp_order_lines l
  WHERE l.id = p_line_id
    AND l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Order line not found' USING ERRCODE = 'P0002';
  END IF;

  IF v_row.pp_supplier_group_id IS DISTINCT FROM v_group_id THEN
    RAISE EXCEPTION 'Not allowed for this order line' USING ERRCODE = '42501';
  END IF;

  IF p_placed_qty IS NOT NULL AND p_placed_qty < 0 THEN
    RAISE EXCEPTION 'Placed quantity cannot be negative' USING ERRCODE = '22023';
  END IF;

  v_next_placement := v_row.placement_status;

  IF p_placement_status IS NOT NULL AND v_placement <> '' THEN
    IF v_placement NOT IN ('added_to_cart', 'order_placed') THEN
      RAISE EXCEPTION 'Invalid placement status: %', p_placement_status USING ERRCODE = '22023';
    END IF;

    IF v_placement = 'order_placed' AND v_row.placement_status <> 'added_to_cart' THEN
      IF v_row.placement_status <> 'order_placed' THEN
        RAISE EXCEPTION 'Placement can only advance from added to cart to order placed' USING ERRCODE = '22023';
      END IF;
    END IF;

    IF v_placement = 'added_to_cart' AND v_row.placement_status = 'order_placed' THEN
      RAISE EXCEPTION 'Cannot revert placement to added to cart' USING ERRCODE = '22023';
    END IF;

    IF v_row.placement_status NOT IN ('added_to_cart', 'order_placed')
      AND v_placement <> lower(v_row.placement_status) THEN
      RAISE EXCEPTION 'Placement cannot be changed at this stage' USING ERRCODE = '22023';
    END IF;

    v_next_placement := v_placement;
  END IF;

  IF p_placed_qty IS NOT NULL
    AND v_next_placement NOT IN ('added_to_cart', 'order_placed') THEN
    RAISE EXCEPTION 'Placed quantity cannot be updated at this stage' USING ERRCODE = '22023';
  END IF;

  v_not_in_cart := v_next_placement IN ('none', 'draft', 'requested', 'processing', 'cancelled');

  v_origin := nullif(trim(coalesce(p_origin_order_number, '')), '');
  v_payment := nullif(trim(coalesce(p_payment_ref, '')), '');

  IF v_next_placement = 'order_placed' THEN
    IF v_origin IS NULL THEN
      v_origin := nullif(trim(coalesce(v_row.origin_order_number, '')), '');
    END IF;
    IF v_payment IS NULL THEN
      v_payment := nullif(trim(coalesce(v_row.payment_ref, '')), '');
    END IF;
    IF v_origin IS NULL OR v_payment IS NULL THEN
      RAISE EXCEPTION 'Order number and payment reference are required when placing' USING ERRCODE = '22023';
    END IF;
  END IF;

  UPDATE public.pp_order_lines l
  SET placed_qty = CASE WHEN p_placed_qty IS NULL THEN l.placed_qty ELSE p_placed_qty END,
      placement_status = v_next_placement,
      origin_order_number = CASE
        WHEN p_origin_order_number IS NOT NULL THEN v_origin
        ELSE l.origin_order_number
      END,
      payment_ref = CASE
        WHEN p_payment_ref IS NOT NULL THEN v_payment
        ELSE l.payment_ref
      END,
      is_added_to_cart = NOT v_not_in_cart,
      added_to_cart_at = CASE
        WHEN v_not_in_cart THEN NULL
        WHEN NOT l.is_added_to_cart THEN now()
        ELSE l.added_to_cart_at
      END,
      status = public.pp_derive_order_line_status_from_placement(v_next_placement),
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

ALTER FUNCTION "public"."update_pp_order_line_supplier"(
  "p_tenant_id" bigint, "p_people_group_member_id" bigint, "p_line_id" bigint,
  "p_placed_qty" numeric, "p_placement_status" "text",
  "p_origin_order_number" "text", "p_payment_ref" "text"
) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."bulk_place_pp_order_lines_supplier"(
    "p_tenant_id" bigint,
    "p_people_group_member_id" bigint,
    "p_line_ids" bigint[],
    "p_origin_order_number" "text",
    "p_payment_ref" "text",
    "p_placed_qty" numeric DEFAULT NULL::numeric
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_group_id bigint;
  v_line public.pp_order_lines%ROWTYPE;
  v_url_host text;
  v_origin text := nullif(trim(coalesce(p_origin_order_number, '')), '');
  v_payment text := nullif(trim(coalesce(p_payment_ref, '')), '');
  v_seen int := 0;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  IF p_line_ids IS NULL OR cardinality(p_line_ids) = 0 THEN
    RAISE EXCEPTION 'At least one line id required' USING ERRCODE = '22023';
  END IF;

  IF v_origin IS NULL OR v_payment IS NULL THEN
    RAISE EXCEPTION 'Order number and payment reference are required' USING ERRCODE = '22023';
  END IF;

  IF p_placed_qty IS NOT NULL AND p_placed_qty < 0 THEN
    RAISE EXCEPTION 'Placed quantity cannot be negative' USING ERRCODE = '22023';
  END IF;

  SELECT r.people_group_id INTO v_group_id
  FROM public._pp_resolve_proxy_supplier_member(p_tenant_id, p_people_group_member_id) r
  LIMIT 1;

  IF v_group_id IS NULL THEN
    RAISE EXCEPTION 'Proxy supplier membership required' USING ERRCODE = '42501';
  END IF;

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

    IF v_line.pp_supplier_group_id IS DISTINCT FROM v_group_id THEN
      RAISE EXCEPTION 'Not allowed for line %', v_line.id USING ERRCODE = '42501';
    END IF;

    IF v_line.placement_status NOT IN ('added_to_cart', 'order_placed') THEN
      RAISE EXCEPTION 'Line % must be in cart before place', v_line.id USING ERRCODE = '22023';
    END IF;

    IF v_url_host IS NULL THEN
      v_url_host := public._pp_order_line_url_host(v_line.url);
    ELSIF v_url_host IS DISTINCT FROM public._pp_order_line_url_host(v_line.url) THEN
      RAISE EXCEPTION 'All lines must share the same store URL host' USING ERRCODE = '22023';
    END IF;
  END LOOP;

  IF v_seen <> cardinality(p_line_ids) THEN
    RAISE EXCEPTION 'One or more line ids not found' USING ERRCODE = 'P0002';
  END IF;

  UPDATE public.pp_order_lines l
  SET placement_status = 'order_placed',
      origin_order_number = v_origin,
      payment_ref = v_payment,
      placed_qty = CASE
        WHEN p_placed_qty IS NOT NULL THEN p_placed_qty
        ELSE COALESCE(l.placed_qty, l.needed_qty)
      END,
      is_added_to_cart = true,
      added_to_cart_at = COALESCE(l.added_to_cart_at, now()),
      status = public.pp_derive_order_line_status_from_placement('order_placed'),
      updated_at = now()
  WHERE l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
    AND l.id = ANY(p_line_ids);

  RETURN jsonb_build_object(
    'updated_count', v_seen,
    'line_ids', to_jsonb(p_line_ids),
    'store_host', v_url_host
  );
END;
$$;

ALTER FUNCTION "public"."bulk_place_pp_order_lines_supplier"(
  bigint, bigint, bigint[], text, text, numeric
) OWNER TO "postgres";

GRANT ALL ON FUNCTION public.update_pp_order_line_supplier(bigint, bigint, bigint, numeric, text, text, text) TO anon, authenticated, service_role;
GRANT ALL ON FUNCTION public.bulk_place_pp_order_lines_supplier(bigint, bigint, bigint[], text, text, numeric) TO anon, authenticated, service_role;
