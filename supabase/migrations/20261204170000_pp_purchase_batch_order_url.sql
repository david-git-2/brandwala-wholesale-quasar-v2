-- Add optional order_url (direct link to supplier/store order details page)
-- on pp_purchase_batches and expose/update it in batch & overview RPCs.

ALTER TABLE public.pp_purchase_batches
  ADD COLUMN IF NOT EXISTS order_url text;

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
        'order_url', b.order_url,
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

DROP FUNCTION IF EXISTS "public"."upsert_pp_order_line_purchase_batch"(bigint, bigint, text, numeric, bigint, text, numeric, bigint);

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
        order_url = COALESCE(v_order_url, b.order_url),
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

    IF v_order_url IS NOT NULL THEN
      UPDATE public.pp_purchase_batches b
      SET order_url = v_order_url,
          updated_at = now()
      WHERE b.tenant_id = p_tenant_id
        AND b.order_line_id = p_order_line_id
        AND b.origin_order_number = v_origin
        AND b.deleted_at IS NULL;
    END IF;
  END IF;

  PERFORM public._pp_sync_order_line_from_batches(p_tenant_id, p_order_line_id);

  RETURN public._pp_order_line_purchase_batches_json(p_tenant_id, p_order_line_id);
END;
$$;

ALTER FUNCTION "public"."upsert_pp_order_line_purchase_batch"(bigint, bigint, text, numeric, bigint, text, numeric, bigint, text) OWNER TO "postgres";
GRANT ALL ON FUNCTION "public"."upsert_pp_order_line_purchase_batch"(bigint, bigint, text, numeric, bigint, text, numeric, bigint, text) TO "anon", "authenticated", "service_role";

CREATE OR REPLACE FUNCTION "public"."get_pp_order_overview"(
    "p_tenant_id" bigint,
    "p_origin_order_number" "text",
    "p_people_group_member_id" bigint DEFAULT NULL::bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_origin text := trim(coalesce(p_origin_order_number, ''));
  v_supplier_group_id bigint;
  v_items jsonb;
  v_parcels jsonb;
  v_has_issued_bill boolean := false;
  v_ap_invoice_no text;
  v_order_url text;
BEGIN
  IF v_origin = '' THEN
    RETURN jsonb_build_object(
      'origin_order_number', '',
      'order_url', null,
      'has_issued_ap_bill', false,
      'ap_bill_invoice_no', null,
      'items', '[]'::jsonb,
      'parcels', '[]'::jsonb
    );
  END IF;

  IF p_people_group_member_id IS NOT NULL THEN
    SELECT r.people_group_id INTO v_supplier_group_id
    FROM public._pp_resolve_proxy_supplier_member(p_tenant_id, p_people_group_member_id) r
    LIMIT 1;

    IF v_supplier_group_id IS NULL THEN
      RAISE EXCEPTION 'Proxy supplier membership required' USING ERRCODE = '42501';
    END IF;
  ELSIF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  SELECT b.order_url INTO v_order_url
  FROM public.pp_purchase_batches b
  WHERE b.tenant_id = p_tenant_id
    AND b.origin_order_number = v_origin
    AND b.deleted_at IS NULL
    AND b.order_url IS NOT NULL
    AND (v_supplier_group_id IS NULL OR b.pp_supplier_group_id = v_supplier_group_id)
  ORDER BY b.id DESC
  LIMIT 1;

  SELECT EXISTS (
    SELECT 1
    FROM public.pp_purchase_batches b
    JOIN money_kernel.bill_lines bl
      ON bl.source_entity = 'pp_purchase_batches'
      AND bl.source_id = b.id::text
    JOIN money_kernel.bills mb
      ON mb.id = bl.bill_id
    WHERE b.tenant_id = p_tenant_id
      AND b.origin_order_number = v_origin
      AND b.deleted_at IS NULL
      AND (v_supplier_group_id IS NULL OR b.pp_supplier_group_id = v_supplier_group_id)
      AND mb.status NOT IN ('draft', 'void', 'cancelled')
  ) INTO v_has_issued_bill;

  SELECT mb.invoice_no INTO v_ap_invoice_no
  FROM public.pp_purchase_batches b
  JOIN money_kernel.bill_lines bl
    ON bl.source_entity = 'pp_purchase_batches'
    AND bl.source_id = b.id::text
  JOIN money_kernel.bills mb
    ON mb.id = bl.bill_id
  WHERE b.tenant_id = p_tenant_id
    AND b.origin_order_number = v_origin
    AND b.deleted_at IS NULL
    AND (v_supplier_group_id IS NULL OR b.pp_supplier_group_id = v_supplier_group_id)
    AND mb.status NOT IN ('void', 'cancelled')
  ORDER BY mb.id DESC
  LIMIT 1;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'batch_id', b.id,
        'order_line_id', b.order_line_id,
        'product_name', COALESCE(l.product_name, l.url),
        'needed_qty', l.needed_qty,
        'placed_qty', b.placed_qty,
        'web_purchase_price', b.web_purchase_price,
        'currency_code', b.currency_code,
        'uk_good_received', COALESCE((
          SELECT SUM(opi.received_qty)
          FROM public.pp_origin_parcel_items opi
          WHERE opi.purchase_batch_id = b.id
            AND opi.tenant_id = p_tenant_id
            AND opi.item_condition = 'good'
        ), 0),
        'has_issued_ap_bill', EXISTS (
          SELECT 1
          FROM money_kernel.bill_lines bl2
          JOIN money_kernel.bills mb2 ON mb2.id = bl2.bill_id
          WHERE bl2.source_entity = 'pp_purchase_batches'
            AND bl2.source_id = b.id::text
            AND mb2.status NOT IN ('draft', 'void', 'cancelled')
        )
      )
      ORDER BY b.id ASC
    ),
    '[]'::jsonb
  ) INTO v_items
  FROM public.pp_purchase_batches b
  JOIN public.pp_order_lines l
    ON l.id = b.order_line_id
    AND l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
  WHERE b.tenant_id = p_tenant_id
    AND b.origin_order_number = v_origin
    AND b.deleted_at IS NULL
    AND (v_supplier_group_id IS NULL OR b.pp_supplier_group_id = v_supplier_group_id);

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', p.id,
        'purchase_batch_id', p.purchase_batch_id,
        'order_line_id', p.order_line_id,
        'product_name', COALESCE(l.product_name, l.url),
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
            AND opi.tenant_id = p_tenant_id
        ), 0)
      )
      ORDER BY p.id ASC
    ),
    '[]'::jsonb
  ) INTO v_parcels
  FROM public.pp_origin_parcels p
  JOIN public.pp_purchase_batches b
    ON b.id = p.purchase_batch_id
    AND b.tenant_id = p_tenant_id
    AND b.deleted_at IS NULL
  JOIN public.pp_order_lines l
    ON l.id = p.order_line_id
    AND l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
  WHERE p.tenant_id = p_tenant_id
    AND b.origin_order_number = v_origin
    AND (v_supplier_group_id IS NULL OR b.pp_supplier_group_id = v_supplier_group_id);

  RETURN jsonb_build_object(
    'origin_order_number', v_origin,
    'order_url', v_order_url,
    'has_issued_ap_bill', v_has_issued_bill,
    'ap_bill_invoice_no', v_ap_invoice_no,
    'items', v_items,
    'parcels', v_parcels
  );
END;
$$;
