-- Quantity-driven fulfillment/transit funnel on pp_order_lines + Order-ID-based Store AP bills.

ALTER TABLE "public"."pp_order_lines"
  ADD COLUMN IF NOT EXISTS "cart_qty" numeric DEFAULT 0 NOT NULL,
  ADD COLUMN IF NOT EXISTS "in_flight_qty" numeric DEFAULT 0 NOT NULL,
  ADD COLUMN IF NOT EXISTS "local_warehouse_qty" numeric DEFAULT 0 NOT NULL,
  ADD COLUMN IF NOT EXISTS "delivered_qty" numeric DEFAULT 0 NOT NULL,
  ADD COLUMN IF NOT EXISTS "local_lost_qty" numeric DEFAULT 0 NOT NULL,
  ADD COLUMN IF NOT EXISTS "local_damaged_qty" numeric DEFAULT 0 NOT NULL;

ALTER TABLE "public"."pp_order_lines"
  DROP CONSTRAINT IF EXISTS "pp_order_lines_cart_qty_nonneg",
  ADD CONSTRAINT "pp_order_lines_cart_qty_nonneg" CHECK (("cart_qty" >= (0)::numeric));

ALTER TABLE "public"."pp_order_lines"
  DROP CONSTRAINT IF EXISTS "pp_order_lines_in_flight_qty_nonneg",
  ADD CONSTRAINT "pp_order_lines_in_flight_qty_nonneg" CHECK (("in_flight_qty" >= (0)::numeric));

ALTER TABLE "public"."pp_order_lines"
  DROP CONSTRAINT IF EXISTS "pp_order_lines_local_warehouse_qty_nonneg",
  ADD CONSTRAINT "pp_order_lines_local_warehouse_qty_nonneg" CHECK (("local_warehouse_qty" >= (0)::numeric));

ALTER TABLE "public"."pp_order_lines"
  DROP CONSTRAINT IF EXISTS "pp_order_lines_delivered_qty_nonneg",
  ADD CONSTRAINT "pp_order_lines_delivered_qty_nonneg" CHECK (("delivered_qty" >= (0)::numeric));

ALTER TABLE "public"."pp_order_lines"
  DROP CONSTRAINT IF EXISTS "pp_order_lines_local_lost_qty_nonneg",
  ADD CONSTRAINT "pp_order_lines_local_lost_qty_nonneg" CHECK (("local_lost_qty" >= (0)::numeric));

ALTER TABLE "public"."pp_order_lines"
  DROP CONSTRAINT IF EXISTS "pp_order_lines_local_damaged_qty_nonneg",
  ADD CONSTRAINT "pp_order_lines_local_damaged_qty_nonneg" CHECK (("local_damaged_qty" >= (0)::numeric));

-- Backfill cart_qty from is_added_to_cart
UPDATE "public"."pp_order_lines" l
SET "cart_qty" = l."needed_qty"
WHERE l."deleted_at" IS NULL
  AND l."is_added_to_cart" IS TRUE
  AND l."cart_qty" = 0;

-- Backfill transit/local/delivered quantities from existing shipment allocations
WITH ship_agg AS (
  SELECT
    sl.order_line_id,
    COALESCE(SUM(CASE WHEN s.status = 'in_flight' THEN sl.qty ELSE 0 END), 0) AS in_flight_qty,
    COALESCE(SUM(CASE WHEN s.status = 'local_warehouse' THEN GREATEST(sl.cargo_received_qty - sl.local_damaged_qty, 0) ELSE 0 END), 0) AS local_warehouse_qty,
    COALESCE(SUM(CASE WHEN s.status = 'delivered' THEN CASE WHEN sl.local_received_qty > 0 THEN sl.local_received_qty ELSE GREATEST(sl.qty - sl.local_damaged_qty, 0) END ELSE 0 END), 0) AS delivered_qty,
    COALESCE(SUM(sl.local_damaged_qty), 0) AS local_damaged_qty
  FROM public.pp_shipment_line sl
  INNER JOIN public.pp_shipment s
    ON s.id = sl.shipment_id
    AND s.deleted_at IS NULL
    AND s.status <> 'cancelled'
  WHERE sl.deleted_at IS NULL
  GROUP BY sl.order_line_id
)
UPDATE public.pp_order_lines l
SET
  in_flight_qty = CASE WHEN l.in_flight_qty = 0 THEN sa.in_flight_qty ELSE l.in_flight_qty END,
  local_warehouse_qty = CASE WHEN l.local_warehouse_qty = 0 THEN sa.local_warehouse_qty ELSE l.local_warehouse_qty END,
  delivered_qty = CASE WHEN l.delivered_qty = 0 THEN sa.delivered_qty ELSE l.delivered_qty END,
  local_damaged_qty = CASE WHEN l.local_damaged_qty = 0 THEN sa.local_damaged_qty ELSE l.local_damaged_qty END
