-- Drop line-level UK qty from staff/supplier/bulk/add RPCs; remove AR draft line received_qty write; DROP columns.

DROP FUNCTION IF EXISTS "public"."update_pp_order_line_staff"(
  bigint, bigint, text, numeric, text, text, text, text,
  numeric, bigint, boolean, text, numeric, numeric, text, numeric, numeric, text[], text,
  numeric, numeric, numeric, numeric, numeric, numeric, text, text[], text[]
);

CREATE OR REPLACE FUNCTION "public"."update_pp_order_line_staff"(
    "p_tenant_id" bigint,
    "p_line_id" bigint,
    "p_url" "text" DEFAULT NULL::"text",
    "p_needed_qty" numeric DEFAULT NULL::numeric,
    "p_tracking_url" "text" DEFAULT NULL::"text",
    "p_description" "text" DEFAULT NULL::"text",
    "p_product_name" "text" DEFAULT NULL::"text",
    "p_image_url" "text" DEFAULT NULL::"text",
    "p_unit_price" numeric DEFAULT NULL::numeric,
    "p_pp_supplier_group_id" bigint DEFAULT NULL::bigint,
    "p_is_added_to_cart" boolean DEFAULT NULL::boolean,
    "p_placement_status" "text" DEFAULT NULL::"text",
    "p_placed_qty" numeric DEFAULT NULL::numeric,
    "p_currency_code" "text" DEFAULT NULL::"text",
    "p_tracking_urls" "text"[] DEFAULT NULL::"text"[],
    "p_origin_order_number" "text" DEFAULT NULL::"text",
    "p_cart_qty" numeric DEFAULT NULL::numeric,
    "p_in_flight_qty" numeric DEFAULT NULL::numeric,
    "p_local_warehouse_qty" numeric DEFAULT NULL::numeric,
    "p_delivered_qty" numeric DEFAULT NULL::numeric,
    "p_local_lost_qty" numeric DEFAULT NULL::numeric,
    "p_local_damaged_qty" numeric DEFAULT NULL::numeric,
    "p_tracking_id" "text" DEFAULT NULL::"text",
    "p_tracking_ids" "text"[] DEFAULT NULL::"text"[],
    "p_patch_fields" "text"[] DEFAULT NULL::"text"[]
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_is_partial boolean := (p_patch_fields IS NOT NULL);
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
  v_qty numeric;
  v_row public.pp_order_lines%ROWTYPE;
  v_shipment_id bigint;
  v_shipment_status text;
  v_placement text := lower(trim(coalesce(p_placement_status, '')));
  v_final_placement text;
  v_not_in_cart boolean;
  v_currency text;
  v_uk_refund numeric;
  v_uk_lost numeric;
  v_uk_good numeric;
  v_cart_qty numeric;
  v_placed_qty numeric;
  v_in_flight_qty numeric;
  v_local_wh_qty numeric;
  v_delivered_qty numeric;
  v_local_lost_qty numeric;
  v_local_damaged_qty numeric;
  v_has_batches boolean := false;
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  IF (NOT v_is_partial OR 'url' = ANY(p_patch_fields)) AND length(v_url) = 0 THEN
    RAISE EXCEPTION 'URL is required' USING ERRCODE = '22023';
  END IF;

  IF (NOT v_is_partial OR 'needed_qty' = ANY(p_patch_fields)) AND (p_needed_qty IS NULL OR p_needed_qty <= 0) THEN
    RAISE EXCEPTION 'Quantity must be positive' USING ERRCODE = '22023';
  END IF;

  IF COALESCE(p_cart_qty, 0) < 0
     OR COALESCE(p_in_flight_qty, 0) < 0
     OR COALESCE(p_local_warehouse_qty, 0) < 0
     OR COALESCE(p_delivered_qty, 0) < 0
     OR COALESCE(p_local_lost_qty, 0) < 0
     OR COALESCE(p_local_damaged_qty, 0) < 0 THEN
    RAISE EXCEPTION 'Quantities cannot be negative' USING ERRCODE = '22023';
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

  SELECT * INTO v_row
  FROM public.pp_order_lines l
  WHERE l.id = p_line_id
    AND l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Order line not found' USING ERRCODE = 'P0002';
  END IF;

  SELECT EXISTS (
    SELECT 1
    FROM public.pp_purchase_batches b
    WHERE b.tenant_id = p_tenant_id
      AND b.order_line_id = p_line_id
      AND b.deleted_at IS NULL
  ) INTO v_has_batches;

  v_qty := CASE
    WHEN NOT v_is_partial OR 'needed_qty' = ANY(p_patch_fields) THEN p_needed_qty
    ELSE v_row.needed_qty
  END;
  v_placed_qty := CASE
    WHEN v_has_batches THEN v_row.placed_qty
    WHEN NOT v_is_partial OR 'placed_qty' = ANY(p_patch_fields) THEN p_placed_qty
    ELSE v_row.placed_qty
  END;
  v_uk_refund := public._pp_order_line_batch_refund_sum(p_tenant_id, p_line_id);
  v_uk_lost := public._pp_order_line_batch_lost_sum(p_tenant_id, p_line_id);
  v_uk_good := public._pp_order_line_uk_good_sum(p_tenant_id, p_line_id);
  v_cart_qty := COALESCE(p_cart_qty, v_row.cart_qty);
  v_in_flight_qty := COALESCE(p_in_flight_qty, v_row.in_flight_qty);
  v_local_wh_qty := COALESCE(p_local_warehouse_qty, v_row.local_warehouse_qty);
  v_delivered_qty := COALESCE(p_delivered_qty, v_row.delivered_qty);
  v_local_lost_qty := COALESCE(p_local_lost_qty, v_row.local_lost_qty);
  v_local_damaged_qty := COALESCE(p_local_damaged_qty, v_row.local_damaged_qty);

  IF v_placement IN ('cancelled', 'draft') THEN
    v_final_placement := v_placement;
  ELSE
    v_final_placement := public._pp_derive_placement_from_quantities(
      CASE WHEN v_placement = '' THEN v_row.placement_status ELSE v_placement END,
      v_row.status,
      v_qty,
      v_cart_qty,
      v_placed_qty,
      v_uk_good,
      v_uk_refund,
      v_uk_lost,
      v_in_flight_qty,
      v_local_wh_qty,
      v_delivered_qty,
      v_local_lost_qty,
      v_local_damaged_qty
    );
  END IF;

  v_not_in_cart := v_final_placement IN ('none', 'draft', 'requested', 'processing', 'cancelled') AND v_cart_qty <= 0;

  UPDATE public.pp_order_lines l
  SET url = CASE WHEN NOT v_is_partial OR 'url' = ANY(p_patch_fields) THEN v_url ELSE l.url END,
      tracking_urls = CASE
        WHEN v_has_batches THEN l.tracking_urls
        WHEN v_has_tracking THEN v_tracking_urls
        ELSE l.tracking_urls
      END,
      tracking_url = CASE
        WHEN v_has_batches THEN l.tracking_url
        WHEN v_has_tracking THEN v_tracking_urls[1]
        ELSE l.tracking_url
      END,
      tracking_ids = CASE
        WHEN v_has_batches THEN l.tracking_ids
        WHEN v_has_tracking_ids THEN v_tracking_ids
        ELSE l.tracking_ids
      END,
      tracking_id = CASE
        WHEN v_has_batches THEN l.tracking_id
        WHEN v_has_tracking_ids THEN v_tracking_ids[1]
        ELSE l.tracking_id
      END,
      origin_order_number = CASE
        WHEN v_has_batches THEN l.origin_order_number
        WHEN p_origin_order_number IS NULL THEN l.origin_order_number
        ELSE nullif(trim(p_origin_order_number), '')
      END,
      needed_qty = v_qty,
      description = CASE WHEN NOT v_is_partial OR 'description' = ANY(p_patch_fields) THEN v_desc ELSE l.description END,
      product_name = CASE WHEN NOT v_is_partial OR 'product_name' = ANY(p_patch_fields) THEN v_product_name ELSE l.product_name END,
      image_url = CASE WHEN NOT v_is_partial OR 'image_url' = ANY(p_patch_fields) THEN v_image_url ELSE l.image_url END,
      unit_price = CASE WHEN NOT v_is_partial OR 'unit_price' = ANY(p_patch_fields) THEN p_unit_price ELSE l.unit_price END,
      pp_supplier_group_id = CASE
        WHEN NOT v_is_partial OR 'pp_supplier_group_id' = ANY(p_patch_fields) THEN p_pp_supplier_group_id
        ELSE l.pp_supplier_group_id
      END,
      placement_status = v_final_placement,
      is_added_to_cart = CASE
        WHEN v_cart_qty > 0 THEN true
        WHEN v_placement <> '' THEN NOT v_not_in_cart
        ELSE coalesce(p_is_added_to_cart, l.is_added_to_cart)
      END,
      added_to_cart_at = CASE
        WHEN v_not_in_cart THEN NULL
        WHEN NOT l.is_added_to_cart THEN now()
        ELSE l.added_to_cart_at
      END,
      placed_qty = v_placed_qty,
      cart_qty = v_cart_qty,
      in_flight_qty = v_in_flight_qty,
      local_warehouse_qty = v_local_wh_qty,
      delivered_qty = v_delivered_qty,
      local_lost_qty = v_local_lost_qty,
      local_damaged_qty = v_local_damaged_qty,
      currency_code = CASE
        WHEN NOT v_is_partial OR 'currency_code' = ANY(p_patch_fields) THEN
          CASE WHEN p_currency_code IS NULL THEN l.currency_code ELSE v_currency END
        ELSE l.currency_code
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

  IF NOT v_has_batches THEN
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
  ELSE
    PERFORM public._pp_sync_order_line_from_batches(p_tenant_id, p_line_id);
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
  numeric, bigint, boolean, text, numeric, text, text[], text,
  numeric, numeric, numeric, numeric, numeric, numeric, text, text[], text[]
) OWNER TO "postgres";
GRANT ALL ON FUNCTION "public"."update_pp_order_line_staff"(
  bigint, bigint, text, numeric, text, text, text, text,
  numeric, bigint, boolean, text, numeric, text, text[], text,
  numeric, numeric, numeric, numeric, numeric, numeric, text, text[], text[]
) TO "anon", "authenticated", "service_role";

