-- Include paid books_exchange_rate in list_pp_store_ap_order_groups_page bill_json.

CREATE OR REPLACE FUNCTION "public"."list_pp_store_ap_order_groups_page"(
    "p_tenant_id" bigint,
    "p_store_host" "text",
    "p_limit" integer DEFAULT 25,
    "p_cursor_sort_key" "text" DEFAULT NULL::"text"
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_store text;
  v_limit integer;
  v_rows jsonb := '[]'::jsonb;
  v_fetched integer;
  v_has_more boolean := false;
  v_next_cursor text := NULL;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  v_store := nullif(lower(btrim(COALESCE(p_store_host, ''))), '');
  IF v_store IS NULL THEN
    RETURN jsonb_build_object(
      'data', '[]'::jsonb,
      'meta', jsonb_build_object('has_more', false, 'next_cursor', NULL)
    );
  END IF;

  v_limit := greatest(1, least(COALESCE(p_limit, 25), 100));

  WITH store_groups AS (
    SELECT
      COALESCE(NULLIF(btrim(l.origin_order_number), ''), '') AS sort_key,
      array_remove(array_agg(DISTINCT l.bill_id), NULL) AS line_bill_ids
    FROM public.pp_order_lines l
    WHERE l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL
      AND lower(COALESCE(public._pp_order_line_url_host(l.url), '')) = v_store
    GROUP BY 1
  ),
  paged_groups AS (
    SELECT g.sort_key, g.line_bill_ids
    FROM store_groups g
    WHERE p_cursor_sort_key IS NULL OR g.sort_key < p_cursor_sort_key
    ORDER BY g.sort_key DESC
    LIMIT v_limit + 1
  )
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'sort_key', pg.sort_key,
        'order_key', CASE WHEN pg.sort_key = '' THEN '__UNASSIGNED__' ELSE pg.sort_key END,
        'order_no', NULLIF(pg.sort_key, ''),
        'lines', COALESCE(gl.lines_json, '[]'::jsonb),
        'bill', gb.bill_json
      )
      ORDER BY pg.sort_key DESC
    ),
    '[]'::jsonb
  )
  INTO v_rows
  FROM paged_groups pg
  LEFT JOIN LATERAL (
    SELECT COALESCE(
      jsonb_agg(
        public._pp_order_line_to_json(l, ship.shipment_id, ship.shipment_status)
        || jsonb_build_object(
          'customer_group_name', cg.name,
          'supplier_group_name', sg.name,
          'request_number', req.request_number,
          'request_bucket_instructions', req.bucket_instructions,
          'invoice_no', b.invoice_no,
          'ar_invoice_no', arb.invoice_no,
          'ap_bills', public._pp_order_line_linked_bills_json(p_tenant_id, l.id, 'proxy_purchase_ap'),
          'ar_bills', public._pp_order_line_linked_bills_json(p_tenant_id, l.id, 'proxy_purchase_ar'),
          'shipment_allocations', public._pp_order_line_shipments_json(p_tenant_id, l.id),
          'shipped_qty', public._pp_order_line_shipped_qty(p_tenant_id, l.id),
          'uk_ready_qty', public._pp_order_line_uk_ready_qty(p_tenant_id, l.id),
          'ap_billed_qty', public._pp_order_line_billed_qty(p_tenant_id, l.id, 'proxy_purchase_ap'),
          'ar_billed_qty', public._pp_order_line_billed_qty(p_tenant_id, l.id, 'proxy_purchase_ar'),
          'purchase_batches', public._pp_order_line_purchase_batches_json(p_tenant_id, l.id)
        )
        ORDER BY l.created_at DESC, l.id DESC
      ),
      '[]'::jsonb
    ) AS lines_json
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
    LEFT JOIN money_kernel.bills b
      ON b.id = l.bill_id
      AND b.tenant_id = p_tenant_id
    LEFT JOIN money_kernel.bills arb
      ON arb.id = l.ar_bill_id
      AND arb.tenant_id = p_tenant_id
    WHERE l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL
      AND lower(COALESCE(public._pp_order_line_url_host(l.url), '')) = v_store
      AND COALESCE(NULLIF(btrim(l.origin_order_number), ''), '') = pg.sort_key
  ) gl ON true
  LEFT JOIN LATERAL (
    SELECT jsonb_build_object(
      'bill_id', b.id,
      'kind', b.kind,
      'status', b.status,
      'invoice_no', b.invoice_no,
      'invoice_date', b.invoice_date,
      'currency_code', b.currency_code,
      'total_amount', b.total_amount,
      'paid_amount', b.paid_amount,
      'due_amount', b.due_amount,
      'books_exchange_rate', (
        SELECT round(SUM(bs.allocated_books_amount) / NULLIF(SUM(bs.allocated_amount), 0), 6)
        FROM money_kernel.bill_settlements bs
        WHERE bs.tenant_id = p_tenant_id
          AND bs.bill_id = b.id
          AND bs.settlement_kind = 'pay'
          AND bs.allocated_books_amount > 0
      ),
      'note', b.note,
      'store_host', b.meta->>'pp_store_host',
      'origin_order_number', b.meta->>'pp_origin_order_number',
      'pp_supplier_group_id', nullif(b.meta->>'pp_supplier_group_id', '')::bigint,
      'created_at', b.created_at,
      'updated_at', b.updated_at
    ) AS bill_json
    FROM money_kernel.bills b
    WHERE b.tenant_id = p_tenant_id
      AND b.kind = 'proxy_purchase_ap'
      AND b.status <> 'voided'
      AND lower(COALESCE(b.meta->>'pp_store_host', '')) = v_store
      AND (
        (pg.sort_key <> '' AND btrim(COALESCE(b.meta->>'pp_origin_order_number', '')) = pg.sort_key)
        OR b.id = ANY(pg.line_bill_ids)
      )
    ORDER BY
      CASE WHEN pg.sort_key <> '' AND btrim(COALESCE(b.meta->>'pp_origin_order_number', '')) = pg.sort_key THEN 0 ELSE 1 END,
      b.id DESC
    LIMIT 1
  ) gb ON true;

  v_fetched := COALESCE(jsonb_array_length(v_rows), 0);
  IF v_fetched > v_limit THEN
    v_has_more := true;
    v_rows := COALESCE(
      (
        SELECT jsonb_agg(elem ORDER BY (elem->>'sort_key') DESC)
        FROM (
          SELECT elem
          FROM jsonb_array_elements(v_rows) AS elem
          LIMIT v_limit
        ) trimmed
      ),
      '[]'::jsonb
    );
  END IF;

  IF v_has_more AND COALESCE(jsonb_array_length(v_rows), 0) > 0 THEN
    v_next_cursor := v_rows->(jsonb_array_length(v_rows) - 1)->>'sort_key';
  END IF;

  RETURN jsonb_build_object(
    'data', v_rows,
    'meta', jsonb_build_object(
      'has_more', v_has_more,
      'next_cursor', v_next_cursor
    )
  );
END;
$$;