FROM ship_agg sa
WHERE l.id = sa.order_line_id
  AND l.deleted_at IS NULL;

CREATE OR REPLACE FUNCTION "public"."_pp_derive_placement_from_quantities"(
    "p_current_placement" "text",
    "p_current_status" "text",
    "p_needed_qty" numeric,
    "p_cart_qty" numeric,
    "p_placed_qty" numeric,
    "p_received_qty" numeric,
    "p_uk_refund_qty" numeric,
    "p_uk_lost_qty" numeric,
    "p_in_flight_qty" numeric,
    "p_local_warehouse_qty" numeric,
    "p_delivered_qty" numeric,
    "p_local_lost_qty" numeric,
    "p_local_damaged_qty" numeric
) RETURNS "text"
    LANGUAGE "sql"
    IMMUTABLE
    AS $$
  SELECT CASE
    WHEN p_current_placement = 'cancelled' OR p_current_status = 'cancelled' THEN 'cancelled'
    WHEN p_current_placement = 'draft' OR p_current_status = 'draft' THEN 'draft'
    WHEN COALESCE(p_delivered_qty, 0) > 0
      AND COALESCE(p_delivered_qty, 0)
        + COALESCE(p_uk_refund_qty, 0)
        + COALESCE(p_uk_lost_qty, 0)
        + COALESCE(p_local_lost_qty, 0)
        + COALESCE(p_local_damaged_qty, 0) >= COALESCE(NULLIF(p_placed_qty, 0), p_needed_qty, 0)
      THEN 'delivered'
    WHEN COALESCE(p_local_warehouse_qty, 0) > 0 THEN 'local_warehouse'
    WHEN COALESCE(p_in_flight_qty, 0) > 0 THEN 'in_flight'
    WHEN COALESCE(p_received_qty, 0) > 0 THEN 'cargo_warehouse'
    WHEN COALESCE(p_placed_qty, 0) > 0 THEN 'order_placed'
    WHEN COALESCE(p_cart_qty, 0) > 0 THEN 'added_to_cart'
    WHEN p_current_placement = 'processing' THEN 'processing'
    ELSE 'requested'
  END;
$$;

ALTER FUNCTION "public"."_pp_derive_placement_from_quantities"(
  text, text, numeric, numeric, numeric, numeric, numeric, numeric, numeric, numeric, numeric, numeric, numeric
) OWNER TO "postgres";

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

  IF v_line.placement_status IN ('cancelled', 'draft')
     OR v_line.status IN ('draft', 'cancelled') THEN
    RETURN;
  END IF;

  v_placement := public._pp_derive_placement_from_quantities(
    v_line.placement_status,
    v_line.status,
    v_line.needed_qty,
    v_line.cart_qty,
    v_line.placed_qty,
    v_line.received_qty,
    v_line.uk_refund_qty,
    v_line.uk_lost_qty,
    v_line.in_flight_qty,
    v_line.local_warehouse_qty,
    v_line.delivered_qty,
    v_line.local_lost_qty,
    v_line.local_damaged_qty
  );

  IF v_placement IS DISTINCT FROM v_line.placement_status THEN
    UPDATE public.pp_order_lines l
    SET placement_status = v_placement,
        status = public.pp_derive_order_line_status_from_placement(v_placement),
        updated_at = now()
    WHERE l.id = p_line_id
      AND l.tenant_id = p_tenant_id;
  END IF;
