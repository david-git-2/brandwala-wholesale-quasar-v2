-- Include store_host, pp_supplier_group_id, and shipping_fee in get_pp_ap_bill,
-- and support p_web_purchase_prices and p_shipping_fee in update_pp_ap_bill_draft.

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
  v_bill        money_kernel.bills;
  v_lines       jsonb;
  v_candidates  jsonb;
  v_supplier_id bigint;
  v_url_host    text;
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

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
      ), 0)
    ),
    'lines', v_lines,
    'candidates', v_candidates
  );
END;
$$;

DROP FUNCTION IF EXISTS "public"."update_pp_ap_bill_draft"(bigint, bigint, bigint[], "text", "text", "date", jsonb);

CREATE OR REPLACE FUNCTION "public"."update_pp_ap_bill_draft"(
    "p_tenant_id" bigint,
    "p_bill_id" bigint,
    "p_line_ids" bigint[],
    "p_currency_code" "text",
    "p_note" "text" DEFAULT NULL::"text",
    "p_invoice_date" "date" DEFAULT NULL::"date",
    "p_quantities" jsonb DEFAULT NULL::jsonb,
    "p_web_purchase_prices" jsonb DEFAULT NULL::jsonb,
    "p_shipping_fee" numeric DEFAULT 0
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
      RAISE EXCEPTION 'invalid_state: line % already billed on bill %', v_line.id, v_line.bill_id;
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

  IF v_shipping_fee > 0 THEN
    v_lines_json := v_lines_json || jsonb_build_array(
      jsonb_build_object(
        'item_kind', 'charge',
        'description', 'Store shipping fee',
        'quantity', 1,
        'unit_price', round(v_shipping_fee, 2),
        'line_total', round(v_shipping_fee, 2),
        'meta', jsonb_build_object(
          'kind', 'store_shipping_fee',
          'pp_store_host', v_url_host
        )
      )
    );
  END IF;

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
  "p_shipping_fee" numeric
) OWNER TO "postgres";

GRANT EXECUTE ON FUNCTION "public"."update_pp_ap_bill_draft"(bigint, bigint, bigint[], text, text, date, jsonb, jsonb, numeric) TO authenticated;
GRANT EXECUTE ON FUNCTION "public"."update_pp_ap_bill_draft"(bigint, bigint, bigint[], text, text, date, jsonb, jsonb, numeric) TO service_role;
