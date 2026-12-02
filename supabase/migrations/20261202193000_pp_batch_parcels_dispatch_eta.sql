-- Link pp_origin_parcels to pp_purchase_batches with dispatch & ETA timestamps,
-- lock Order # and Qty when a non-draft Store AP Bill is issued,
-- and add upsert_pp_batch_parcel / delete_pp_batch_parcel RPCs.

ALTER TABLE "public"."pp_origin_parcels"
  ADD COLUMN IF NOT EXISTS "purchase_batch_id" bigint REFERENCES "public"."pp_purchase_batches"("id") ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS "tracking_url" "text",
  ADD COLUMN IF NOT EXISTS "dispatched_at" timestamp with time zone,
  ADD COLUMN IF NOT EXISTS "estimated_arrival_at" timestamp with time zone;

CREATE INDEX IF NOT EXISTS "pp_origin_parcels_purchase_batch_idx"
  ON "public"."pp_origin_parcels" ("purchase_batch_id")
  WHERE ("purchase_batch_id" IS NOT NULL);

-- Helper: sync batch & order_line tracking arrays from pp_origin_parcels
CREATE OR REPLACE FUNCTION "public"."_pp_sync_tracking_from_parcels"(
    "p_tenant_id" bigint,
    "p_order_line_id" bigint,
    "p_batch_id" bigint DEFAULT NULL::bigint
) RETURNS void
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_batch_urls text[];
  v_batch_ids text[];
  v_line_urls text[];
  v_line_ids text[];
BEGIN
  IF p_batch_id IS NOT NULL THEN
    SELECT
      COALESCE(array_agg(COALESCE(nullif(trim(p.tracking_url), ''), '') ORDER BY p.id ASC) FILTER (WHERE length(trim(coalesce(p.tracking_url, ''))) > 0), '{}'::text[]),
      COALESCE(array_agg(p.tracking_number ORDER BY p.id ASC) FILTER (WHERE length(trim(coalesce(p.tracking_number, ''))) > 0), '{}'::text[])
    INTO v_batch_urls, v_batch_ids
    FROM public.pp_origin_parcels p
    WHERE p.tenant_id = p_tenant_id
      AND p.purchase_batch_id = p_batch_id;

    UPDATE public.pp_purchase_batches b
    SET tracking_urls = COALESCE(v_batch_urls, '{}'::text[]),
        tracking_ids = COALESCE(v_batch_ids, '{}'::text[]),
        updated_at = now()
    WHERE b.id = p_batch_id
      AND b.tenant_id = p_tenant_id;
  END IF;

  SELECT
    COALESCE(array_agg(COALESCE(nullif(trim(p.tracking_url), ''), '') ORDER BY p.id ASC) FILTER (WHERE length(trim(coalesce(p.tracking_url, ''))) > 0), '{}'::text[]),
    COALESCE(array_agg(p.tracking_number ORDER BY p.id ASC) FILTER (WHERE length(trim(coalesce(p.tracking_number, ''))) > 0), '{}'::text[])
  INTO v_line_urls, v_line_ids
  FROM public.pp_origin_parcels p
  WHERE p.tenant_id = p_tenant_id
    AND p.order_line_id = p_order_line_id;

  UPDATE public.pp_order_lines l
  SET tracking_urls = COALESCE(v_line_urls, '{}'::text[]),
      tracking_url = v_line_urls[1],
      tracking_ids = COALESCE(v_line_ids, '{}'::text[]),
      tracking_id = v_line_ids[1],
      updated_at = now()
  WHERE l.id = p_order_line_id
    AND l.tenant_id = p_tenant_id;
END;
$$;

ALTER FUNCTION "public"."_pp_sync_tracking_from_parcels"(bigint, bigint, bigint) OWNER TO "postgres";

