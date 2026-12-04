-- Store AP bill lines use purchase-batch web_purchase_price (case study).
-- Draft bills also pick up batch price changes via widened line matching.


CREATE OR REPLACE FUNCTION "public"."_pp_sync_web_price_to_line_and_draft_ap_bill"(
    "p_tenant_id" bigint,
    "p_order_line_id" bigint,
    "p_batch_id" bigint,
    "p_web_purchase_price" numeric
) RETURNS void
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_bill_ids bigint[];
BEGIN
  IF p_web_purchase_price IS NULL OR p_web_purchase_price < 0 THEN
    RETURN;
  END IF;

  WITH updated_lines AS (
    UPDATE money_kernel.bill_lines bl
    SET unit_price = p_web_purchase_price,
        line_total = round(bl.quantity * p_web_purchase_price, 2)
    FROM money_kernel.bills mb
    WHERE mb.id = bl.bill_id
      AND mb.tenant_id = p_tenant_id
      AND mb.kind = 'proxy_purchase_ap'
      AND mb.status = 'draft'
      AND COALESCE(bl.item_kind, 'charge') = 'charge'
      AND COALESCE(bl.meta->>'kind', '') NOT IN ('store_shipping_fee', 'store_tax_fee', 'store_other_fee')
      AND (
        (
          bl.source_entity IN ('public.pp_purchase_batches', 'pp_purchase_batches')
          AND bl.source_id = p_batch_id::text
        )
        OR (
          bl.source_entity IN ('public.pp_order_lines', 'pp_order_lines')
          AND bl.source_id = p_order_line_id::text
        )
        OR (bl.meta->>'pp_purchase_batch_id') = p_batch_id::text
        OR (bl.meta->>'pp_order_line_id') = p_order_line_id::text
      )
      AND (
        bl.unit_price IS DISTINCT FROM p_web_purchase_price
        OR bl.line_total IS DISTINCT FROM round(bl.quantity * p_web_purchase_price, 2)
      )
    RETURNING bl.bill_id
  )
  SELECT COALESCE(array_agg(DISTINCT bill_id), ARRAY[]::bigint[])
  INTO v_bill_ids
  FROM updated_lines;

  IF v_bill_ids IS NULL OR cardinality(v_bill_ids) = 0 THEN
    RETURN;
  END IF;

  UPDATE money_kernel.bills mb
  SET total_amount = s.total,
      due_amount = s.total - mb.paid_amount - mb.written_off_amount,
      updated_at = now()
  FROM (
    SELECT bl.bill_id, COALESCE(SUM(bl.line_total), 0) AS total
    FROM money_kernel.bill_lines bl
    WHERE bl.bill_id = ANY(v_bill_ids)
    GROUP BY bl.bill_id
  ) s
  WHERE mb.id = s.bill_id
    AND mb.status = 'draft'
    AND mb.tenant_id = p_tenant_id;
END;
$$;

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

    v_origin_order := NULLIF(btrim(COALESCE(v_line.origin_order_number, '')), '');
    SELECT * INTO v_batch
    FROM public.pp_purchase_batches b
    WHERE b.tenant_id = p_tenant_id
      AND b.order_line_id = v_line.id
      AND b.deleted_at IS NULL
      AND (v_origin_order IS NULL OR b.origin_order_number = v_origin_order)
    ORDER BY b.id DESC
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

    v_price := COALESCE(v_web_price, v_batch.web_purchase_price);
    IF v_price IS NULL OR v_price <= 0 THEN
      RAISE EXCEPTION 'invalid_state: line % has no checkout web_purchase_price on a purchase batch', v_line.id;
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
      'pp_store_host', v_url_host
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
      updated_at = now()
  WHERE l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
    AND l.id = ANY(p_line_ids);

  RETURN v_result || jsonb_build_object(
    'line_ids', to_jsonb(p_line_ids),
    'pp_supplier_group_id', v_supplier_id,
    'store_host', v_url_host
  );
