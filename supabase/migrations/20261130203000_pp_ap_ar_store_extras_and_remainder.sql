-- AP store extra fees (shipping, tax, other), AR store extra fees with BDT conversion,
-- and per-(customer, ap_bill) remainder tracking via money_kernel.bill_lines.meta.

DROP FUNCTION IF EXISTS "public"."create_pp_ap_bill_from_lines"(bigint, bigint[], text, text, jsonb, jsonb, numeric);
DROP FUNCTION IF EXISTS "public"."update_pp_ap_bill_draft"(bigint, bigint, bigint[], text, text, date, jsonb, jsonb, numeric);
DROP FUNCTION IF EXISTS "public"."create_pp_ar_bill_from_lines"(bigint, bigint[], numeric, numeric, text, jsonb);
DROP FUNCTION IF EXISTS "public"."update_pp_ar_bill_draft"(bigint, bigint, bigint[], numeric, numeric, text, date, jsonb);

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

ALTER FUNCTION "public"."_pp_ap_bills_extras_summary"(bigint, bigint, bigint[], bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."get_pp_ar_ap_extras_summary"(
    "p_tenant_id" bigint,
    "p_customer_group_id" bigint,
    "p_line_ids" bigint[],
    "p_exclude_ar_bill_id" bigint DEFAULT NULL::bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  RETURN public._pp_ap_bills_extras_summary(
    p_tenant_id,
    p_customer_group_id,
    p_line_ids,
    p_exclude_ar_bill_id
  );
END;
$$;

ALTER FUNCTION "public"."get_pp_ar_ap_extras_summary"(bigint, bigint, bigint[], bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."create_pp_ap_bill_from_lines"(
    "p_tenant_id" bigint,
    "p_line_ids" bigint[],
    "p_currency_code" "text",
    "p_note" "text" DEFAULT NULL::"text",
    "p_quantities" jsonb DEFAULT NULL::jsonb,
    "p_web_purchase_prices" jsonb DEFAULT NULL::jsonb,
    "p_shipping_fee" numeric DEFAULT 0,
    "p_tax_fee" numeric DEFAULT 0,
    "p_other_fee" numeric DEFAULT 0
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
    ),
    'lines', v_lines_json
  );

  v_result := public.rpc_create_bill(v_payload);
  v_bill_id := NULLIF(v_result->>'bill_id', '')::bigint;

  IF v_bill_id IS NULL THEN
    RAISE EXCEPTION 'create_bill_failed: missing bill_id';
  END IF;

  UPDATE public.pp_order_lines l
  SET bill_id = v_bill_id,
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
    'store_host', v_url_host
  );
END;
$$;

ALTER FUNCTION "public"."create_pp_ap_bill_from_lines"(
  "p_tenant_id" bigint,
  "p_line_ids" bigint[],
  "p_currency_code" "text",
  "p_note" "text",
  "p_quantities" jsonb,
  "p_web_purchase_prices" jsonb,
  "p_shipping_fee" numeric,
  "p_tax_fee" numeric,
  "p_other_fee" numeric
) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_ap_store_extra_lines_json"(
    "p_shipping_fee" numeric,
    "p_tax_fee" numeric,
    "p_other_fee" numeric,
    "p_store_host" "text"
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    IMMUTABLE
    AS $$
DECLARE
  v_out jsonb := '[]'::jsonb;
  v_items jsonb;
  v_item jsonb;
BEGIN
  v_items := jsonb_build_array(
    jsonb_build_object('amount', COALESCE(p_shipping_fee, 0), 'desc', 'Store shipping fee', 'kind', 'store_shipping_fee'),
    jsonb_build_object('amount', COALESCE(p_tax_fee, 0), 'desc', 'Store tax / VAT', 'kind', 'store_tax_fee'),
    jsonb_build_object('amount', COALESCE(p_other_fee, 0), 'desc', 'Store other fee', 'kind', 'store_other_fee')
  );

  FOR v_item IN SELECT * FROM jsonb_array_elements(v_items)
  LOOP
    IF (v_item->>'amount')::numeric > 0 THEN
      v_out := v_out || jsonb_build_array(
        jsonb_build_object(
          'item_kind', 'charge',
          'description', v_item->>'desc',
          'quantity', 1,
          'unit_price', round((v_item->>'amount')::numeric, 2),
          'line_total', round((v_item->>'amount')::numeric, 2),
          'meta', jsonb_build_object(
            'kind', v_item->>'kind',
            'pp_store_host', p_store_host
          )
        )
      );
    END IF;
  END LOOP;

  RETURN v_out;
END;
$$;

ALTER FUNCTION "public"."_pp_ap_store_extra_lines_json"(numeric, numeric, numeric, text) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_ar_store_extra_lines_json"(
    "p_shipping_fee" numeric,
    "p_tax_fee" numeric,
    "p_other_fee" numeric,
    "p_txn_ccy" "text",
    "p_profit_pct" numeric,
    "p_apply_profit_on_fees" boolean,
    "p_books_exchange_rate" numeric,
    "p_ap_fee_allocations" jsonb DEFAULT NULL::jsonb
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    IMMUTABLE
    AS $$
DECLARE
  v_out jsonb := '[]'::jsonb;
  v_items jsonb;
  v_item jsonb;
  v_src_amt numeric;
  v_eff_profit numeric;
  v_billed_src numeric;
  v_unit_bdt numeric;
  v_line_total numeric;
  v_alloc_key text;
  v_allocs jsonb;
BEGIN
  v_eff_profit := CASE WHEN COALESCE(p_apply_profit_on_fees, false) THEN COALESCE(p_profit_pct, 0) ELSE 0 END;

  v_items := jsonb_build_array(
    jsonb_build_object('amount', COALESCE(p_shipping_fee, 0), 'desc', 'Store shipping fee', 'kind', 'store_shipping_fee', 'alloc_key', 'shipping_fee'),
    jsonb_build_object('amount', COALESCE(p_tax_fee, 0), 'desc', 'Store tax / VAT', 'kind', 'store_tax_fee', 'alloc_key', 'tax_fee'),
    jsonb_build_object('amount', COALESCE(p_other_fee, 0), 'desc', 'Store other fee', 'kind', 'store_other_fee', 'alloc_key', 'other_fee')
  );

  FOR v_item IN SELECT * FROM jsonb_array_elements(v_items)
  LOOP
    v_src_amt := (v_item->>'amount')::numeric;
    IF v_src_amt > 0 THEN
      v_billed_src := round(v_src_amt * (1 + v_eff_profit / 100), 4);
      v_unit_bdt := round(v_billed_src * p_books_exchange_rate, 4);
      v_line_total := round(v_unit_bdt, 0);
      v_alloc_key := v_item->>'alloc_key';

      SELECT COALESCE(
        jsonb_agg(
          jsonb_build_object(
            'ap_bill_id', (a->>'ap_bill_id')::bigint,
            'amount', round((a->>v_alloc_key)::numeric, 4)
          )
        ),
        '[]'::jsonb
      )
      INTO v_allocs
      FROM jsonb_array_elements(COALESCE(p_ap_fee_allocations, '[]'::jsonb)) AS a
      WHERE NULLIF(a->>'ap_bill_id', '') IS NOT NULL
        AND COALESCE((a->>v_alloc_key)::numeric, 0) > 0;

      v_out := v_out || jsonb_build_array(
        jsonb_build_object(
          'item_kind', 'charge',
          'description', v_item->>'desc',
          'quantity', 1,
          'unit_price', v_unit_bdt,
          'line_total', v_line_total,
          'meta', jsonb_build_object(
            'kind', v_item->>'kind',
            'source_currency', p_txn_ccy,
            'source_amount', round(v_src_amt, 4),
            'apply_profit_pct', COALESCE(p_apply_profit_on_fees, false),
            'profit_pct', v_eff_profit,
            'books_exchange_rate', p_books_exchange_rate,
            'ap_bill_allocations', COALESCE(v_allocs, '[]'::jsonb)
          )
        )
      );
    END IF;
  END LOOP;

  RETURN v_out;
END;
$$;

ALTER FUNCTION "public"."_pp_ar_store_extra_lines_json"(numeric, numeric, numeric, text, numeric, boolean, numeric, jsonb) OWNER TO "postgres";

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

  v_idem := 'pp-ar-lines-' || p_tenant_id::text || '-'
    || md5(array_to_string(ARRAY(SELECT unnest(p_line_ids) ORDER BY 1), ',') || '-' || v_profit::text || '-' || v_rate::text);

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
      'apply_profit_on_fees', COALESCE(p_apply_profit_on_fees, false)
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

ALTER FUNCTION "public"."create_pp_ar_bill_from_lines"(
  "p_tenant_id" bigint,
  "p_line_ids" bigint[],
  "p_profit_pct" numeric,
  "p_books_exchange_rate" numeric,
  "p_note" text,
  "p_quantities" jsonb,
  "p_shipping_fee" numeric,
  "p_tax_fee" numeric,
  "p_other_fee" numeric,
  "p_apply_profit_on_fees" boolean,
  "p_ap_fee_allocations" jsonb
) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."get_pp_ap_bill"(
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
  v_supplier_id   bigint;
  v_url_host      text;
  v_lines         jsonb;
  v_candidates    jsonb;
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_bill
  FROM money_kernel.bills b
  WHERE b.id = p_bill_id
    AND b.tenant_id = p_tenant_id
    AND b.kind = 'proxy_purchase_ap';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: proxy purchase bill %', p_bill_id USING ERRCODE = 'P0002';
  END IF;

  SELECT COALESCE(
    jsonb_agg(
      public._pp_order_line_to_json(l, ship.shipment_id, ship.shipment_status)
      || jsonb_build_object(
        'customer_group_name', cg.name,
        'supplier_group_name', sg.name,
        'request_number', req.request_number,
        'request_bucket_instructions', req.bucket_instructions,
        'invoice_no', b2.invoice_no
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
    ON b2.id = l.bill_id
    AND b2.tenant_id = p_tenant_id
  WHERE l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
    AND l.bill_id = p_bill_id;

  SELECT l.pp_supplier_group_id, public._pp_order_line_url_host(l.url)
  INTO v_supplier_id, v_url_host
  FROM public.pp_order_lines l
  WHERE l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
    AND l.bill_id = p_bill_id
  ORDER BY l.id
  LIMIT 1;

  IF v_supplier_id IS NOT NULL AND v_url_host IS NOT NULL THEN
    SELECT COALESCE(
      jsonb_agg(
        public._pp_order_line_to_json(l, ship.shipment_id, ship.shipment_status)
        || jsonb_build_object(
          'customer_group_name', cg.name,
          'supplier_group_name', sg.name,
          'request_number', req.request_number,
          'request_bucket_instructions', req.bucket_instructions,
          'invoice_no', NULL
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
      AND public._pp_order_line_ap_billable_qty(p_tenant_id, l.id) > 0
      AND (l.bill_id IS NULL OR l.bill_id = p_bill_id)
      AND l.pp_supplier_group_id = v_supplier_id
      AND public._pp_order_line_url_host(l.url) = v_url_host;
  ELSE
    v_candidates := '[]'::jsonb;
  END IF;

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
      'store_host', v_bill.meta->>'pp_store_host',
      'pp_supplier_group_id', NULLIF(v_bill.meta->>'pp_supplier_group_id', '')::bigint,
      'shipping_fee', COALESCE((
        SELECT SUM(bl.line_total)
        FROM money_kernel.bill_lines bl
        WHERE bl.bill_id = v_bill.id
          AND bl.meta->>'kind' = 'store_shipping_fee'
      ), 0),
      'tax_fee', COALESCE((
        SELECT SUM(bl.line_total)
        FROM money_kernel.bill_lines bl
        WHERE bl.bill_id = v_bill.id
          AND bl.meta->>'kind' = 'store_tax_fee'
      ), 0),
      'other_fee', COALESCE((
        SELECT SUM(bl.line_total)
        FROM money_kernel.bill_lines bl
        WHERE bl.bill_id = v_bill.id
          AND bl.meta->>'kind' = 'store_other_fee'
      ), 0)
    ),
    'lines', v_lines,
    'candidates', v_candidates
  );
END;
$$;

ALTER FUNCTION "public"."get_pp_ap_bill"("p_tenant_id" bigint, "p_bill_id" bigint) OWNER TO "postgres";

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
    "p_other_fee" numeric DEFAULT 0
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_bill          money_kernel.bills;
  v_line          public.pp_order_lines%ROWTYPE;
  v_supplier_id   bigint;
  v_url_host      text;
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

  v_lines_json := v_lines_json || public._pp_ap_store_extra_lines_json(
    v_shipping_fee,
    v_tax_fee,
    v_other_fee,
    v_url_host
  );

  UPDATE public.pp_order_lines l
  SET bill_id = NULL,
      updated_at = now()
  WHERE l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
    AND l.bill_id = p_bill_id
    AND NOT (l.id = ANY(p_line_ids));

  UPDATE public.pp_order_lines l
  SET bill_id = p_bill_id,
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

ALTER FUNCTION "public"."update_pp_ap_bill_draft"(
  "p_tenant_id" bigint,
  "p_bill_id" bigint,
  "p_line_ids" bigint[],
  "p_currency_code" text,
  "p_note" text,
  "p_invoice_date" date,
  "p_quantities" jsonb,
  "p_web_purchase_prices" jsonb,
  "p_shipping_fee" numeric,
  "p_tax_fee" numeric,
  "p_other_fee" numeric
) OWNER TO "postgres";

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
      'apply_profit_on_fees', COALESCE((v_meta->>'apply_profit_on_fees')::boolean, false)
    ),
    'lines', v_lines,
    'candidates', v_candidates,
    'ap_extras_summary', v_extras_summary
  );
END;
$$;

ALTER FUNCTION "public"."get_pp_ar_bill"("p_tenant_id" bigint, "p_bill_id" bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."update_pp_ar_bill_draft"(
    "p_tenant_id" bigint,
    "p_bill_id" bigint,
    "p_line_ids" bigint[],
    "p_profit_pct" numeric,
    "p_books_exchange_rate" numeric,
    "p_note" "text" DEFAULT NULL::"text",
    "p_invoice_date" "date" DEFAULT NULL::"date",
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
  v_bill            money_kernel.bills;
  v_line            public.pp_order_lines%ROWTYPE;
  v_customer_id     bigint;
  v_txn_ccy         text;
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
  v_seen            int := 0;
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

  SELECT * INTO v_bill
  FROM money_kernel.bills b
  WHERE b.id = p_bill_id
    AND b.tenant_id = p_tenant_id
    AND b.kind = 'proxy_purchase_ar'
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: proxy purchase bill %', p_bill_id USING ERRCODE = 'P0002';
  END IF;

  IF v_bill.status <> 'draft' THEN
    RAISE EXCEPTION 'invalid_state: only draft bills can be updated (got %)', v_bill.status;
  END IF;

  v_customer_id := NULL;
  v_txn_ccy := NULL;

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

    IF v_line.ar_bill_id IS NOT NULL AND v_line.ar_bill_id IS DISTINCT FROM p_bill_id THEN
      RAISE EXCEPTION 'invalid_state: line % already has AR bill %', v_line.id, v_line.ar_bill_id;
    END IF;

    IF public._pp_order_line_ar_billable_qty(p_tenant_id, v_line.id) <= 0 THEN
      RAISE EXCEPTION 'invalid_state: line % has no local received quantity to bill', v_line.id;
    END IF;

    IF v_customer_id IS NULL THEN
      v_customer_id := v_line.pp_customer_group_id;
    ELSIF v_customer_id IS DISTINCT FROM v_line.pp_customer_group_id THEN
      RAISE EXCEPTION 'invalid_arguments: all lines must share the same customer group';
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
      RAISE EXCEPTION 'invalid_state: line % has no billable quantity', v_line.id;
    END IF;

    v_source_price := coalesce(v_line.unit_price, 0);
    IF v_source_price <= 0 THEN
      RAISE EXCEPTION 'invalid_state: line % has no unit price', v_line.id;
    END IF;

    IF upper(v_txn_ccy) = 'BDT' AND v_rate <> 1 THEN
      v_rate := 1;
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

  UPDATE public.pp_order_lines l
  SET ar_bill_id = NULL,
      updated_at = now()
  WHERE l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
    AND l.ar_bill_id = p_bill_id
    AND NOT (l.id = ANY(p_line_ids));

  UPDATE public.pp_order_lines l
  SET ar_bill_id = p_bill_id,
      received_qty = COALESCE(
        NULLIF((p_quantities->>l.id::text)::numeric, NULL),
        COALESCE(l.received_qty, l.placed_qty, l.needed_qty)
      ),
      updated_at = now()
  WHERE l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
    AND l.id = ANY(p_line_ids);

  v_note := nullif(btrim(coalesce(p_note, '')), '');

  v_payload := jsonb_build_object(
    'currency_code', 'BDT',
    'note', COALESCE(v_note, v_bill.note),
    'invoice_date', COALESCE(p_invoice_date, v_bill.invoice_date),
    'meta', COALESCE(v_bill.meta, '{}'::jsonb) || jsonb_build_object(
      'profit_pct', v_profit,
      'books_exchange_rate', v_rate,
      'txn_currency_code', v_txn_ccy,
      'pp_customer_group_id', v_customer_id,
      'apply_profit_on_fees', COALESCE(p_apply_profit_on_fees, false)
    ),
    'lines', v_lines_json
  );

  v_result := public.rpc_update_draft_bill_v2(p_tenant_id, p_bill_id, v_payload);

  RETURN v_result || jsonb_build_object(
    'line_ids', to_jsonb(p_line_ids),
    'pp_customer_group_id', v_customer_id,
    'profit_pct', v_profit,
    'books_exchange_rate', v_rate,
    'txn_currency_code', v_txn_ccy
  );
END;
$$;

ALTER FUNCTION "public"."update_pp_ar_bill_draft"(
  "p_tenant_id" bigint,
  "p_bill_id" bigint,
  "p_line_ids" bigint[],
  "p_profit_pct" numeric,
  "p_books_exchange_rate" numeric,
  "p_note" text,
  "p_invoice_date" date,
  "p_quantities" jsonb,
  "p_shipping_fee" numeric,
  "p_tax_fee" numeric,
  "p_other_fee" numeric,
  "p_apply_profit_on_fees" boolean,
  "p_ap_fee_allocations" jsonb
) OWNER TO "postgres";

GRANT EXECUTE ON FUNCTION "public"."get_pp_ar_ap_extras_summary"(bigint, bigint, bigint[], bigint) TO authenticated;
GRANT EXECUTE ON FUNCTION "public"."get_pp_ar_ap_extras_summary"(bigint, bigint, bigint[], bigint) TO service_role;
GRANT EXECUTE ON FUNCTION "public"."get_pp_order_lines_by_ids"(bigint, bigint[]) TO authenticated;
GRANT EXECUTE ON FUNCTION "public"."get_pp_order_lines_by_ids"(bigint, bigint[]) TO service_role;
GRANT EXECUTE ON FUNCTION "public"."create_pp_ap_bill_from_lines"(bigint, bigint[], text, text, jsonb, jsonb, numeric, numeric, numeric) TO authenticated;
GRANT EXECUTE ON FUNCTION "public"."create_pp_ap_bill_from_lines"(bigint, bigint[], text, text, jsonb, jsonb, numeric, numeric, numeric) TO service_role;
GRANT EXECUTE ON FUNCTION "public"."create_pp_ar_bill_from_lines"(bigint, bigint[], numeric, numeric, text, jsonb, numeric, numeric, numeric, boolean, jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION "public"."create_pp_ar_bill_from_lines"(bigint, bigint[], numeric, numeric, text, jsonb, numeric, numeric, numeric, boolean, jsonb) TO service_role;
GRANT EXECUTE ON FUNCTION "public"."bulk_update_pp_order_lines_staff"(bigint, bigint[], jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION "public"."bulk_update_pp_order_lines_staff"(bigint, bigint[], jsonb) TO service_role;
GRANT EXECUTE ON FUNCTION "public"."list_pp_ap_bills"(bigint, integer, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION "public"."list_pp_ap_bills"(bigint, integer, text, text) TO service_role;
GRANT EXECUTE ON FUNCTION "public"."get_pp_ap_bill"(bigint, bigint) TO authenticated;
GRANT EXECUTE ON FUNCTION "public"."get_pp_ap_bill"(bigint, bigint) TO service_role;
GRANT EXECUTE ON FUNCTION "public"."update_pp_ap_bill_draft"(bigint, bigint, bigint[], text, text, date, jsonb, jsonb, numeric, numeric, numeric) TO authenticated;
GRANT EXECUTE ON FUNCTION "public"."update_pp_ap_bill_draft"(bigint, bigint, bigint[], text, text, date, jsonb, jsonb, numeric, numeric, numeric) TO service_role;
GRANT EXECUTE ON FUNCTION "public"."get_pp_ar_bill"(bigint, bigint) TO authenticated;
GRANT EXECUTE ON FUNCTION "public"."get_pp_ar_bill"(bigint, bigint) TO service_role;
GRANT EXECUTE ON FUNCTION "public"."update_pp_ar_bill_draft"(bigint, bigint, bigint[], numeric, numeric, text, date, jsonb, numeric, numeric, numeric, boolean, jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION "public"."update_pp_ar_bill_draft"(bigint, bigint, bigint[], numeric, numeric, text, date, jsonb, numeric, numeric, numeric, boolean, jsonb) TO service_role;
GRANT EXECUTE ON FUNCTION "public"."get_pp_shipment"(bigint, bigint) TO authenticated;
GRANT EXECUTE ON FUNCTION "public"."get_pp_shipment"(bigint, bigint) TO service_role;
GRANT EXECUTE ON FUNCTION "public"."set_pp_shipment_line_qty"(bigint, bigint, bigint, numeric) TO authenticated;
GRANT EXECUTE ON FUNCTION "public"."set_pp_shipment_line_qty"(bigint, bigint, bigint, numeric) TO service_role;
GRANT EXECUTE ON FUNCTION "public"."set_pp_shipment_line_receive"(bigint, bigint, bigint, numeric, numeric, numeric) TO authenticated;
