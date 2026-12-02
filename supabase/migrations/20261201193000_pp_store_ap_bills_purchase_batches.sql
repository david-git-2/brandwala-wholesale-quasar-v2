-- MVP 2.4: Store AP Bills (Source Currency)
-- Updates create_pp_ap_bill_from_lines, update_pp_ap_bill_draft, and list_pp_ap_bills
-- to link bill_lines to pp_purchase_batches (source_entity = 'pp_purchase_batches'),
-- group strictly by (pp_supplier_group_id, store_host, origin_order_number),
-- use web_purchase_price, and include 1st-bill store extras once per group.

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
        'source_entity', CASE WHEN v_batch.id IS NOT NULL THEN 'pp_purchase_batches' ELSE 'public.pp_order_lines' END,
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

-- Update list_pp_ap_bills to include origin_order_number and pp_supplier_group_id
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