END;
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
    "p_cart_qty" numeric DEFAULT NULL::numeric,
    "p_in_flight_qty" numeric DEFAULT NULL::numeric,
    "p_local_warehouse_qty" numeric DEFAULT NULL::numeric,
    "p_delivered_qty" numeric DEFAULT NULL::numeric,
    "p_local_lost_qty" numeric DEFAULT NULL::numeric,
    "p_local_damaged_qty" numeric DEFAULT NULL::numeric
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

  SELECT m.shipment_id, m.shipment_status
  INTO v_shipment_id, v_shipment_status
  FROM public._pp_order_line_primary_shipment_meta(p_tenant_id, p_line_id) m;

  RETURN public._pp_order_line_to_json(v_row, v_shipment_id, v_shipment_status);
END;
$$;

ALTER FUNCTION "public"."update_pp_order_line_staff"(
  bigint, bigint, text, numeric, text, text, text, text,
  numeric, bigint, boolean, text, numeric, numeric, text, numeric, numeric, text[], text,
  numeric, numeric, numeric, numeric, numeric, numeric
) OWNER TO "postgres";

GRANT ALL ON FUNCTION "public"."update_pp_order_line_staff"(
  bigint, bigint, text, numeric, text, text, text, text,
  numeric, bigint, boolean, text, numeric, numeric, text, numeric, numeric, text[], text,
  numeric, numeric, numeric, numeric, numeric, numeric
) TO "anon", "authenticated", "service_role";

-- Extend create_pp_ap_bill_from_lines with p_origin_order_number and p_supplier_group_id
DROP FUNCTION IF EXISTS "public"."create_pp_ap_bill_from_lines"(
  bigint, bigint[], text, text, jsonb, jsonb, numeric, numeric, numeric
);

