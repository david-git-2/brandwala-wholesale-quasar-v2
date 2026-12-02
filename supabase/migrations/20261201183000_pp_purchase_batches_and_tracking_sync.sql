-- MVP 2.1: Purchase Batches (pp_purchase_batches) & Tracking Sync
-- Creates pp_purchase_batches with conservation constraint (SUM(placed_qty) <= needed_qty),
-- adds helper functions for upserting purchase batches and syncing tracking IDs,
-- and updates supplier checkout & Brandwala on-behalf-of RPCs.

-- 1. Create pp_purchase_batches table
CREATE TABLE IF NOT EXISTS "public"."pp_purchase_batches" (
    "id" bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    "tenant_id" bigint NOT NULL REFERENCES "public"."tenants"("id") ON DELETE CASCADE,
    "order_line_id" bigint NOT NULL REFERENCES "public"."pp_order_lines"("id") ON DELETE CASCADE,
    "pp_supplier_group_id" bigint NOT NULL REFERENCES "public"."pp_people_group"("id") ON DELETE RESTRICT,
    "origin_order_number" "text" NOT NULL,
    "payment_ref" "text",
    "currency_code" "text" DEFAULT 'GBP'::"text" NOT NULL REFERENCES "public"."global_currencies"("code") ON DELETE RESTRICT,
    "placed_qty" numeric NOT NULL,
    "web_purchase_price" numeric,
    "store_delivery_charge" numeric DEFAULT 0 NOT NULL,
    "store_tax_amount" numeric DEFAULT 0 NOT NULL,
    "store_other_fee" numeric DEFAULT 0 NOT NULL,
    "store_fee_notes" "text",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "deleted_at" timestamp with time zone,
    CONSTRAINT "pp_purchase_batches_origin_order_not_blank" CHECK (("length"(TRIM(BOTH FROM "origin_order_number")) > 0)),
    CONSTRAINT "pp_purchase_batches_placed_qty_positive" CHECK (("placed_qty" > (0)::numeric)),
    CONSTRAINT "pp_purchase_batches_web_purchase_price_nonneg" CHECK (("web_purchase_price" IS NULL OR "web_purchase_price" >= (0)::numeric)),
    CONSTRAINT "pp_purchase_batches_store_delivery_nonneg" CHECK (("store_delivery_charge" >= (0)::numeric)),
    CONSTRAINT "pp_purchase_batches_store_tax_nonneg" CHECK (("store_tax_amount" >= (0)::numeric)),
    CONSTRAINT "pp_purchase_batches_store_other_nonneg" CHECK (("store_other_fee" >= (0)::numeric))
);

ALTER TABLE "public"."pp_purchase_batches" OWNER TO "postgres";

CREATE UNIQUE INDEX IF NOT EXISTS "pp_purchase_batches_line_supplier_order_uidx"
    ON "public"."pp_purchase_batches" ("tenant_id", "order_line_id", "pp_supplier_group_id", "origin_order_number")
    WHERE ("deleted_at" IS NULL);

CREATE INDEX IF NOT EXISTS "pp_purchase_batches_order_line_idx"
    ON "public"."pp_purchase_batches" ("order_line_id")
    WHERE ("deleted_at" IS NULL);

CREATE INDEX IF NOT EXISTS "pp_purchase_batches_supplier_order_idx"
    ON "public"."pp_purchase_batches" ("tenant_id", "pp_supplier_group_id", "origin_order_number")
    WHERE ("deleted_at" IS NULL);

CREATE OR REPLACE TRIGGER "trg_pp_purchase_batches_updated_at"
    BEFORE UPDATE ON "public"."pp_purchase_batches"
    FOR EACH ROW EXECUTE FUNCTION "public"."set_updated_at"();

-- RLS & Grants
ALTER TABLE "public"."pp_purchase_batches" ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "pp_purchase_batches_select" ON "public"."pp_purchase_batches";
CREATE POLICY "pp_purchase_batches_select" ON "public"."pp_purchase_batches"
    FOR SELECT TO "authenticated"
    USING ("public"."has_active_tenant_membership"("tenant_id"));

