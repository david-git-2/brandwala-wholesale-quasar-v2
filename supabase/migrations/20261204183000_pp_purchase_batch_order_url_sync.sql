-- Sync order_url across all pp_purchase_batches sharing the same
-- (tenant_id, pp_supplier_group_id, origin_order_number).
-- Also expose order_url in list_pp_order_numbers_for_store_supplier so
-- dialogs can pre-fill the order URL when selecting an existing order ID.

CREATE OR REPLACE FUNCTION "public"."upsert_pp_order_line_purchase_batch"(
    "p_tenant_id" bigint,
    "p_order_line_id" bigint,
    "p_origin_order_number" "text",
    "p_placed_qty" numeric,
    "p_batch_id" bigint DEFAULT NULL::bigint,
    "p_payment_ref" "text" DEFAULT NULL::"text",
    "p_web_purchase_price" numeric DEFAULT NULL::numeric,
    "p_people_group_member_id" bigint DEFAULT NULL::bigint,
    "p_order_url" "text" DEFAULT NULL::"text"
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
  v_order_url text := nullif(trim(coalesce(p_order_url, '')), '');
  v_shared_order_url text;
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

  IF v_order_url IS NULL THEN
    SELECT b.order_url INTO v_shared_order_url
    FROM public.pp_purchase_batches b
    WHERE b.tenant_id = p_tenant_id
      AND b.pp_supplier_group_id = v_line.pp_supplier_group_id
      AND b.origin_order_number = v_origin
      AND b.deleted_at IS NULL
      AND b.order_url IS NOT NULL
    ORDER BY b.id DESC
    LIMIT 1;
  END IF;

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
        order_url = COALESCE(v_order_url, b.order_url, v_shared_order_url),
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

    IF v_order_url IS NULL AND v_shared_order_url IS NOT NULL THEN
      UPDATE public.pp_purchase_batches b
      SET order_url = COALESCE(b.order_url, v_shared_order_url),
          updated_at = now()
      WHERE b.tenant_id = p_tenant_id
        AND b.order_line_id = p_order_line_id
        AND b.pp_supplier_group_id = v_line.pp_supplier_group_id
        AND b.origin_order_number = v_origin
        AND b.deleted_at IS NULL;
    END IF;
  END IF;

  -- Propagate a provided order_url to all batches sharing this order ID.
  IF v_order_url IS NOT NULL THEN
    UPDATE public.pp_purchase_batches b
    SET order_url = v_order_url,
        updated_at = now()
    WHERE b.tenant_id = p_tenant_id
      AND b.pp_supplier_group_id = v_line.pp_supplier_group_id
      AND b.origin_order_number = v_origin
      AND b.deleted_at IS NULL
      AND b.order_url IS DISTINCT FROM v_order_url;
  END IF;

  PERFORM public._pp_sync_order_line_from_batches(p_tenant_id, p_order_line_id);

  RETURN public._pp_order_line_purchase_batches_json(p_tenant_id, p_order_line_id);
END;
$$;

CREATE OR REPLACE FUNCTION "public"."list_pp_order_numbers_for_store_supplier"(
    "p_tenant_id" bigint,
    "p_supplier_group_id" bigint,
    "p_url_host" "text",
    "p_people_group_member_id" bigint DEFAULT NULL::bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_host text := lower(trim(coalesce(p_url_host, '')));
  v_supplier_group_id bigint := p_supplier_group_id;
  v_member_group_id bigint;
BEGIN
  IF v_host = '' OR v_supplier_group_id IS NULL THEN
    RETURN '[]'::jsonb;
  END IF;

  IF p_people_group_member_id IS NOT NULL THEN
    SELECT r.people_group_id INTO v_member_group_id
    FROM public._pp_resolve_proxy_supplier_member(p_tenant_id, p_people_group_member_id) r
    LIMIT 1;

    IF v_member_group_id IS NULL OR v_member_group_id IS DISTINCT FROM v_supplier_group_id THEN
      RAISE EXCEPTION 'Proxy supplier membership required' USING ERRCODE = '42501';
    END IF;
  ELSIF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  RETURN (
    SELECT COALESCE(
      jsonb_agg(
        jsonb_build_object(
          'origin_order_number', sub.origin_order_number,
          'order_url', sub.order_url,
          'line_count', sub.line_count,
          'total_qty', sub.total_qty,
          'last_created_at', sub.last_created_at
        )
        ORDER BY sub.last_created_at DESC
      ),
      '[]'::jsonb
    )
    FROM (
      SELECT
        b.origin_order_number,
        MAX(b.order_url) FILTER (WHERE b.order_url IS NOT NULL) AS order_url,
        COUNT(DISTINCT b.order_line_id)::int AS line_count,
        COALESCE(SUM(b.placed_qty), 0) AS total_qty,
        MAX(b.created_at) AS last_created_at
      FROM public.pp_purchase_batches b
      JOIN public.pp_order_lines l
        ON l.id = b.order_line_id
        AND l.tenant_id = p_tenant_id
        AND l.deleted_at IS NULL
      WHERE b.tenant_id = p_tenant_id
        AND b.deleted_at IS NULL
        AND b.pp_supplier_group_id = v_supplier_group_id
        AND public._pp_order_line_url_host(l.url) = v_host
      GROUP BY b.origin_order_number
      HAVING
        NOT BOOL_OR(
          EXISTS (
            SELECT 1
            FROM money_kernel.bill_lines bl2
            JOIN money_kernel.bills mb2 ON mb2.id = bl2.bill_id
            WHERE bl2.source_entity = 'pp_purchase_batches'
              AND bl2.source_id = b.id::text
              AND mb2.status NOT IN ('draft', 'void', 'cancelled')
          )
        )
        AND (
          NOT EXISTS (
            SELECT 1
            FROM public.pp_origin_parcels p
            JOIN public.pp_purchase_batches b2
              ON b2.id = p.purchase_batch_id
              AND b2.tenant_id = p_tenant_id
              AND b2.deleted_at IS NULL
            WHERE p.tenant_id = p_tenant_id
              AND b2.pp_supplier_group_id = v_supplier_group_id
              AND b2.origin_order_number = b.origin_order_number
          )
          OR EXISTS (
            SELECT 1
            FROM public.pp_origin_parcels p
            JOIN public.pp_purchase_batches b2
              ON b2.id = p.purchase_batch_id
              AND b2.tenant_id = p_tenant_id
              AND b2.deleted_at IS NULL
            WHERE p.tenant_id = p_tenant_id
              AND b2.pp_supplier_group_id = v_supplier_group_id
              AND b2.origin_order_number = b.origin_order_number
              AND p.status = 'pending'
          )
          OR COALESCE(SUM(b.placed_qty), 0) > COALESCE(SUM(
            COALESCE((
              SELECT SUM(opi.received_qty)
              FROM public.pp_origin_parcel_items opi
              WHERE opi.purchase_batch_id = b.id
                AND opi.tenant_id = p_tenant_id
                AND opi.item_condition = 'good'
            ), 0) + COALESCE(b.uk_refund_qty, 0) + COALESCE(b.uk_lost_qty, 0)
          ), 0)
        )
      ORDER BY MAX(b.created_at) DESC
      LIMIT 20
    ) sub
  );
END;
$$;