CREATE OR REPLACE FUNCTION "public"."create_pp_ap_bill_from_lines"(
    "p_tenant_id" bigint,
    "p_line_ids" bigint[],
    "p_currency_code" "text",
    "p_note" "text" DEFAULT NULL::"text",
    "p_quantities" jsonb DEFAULT NULL::jsonb,
    "p_web_purchase_prices" jsonb DEFAULT NULL::jsonb,
    "p_shipping_fee" numeric DEFAULT 0,
    "p_tax_fee" numeric DEFAULT 0,
    "p_other_fee" numeric DEFAULT 0,
    "p_origin_order_number" "text" DEFAULT NULL::"text",
    "p_supplier_group_id" bigint DEFAULT NULL::bigint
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
  v_web_price     numeric;
  v_price         numeric;
  v_shipping_fee  numeric;
  v_tax_fee       numeric;
  v_other_fee     numeric;
  v_line_total    numeric;
  v_desc          text;
  v_note          text;
  v_origin        text := nullif(trim(coalesce(p_origin_order_number, '')), '');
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

  v_shipping_fee := COALESCE(p_shipping_fee, 0);
  IF v_shipping_fee < 0 THEN
    RAISE EXCEPTION 'invalid_arguments: shipping fee cannot be negative';
  END IF;

  v_tax_fee := COALESCE(p_tax_fee, 0);
  IF v_tax_fee < 0 THEN
    RAISE EXCEPTION 'invalid_arguments: tax fee cannot be negative';
  END IF;

  v_other_fee := COALESCE(p_other_fee, 0);
  IF v_other_fee < 0 THEN
    RAISE EXCEPTION 'invalid_arguments: other fee cannot be negative';
  END IF;

  v_currency := upper(btrim(COALESCE(p_currency_code, 'BDT')));
  IF NOT EXISTS (SELECT 1 FROM public.global_currencies c WHERE c.code = v_currency) THEN
    RAISE EXCEPTION 'invalid_arguments: currency % not in global_currencies', v_currency;
  END IF;

  IF p_supplier_group_id IS NOT NULL THEN
    PERFORM 1
    FROM public.pp_people_group g
    WHERE g.id = p_supplier_group_id
      AND g.tenant_id = p_tenant_id
      AND g.deleted_at IS NULL
      AND g.type = 'supplier';
    IF NOT FOUND THEN
      RAISE EXCEPTION 'invalid_arguments: invalid supplier group %', p_supplier_group_id;
    END IF;
    v_supplier_id := p_supplier_group_id;
  ELSE
    v_supplier_id := NULL;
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

    IF p_supplier_group_id IS NULL THEN
      IF v_line.pp_supplier_group_id IS NULL THEN
        RAISE EXCEPTION 'invalid_state: line % has no supplier group', v_line.id;
      END IF;
      IF v_supplier_id IS NULL THEN
        v_supplier_id := v_line.pp_supplier_group_id;
      ELSIF v_supplier_id IS DISTINCT FROM v_line.pp_supplier_group_id THEN
        RAISE EXCEPTION 'invalid_arguments: all lines must share the same supplier group';
      END IF;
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

    v_web_price := NULLIF((p_web_purchase_prices->>v_line.id::text)::numeric, NULL);
    IF v_web_price IS NOT NULL AND v_web_price < 0 THEN
      RAISE EXCEPTION 'invalid_arguments: web_purchase_price cannot be negative for line %', v_line.id;
    END IF;

    v_price := COALESCE(v_web_price, v_line.web_purchase_price, v_line.unit_price, 0);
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

  IF v_origin IS NOT NULL AND EXISTS (
    SELECT 1
    FROM money_kernel.bills b
    WHERE b.tenant_id = p_tenant_id
      AND b.kind = 'proxy_purchase_ap'
      AND b.status <> 'voided'
      AND b.meta->>'pp_store_host' = v_url_host
      AND b.meta->>'pp_origin_order_number' = v_origin
  ) THEN
    RAISE EXCEPTION 'invalid_state: AP bill already exists for order % on %', v_origin, v_url_host;
  END IF;

  v_lines_json := v_lines_json || public._pp_ap_store_extra_lines_json(
    v_shipping_fee,
    v_tax_fee,
    v_other_fee,
    v_url_host
  );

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
    CASE WHEN v_origin IS NOT NULL THEN v_url_host || ' · Order #' || v_origin ELSE NULLIF(btrim(v_url_host), '') END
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
    ) || CASE
      WHEN v_origin IS NOT NULL THEN jsonb_build_object('pp_origin_order_number', v_origin)
      ELSE '{}'::jsonb
    END,
    'lines', v_lines_json
  );

  v_result := public.rpc_create_bill(v_payload);
  v_bill_id := NULLIF(v_result->>'bill_id', '')::bigint;

  IF v_bill_id IS NULL THEN
    RAISE EXCEPTION 'create_bill_failed: missing bill_id';
  END IF;

  UPDATE public.pp_order_lines l
  SET bill_id = v_bill_id,
      pp_supplier_group_id = COALESCE(p_supplier_group_id, l.pp_supplier_group_id),
      placed_qty = COALESCE(
        NULLIF((p_quantities->>l.id::text)::numeric, NULL),
        COALESCE(l.placed_qty, l.needed_qty)
      ),
      web_purchase_price = COALESCE(
        NULLIF((p_web_purchase_prices->>l.id::text)::numeric, NULL),
        l.web_purchase_price
      ),
      updated_at = now()
  WHERE l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
    AND l.id = ANY(p_line_ids);

  RETURN v_result || jsonb_build_object(
    'line_ids', to_jsonb(p_line_ids),
    'pp_supplier_group_id', v_supplier_id,
    'store_host', v_url_host,
    'origin_order_number', v_origin
  );
END;
$$;

ALTER FUNCTION "public"."create_pp_ap_bill_from_lines"(
  bigint, bigint[], text, text, jsonb, jsonb, numeric, numeric, numeric, text, bigint
) OWNER TO "postgres";

GRANT EXECUTE ON FUNCTION "public"."create_pp_ap_bill_from_lines"(
  bigint, bigint[], text, text, jsonb, jsonb, numeric, numeric, numeric, text, bigint
) TO authenticated;
GRANT EXECUTE ON FUNCTION "public"."create_pp_ap_bill_from_lines"(
  bigint, bigint[], text, text, jsonb, jsonb, numeric, numeric, numeric, text, bigint
) TO service_role;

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
          'store_host', b.meta->>'pp_store_host',
          'origin_order_number', b.meta->>'pp_origin_order_number',
          'pp_supplier_group_id', NULLIF(b.meta->>'pp_supplier_group_id', '')::bigint,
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