-- Update _pp_order_line_purchase_batches_json to include AP bill lock info and parcels
CREATE OR REPLACE FUNCTION "public"."_pp_order_line_purchase_batches_json"(
    "p_tenant_id" bigint,
    "p_order_line_id" bigint
) RETURNS "jsonb"
    LANGUAGE "sql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', b.id,
        'origin_order_number', b.origin_order_number,
        'placed_qty', b.placed_qty,
        'web_purchase_price', b.web_purchase_price,
        'currency_code', b.currency_code,
        'payment_ref', b.payment_ref,
        'tracking_urls', to_jsonb(COALESCE(b.tracking_urls, '{}'::text[])),
        'tracking_ids', to_jsonb(COALESCE(b.tracking_ids, '{}'::text[])),
        'uk_good_received', COALESCE((
          SELECT SUM(opi.received_qty)
          FROM public.pp_origin_parcel_items opi
          WHERE opi.purchase_batch_id = b.id
            AND opi.tenant_id = p_tenant_id
            AND opi.item_condition = 'good'
        ), 0),
        'uk_refund_qty', COALESCE(b.uk_refund_qty, 0),
        'uk_lost_qty', COALESCE(b.uk_lost_qty, 0),
        'has_issued_ap_bill', EXISTS (
          SELECT 1
          FROM money_kernel.bill_lines bl
          JOIN money_kernel.bills mb ON mb.id = bl.bill_id
          WHERE bl.source_entity = 'pp_purchase_batches'
            AND bl.source_id = b.id::text
            AND mb.status NOT IN ('draft', 'void', 'cancelled')
        ),
        'ap_bill_invoice_no', (
          SELECT mb.invoice_no
          FROM money_kernel.bill_lines bl
          JOIN money_kernel.bills mb ON mb.id = bl.bill_id
          WHERE bl.source_entity = 'pp_purchase_batches'
            AND bl.source_id = b.id::text
            AND mb.status NOT IN ('void', 'cancelled')
          ORDER BY mb.id DESC
          LIMIT 1
        ),
        'parcels', COALESCE((
          SELECT jsonb_agg(
            jsonb_build_object(
              'id', p.id,
              'tracking_number', p.tracking_number,
              'tracking_url', p.tracking_url,
              'status', p.status,
              'dispatched_at', p.dispatched_at,
              'estimated_arrival_at', p.estimated_arrival_at,
              'received_at', p.received_at,
              'received_qty', COALESCE((
                SELECT SUM(opi.received_qty)
                FROM public.pp_origin_parcel_items opi
                WHERE opi.parcel_id = p.id
                  AND opi.purchase_batch_id = b.id
                  AND opi.tenant_id = p_tenant_id
              ), 0)
            )
            ORDER BY p.id ASC
          )
          FROM public.pp_origin_parcels p
          WHERE p.tenant_id = p_tenant_id
            AND p.purchase_batch_id = b.id
        ), '[]'::jsonb),
        'created_at', b.created_at
      )
      ORDER BY b.id ASC
    ),
    '[]'::jsonb
  )
  FROM public.pp_purchase_batches b
  WHERE b.tenant_id = p_tenant_id
    AND b.order_line_id = p_order_line_id
    AND b.deleted_at IS NULL;
$$;

