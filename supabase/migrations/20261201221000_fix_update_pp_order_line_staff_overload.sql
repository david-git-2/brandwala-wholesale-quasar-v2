-- Consolidate update_pp_order_line_staff overloads into a single canonical 27-arg function
-- combining all quantity funnel parameters (p_cart_qty .. p_local_damaged_qty)
-- with nullable tracking_id / tracking_ids[] and purchase batch / tracking sync.

DROP FUNCTION IF EXISTS "public"."update_pp_order_line_staff"(
  bigint, bigint, text, numeric, text, text, text, text,
  numeric, bigint, boolean, text, numeric, numeric, text, numeric, numeric, text[], text
);

DROP FUNCTION IF EXISTS "public"."update_pp_order_line_staff"(
  bigint, bigint, text, numeric, text, text, text, text,
  numeric, bigint, boolean, text, numeric, numeric, text, numeric, numeric, text[], text, text, text[]
);

DROP FUNCTION IF EXISTS "public"."update_pp_order_line_staff"(
  bigint, bigint, text, numeric, text, text, text, text,
  numeric, bigint, boolean, text, numeric, numeric, text, numeric, numeric, text[], text,
  numeric, numeric, numeric, numeric, numeric, numeric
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
    "p_cart_qty" numeric DEFAULT NULL::numeric,
    "p_in_flight_qty" numeric DEFAULT NULL::numeric,
    "p_local_warehouse_qty" numeric DEFAULT NULL::numeric,
    "p_delivered_qty" numeric DEFAULT NULL::numeric,
    "p_local_lost_qty" numeric DEFAULT NULL::numeric,
    "p_local_damaged_qty" numeric DEFAULT NULL::numeric,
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
  v_cart_qty numeric;
  v_in_flight_qty numeric;
  v_local_wh_qty numeric;
  v_delivered_qty numeric;
  v_local_lost_qty numeric;
  v_local_damaged_qty numeric;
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

  IF COALESCE(p_received_qty, 0) < 0
     OR COALESCE(p_uk_refund_qty, 0) < 0
     OR COALESCE(p_uk_lost_qty, 0) < 0
     OR COALESCE(p_cart_qty, 0) < 0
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

  v_uk_refund := COALESCE(p_uk_refund_qty, v_row.uk_refund_qty);
  v_uk_lost := COALESCE(p_uk_lost_qty, v_row.uk_lost_qty);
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
      p_placed_qty,
      COALESCE(p_received_qty, v_row.received_qty),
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
        WHEN v_cart_qty > 0 THEN true
        WHEN v_placement <> '' THEN NOT v_not_in_cart
        ELSE coalesce(p_is_added_to_cart, l.is_added_to_cart)
      END,
      added_to_cart_at = CASE
        WHEN v_not_in_cart THEN NULL
        WHEN NOT l.is_added_to_cart THEN now()
        ELSE l.added_to_cart_at
      END,
      placed_qty = p_placed_qty,
      received_qty = CASE
        WHEN p_received_qty IS NULL THEN l.received_qty
        ELSE p_received_qty
      END,
      uk_refund_qty = v_uk_refund,
      uk_lost_qty = v_uk_lost,
      cart_qty = v_cart_qty,
      in_flight_qty = v_in_flight_qty,
      local_warehouse_qty = v_local_wh_qty,
      delivered_qty = v_delivered_qty,
      local_lost_qty = v_local_lost_qty,
      local_damaged_qty = v_local_damaged_qty,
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
  numeric, bigint, boolean, text, numeric, numeric, text, numeric, numeric, text[], text,
  numeric, numeric, numeric, numeric, numeric, numeric, text, text[]
) OWNER TO "postgres";

GRANT ALL ON FUNCTION "public"."update_pp_order_line_staff"(
  bigint, bigint, text, numeric, text, text, text, text,
  numeric, bigint, boolean, text, numeric, numeric, text, numeric, numeric, text[], text,
  numeric, numeric, numeric, numeric, numeric, numeric, text, text[]
) TO "anon", "authenticated", "service_role";

NOTIFY pgrst, 'reload schema';
