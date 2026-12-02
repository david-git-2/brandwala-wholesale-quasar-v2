-- Proxy Purchase AR Bill Groups (store_host + origin_order_number) and 1-active-bundle-per-bill guard

CREATE OR REPLACE FUNCTION public.rpc_add_bills_to_bundle(
  p_tenant_id bigint,
  p_bundle_id bigint,
  p_bill_ids  bigint[]
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_bundle          money_kernel.bill_bundles%ROWTYPE;
  v_bill            money_kernel.bills%ROWTYPE;
  v_bill_id         bigint;
  v_next_ord        integer;
  v_existing_bnd_no text;
BEGIN
  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  IF p_bill_ids IS NULL OR cardinality(p_bill_ids) = 0 THEN
    RAISE EXCEPTION 'invalid_arguments: at least one bill_id is required';
  END IF;

  SELECT * INTO v_bundle
  FROM money_kernel.bill_bundles bb
  WHERE bb.id = p_bundle_id AND bb.tenant_id = p_tenant_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: bill bundle %', p_bundle_id USING ERRCODE = 'P0002';
  END IF;

  IF v_bundle.status <> 'open' THEN
    RAISE EXCEPTION 'invalid_state: bundle % is % (must be open)', p_bundle_id, v_bundle.status;
  END IF;

  SELECT COALESCE(MAX(bi.sort_order), 0) INTO v_next_ord
  FROM money_kernel.bill_bundle_items bi
  WHERE bi.tenant_id = p_tenant_id AND bi.bundle_id = p_bundle_id;

  FOREACH v_bill_id IN ARRAY p_bill_ids
  LOOP
    SELECT * INTO v_bill
    FROM money_kernel.bills b
    WHERE b.id = v_bill_id AND b.tenant_id = p_tenant_id;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'not_found: bill %', v_bill_id USING ERRCODE = 'P0002';
    END IF;

    IF v_bill.status = 'voided' THEN
      RAISE EXCEPTION 'invalid_state: cannot staple voided bill %', v_bill_id;
    END IF;

    IF v_bundle.counterparty_profile_id IS NOT NULL
       AND v_bill.counterparty_profile_id IS DISTINCT FROM v_bundle.counterparty_profile_id THEN
      RAISE EXCEPTION 'invalid_arguments: bill % counterparty does not match bundle counterparty', v_bill_id;
    END IF;

    IF v_bill.currency_code IS DISTINCT FROM v_bundle.currency_code THEN
      RAISE EXCEPTION 'invalid_arguments: bill % currency (%) does not match bundle currency (%)',
        v_bill_id, v_bill.currency_code, v_bundle.currency_code;
    END IF;

    SELECT bb2.bundle_no INTO v_existing_bnd_no
    FROM money_kernel.bill_bundle_items bi2
    JOIN money_kernel.bill_bundles bb2
      ON bb2.id = bi2.bundle_id
      AND bb2.tenant_id = bi2.tenant_id
    WHERE bi2.tenant_id = p_tenant_id
      AND bi2.bill_id = v_bill_id
      AND bb2.status <> 'voided'
      AND bb2.id <> p_bundle_id
    LIMIT 1;

    IF v_existing_bnd_no IS NOT NULL THEN
      RAISE EXCEPTION 'invalid_state: bill % already belongs to active bundle %',
        v_bill_id, v_existing_bnd_no;
    END IF;

    v_next_ord := v_next_ord + 1;
    INSERT INTO money_kernel.bill_bundle_items (tenant_id, bundle_id, bill_id, sort_order)
    VALUES (p_tenant_id, p_bundle_id, v_bill_id, v_next_ord)
    ON CONFLICT (tenant_id, bundle_id, bill_id) DO NOTHING;
  END LOOP;

  UPDATE money_kernel.bill_bundles
  SET updated_at = now()
  WHERE id = p_bundle_id AND tenant_id = p_tenant_id;

  RETURN public.rpc_get_bill_bundle(p_tenant_id, p_bundle_id);
END;
$$;

CREATE OR REPLACE FUNCTION "public"."_pp_ap_bills_extras_summary"(
    "p_tenant_id" bigint,
    "p_customer_group_id" bigint,
    "p_line_ids" bigint[],
    "p_exclude_ar_bill_id" bigint DEFAULT NULL::bigint
) RETURNS "jsonb"
    LANGUAGE "sql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
  WITH target_ap_bills AS (
    SELECT DISTINCT b.id, b.invoice_no, b.status, b.currency_code, b.meta, b.created_at
    FROM money_kernel.bill_lines bl
    INNER JOIN money_kernel.bills b
      ON b.tenant_id = bl.tenant_id
      AND b.id = bl.bill_id
    WHERE bl.tenant_id = p_tenant_id
      AND bl.source_entity = 'public.pp_order_lines'
      AND bl.source_id = ANY(SELECT x::text FROM unnest(COALESCE(p_line_ids, ARRAY[]::bigint[])) AS x)
      AND b.kind = 'proxy_purchase_ap'
      AND b.status <> 'voided'
  ),
  ap_fees AS (
    SELECT
      bl.bill_id,
      COALESCE(SUM(bl.line_total) FILTER (WHERE bl.meta->>'kind' = 'store_shipping_fee'), 0) AS shipping_fee,
      COALESCE(SUM(bl.line_total) FILTER (WHERE bl.meta->>'kind' = 'store_tax_fee'), 0) AS tax_fee,
      COALESCE(SUM(bl.line_total) FILTER (WHERE bl.meta->>'kind' = 'store_other_fee'), 0) AS other_fee
    FROM money_kernel.bill_lines bl
    INNER JOIN target_ap_bills t ON t.id = bl.bill_id
    WHERE bl.tenant_id = p_tenant_id
    GROUP BY bl.bill_id
  ),
  ap_customers AS (
    SELECT
      bl.bill_id,
      COUNT(DISTINCT l.pp_customer_group_id)::int AS customer_count
    FROM money_kernel.bill_lines bl
    INNER JOIN target_ap_bills t ON t.id = bl.bill_id
    INNER JOIN public.pp_order_lines l
      ON l.tenant_id = bl.tenant_id
      AND l.id::text = bl.source_id
      AND l.deleted_at IS NULL
    WHERE bl.tenant_id = p_tenant_id
      AND bl.source_entity = 'public.pp_order_lines'
    GROUP BY bl.bill_id
  ),
  ar_billed AS (
    SELECT
      (alloc->>'ap_bill_id')::bigint AS ap_bill_id,
      COALESCE(SUM((alloc->>'amount')::numeric) FILTER (WHERE arbl.meta->>'kind' = 'store_shipping_fee'), 0) AS billed_shipping_fee,
      COALESCE(SUM((alloc->>'amount')::numeric) FILTER (WHERE arbl.meta->>'kind' = 'store_tax_fee'), 0) AS billed_tax_fee,
      COALESCE(SUM((alloc->>'amount')::numeric) FILTER (WHERE arbl.meta->>'kind' = 'store_other_fee'), 0) AS billed_other_fee
    FROM money_kernel.bills arb
    INNER JOIN money_kernel.bill_lines arbl
      ON arbl.tenant_id = arb.tenant_id
      AND arbl.bill_id = arb.id
    CROSS JOIN LATERAL jsonb_array_elements(COALESCE(arbl.meta->'ap_bill_allocations', '[]'::jsonb)) AS alloc
    WHERE arb.tenant_id = p_tenant_id
      AND arb.kind = 'proxy_purchase_ar'
      AND arb.status <> 'voided'
      AND (p_exclude_ar_bill_id IS NULL OR arb.id <> p_exclude_ar_bill_id)
      AND (p_customer_group_id IS NULL OR NULLIF(arb.meta->>'pp_customer_group_id', '')::bigint = p_customer_group_id)
      AND arbl.meta->>'kind' IN ('store_shipping_fee', 'store_tax_fee', 'store_other_fee')
      AND NULLIF(alloc->>'ap_bill_id', '') IS NOT NULL
    GROUP BY (alloc->>'ap_bill_id')::bigint
  ),
  target_group_key AS (
    SELECT
      COALESCE(p_customer_group_id, l.pp_customer_group_id)::text
        || '::' || COALESCE(NULLIF(btrim(public._pp_order_line_url_host(l.url)), ''), 'unknown')
        || '::' || COALESCE(NULLIF(btrim(l.origin_order_number), ''), 'NO_ORDER') AS group_key
    FROM public.pp_order_lines l
    WHERE l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL
      AND l.id = ANY(COALESCE(p_line_ids, ARRAY[]::bigint[]))
    ORDER BY l.id ASC
    LIMIT 1
  ),
  group_ar_count AS (
    SELECT COUNT(*)::int AS cnt
    FROM money_kernel.bills arb
    CROSS JOIN target_group_key gk
    WHERE arb.tenant_id = p_tenant_id
      AND arb.kind = 'proxy_purchase_ar'
      AND arb.status <> 'voided'
      AND (p_exclude_ar_bill_id IS NULL OR arb.id <> p_exclude_ar_bill_id)
      AND arb.meta->>'pp_ar_bill_group_key' = gk.group_key
  )
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'ap_bill_id', t.id,
        'invoice_no', t.invoice_no,
        'status', t.status,
        'currency_code', t.currency_code,
        'store_host', t.meta->>'pp_store_host',
        'customer_count', COALESCE(c.customer_count, 1),
        'existing_group_ar_bill_count', COALESCE((SELECT cnt FROM group_ar_count), 0),
        'shipping_fee', COALESCE(f.shipping_fee, 0),
        'tax_fee', COALESCE(f.tax_fee, 0),
        'other_fee', COALESCE(f.other_fee, 0),
        'billed_shipping_fee', COALESCE(b.billed_shipping_fee, 0),
        'billed_tax_fee', COALESCE(b.billed_tax_fee, 0),
        'billed_other_fee', COALESCE(b.billed_other_fee, 0),
        'remaining_shipping_fee', GREATEST(0, COALESCE(f.shipping_fee, 0) - COALESCE(b.billed_shipping_fee, 0)),
        'remaining_tax_fee', GREATEST(0, COALESCE(f.tax_fee, 0) - COALESCE(b.billed_tax_fee, 0)),
        'remaining_other_fee', GREATEST(0, COALESCE(f.other_fee, 0) - COALESCE(b.billed_other_fee, 0))
      )
      ORDER BY t.created_at ASC, t.id ASC
    ),
    '[]'::jsonb
  )
  FROM target_ap_bills t
  LEFT JOIN ap_fees f ON f.bill_id = t.id
  LEFT JOIN ap_customers c ON c.bill_id = t.id
  LEFT JOIN ar_billed b ON b.ap_bill_id = t.id;