GRANT ALL ON TABLE "public"."pp_purchase_batches" TO "anon";
GRANT ALL ON TABLE "public"."pp_purchase_batches" TO "authenticated";
GRANT ALL ON TABLE "public"."pp_purchase_batches" TO "service_role";

-- 2. Conservation constraint trigger: SUM(placed_qty) <= needed_qty
CREATE OR REPLACE FUNCTION "public"."_pp_enforce_purchase_batch_qty_conservation"()
RETURNS trigger
LANGUAGE "plpgsql"
SECURITY DEFINER
SET "search_path" TO 'public'
AS $$
DECLARE
  v_needed_qty numeric;
  v_other_placed numeric;
  v_total_placed numeric;
BEGIN
  IF NEW.deleted_at IS NOT NULL THEN
    RETURN NEW;
  END IF;

  SELECT l.needed_qty INTO v_needed_qty
  FROM public.pp_order_lines l
  WHERE l.id = NEW.order_line_id
    AND l.tenant_id = NEW.tenant_id
    AND l.deleted_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Order line % not found', NEW.order_line_id USING ERRCODE = 'P0002';
  END IF;

  SELECT COALESCE(SUM(b.placed_qty), 0) INTO v_other_placed
  FROM public.pp_purchase_batches b
  WHERE b.tenant_id = NEW.tenant_id
    AND b.order_line_id = NEW.order_line_id
    AND b.deleted_at IS NULL
    AND b.id IS DISTINCT FROM NEW.id;

  v_total_placed := v_other_placed + NEW.placed_qty;

  IF v_total_placed > v_needed_qty THEN
    RAISE EXCEPTION 'Total placed quantity (%) exceeds needed quantity (%) for order line %',
      v_total_placed, v_needed_qty, NEW.order_line_id
      USING ERRCODE = '22023';
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS "trg_pp_purchase_batches_qty_conservation" ON "public"."pp_purchase_batches";
CREATE TRIGGER "trg_pp_purchase_batches_qty_conservation"
    BEFORE INSERT OR UPDATE ON "public"."pp_purchase_batches"
    FOR EACH ROW EXECUTE FUNCTION "public"."_pp_enforce_purchase_batch_qty_conservation"();

-- 3. Helper to upsert pp_purchase_batches from checkout/staff RPCs
CREATE OR REPLACE FUNCTION "public"."_pp_upsert_purchase_batch"(
    "p_tenant_id" bigint,
    "p_order_line_id" bigint,
    "p_supplier_group_id" bigint,
    "p_origin_order_number" "text",
    "p_payment_ref" "text",
    "p_currency_code" "text",
    "p_placed_qty" numeric,
    "p_web_purchase_price" numeric DEFAULT NULL::numeric
) RETURNS bigint
LANGUAGE "plpgsql"
SECURITY DEFINER
SET "search_path" TO 'public'
AS $$
DECLARE
  v_origin text := nullif(trim(coalesce(p_origin_order_number, '')), '');
  v_payment text := nullif(trim(coalesce(p_payment_ref, '')), '');
  v_currency text := COALESCE(nullif(upper(btrim(coalesce(p_currency_code, ''))), ''), 'GBP');
  v_batch_id bigint;
