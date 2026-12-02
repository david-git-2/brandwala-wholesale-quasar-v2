-- MVP 4 Task 1.1 (L315): Link AR bill_lines.source_id -> pp_shipment_line.id,
-- enforce requested qty <= ar_billable_qty, stop overwriting pp_order_lines.received_qty,
-- and update get_pp_ar_bill to read lines from money_kernel.bill_lines instead of pp_order_lines.ar_bill_id.

CREATE OR REPLACE FUNCTION "public"."_pp_shipment_line_ar_billed_qty"(
    "p_tenant_id" bigint,
    "p_shipment_line_id" bigint
) RETURNS numeric
    LANGUAGE "sql"
    STABLE
    AS $$
  SELECT COALESCE(sum(bl.quantity), 0)
  FROM money_kernel.bill_lines bl
  INNER JOIN money_kernel.bills b
    ON b.tenant_id = bl.tenant_id
    AND b.id = bl.bill_id
  WHERE bl.tenant_id = p_tenant_id
    AND bl.source_entity = 'public.pp_shipment_line'
    AND bl.source_id = p_shipment_line_id::text
    AND b.kind = 'proxy_purchase_ar'
    AND b.status <> 'voided';
$$;

ALTER FUNCTION "public"."_pp_shipment_line_ar_billed_qty"(bigint, bigint) OWNER TO "postgres";
GRANT EXECUTE ON FUNCTION "public"."_pp_shipment_line_ar_billed_qty"(bigint, bigint) TO authenticated;
GRANT EXECUTE ON FUNCTION "public"."_pp_shipment_line_ar_billed_qty"(bigint, bigint) TO service_role;

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_billed_qty"(
    "p_tenant_id" bigint,
    "p_line_id" bigint,
    "p_kind" text
) RETURNS numeric
    LANGUAGE "sql"
    STABLE
    AS $$
  SELECT COALESCE(sum(bl.quantity), 0)
  FROM money_kernel.bill_lines bl
  INNER JOIN money_kernel.bills b
    ON b.tenant_id = bl.tenant_id
    AND b.id = bl.bill_id
  WHERE bl.tenant_id = p_tenant_id
    AND b.kind = p_kind
    AND b.status <> 'voided'
    AND (
      (bl.source_entity = 'public.pp_order_lines' AND bl.source_id = p_line_id::text)
      OR (
        p_kind = 'proxy_purchase_ar'
        AND bl.source_entity = 'public.pp_shipment_line'
        AND EXISTS (
          SELECT 1
          FROM public.pp_shipment_line sl
          WHERE sl.tenant_id = p_tenant_id
            AND sl.id::text = bl.source_id
            AND sl.order_line_id = p_line_id
            AND sl.deleted_at IS NULL
        )
      )
    );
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
    "p_ap_fee_allocations" jsonb DEFAULT NULL::jsonb,
    "p_request_nonce" uuid DEFAULT NULL::uuid
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_line            public.pp_order_lines%ROWTYPE;
  v_sl              record;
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
  v_avail           numeric;
  v_qty             numeric;
  v_rem             numeric;
  v_take_qty        numeric;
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

  v_profit := COALESCE(p_profit_pct, 0);
  v_rate := COALESCE(p_books_exchange_rate, 0);
  IF v_rate <= 0 THEN
    RAISE EXCEPTION 'invalid_arguments: books_exchange_rate must be > 0';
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

    v_avail := public._pp_order_line_ar_billable_qty(p_tenant_id, v_line.id);
    IF v_avail <= 0 THEN
      RAISE EXCEPTION 'invalid_state: line % has no packed quantity available to bill', v_line.id;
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
      v_avail
    );
    IF v_qty IS NULL OR v_qty <= 0 THEN
      RAISE EXCEPTION 'invalid_state: line % has no remaining billable quantity', v_line.id;
    END IF;
    IF v_qty > v_avail THEN
      RAISE EXCEPTION 'invalid_state: requested qty (%) exceeds ar_billable_qty (%) for line %',
        v_qty, v_avail, v_line.id;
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

    v_desc := coalesce(
      nullif(btrim(v_line.product_name), ''),
      nullif(btrim(v_line.description), ''),
      nullif(btrim(v_line.url), ''),
      'Proxy purchase line'
    );

    v_rem := v_qty;
    FOR v_sl IN
      SELECT
        sl.id AS shipment_line_id,
        sl.shipment_id,
        GREATEST(
          COALESCE(SUM(bbsl.packed_qty), 0)
            - public._pp_shipment_line_ar_billed_qty(p_tenant_id, sl.id),
          0
        ) AS sl_avail
      FROM public.pp_shipment_line sl
      INNER JOIN public.pp_shipment s
        ON s.id = sl.shipment_id
        AND s.tenant_id = p_tenant_id
        AND s.deleted_at IS NULL
        AND s.status <> 'cancelled'
      INNER JOIN public.bill_bundle_shipment_lines bbsl
        ON bbsl.shipment_line_id = sl.id
        AND bbsl.tenant_id = p_tenant_id
        AND bbsl.deleted_at IS NULL
      WHERE sl.tenant_id = p_tenant_id
        AND sl.order_line_id = v_line.id
        AND sl.deleted_at IS NULL
      GROUP BY sl.id, sl.shipment_id, s.created_at
      HAVING GREATEST(
        COALESCE(SUM(bbsl.packed_qty), 0)
          - public._pp_shipment_line_ar_billed_qty(p_tenant_id, sl.id),
        0
      ) > 0
      ORDER BY s.created_at ASC, sl.id ASC
    LOOP
      EXIT WHEN v_rem <= 0;
      v_take_qty := LEAST(v_rem, v_sl.sl_avail);
      v_line_total := round(v_unit_bdt * v_take_qty, 0);

      v_lines_json := v_lines_json || jsonb_build_array(
        jsonb_build_object(
          'item_kind', 'charge',
          'description', v_desc,
          'quantity', v_take_qty,
          'unit_price', v_unit_bdt,
          'line_total', v_line_total,
          'source_entity', 'public.pp_shipment_line',
          'source_id', v_sl.shipment_line_id::text,
          'meta', jsonb_build_object(
            'pp_order_line_id', v_line.id,
            'pp_shipment_line_id', v_sl.shipment_line_id,
            'pp_shipment_id', v_sl.shipment_id,
            'url', v_line.url,
            'source_unit_price', v_source_price,
            'source_currency', v_txn_ccy,
            'billed_unit_source', v_billed_src,
            'profit_pct', v_profit,
            'books_exchange_rate', v_rate
          )
        )
      );

      v_rem := v_rem - v_take_qty;
    END LOOP;

    IF v_rem > 0 THEN
      RAISE EXCEPTION 'invalid_state: insufficient packed shipment line quantity for line % (remaining %)',
        v_line.id, v_rem;
    END IF;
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
    || COALESCE(p_request_nonce, gen_random_uuid())::text;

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

  WITH bill_order_lines AS (
    SELECT
      COALESCE(
        NULLIF(bl.meta->>'pp_order_line_id', '')::bigint,
        sl.order_line_id,
        CASE WHEN bl.source_entity = 'public.pp_order_lines' THEN NULLIF(bl.source_id, '')::bigint ELSE NULL END
      ) AS order_line_id,
      SUM(bl.quantity) AS billed_qty
    FROM money_kernel.bill_lines bl
    LEFT JOIN public.pp_shipment_line sl
      ON bl.source_entity = 'public.pp_shipment_line'
      AND sl.id::text = bl.source_id
      AND sl.tenant_id = p_tenant_id
      AND sl.deleted_at IS NULL
    WHERE bl.tenant_id = p_tenant_id
      AND bl.bill_id = p_bill_id
      AND bl.source_entity IN ('public.pp_shipment_line', 'public.pp_order_lines')
    GROUP BY 1
  )
  SELECT
    COALESCE(
      jsonb_agg(
        public._pp_order_line_to_json(l, ship.shipment_id, ship.shipment_status)
        || jsonb_build_object(
          'customer_group_name', cg.name,
          'supplier_group_name', sg.name,
          'request_number', req.request_number,
          'request_bucket_instructions', req.bucket_instructions,
          'ar_invoice_no', v_bill.invoice_no,
          'billed_qty', bol.billed_qty
        )
        ORDER BY l.id ASC
      ),
      '[]'::jsonb
    ),
    COALESCE(array_agg(l.id ORDER BY l.id ASC), ARRAY[]::bigint[])
  INTO v_lines, v_bill_line_ids
  FROM bill_order_lines bol
  INNER JOIN public.pp_order_lines l
    ON l.id = bol.order_line_id
    AND l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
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
    AND req.deleted_at IS NULL;

  SELECT l.pp_customer_group_id, upper(btrim(l.currency_code))
  INTO v_customer_id, v_txn_ccy
  FROM public.pp_order_lines l
  WHERE l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
    AND l.id = ANY(v_bill_line_ids)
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
      AND l.pp_customer_group_id = v_customer_id
      AND upper(btrim(l.currency_code)) = v_txn_ccy;
  ELSE
    v_candidates := '[]'::jsonb;
  END IF;

  v_rate := COALESCE(NULLIF(v_meta->>'books_exchange_rate', '')::numeric, 1);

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