-- Revert supplier UK qty params (parcels only)
DROP FUNCTION IF EXISTS public.update_pp_order_line_supplier(
  bigint, bigint, bigint, numeric, text, text, text, numeric, numeric, numeric
);

CREATE OR REPLACE FUNCTION public.update_pp_order_line_supplier(
  p_tenant_id bigint,
  p_people_group_member_id bigint,
  p_line_id bigint,
  p_placed_qty numeric DEFAULT NULL,
  p_placement_status text DEFAULT NULL,
  p_origin_order_number text DEFAULT NULL,
  p_payment_ref text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $$
DECLARE
  v_group_id bigint;
  v_row public.pp_order_lines%ROWTYPE;
  v_placement text := lower(trim(coalesce(p_placement_status, '')));
  v_next_placement text;
  v_not_in_cart boolean;
  v_shipment_id bigint;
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
  WHERE l.id = p_line_id AND l.tenant_id = p_tenant_id AND l.deleted_at IS NULL;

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

  IF p_placed_qty IS NOT NULL AND v_next_placement NOT IN ('added_to_cart', 'order_placed') THEN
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
      origin_order_number = CASE WHEN p_origin_order_number IS NOT NULL THEN v_origin ELSE l.origin_order_number END,
      payment_ref = CASE WHEN p_payment_ref IS NOT NULL THEN v_payment ELSE l.payment_ref END,
      is_added_to_cart = NOT v_not_in_cart,
      added_to_cart_at = CASE
        WHEN v_not_in_cart THEN NULL
        WHEN NOT l.is_added_to_cart THEN now()
        ELSE l.added_to_cart_at
      END,
      status = public.pp_derive_order_line_status_from_placement(v_next_placement),
      updated_at = now()
  WHERE l.id = p_line_id AND l.tenant_id = p_tenant_id AND l.deleted_at IS NULL
  RETURNING * INTO v_row;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Order line not found' USING ERRCODE = 'P0002';
  END IF;

  IF v_next_placement = 'order_placed' AND v_row.pp_supplier_group_id IS NOT NULL
     AND v_row.origin_order_number IS NOT NULL AND COALESCE(v_row.placed_qty, 0) > 0 THEN
    PERFORM public._pp_upsert_purchase_batch(
      p_tenant_id, v_row.id, v_row.pp_supplier_group_id, v_row.origin_order_number,
      v_row.payment_ref, v_row.currency_code, v_row.placed_qty, v_row.web_purchase_price
    );
  END IF;

  PERFORM public.pp_recompute_order_line_placement(p_tenant_id, p_line_id);
  SELECT * INTO v_row FROM public.pp_order_lines l WHERE l.id = p_line_id;

  SELECT m.shipment_id, m.shipment_status
  INTO v_shipment_id, v_shipment_status
  FROM public._pp_order_line_primary_shipment_meta(p_tenant_id, p_line_id) m;

  RETURN public._pp_order_line_to_json(v_row, v_shipment_id, v_shipment_status);
END;
$$;

GRANT ALL ON FUNCTION public.update_pp_order_line_supplier(
  bigint, bigint, bigint, numeric, text, text, text
) TO anon, authenticated, service_role;

-- bulk_update: no received / uk patch keys
CREATE OR REPLACE FUNCTION public.bulk_update_pp_order_lines_staff(
  p_tenant_id bigint,
  p_line_ids bigint[],
  p_patch jsonb
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $$
DECLARE
  v_line_id bigint;
  v_line public.pp_order_lines%ROWTYPE;
  v_placement text;
  v_supplier bigint;
  v_placed numeric;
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
    IF jsonb_typeof(p_patch->'pp_supplier_group_id') <> 'null' THEN
      v_supplier_id_text := nullif(trim(p_patch->>'pp_supplier_group_id'), '');
      v_supplier := v_supplier_id_text::bigint;
      PERFORM 1 FROM public.pp_people_group g
      WHERE g.id = v_supplier AND g.tenant_id = p_tenant_id AND g.type = 'supplier' AND g.deleted_at IS NULL;
      IF NOT FOUND THEN
        RAISE EXCEPTION 'Invalid supplier group' USING ERRCODE = '22023';
      END IF;
    END IF;
  END IF;

  FOREACH v_line_id IN ARRAY p_line_ids LOOP
    SELECT * INTO v_line FROM public.pp_order_lines l
    WHERE l.id = v_line_id AND l.tenant_id = p_tenant_id AND l.deleted_at IS NULL;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Order line % not found', v_line_id USING ERRCODE = 'P0002';
    END IF;
    v_placement := CASE WHEN p_patch ? 'placement_status' THEN lower(trim(p_patch->>'placement_status')) ELSE '' END;
    v_supplier := CASE
      WHEN NOT (p_patch ? 'pp_supplier_group_id') THEN v_line.pp_supplier_group_id
      WHEN jsonb_typeof(p_patch->'pp_supplier_group_id') = 'null' THEN NULL::bigint
      ELSE nullif(trim(p_patch->>'pp_supplier_group_id'), '')::bigint
    END;
    v_placed := v_line.placed_qty;
    IF coalesce((p_patch->>'set_placed_qty_from_needed')::boolean, false) THEN
      v_placed := v_line.needed_qty;
    END IF;
    v_cart := CASE WHEN p_patch ? 'placement_status' THEN NULL::boolean ELSE v_line.is_added_to_cart END;
    v_currency := CASE WHEN p_patch ? 'currency_code' THEN upper(btrim(p_patch->>'currency_code')) ELSE NULL::text END;

    PERFORM public.update_pp_order_line_staff(
      p_tenant_id, v_line_id, v_line.url, v_line.needed_qty, v_line.tracking_url,
      v_line.description, v_line.product_name, v_line.image_url, v_line.unit_price,
      v_supplier, v_cart, v_placement, v_placed, v_currency
    );
    v_updated := v_updated + 1;
  END LOOP;
  RETURN jsonb_build_object('updated_count', v_updated);
END;
$$;

-- add_pp_order_line_staff: drop p_received_qty
DROP FUNCTION IF EXISTS public.add_pp_order_line_staff(
  bigint, bigint, text, numeric, text, text, text, text, numeric, bigint, boolean, text, numeric, numeric, text[], text
);

CREATE OR REPLACE FUNCTION public.add_pp_order_line_staff(
  p_tenant_id bigint,
  p_request_id bigint,
  p_url text,
  p_needed_qty numeric,
  p_tracking_url text DEFAULT NULL,
  p_description text DEFAULT NULL,
  p_product_name text DEFAULT NULL,
  p_image_url text DEFAULT NULL,
  p_unit_price numeric DEFAULT NULL,
  p_pp_supplier_group_id bigint DEFAULT NULL,
  p_is_added_to_cart boolean DEFAULT NULL,
  p_placement_status text DEFAULT NULL,
  p_placed_qty numeric DEFAULT NULL,
  p_tracking_urls text[] DEFAULT NULL,
  p_origin_order_number text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $$
DECLARE
  v_req public.pp_purchase_requests%ROWTYPE;
  v_url text := trim(coalesce(p_url, ''));
  v_tracking_urls text[] := public._pp_normalize_tracking_urls(p_tracking_urls, p_tracking_url);
  v_desc text := nullif(trim(coalesce(p_description, '')), '');
  v_product_name text := nullif(trim(coalesce(p_product_name, '')), '');
  v_image_url text := nullif(trim(coalesce(p_image_url, '')), '');
  v_qty numeric := p_needed_qty;
  v_origin text := nullif(trim(coalesce(p_origin_order_number, '')), '');
  v_placement text := lower(trim(coalesce(p_placement_status, '')));
  v_final_placement text;
  v_not_in_cart boolean;
  v_in_cart boolean;
  v_line_status text;
  v_row public.pp_order_lines%ROWTYPE;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;
  IF length(v_url) = 0 THEN
    RAISE EXCEPTION 'URL is required' USING ERRCODE = '22023';
  END IF;
  IF v_qty IS NULL OR v_qty <= 0 THEN
    RAISE EXCEPTION 'Quantity must be positive' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO v_req FROM public.pp_purchase_requests r
  WHERE r.id = p_request_id AND r.tenant_id = p_tenant_id AND r.deleted_at IS NULL;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Purchase request not found' USING ERRCODE = 'P0002';
  END IF;
  IF v_placement <> '' AND v_placement NOT IN (
    'none', 'draft', 'requested', 'processing', 'cancelled',
    'added_to_cart', 'order_placed', 'cargo_warehouse',
    'in_flight', 'local_warehouse', 'delivered', 'lost'
  ) THEN
    RAISE EXCEPTION 'Invalid placement status: %', p_placement_status USING ERRCODE = '22023';
  END IF;
  IF v_placement IN ('cancelled', 'draft') THEN
    v_final_placement := v_placement;
  ELSE
    v_final_placement := public._pp_derive_placement_from_quantities(
      CASE WHEN v_placement = '' THEN 'none' ELSE v_placement END,
      'active', v_qty, 0, coalesce(p_placed_qty, 0), 0, 0, 0, 0, 0, 0, 0, 0
    );
  END IF;
  v_not_in_cart := v_final_placement IN ('none', 'draft', 'requested', 'processing', 'cancelled');
  v_in_cart := CASE WHEN p_is_added_to_cart IS NOT NULL THEN p_is_added_to_cart ELSE NOT v_not_in_cart END;
  v_line_status := public.pp_derive_order_line_status_from_placement(v_final_placement);
  INSERT INTO public.pp_order_lines (
    tenant_id, purchase_request_id, pp_customer_group_id, url, tracking_url, tracking_urls,
    origin_order_number, needed_qty, description, product_name, image_url, unit_price,
    pp_supplier_group_id, placement_status, is_added_to_cart, added_to_cart_at, placed_qty, status
  ) VALUES (
    p_tenant_id, p_request_id, v_req.people_group_id, v_url, v_tracking_urls[1], v_tracking_urls,
    v_origin, v_qty, v_desc, v_product_name, v_image_url, p_unit_price,
    p_pp_supplier_group_id, v_final_placement, v_in_cart,
    CASE WHEN v_in_cart THEN now() ELSE NULL END, p_placed_qty, v_line_status
  ) RETURNING * INTO v_row;
  RETURN public._pp_order_line_to_json(v_row, NULL::bigint, NULL::text);
END;
$$;

GRANT ALL ON FUNCTION public.add_pp_order_line_staff(
  bigint, bigint, text, numeric, text, text, text, text, numeric, bigint, boolean, text, numeric, text[], text
) TO anon, authenticated, service_role;

-- update_pp_ar_bill_draft: bill qty only (no line received_qty write)
CREATE OR REPLACE FUNCTION public.update_pp_ar_bill_draft(
  p_tenant_id bigint,
  p_bill_id bigint,
  p_line_ids bigint[],
  p_profit_pct numeric,
  p_books_exchange_rate numeric,
  p_note text DEFAULT NULL,
  p_invoice_date date DEFAULT NULL,
  p_quantities jsonb DEFAULT NULL,
  p_shipping_fee numeric DEFAULT 0,
  p_tax_fee numeric DEFAULT 0,
  p_other_fee numeric DEFAULT 0,
  p_apply_profit_on_fees boolean DEFAULT false,
  p_ap_fee_allocations jsonb DEFAULT NULL,
  p_request_nonce uuid DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public, money_kernel, pg_temp
AS $$
DECLARE
  v_bill money_kernel.bills;
  v_line public.pp_order_lines%ROWTYPE;
  v_customer_id bigint;
  v_txn_ccy text;
  v_profit numeric;
  v_rate numeric;
  v_shipping_fee numeric;
  v_tax_fee numeric;
  v_other_fee numeric;
  v_lines_json jsonb := '[]'::jsonb;
  v_qty numeric;
  v_source_price numeric;
  v_billed_src numeric;
  v_unit_bdt numeric;
  v_line_total numeric;
  v_desc text;
  v_note text;
  v_payload jsonb;
  v_result jsonb;
  v_seen int := 0;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;
  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');
  IF p_line_ids IS NULL OR cardinality(p_line_ids) = 0 THEN
    RAISE EXCEPTION 'invalid_arguments: at least one line id required';
  END IF;
  v_shipping_fee := COALESCE(p_shipping_fee, 0);
  v_tax_fee := COALESCE(p_tax_fee, 0);
  v_other_fee := COALESCE(p_other_fee, 0);
  v_profit := coalesce(p_profit_pct, 0);
  v_rate := coalesce(p_books_exchange_rate, 1);
  SELECT * INTO v_bill FROM money_kernel.bills b
  WHERE b.id = p_bill_id AND b.tenant_id = p_tenant_id AND b.kind = 'proxy_purchase_ar' FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: proxy purchase bill %', p_bill_id USING ERRCODE = 'P0002';
  END IF;
  IF v_bill.status <> 'draft' THEN
    RAISE EXCEPTION 'invalid_state: only draft bills can be updated (got %)', v_bill.status;
  END IF;
  FOR v_line IN
    SELECT l.* FROM public.pp_order_lines l
    WHERE l.tenant_id = p_tenant_id AND l.deleted_at IS NULL AND l.id = ANY(p_line_ids)
    ORDER BY l.id FOR UPDATE
  LOOP
    v_seen := v_seen + 1;
    IF public._pp_order_line_ar_billable_qty(p_tenant_id, v_line.id) <= 0 THEN
      RAISE EXCEPTION 'invalid_state: line % has no local received quantity to bill', v_line.id;
    END IF;
    IF v_customer_id IS NULL THEN v_customer_id := v_line.pp_customer_group_id;
    ELSIF v_customer_id IS DISTINCT FROM v_line.pp_customer_group_id THEN
      RAISE EXCEPTION 'invalid_arguments: all lines must share the same customer group';
    END IF;
    IF v_txn_ccy IS NULL THEN v_txn_ccy := upper(btrim(v_line.currency_code));
    ELSIF v_txn_ccy IS DISTINCT FROM upper(btrim(v_line.currency_code)) THEN
      RAISE EXCEPTION 'invalid_arguments: all lines must share the same currency';
    END IF;
    v_qty := COALESCE(
      NULLIF((p_quantities->>v_line.id::text)::numeric, NULL),
      public._pp_order_line_ar_billable_qty(p_tenant_id, v_line.id)
    );
    v_source_price := coalesce(v_line.unit_price, 0);
    v_billed_src := round(v_source_price * (1 + v_profit / 100), 4);
    v_unit_bdt := round(v_billed_src * v_rate, 4);
    v_line_total := round(v_unit_bdt * v_qty, 0);
    v_desc := coalesce(nullif(btrim(v_line.product_name), ''), nullif(btrim(v_line.description), ''), nullif(btrim(v_line.url), ''), 'Proxy purchase line');
    v_lines_json := v_lines_json || jsonb_build_array(jsonb_build_object(
      'item_kind', 'charge', 'description', v_desc, 'quantity', v_qty,
      'unit_price', v_unit_bdt, 'line_total', v_line_total,
      'source_entity', 'public.pp_order_lines', 'source_id', v_line.id::text,
      'meta', jsonb_build_object('pp_order_line_id', v_line.id, 'url', v_line.url,
        'source_unit_price', v_source_price, 'source_currency', v_txn_ccy,
        'billed_unit_source', v_billed_src, 'profit_pct', v_profit, 'books_exchange_rate', v_rate)
    ));
  END LOOP;
  IF v_seen <> cardinality(p_line_ids) THEN
    RAISE EXCEPTION 'invalid_arguments: one or more line ids not found';
  END IF;
  v_lines_json := v_lines_json || public._pp_ar_store_extra_lines_json(
    v_shipping_fee, v_tax_fee, v_other_fee, v_txn_ccy, v_profit, p_apply_profit_on_fees, v_rate, p_ap_fee_allocations
  );
  v_note := nullif(btrim(coalesce(p_note, '')), '');
  v_payload := jsonb_build_object(
    'currency_code', 'BDT', 'note', COALESCE(v_note, v_bill.note),
    'invoice_date', COALESCE(p_invoice_date, v_bill.invoice_date),
    'meta', COALESCE(v_bill.meta, '{}'::jsonb) || jsonb_build_object(
      'profit_pct', v_profit, 'books_exchange_rate', v_rate, 'txn_currency_code', v_txn_ccy,
      'pp_customer_group_id', v_customer_id, 'apply_profit_on_fees', COALESCE(p_apply_profit_on_fees, false)
    ),
    'lines', v_lines_json
  );
  v_result := public.rpc_update_draft_bill_v2(p_tenant_id, p_bill_id, v_payload);
  RETURN v_result || jsonb_build_object(
    'line_ids', to_jsonb(p_line_ids), 'pp_customer_group_id', v_customer_id,
    'profit_pct', v_profit, 'books_exchange_rate', v_rate, 'txn_currency_code', v_txn_ccy
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public.update_pp_ar_bill_draft(
  bigint, bigint, bigint[], numeric, numeric, text, date, jsonb, numeric, numeric, numeric, boolean, jsonb, uuid
) TO authenticated, service_role;

ALTER TABLE public.pp_order_lines
  DROP CONSTRAINT IF EXISTS pp_order_lines_received_qty_nonneg,
  DROP CONSTRAINT IF EXISTS pp_order_lines_uk_refund_qty_nonneg,
  DROP CONSTRAINT IF EXISTS pp_order_lines_uk_lost_qty_nonneg,
  DROP CONSTRAINT IF EXISTS pp_order_lines_uk_qty_cap;

ALTER TABLE public.pp_order_lines
  DROP COLUMN IF EXISTS received_qty,
  DROP COLUMN IF EXISTS uk_refund_qty,
  DROP COLUMN IF EXISTS uk_lost_qty;