BEGIN
  IF v_origin IS NULL OR p_supplier_group_id IS NULL OR p_placed_qty IS NULL OR p_placed_qty <= 0 THEN
    RETURN NULL;
  END IF;

  INSERT INTO public.pp_purchase_batches (
    tenant_id,
    order_line_id,
    pp_supplier_group_id,
    origin_order_number,
    payment_ref,
    currency_code,
    placed_qty,
    web_purchase_price
  ) VALUES (
    p_tenant_id,
    p_order_line_id,
    p_supplier_group_id,
    v_origin,
    v_payment,
    v_currency,
    p_placed_qty,
    p_web_purchase_price
  )
  ON CONFLICT ("tenant_id", "order_line_id", "pp_supplier_group_id", "origin_order_number")
  WHERE ("deleted_at" IS NULL)
  DO UPDATE SET
    payment_ref = COALESCE(EXCLUDED.payment_ref, public.pp_purchase_batches.payment_ref),
    currency_code = EXCLUDED.currency_code,
    placed_qty = EXCLUDED.placed_qty,
    web_purchase_price = COALESCE(EXCLUDED.web_purchase_price, public.pp_purchase_batches.web_purchase_price),
    updated_at = now()
  RETURNING id INTO v_batch_id;

  RETURN v_batch_id;
END;
$$;

-- 4. Helper to sync tracking IDs with pp_origin_parcels (when pp_origin_parcels exists)
CREATE OR REPLACE FUNCTION "public"."_pp_sync_order_line_tracking_ids"(
    "p_tenant_id" bigint,
    "p_order_line_id" bigint,
    "p_tracking_urls" "text"[]
) RETURNS void
LANGUAGE "plpgsql"
SECURITY DEFINER
SET "search_path" TO 'public'
AS $$
DECLARE
  v_normalized text[] := public._pp_normalize_tracking_urls(p_tracking_urls, NULL);
  v_tracking text;
BEGIN
  IF to_regclass('public.pp_origin_parcels') IS NULL THEN
    RETURN;
  END IF;

  -- Auto-remove unreceived parcel rows when a tracking ID is removed from the order line
  EXECUTE $sql$
    DELETE FROM public.pp_origin_parcels p
    WHERE p.tenant_id = $1
      AND p.order_line_id = $2
      AND p.received_at IS NULL
      AND NOT (p.tracking_number = ANY($3))
  $sql$ USING p_tenant_id, p_order_line_id, v_normalized;

  -- Auto-add newly entered tracking IDs
  FOREACH v_tracking IN ARRAY v_normalized
  LOOP
    EXECUTE $sql$
      INSERT INTO public.pp_origin_parcels (tenant_id, order_line_id, tracking_number)
      VALUES ($1, $2, $3)
      ON CONFLICT DO NOTHING
    $sql$ USING p_tenant_id, p_order_line_id, v_tracking;
  END LOOP;
END;
$$;

-- 5. Update update_pp_order_line_supplier to upsert pp_purchase_batches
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

  SELECT m.shipment_id, m.shipment_status
  INTO v_shipment_id, v_shipment_status
  FROM public._pp_order_line_primary_shipment_meta(p_tenant_id, p_line_id) m;

  RETURN public._pp_order_line_to_json(v_row, v_shipment_id, v_shipment_status);
END;
$$;

-- 6. Update bulk_place_pp_order_lines_supplier to upsert pp_purchase_batches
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

  FOR v_line IN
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
      AND l.id = ANY(p_line_ids)
    RETURNING *
  LOOP
    IF COALESCE(v_line.placed_qty, 0) > 0 THEN
      PERFORM public._pp_upsert_purchase_batch(
        p_tenant_id,
        v_line.id,
        v_line.pp_supplier_group_id,
        v_line.origin_order_number,
        v_line.payment_ref,
        v_line.currency_code,
        v_line.placed_qty,
        v_line.web_purchase_price
      );
    END IF;
  END LOOP;

  RETURN jsonb_build_object(
    'updated_count', v_seen,
    'line_ids', to_jsonb(p_line_ids),
    'store_host', v_url_host
  );
END;
$$;

-- 7. Update update_pp_order_line_staff (used by both single and bulk staff updates)
--    to upsert pp_purchase_batches and sync tracking IDs.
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
    "p_origin_order_number" "text" DEFAULT NULL::"text"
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

  IF v_has_tracking THEN
    PERFORM public._pp_sync_order_line_tracking_ids(p_tenant_id, p_line_id, v_row.tracking_urls);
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