CREATE OR REPLACE FUNCTION "public"."sync_pp_ap_bill_draft_from_order"(
    "p_tenant_id" bigint,
    "p_bill_id" bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_bill          money_kernel.bills;
  v_store_host    text;
  v_origin        text;
  v_supplier_id   bigint;
  v_line_ids      bigint[];
  v_shipping_fee  numeric;
  v_tax_fee       numeric;
  v_other_fee     numeric;
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  SELECT * INTO v_bill
  FROM money_kernel.bills b
  WHERE b.id = p_bill_id
    AND b.tenant_id = p_tenant_id
    AND b.kind = 'proxy_purchase_ap'
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: proxy purchase AP bill %', p_bill_id USING ERRCODE = 'P0002';
  END IF;

  IF v_bill.status <> 'draft' THEN
    RAISE EXCEPTION 'invalid_state: only draft bills can be updated (got %)', v_bill.status;
  END IF;

  v_store_host := nullif(btrim(coalesce(v_bill.meta->>'pp_store_host', '')), '');
  v_origin := nullif(btrim(coalesce(v_bill.meta->>'pp_origin_order_number', '')), '');
  v_supplier_id := NULLIF(v_bill.meta->>'pp_supplier_group_id', '')::bigint;

  IF v_store_host IS NULL OR v_origin IS NULL THEN
    RAISE EXCEPTION 'invalid_state: bill % is missing store host or order number', p_bill_id;
  END IF;

  IF v_supplier_id IS NOT NULL THEN
    UPDATE public.pp_order_lines l
    SET pp_supplier_group_id = v_supplier_id,
        updated_at = now()
    WHERE l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL
      AND public._pp_order_line_url_host(l.url) = v_store_host
      AND btrim(coalesce(l.origin_order_number, '')) = v_origin
      AND l.bill_id IS NULL
      AND l.pp_supplier_group_id IS NULL;
  END IF;

  SELECT ARRAY(
    SELECT l.id
    FROM public.pp_order_lines l
    WHERE l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL
      AND (
        l.bill_id = p_bill_id
        OR (
          l.bill_id IS NULL
          AND public._pp_order_line_url_host(l.url) = v_store_host
          AND btrim(coalesce(l.origin_order_number, '')) = v_origin
        )
      )
    ORDER BY l.id
  )
  INTO v_line_ids;

  IF v_line_ids IS NULL OR cardinality(v_line_ids) = 0 THEN
    RAISE EXCEPTION 'invalid_state: no order lines found for order %', v_origin;
  END IF;

  SELECT COALESCE(SUM(bl.line_total), 0) INTO v_shipping_fee
  FROM money_kernel.bill_lines bl
  WHERE bl.bill_id = p_bill_id AND bl.meta->>'kind' = 'store_shipping_fee';

  SELECT COALESCE(SUM(bl.line_total), 0) INTO v_tax_fee
  FROM money_kernel.bill_lines bl
  WHERE bl.bill_id = p_bill_id AND bl.meta->>'kind' = 'store_tax_fee';

  SELECT COALESCE(SUM(bl.line_total), 0) INTO v_other_fee
  FROM money_kernel.bill_lines bl
  WHERE bl.bill_id = p_bill_id AND bl.meta->>'kind' = 'store_other_fee';

  RETURN public.update_pp_ap_bill_draft(
    p_tenant_id,
    p_bill_id,
    v_line_ids,
    v_bill.currency_code,
    v_bill.note,
    v_bill.invoice_date,
    NULL::jsonb,
    NULL::jsonb,
    v_shipping_fee,
    v_tax_fee,
    v_other_fee
  );
END;
$$;

ALTER FUNCTION "public"."sync_pp_ap_bill_draft_from_order"(bigint, bigint) OWNER TO "postgres";
GRANT EXECUTE ON FUNCTION "public"."sync_pp_ap_bill_draft_from_order"(bigint, bigint) TO authenticated;
GRANT EXECUTE ON FUNCTION "public"."sync_pp_ap_bill_draft_from_order"(bigint, bigint) TO service_role;