END;
$$;

CREATE OR REPLACE FUNCTION "public"."update_pp_ap_bill_draft"(
    "p_tenant_id" bigint,
    "p_bill_id" bigint,
    "p_line_ids" bigint[],
    "p_currency_code" "text",
    "p_note" "text" DEFAULT NULL::"text",
    "p_invoice_date" "date" DEFAULT NULL::"date",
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
  v_bill          money_kernel.bills;
  v_line          public.pp_order_lines%ROWTYPE;
  v_batch         public.pp_purchase_batches%ROWTYPE;
  v_supplier_id   bigint;
  v_url_host      text;
  v_origin_order  text;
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

  SELECT * INTO v_bill
  FROM money_kernel.bills b
  WHERE b.id = p_bill_id
    AND b.tenant_id = p_tenant_id
    AND b.kind = 'proxy_purchase_ap'
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: proxy purchase bill %', p_bill_id USING ERRCODE = 'P0002';
  END IF;

  IF v_bill.status <> 'draft' THEN
    RAISE EXCEPTION 'invalid_state: only draft bills can be updated (got %)', v_bill.status;
  END IF;

  v_currency := upper(btrim(COALESCE(p_currency_code, v_bill.currency_code, 'BDT')));
  IF NOT EXISTS (SELECT 1 FROM public.global_currencies c WHERE c.code = v_currency) THEN
    RAISE EXCEPTION 'invalid_arguments: currency % not in global_currencies', v_currency;
  END IF;

  v_supplier_id := NULL;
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

    IF v_line.bill_id IS NOT NULL AND v_line.bill_id IS DISTINCT FROM p_bill_id THEN
      RAISE EXCEPTION 'invalid_state: line % already has bill %', v_line.id, v_line.bill_id;
    END IF;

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

    v_origin_order := NULLIF(btrim(COALESCE(v_line.origin_order_number, '')), '');
    SELECT * INTO v_batch
    FROM public.pp_purchase_batches b
    WHERE b.tenant_id = p_tenant_id
      AND b.order_line_id = v_line.id
      AND b.deleted_at IS NULL
      AND (v_origin_order IS NULL OR b.origin_order_number = v_origin_order)
    ORDER BY b.id DESC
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

    v_price := COALESCE(v_web_price, v_batch.web_purchase_price);
    IF v_price IS NULL OR v_price <= 0 THEN
      RAISE EXCEPTION 'invalid_state: line % has no checkout web_purchase_price on a purchase batch', v_line.id;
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

  v_lines_json := v_lines_json || public._pp_ap_store_extra_lines_json(
    v_shipping_fee,
    v_tax_fee,
    v_other_fee,
    v_url_host
  );

  UPDATE public.pp_order_lines l
  SET placed_qty = COALESCE(
        NULLIF((p_quantities->>l.id::text)::numeric, NULL),
        COALESCE(l.placed_qty, l.needed_qty)
      ),
      updated_at = now()
  WHERE l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
    AND l.id = ANY(p_line_ids);

  v_note := COALESCE(
    NULLIF(btrim(p_note), ''),
    v_bill.note,
    NULLIF(btrim(v_url_host), '')
  )::text;

  v_payload := jsonb_build_object(
    'currency_code', v_currency,
    'note', v_note,
    'invoice_date', COALESCE(p_invoice_date, v_bill.invoice_date),
    'meta', COALESCE(v_bill.meta, '{}'::jsonb) || jsonb_build_object(
      'pp_supplier_group_id', v_supplier_id,
      'pp_store_host', v_url_host
    ),
    'lines', v_lines_json
  );

  v_result := public.rpc_update_draft_bill_v2(p_tenant_id, p_bill_id, v_payload);

  RETURN v_result || jsonb_build_object(
    'line_ids', to_jsonb(p_line_ids),
    'pp_supplier_group_id', v_supplier_id,
    'store_host', v_url_host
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

