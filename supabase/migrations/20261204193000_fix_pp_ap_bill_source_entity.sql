-- Use schema-qualified 'public.pp_purchase_batches' for money_kernel.bill_lines.source_entity
-- in create_pp_ap_bill_from_lines and match both 'public.pp_purchase_batches' and
-- 'pp_purchase_batches' in all batch/order/bill lookup RPCs.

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
    "p_request_nonce" uuid DEFAULT NULL::uuid
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_line          public.pp_order_lines%ROWTYPE;
  v_batch         public.pp_purchase_batches%ROWTYPE;
  v_supplier_id   bigint;
  v_url_host      text;
  v_origin_order  text;
  v_line_origin   text;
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
  v_payload       jsonb;
  v_result        jsonb;
  v_bill_id       bigint;
  v_idem          text;
  v_seen          int := 0;
  v_has_prior_bill boolean := false;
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

  v_supplier_id := NULL;
  v_url_host := NULL;
  v_origin_order := NULL;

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

    v_line_origin := NULLIF(btrim(COALESCE(v_line.origin_order_number, '')), '');
    IF v_line_origin IS NULL THEN
      RAISE EXCEPTION 'invalid_state: line % has no origin_order_number', v_line.id;
    END IF;

    IF v_origin_order IS NULL THEN
      v_origin_order := v_line_origin;
    ELSIF v_origin_order IS DISTINCT FROM v_line_origin THEN
      RAISE EXCEPTION 'invalid_arguments: all lines must share the same origin_order_number';
    END IF;

    SELECT * INTO v_batch
    FROM public.pp_purchase_batches b
    WHERE b.tenant_id = p_tenant_id
      AND b.order_line_id = v_line.id
      AND b.pp_supplier_group_id = v_supplier_id
      AND b.origin_order_number = v_origin_order
      AND b.deleted_at IS NULL
    LIMIT 1;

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

    v_price := COALESCE(v_web_price, v_batch.web_purchase_price, v_line.web_purchase_price, v_line.unit_price, 0);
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
        'source_entity', CASE WHEN v_batch.id IS NOT NULL THEN 'public.pp_purchase_batches' ELSE 'public.pp_order_lines' END,
        'source_id', COALESCE(v_batch.id, v_line.id)::text,
        'meta', jsonb_build_object(
          'pp_order_line_id', v_line.id,
          'pp_purchase_batch_id', v_batch.id,
          'origin_order_number', v_origin_order,
          'url', v_line.url
        )
      )
    );
  END LOOP;

  IF v_seen <> cardinality(p_line_ids) THEN
    RAISE EXCEPTION 'invalid_arguments: one or more line ids not found';
  END IF;

  SELECT EXISTS (
    SELECT 1
    FROM money_kernel.bills b
    WHERE b.tenant_id = p_tenant_id
      AND b.kind = 'proxy_purchase_ap'
      AND b.status <> 'voided'
      AND b.meta->>'pp_supplier_group_id' = v_supplier_id::text
      AND b.meta->>'pp_store_host' = v_url_host
      AND b.meta->>'pp_origin_order_number' = v_origin_order
  ) INTO v_has_prior_bill;

  IF NOT v_has_prior_bill THEN
    v_lines_json := v_lines_json || public._pp_ap_store_extra_lines_json(
      v_shipping_fee,
      v_tax_fee,
      v_other_fee,
      v_url_host
    );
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
    || COALESCE(p_request_nonce, gen_random_uuid())::text;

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
      'pp_store_host', v_url_host,
      'pp_origin_order_number', v_origin_order
    ),
    'lines', v_lines_json
  );

  v_result := public.rpc_create_bill(v_payload);
  v_bill_id := NULLIF(v_result->>'bill_id', '')::bigint;

  IF v_bill_id IS NULL THEN
    RAISE EXCEPTION 'create_bill_failed: missing bill_id';
  END IF;

  UPDATE public.pp_order_lines l
  SET placed_qty = COALESCE(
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

  UPDATE public.pp_purchase_batches b
  SET web_purchase_price = COALESCE(
        NULLIF((p_web_purchase_prices->>b.order_line_id::text)::numeric, NULL),
        b.web_purchase_price
      ),
      updated_at = now()
  WHERE b.tenant_id = p_tenant_id
    AND b.deleted_at IS NULL
    AND b.order_line_id = ANY(p_line_ids)
    AND b.pp_supplier_group_id = v_supplier_id
    AND b.origin_order_number = v_origin_order;

  RETURN v_result || jsonb_build_object(
    'line_ids', to_jsonb(p_line_ids),
    'pp_supplier_group_id', v_supplier_id,
    'store_host', v_url_host,
    'origin_order_number', v_origin_order
  );
END;
$$;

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
          WHERE bl.source_entity IN ('public.pp_purchase_batches', 'pp_purchase_batches')
            AND bl.source_id = b.id::text
            AND mb.status NOT IN ('draft', 'void', 'cancelled')
        ),
        'ap_bill_invoice_no', (
          SELECT mb.invoice_no
          FROM money_kernel.bill_lines bl
          JOIN money_kernel.bills mb ON mb.id = bl.bill_id
          WHERE bl.source_entity IN ('public.pp_purchase_batches', 'pp_purchase_batches')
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
      WHERE bl.source_entity IN ('public.pp_purchase_batches', 'pp_purchase_batches')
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

CREATE OR REPLACE FUNCTION "public"."delete_pp_order_line_purchase_batch"(
    "p_tenant_id" bigint,
    "p_batch_id" bigint,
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
BEGIN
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
    AND l.deleted_at IS NULL
  FOR UPDATE;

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

  IF EXISTS (
       SELECT 1 FROM public.pp_origin_parcel_items opi
       WHERE opi.purchase_batch_id = p_batch_id
     )
     OR EXISTS (
       SELECT 1 FROM public.pp_shipment_line sl
       WHERE sl.purchase_batch_id = p_batch_id AND sl.deleted_at IS NULL
     )
     OR EXISTS (
       SELECT 1 FROM public.pp_uk_complaints c
       WHERE c.purchase_batch_id = p_batch_id AND c.status = 'open'
     )
     OR EXISTS (
       SELECT 1 FROM money_kernel.bill_lines bl
       WHERE bl.source_entity IN ('public.pp_purchase_batches', 'pp_purchase_batches')
         AND bl.source_id = p_batch_id::text
         AND bl.deleted_at IS NULL
     ) THEN
    RAISE EXCEPTION 'Cannot remove a batch that already has receipts, shipments, complaints, or bills' USING ERRCODE = '22023';
  END IF;

  UPDATE public.pp_purchase_batches
  SET deleted_at = now(),
      updated_at = now()
  WHERE id = p_batch_id
    AND tenant_id = p_tenant_id;

  PERFORM public._pp_sync_order_line_from_batches(p_tenant_id, v_batch.order_line_id);

  RETURN public._pp_order_line_purchase_batches_json(p_tenant_id, v_batch.order_line_id);
END;
$$;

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
      ON bl.source_entity IN ('public.pp_purchase_batches', 'pp_purchase_batches')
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
    ON bl.source_entity IN ('public.pp_purchase_batches', 'pp_purchase_batches')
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
          WHERE bl2.source_entity IN ('public.pp_purchase_batches', 'pp_purchase_batches')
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
            WHERE bl2.source_entity IN ('public.pp_purchase_batches', 'pp_purchase_batches')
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