$$;

CREATE OR REPLACE FUNCTION "public"."create_pp_ar_bill_from_lines"(
    "p_tenant_id" bigint,
    "p_line_ids" bigint[],
    "p_profit_pct" numeric,
    "p_books_exchange_rate" numeric,
    "p_note" "text" DEFAULT NULL::"text",
    "p_quantities" jsonb DEFAULT NULL::jsonb,
    "p_shipping_fee" numeric DEFAULT 0,
    "p_tax_fee" numeric DEFAULT 0,
    "p_other_fee" numeric DEFAULT 0,
    "p_apply_profit_on_fees" boolean DEFAULT false,
    "p_ap_fee_allocations" jsonb DEFAULT NULL::jsonb
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_line            public.pp_order_lines%ROWTYPE;
  v_customer_id     bigint;
  v_txn_ccy         text;
  v_from_profile    bigint;
  v_to_profile      bigint;
  v_customer_prof   bigint;
  v_profit          numeric;
  v_rate            numeric;
  v_shipping_fee    numeric;
  v_tax_fee         numeric;
  v_other_fee       numeric;
  v_lines_json      jsonb := '[]'::jsonb;
  v_qty             numeric;
  v_source_price    numeric;
  v_billed_src      numeric;
  v_unit_bdt        numeric;
  v_line_total      numeric;
  v_desc            text;
  v_note            text;
  v_payload         jsonb;
  v_result          jsonb;
  v_bill_id         bigint;
  v_idem            text;
  v_seen            int := 0;
  v_store_host      text;
  v_line_host       text;
  v_order_no        text;
  v_line_order_no   text;
  v_group_key       text;
  v_has_charges     boolean;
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

  v_profit := coalesce(p_profit_pct, 0);
  IF v_profit < 0 OR v_profit > 1000 THEN
    RAISE EXCEPTION 'invalid_arguments: profit_pct out of range';
  END IF;

  v_rate := coalesce(p_books_exchange_rate, 1);
  IF v_rate <= 0 THEN
    RAISE EXCEPTION 'invalid_arguments: books_exchange_rate must be positive';
  END IF;

  v_customer_id := NULL;
  v_txn_ccy := NULL;
  v_store_host := NULL;
  v_order_no := NULL;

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

    IF public._pp_order_line_ar_billable_qty(p_tenant_id, v_line.id) <= 0 THEN
      RAISE EXCEPTION 'invalid_state: line % has no local received quantity to bill', v_line.id;
    END IF;

    IF v_customer_id IS NULL THEN
      v_customer_id := v_line.pp_customer_group_id;
    ELSIF v_customer_id IS DISTINCT FROM v_line.pp_customer_group_id THEN
      RAISE EXCEPTION 'invalid_arguments: all lines must share the same customer group';
    END IF;

    v_line_host := COALESCE(NULLIF(btrim(public._pp_order_line_url_host(v_line.url)), ''), 'unknown');
    v_line_order_no := COALESCE(NULLIF(btrim(v_line.origin_order_number), ''), 'NO_ORDER');

    IF v_store_host IS NULL THEN
      v_store_host := v_line_host;
    ELSIF v_store_host IS DISTINCT FROM v_line_host THEN
      RAISE EXCEPTION 'invalid_arguments: all lines must share the same store';
    END IF;

    IF v_order_no IS NULL THEN
      v_order_no := v_line_order_no;
    ELSIF v_order_no IS DISTINCT FROM v_line_order_no THEN
      RAISE EXCEPTION 'invalid_arguments: all lines must share the same store order number';
    END IF;

    IF v_line.currency_code IS NULL OR btrim(v_line.currency_code) = '' THEN
      RAISE EXCEPTION 'invalid_state: line % has no currency_code', v_line.id;
    END IF;

    IF v_txn_ccy IS NULL THEN
      v_txn_ccy := upper(btrim(v_line.currency_code));
    ELSIF v_txn_ccy IS DISTINCT FROM upper(btrim(v_line.currency_code)) THEN
      RAISE EXCEPTION 'invalid_arguments: all lines must share the same currency';
    END IF;

    v_qty := COALESCE(
      NULLIF((p_quantities->>v_line.id::text)::numeric, NULL),
      public._pp_order_line_ar_billable_qty(p_tenant_id, v_line.id)
    );
    IF v_qty IS NULL OR v_qty <= 0 THEN
      RAISE EXCEPTION 'invalid_state: line % has no remaining billable quantity', v_line.id;
    END IF;

    v_source_price := coalesce(v_line.unit_price, 0);
    IF v_source_price <= 0 THEN
      RAISE EXCEPTION 'invalid_state: line % has no unit price', v_line.id;
    END IF;

    v_billed_src := round(v_source_price * (1 + v_profit / 100), 4);
    v_unit_bdt := round(v_billed_src * v_rate, 4);
    v_line_total := round(v_unit_bdt * v_qty, 0);

    v_desc := coalesce(
      nullif(btrim(v_line.product_name), ''),
      nullif(btrim(v_line.description), ''),
      nullif(btrim(v_line.url), ''),
      'Proxy purchase line'
    );

    v_lines_json := v_lines_json || jsonb_build_array(
      jsonb_build_object(
        'item_kind', 'charge',
        'description', v_desc,
        'quantity', v_qty,
        'unit_price', v_unit_bdt,
        'line_total', v_line_total,
        'source_entity', 'public.pp_order_lines',
        'source_id', v_line.id::text,
        'meta', jsonb_build_object(
          'pp_order_line_id', v_line.id,
          'url', v_line.url,
          'source_unit_price', v_source_price,
          'source_currency', v_txn_ccy,
          'billed_unit_source', v_billed_src,
          'profit_pct', v_profit,
          'books_exchange_rate', v_rate
        )
      )
    );
  END LOOP;

  IF v_seen <> cardinality(p_line_ids) THEN
    RAISE EXCEPTION 'invalid_arguments: one or more line ids not found';
  END IF;

  IF upper(v_txn_ccy) = 'BDT' AND v_rate <> 1 THEN
    v_rate := 1;
  END IF;

  v_lines_json := v_lines_json || public._pp_ar_store_extra_lines_json(
    v_shipping_fee,
    v_tax_fee,
    v_other_fee,
    v_txn_ccy,
    v_profit,
    p_apply_profit_on_fees,
    v_rate,
    p_ap_fee_allocations
  );

  SELECT g.profile_id INTO v_from_profile
  FROM public.pp_people_group g
  WHERE g.id = v_customer_id
    AND g.tenant_id = p_tenant_id
    AND g.deleted_at IS NULL
    AND g.type = 'customer';

  IF v_from_profile IS NULL THEN
    RAISE EXCEPTION 'invalid_state: customer group % has no profile', v_customer_id;
  END IF;

  v_to_profile := public._kernel_tenant_mirror_profile_id(p_tenant_id);
  IF v_to_profile IS NULL THEN
    RAISE EXCEPTION 'invalid_state: tenant self profile missing';
  END IF;

  v_customer_prof := v_from_profile;

  v_note := nullif(btrim(coalesce(p_note, '')), '');
  v_group_key := v_customer_id::text || '::' || COALESCE(v_store_host, 'unknown') || '::' || COALESCE(v_order_no, 'NO_ORDER');
  v_has_charges := (v_shipping_fee > 0 OR v_tax_fee > 0 OR v_other_fee > 0);

  v_idem := 'pp-ar-lines-' || p_tenant_id::text || '-'
    || md5(
      array_to_string(ARRAY(SELECT unnest(p_line_ids) ORDER BY 1), ',')
      || '-' || v_profit::text
      || '-' || v_rate::text
      || '-' || COALESCE(p_quantities::text, '{}')
      || '-' || v_shipping_fee::text
      || '-' || v_tax_fee::text
      || '-' || v_other_fee::text
    );

  v_payload := jsonb_build_object(
    'tenant_id', p_tenant_id,
    'kind', 'proxy_purchase_ar',
    'currency_code', 'BDT',
    'from_profile_id', v_from_profile,
    'to_profile_id', v_to_profile,
    'counterparty_profile_id', v_customer_prof,
    'source_type', 'proxy_purchase',
    'note', v_note,
    'idempotency_key', v_idem,
    'meta', jsonb_build_object(
      'profit_pct', v_profit,
      'books_exchange_rate', v_rate,
      'txn_currency_code', v_txn_ccy,
      'pp_customer_group_id', v_customer_id,
      'apply_profit_on_fees', COALESCE(p_apply_profit_on_fees, false),
      'pp_store_host', v_store_host,
      'pp_origin_order_number', v_order_no,
      'pp_ar_bill_group_key', v_group_key,
      'pp_is_group_charges_bill', v_has_charges
    ),
    'lines', v_lines_json
  );

  v_result := public.rpc_create_bill(v_payload);
  v_bill_id := nullif(v_result->>'bill_id', '')::bigint;

  IF v_bill_id IS NULL THEN
    RAISE EXCEPTION 'create_bill_failed: missing bill_id';
  END IF;

  UPDATE public.pp_order_lines l
  SET ar_bill_id = v_bill_id,
      received_qty = COALESCE(
        NULLIF((p_quantities->>l.id::text)::numeric, NULL),
        COALESCE(l.received_qty, l.placed_qty, l.needed_qty)
      ),
      updated_at = now()
  WHERE l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
    AND l.id = ANY(p_line_ids);

  RETURN v_result || jsonb_build_object(
    'line_ids', to_jsonb(p_line_ids),
    'pp_customer_group_id', v_customer_id,
    'profit_pct', v_profit,
    'books_exchange_rate', v_rate,
    'txn_currency_code', v_txn_ccy
  );
END;
$$;

CREATE OR REPLACE FUNCTION "public"."get_pp_ar_bill"(
    "p_tenant_id" bigint,
    "p_bill_id" bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_bill          money_kernel.bills;
  v_customer_id   bigint;
  v_txn_ccy       text;
  v_lines         jsonb;
  v_candidates    jsonb;
  v_meta          jsonb;
  v_bill_line_ids bigint[];
  v_rate          numeric;
  v_shipping_fee  numeric;
  v_tax_fee       numeric;
  v_other_fee     numeric;
  v_extras_summary jsonb;
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_bill
  FROM money_kernel.bills b
  WHERE b.id = p_bill_id
    AND b.tenant_id = p_tenant_id
    AND b.kind = 'proxy_purchase_ar';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: proxy purchase bill %', p_bill_id USING ERRCODE = 'P0002';
  END IF;

  v_meta := COALESCE(v_bill.meta, '{}'::jsonb);

  SELECT COALESCE(
    jsonb_agg(
      public._pp_order_line_to_json(l, ship.shipment_id, ship.shipment_status)
      || jsonb_build_object(
        'customer_group_name', cg.name,
        'supplier_group_name', sg.name,
        'request_number', req.request_number,
        'request_bucket_instructions', req.bucket_instructions,
        'ar_invoice_no', b2.invoice_no
      )
      ORDER BY l.id ASC
    ),
    '[]'::jsonb
  )
  INTO v_lines
  FROM public.pp_order_lines l
  LEFT JOIN LATERAL (
    SELECT s.id AS shipment_id, s.status::text AS shipment_status
    FROM public.pp_shipment_line sl
    INNER JOIN public.pp_shipment s
      ON s.id = sl.shipment_id
      AND s.tenant_id = l.tenant_id
      AND s.deleted_at IS NULL
    WHERE sl.tenant_id = l.tenant_id
      AND sl.order_line_id = l.id
      AND sl.deleted_at IS NULL
    ORDER BY s.created_at DESC, s.id DESC
    LIMIT 1
  ) ship ON true
  LEFT JOIN public.pp_people_group cg ON cg.id = l.pp_customer_group_id AND cg.deleted_at IS NULL
  LEFT JOIN public.pp_people_group sg ON sg.id = l.pp_supplier_group_id AND sg.deleted_at IS NULL
  LEFT JOIN public.pp_purchase_requests req
    ON req.id = l.purchase_request_id
    AND req.tenant_id = p_tenant_id
    AND req.deleted_at IS NULL
  LEFT JOIN money_kernel.bills b2
    ON b2.id = l.ar_bill_id
    AND b2.tenant_id = p_tenant_id
  WHERE l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
    AND l.ar_bill_id = p_bill_id;

  SELECT l.pp_customer_group_id, upper(btrim(l.currency_code))
  INTO v_customer_id, v_txn_ccy
  FROM public.pp_order_lines l
  WHERE l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
    AND l.ar_bill_id = p_bill_id
  ORDER BY l.id
  LIMIT 1;

  IF v_customer_id IS NULL THEN
    v_customer_id := nullif(v_meta->>'pp_customer_group_id', '')::bigint;
  END IF;
  IF v_txn_ccy IS NULL OR btrim(v_txn_ccy) = '' THEN
    v_txn_ccy := upper(btrim(v_meta->>'txn_currency_code'));
  END IF;

  IF v_customer_id IS NOT NULL AND v_txn_ccy IS NOT NULL AND btrim(v_txn_ccy) <> '' THEN
    SELECT COALESCE(
      jsonb_agg(
        public._pp_order_line_to_json(l, ship.shipment_id, ship.shipment_status)
        || jsonb_build_object(
          'customer_group_name', cg.name,
          'supplier_group_name', sg.name,
          'request_number', req.request_number,
          'request_bucket_instructions', req.bucket_instructions,
          'ar_invoice_no', NULL
        )
        ORDER BY l.id ASC
      ),
      '[]'::jsonb
    )
    INTO v_candidates
    FROM public.pp_order_lines l
    LEFT JOIN LATERAL (
      SELECT s.id AS shipment_id, s.status::text AS shipment_status
      FROM public.pp_shipment_line sl
      INNER JOIN public.pp_shipment s
        ON s.id = sl.shipment_id
        AND s.tenant_id = l.tenant_id
        AND s.deleted_at IS NULL
      WHERE sl.tenant_id = l.tenant_id
        AND sl.order_line_id = l.id
        AND sl.deleted_at IS NULL
      ORDER BY s.created_at DESC, s.id DESC
      LIMIT 1
    ) ship ON true
    LEFT JOIN public.pp_people_group cg ON cg.id = l.pp_customer_group_id AND cg.deleted_at IS NULL
    LEFT JOIN public.pp_people_group sg ON sg.id = l.pp_supplier_group_id AND sg.deleted_at IS NULL
    LEFT JOIN public.pp_purchase_requests req
      ON req.id = l.purchase_request_id
      AND req.tenant_id = p_tenant_id
      AND req.deleted_at IS NULL
    WHERE l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL
      AND public._pp_order_line_ar_billable_qty(p_tenant_id, l.id) > 0
      AND (l.ar_bill_id IS NULL OR l.ar_bill_id = p_bill_id)
      AND l.pp_customer_group_id = v_customer_id
      AND upper(btrim(l.currency_code)) = v_txn_ccy;
  ELSE
    v_candidates := '[]'::jsonb;
  END IF;

  v_rate := COALESCE(NULLIF(v_meta->>'books_exchange_rate', '')::numeric, 1);

  SELECT COALESCE(array_agg(l.id), ARRAY[]::bigint[])
  INTO v_bill_line_ids
  FROM public.pp_order_lines l
  WHERE l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
    AND l.ar_bill_id = p_bill_id;

  SELECT
    COALESCE(SUM(COALESCE(NULLIF(bl.meta->>'source_amount', '')::numeric, CASE WHEN v_rate > 0 THEN bl.line_total / v_rate ELSE 0 END)) FILTER (WHERE bl.meta->>'kind' = 'store_shipping_fee'), 0),
    COALESCE(SUM(COALESCE(NULLIF(bl.meta->>'source_amount', '')::numeric, CASE WHEN v_rate > 0 THEN bl.line_total / v_rate ELSE 0 END)) FILTER (WHERE bl.meta->>'kind' = 'store_tax_fee'), 0),
    COALESCE(SUM(COALESCE(NULLIF(bl.meta->>'source_amount', '')::numeric, CASE WHEN v_rate > 0 THEN bl.line_total / v_rate ELSE 0 END)) FILTER (WHERE bl.meta->>'kind' = 'store_other_fee'), 0)
  INTO v_shipping_fee, v_tax_fee, v_other_fee
  FROM money_kernel.bill_lines bl
  WHERE bl.tenant_id = p_tenant_id
    AND bl.bill_id = v_bill.id;

  v_extras_summary := public._pp_ap_bills_extras_summary(
    p_tenant_id,
    v_customer_id,
    v_bill_line_ids,
    p_bill_id
  );

  RETURN jsonb_build_object(
    'bill', jsonb_build_object(
      'bill_id', v_bill.id,
      'invoice_no', v_bill.invoice_no,
      'status', v_bill.status,
      'currency_code', v_bill.currency_code,
      'note', v_bill.note,
      'invoice_date', v_bill.invoice_date,
      'due_date', v_bill.due_date,
      'total_amount', v_bill.total_amount,
      'due_amount', v_bill.due_amount,
      'profit_pct', (v_meta->>'profit_pct')::numeric,
      'books_exchange_rate', (v_meta->>'books_exchange_rate')::numeric,
      'txn_currency_code', v_meta->>'txn_currency_code',
      'shipping_fee', v_shipping_fee,
      'tax_fee', v_tax_fee,
      'other_fee', v_other_fee,
      'apply_profit_on_fees', COALESCE((v_meta->>'apply_profit_on_fees')::boolean, false),
      'pp_store_host', v_meta->>'pp_store_host',
      'pp_origin_order_number', v_meta->>'pp_origin_order_number',
      'pp_ar_bill_group_key', v_meta->>'pp_ar_bill_group_key',
      'pp_is_group_charges_bill', COALESCE((v_meta->>'pp_is_group_charges_bill')::boolean, false)
    ),
    'lines', v_lines,
    'candidates', v_candidates,
    'ap_extras_summary', v_extras_summary
  );
END;
$$;

CREATE OR REPLACE FUNCTION "public"."list_pp_ar_bills"(
    "p_tenant_id" bigint,
    "p_customer_group_id" bigint DEFAULT NULL::bigint,
    "p_status_bucket" "text" DEFAULT NULL::"text",
    "p_kind" "text" DEFAULT 'proxy_purchase_ar'::"text",
    "p_limit" integer DEFAULT 100
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_limit integer;
  v_bucket text;
  v_kind text;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  v_limit := greatest(1, least(COALESCE(p_limit, 100), 500));
  v_bucket := nullif(lower(btrim(COALESCE(p_status_bucket, ''))), '');
  v_kind := nullif(lower(btrim(COALESCE(p_kind, 'proxy_purchase_ar'))), '');

  IF v_bucket IS NOT NULL AND v_bucket NOT IN ('draft', 'issued', 'paid') THEN
    RAISE EXCEPTION 'invalid_arguments: status_bucket must be draft, issued, paid, or null';
  END IF;

  IF v_kind IS NOT NULL AND v_kind NOT IN ('all', 'proxy_purchase_ar', 'proxy_purchase_ar_cargo') THEN
    RAISE EXCEPTION 'invalid_arguments: p_kind must be all, proxy_purchase_ar, or proxy_purchase_ar_cargo';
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
          'meta', b.meta,
          'counterparty_profile_id', b.counterparty_profile_id,
          'pp_customer_group_id', COALESCE(
            nullif(b.meta->>'pp_customer_group_id', '')::bigint,
            cg.id
          ),
          'customer_group_name', cg.name,
          'pp_store_host', b.meta->>'pp_store_host',
          'pp_origin_order_number', b.meta->>'pp_origin_order_number',
          'pp_ar_bill_group_key', b.meta->>'pp_ar_bill_group_key',
          'pp_is_group_charges_bill', COALESCE((b.meta->>'pp_is_group_charges_bill')::boolean, false),
          'bundles', COALESCE(bnd.bundles, '[]'::jsonb),
          'created_at', b.created_at,
          'updated_at', b.updated_at
        ) AS row_json
      FROM money_kernel.bills b
      LEFT JOIN public.pp_people_group cg
        ON cg.tenant_id = b.tenant_id
        AND cg.type = 'customer'
        AND cg.deleted_at IS NULL
        AND (
          cg.id = nullif(b.meta->>'pp_customer_group_id', '')::bigint
          OR (
            nullif(b.meta->>'pp_customer_group_id', '') IS NULL
            AND cg.profile_id = b.counterparty_profile_id
          )
        )
      LEFT JOIN LATERAL (
        SELECT COALESCE(
          jsonb_agg(
            jsonb_build_object(
              'bundle_id', bb.id,
              'bundle_no', bb.bundle_no,
              'title', bb.title,
              'status', bb.status
            )
            ORDER BY bb.id DESC
          ),
          '[]'::jsonb
        ) AS bundles
        FROM money_kernel.bill_bundle_items bi
        JOIN money_kernel.bill_bundles bb
          ON bb.id = bi.bundle_id
          AND bb.tenant_id = bi.tenant_id
          AND bb.status <> 'voided'
        WHERE bi.tenant_id = b.tenant_id
          AND bi.bill_id = b.id
      ) bnd ON true
      WHERE b.tenant_id = p_tenant_id
        AND b.status <> 'voided'
        AND (
          (v_kind = 'all' AND b.kind IN ('proxy_purchase_ar', 'proxy_purchase_ar_cargo'))
          OR (v_kind <> 'all' AND b.kind = v_kind)
        )
        AND (
          p_customer_group_id IS NULL
          OR nullif(b.meta->>'pp_customer_group_id', '')::bigint = p_customer_group_id
          OR cg.id = p_customer_group_id
        )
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