-- Update upsert_pp_order_line_purchase_batch to lock Order # and Qty when an issued AP bill exists
CREATE OR REPLACE FUNCTION "public"."upsert_pp_order_line_purchase_batch"(
    "p_tenant_id" bigint,
    "p_order_line_id" bigint,
    "p_origin_order_number" "text",
    "p_placed_qty" numeric,
    "p_batch_id" bigint DEFAULT NULL::bigint,
    "p_payment_ref" "text" DEFAULT NULL::"text",
    "p_web_purchase_price" numeric DEFAULT NULL::numeric,
    "p_people_group_member_id" bigint DEFAULT NULL::bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_supplier_group_id bigint;
  v_line public.pp_order_lines%ROWTYPE;
  v_existing public.pp_purchase_batches%ROWTYPE;
  v_origin text := nullif(trim(coalesce(p_origin_order_number, '')), '');
  v_payment text := nullif(trim(coalesce(p_payment_ref, '')), '');
  v_currency text;
  v_has_issued_bill boolean := false;
BEGIN
  SELECT * INTO v_line
  FROM public.pp_order_lines l
  WHERE l.id = p_order_line_id
    AND l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Order line not found' USING ERRCODE = 'P0002';
  END IF;

  IF p_people_group_member_id IS NOT NULL THEN
    SELECT r.people_group_id INTO v_supplier_group_id
    FROM public._pp_resolve_proxy_supplier_member(p_tenant_id, p_people_group_member_id) r
    LIMIT 1;

    IF v_supplier_group_id IS NULL OR v_line.pp_supplier_group_id IS DISTINCT FROM v_supplier_group_id THEN
      RAISE EXCEPTION 'Not allowed for this order line' USING ERRCODE = '42501';
    END IF;
  ELSIF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  IF v_line.pp_supplier_group_id IS NULL THEN
    RAISE EXCEPTION 'Assign a supplier before recording an order placement' USING ERRCODE = '22023';
  END IF;

  IF v_origin IS NULL THEN
    RAISE EXCEPTION 'Store Order # is required' USING ERRCODE = '22023';
  END IF;

  IF p_placed_qty IS NULL OR p_placed_qty <= 0 THEN
    RAISE EXCEPTION 'Ordered quantity must be greater than 0' USING ERRCODE = '22023';
  END IF;

  v_currency := COALESCE(nullif(upper(btrim(coalesce(v_line.currency_code, ''))), ''), 'GBP');

  IF p_batch_id IS NOT NULL THEN
    SELECT * INTO v_existing
    FROM public.pp_purchase_batches b
    WHERE b.id = p_batch_id
      AND b.tenant_id = p_tenant_id
      AND b.order_line_id = p_order_line_id
      AND b.deleted_at IS NULL
    FOR UPDATE;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Purchase batch not found' USING ERRCODE = 'P0002';
    END IF;

    SELECT EXISTS (
      SELECT 1
      FROM money_kernel.bill_lines bl
      JOIN money_kernel.bills mb ON mb.id = bl.bill_id
      WHERE bl.source_entity = 'pp_purchase_batches'
        AND bl.source_id = p_batch_id::text
        AND mb.status NOT IN ('draft', 'void', 'cancelled')
    ) INTO v_has_issued_bill;

    IF v_has_issued_bill AND (
      v_existing.origin_order_number IS DISTINCT FROM v_origin
      OR v_existing.placed_qty IS DISTINCT FROM p_placed_qty
    ) THEN
      RAISE EXCEPTION 'Order # and quantity are locked because an issued Store AP Bill exists' USING ERRCODE = '22023';
    END IF;

    UPDATE public.pp_purchase_batches b
    SET origin_order_number = v_origin,
        placed_qty = p_placed_qty,
        payment_ref = COALESCE(v_payment, b.payment_ref),
        web_purchase_price = COALESCE(p_web_purchase_price, b.web_purchase_price),
        updated_at = now()
    WHERE b.id = p_batch_id
      AND b.tenant_id = p_tenant_id;
  ELSE
    PERFORM public._pp_upsert_purchase_batch(
      p_tenant_id,
      p_order_line_id,
      v_line.pp_supplier_group_id,
      v_origin,
      COALESCE(v_payment, v_line.payment_ref),
      v_currency,
      p_placed_qty,
      COALESCE(p_web_purchase_price, v_line.web_purchase_price)
    );
  END IF;

  PERFORM public._pp_sync_order_line_from_batches(p_tenant_id, p_order_line_id);

  RETURN public._pp_order_line_purchase_batches_json(p_tenant_id, p_order_line_id);
END;
$$;

-- RPC: Add or update a parcel under a purchase batch
CREATE OR REPLACE FUNCTION "public"."upsert_pp_batch_parcel"(
    "p_tenant_id" bigint,
    "p_batch_id" bigint,
    "p_tracking_number" "text",
    "p_tracking_url" "text" DEFAULT NULL::"text",
    "p_dispatched_at" timestamp with time zone DEFAULT NULL::timestamp with time zone,
    "p_estimated_arrival_at" timestamp with time zone DEFAULT NULL::timestamp with time zone,
    "p_parcel_id" bigint DEFAULT NULL::bigint,
    "p_people_group_member_id" bigint DEFAULT NULL::bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_batch public.pp_purchase_batches%ROWTYPE;
  v_line public.pp_order_lines%ROWTYPE;
  v_supplier_group_id bigint;
  v_tracking text := nullif(trim(coalesce(p_tracking_number, '')), '');
  v_url text := nullif(trim(coalesce(p_tracking_url, '')), '');
BEGIN
  IF v_tracking IS NULL THEN
    RAISE EXCEPTION 'Tracking ID is required' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_batch
  FROM public.pp_purchase_batches b
  WHERE b.id = p_batch_id
    AND b.tenant_id = p_tenant_id
    AND b.deleted_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Purchase batch not found' USING ERRCODE = 'P0002';
  END IF;

  SELECT * INTO v_line
  FROM public.pp_order_lines l
  WHERE l.id = v_batch.order_line_id
    AND l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL;

  IF p_people_group_member_id IS NOT NULL THEN
    SELECT r.people_group_id INTO v_supplier_group_id
    FROM public._pp_resolve_proxy_supplier_member(p_tenant_id, p_people_group_member_id) r
    LIMIT 1;

    IF v_supplier_group_id IS NULL OR v_line.pp_supplier_group_id IS DISTINCT FROM v_supplier_group_id THEN
      RAISE EXCEPTION 'Not allowed for this order line' USING ERRCODE = '42501';
    END IF;
  ELSIF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  IF p_parcel_id IS NOT NULL THEN
    UPDATE public.pp_origin_parcels p
    SET tracking_number = v_tracking,
        tracking_url = v_url,
        dispatched_at = p_dispatched_at,
        estimated_arrival_at = p_estimated_arrival_at,
        purchase_batch_id = p_batch_id,
        updated_at = now()
    WHERE p.id = p_parcel_id
      AND p.tenant_id = p_tenant_id
      AND p.order_line_id = v_batch.order_line_id;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Parcel not found' USING ERRCODE = 'P0002';
    END IF;
  ELSE
    INSERT INTO public.pp_origin_parcels (
      tenant_id,
      order_line_id,
      purchase_batch_id,
      tracking_number,
      tracking_url,
      dispatched_at,
      estimated_arrival_at
    ) VALUES (
      p_tenant_id,
      v_batch.order_line_id,
      p_batch_id,
      v_tracking,
      v_url,
      p_dispatched_at,
      p_estimated_arrival_at
    )
    ON CONFLICT ("tenant_id", "order_line_id", "tracking_number")
    DO UPDATE SET
      purchase_batch_id = EXCLUDED.purchase_batch_id,
      tracking_url = COALESCE(EXCLUDED.tracking_url, public.pp_origin_parcels.tracking_url),
      dispatched_at = COALESCE(EXCLUDED.dispatched_at, public.pp_origin_parcels.dispatched_at),
      estimated_arrival_at = COALESCE(EXCLUDED.estimated_arrival_at, public.pp_origin_parcels.estimated_arrival_at),
      updated_at = now();
  END IF;

  PERFORM public._pp_sync_tracking_from_parcels(p_tenant_id, v_batch.order_line_id, p_batch_id);

  RETURN public._pp_order_line_purchase_batches_json(p_tenant_id, v_batch.order_line_id);
END;
$$;

ALTER FUNCTION "public"."upsert_pp_batch_parcel"(bigint, bigint, text, text, timestamp with time zone, timestamp with time zone, bigint, bigint) OWNER TO "postgres";
GRANT ALL ON FUNCTION "public"."upsert_pp_batch_parcel"(bigint, bigint, text, text, timestamp with time zone, timestamp with time zone, bigint, bigint) TO "anon", "authenticated", "service_role";

-- RPC: Delete an unreceived parcel under a purchase batch
CREATE OR REPLACE FUNCTION "public"."delete_pp_batch_parcel"(
    "p_tenant_id" bigint,
    "p_parcel_id" bigint,
    "p_people_group_member_id" bigint DEFAULT NULL::bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_parcel public.pp_origin_parcels%ROWTYPE;
  v_line public.pp_order_lines%ROWTYPE;
  v_supplier_group_id bigint;
BEGIN
  SELECT * INTO v_parcel
  FROM public.pp_origin_parcels p
  WHERE p.id = p_parcel_id
    AND p.tenant_id = p_tenant_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Parcel not found' USING ERRCODE = 'P0002';
  END IF;

  SELECT * INTO v_line
  FROM public.pp_order_lines l
  WHERE l.id = v_parcel.order_line_id
    AND l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL;

  IF p_people_group_member_id IS NOT NULL THEN
    SELECT r.people_group_id INTO v_supplier_group_id
    FROM public._pp_resolve_proxy_supplier_member(p_tenant_id, p_people_group_member_id) r
    LIMIT 1;

    IF v_supplier_group_id IS NULL OR v_line.pp_supplier_group_id IS DISTINCT FROM v_supplier_group_id THEN
      RAISE EXCEPTION 'Not allowed for this order line' USING ERRCODE = '42501';
    END IF;
  ELSIF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  IF v_parcel.status = 'received' OR EXISTS (
    SELECT 1 FROM public.pp_origin_parcel_items opi WHERE opi.parcel_id = p_parcel_id
  ) THEN
    RAISE EXCEPTION 'Cannot remove a parcel that has already been received' USING ERRCODE = '22023';
  END IF;

  DELETE FROM public.pp_origin_parcels
  WHERE id = p_parcel_id
    AND tenant_id = p_tenant_id;

  PERFORM public._pp_sync_tracking_from_parcels(p_tenant_id, v_parcel.order_line_id, v_parcel.purchase_batch_id);

  RETURN public._pp_order_line_purchase_batches_json(p_tenant_id, v_parcel.order_line_id);
END;
$$;

ALTER FUNCTION "public"."delete_pp_batch_parcel"(bigint, bigint, bigint) OWNER TO "postgres";
GRANT ALL ON FUNCTION "public"."delete_pp_batch_parcel"(bigint, bigint, bigint) TO "anon", "authenticated", "service_role";
