-- Add p_filter parameter to list_pp_ar_store_order_groups_page so Store Orders
-- can be filtered server-side by 'store'/'all', 'ready', 'billed', or 'not_billed_not_ready'.

DROP FUNCTION IF EXISTS "public"."list_pp_ar_store_order_groups_page"(bigint, bigint, integer, text, text);

CREATE OR REPLACE FUNCTION "public"."list_pp_ar_store_order_groups_page"(
    "p_tenant_id" bigint,
    "p_customer_group_id" bigint,
    "p_limit" integer DEFAULT 25,
    "p_cursor_store_host" "text" DEFAULT NULL::"text",
    "p_cursor_order_no" "text" DEFAULT NULL::"text",
    "p_filter" "text" DEFAULT NULL::"text"
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_limit integer;
  v_filter text;
  v_rows jsonb := '[]'::jsonb;
  v_fetched integer;
  v_has_more boolean := false;
  v_next_cursor jsonb := NULL;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  IF p_customer_group_id IS NULL THEN
    RETURN jsonb_build_object(
      'data', '[]'::jsonb,
      'meta', jsonb_build_object('has_more', false, 'next_cursor', NULL)
    );
  END IF;

  v_limit := greatest(1, least(COALESCE(p_limit, 25), 100));
  v_filter := COALESCE(NULLIF(lower(btrim(p_filter)), ''), 'all');

  WITH raw_groups AS (
    SELECT
      COALESCE(NULLIF(public._pp_order_line_url_host(l.url), ''), 'unknown') AS store_host,
      COALESCE(NULLIF(btrim(l.origin_order_number), ''), 'NO_ORDER') AS order_no
    FROM public.pp_order_lines l
    WHERE l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL
      AND l.pp_customer_group_id = p_customer_group_id

    UNION

    SELECT
      COALESCE(NULLIF(btrim(b.meta->>'pp_store_host'), ''), 'unknown') AS store_host,
      COALESCE(NULLIF(btrim(b.meta->>'pp_origin_order_number'), ''), 'NO_ORDER') AS order_no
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
    WHERE b.tenant_id = p_tenant_id
      AND b.status <> 'voided'
      AND b.kind = 'proxy_purchase_ar'
      AND (
        nullif(b.meta->>'pp_customer_group_id', '')::bigint = p_customer_group_id
        OR cg.id = p_customer_group_id
      )
  ),
  distinct_groups AS (
    SELECT
      rg.store_host,
      rg.order_no,
      (rg.order_no = 'NO_ORDER') AS is_no_order
    FROM raw_groups rg
  ),
  filtered_groups AS (
    SELECT dg.store_host, dg.order_no, dg.is_no_order
    FROM distinct_groups dg
    WHERE (
      v_filter IN ('all', 'store')
      OR (
        v_filter = 'ready'
        AND EXISTS (
          SELECT 1
          FROM public.pp_order_lines l
          WHERE l.tenant_id = p_tenant_id
            AND l.deleted_at IS NULL
            AND l.pp_customer_group_id = p_customer_group_id
            AND COALESCE(NULLIF(public._pp_order_line_url_host(l.url), ''), 'unknown') = dg.store_host
            AND COALESCE(NULLIF(btrim(l.origin_order_number), ''), 'NO_ORDER') = dg.order_no
            AND public._pp_order_line_ar_billable_qty(p_tenant_id, l.id) > 0
        )
      )
      OR (
        v_filter = 'billed'
        AND EXISTS (
          SELECT 1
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
          WHERE b.tenant_id = p_tenant_id
            AND b.status <> 'voided'
            AND b.kind = 'proxy_purchase_ar'
            AND (
              nullif(b.meta->>'pp_customer_group_id', '')::bigint = p_customer_group_id
              OR cg.id = p_customer_group_id
            )
            AND COALESCE(NULLIF(btrim(b.meta->>'pp_store_host'), ''), 'unknown') = dg.store_host
            AND COALESCE(NULLIF(btrim(b.meta->>'pp_origin_order_number'), ''), 'NO_ORDER') = dg.order_no
        )
      )
      OR (
        v_filter = 'not_billed_not_ready'
        AND NOT EXISTS (
          SELECT 1
          FROM public.pp_order_lines l
          WHERE l.tenant_id = p_tenant_id
            AND l.deleted_at IS NULL
            AND l.pp_customer_group_id = p_customer_group_id
            AND COALESCE(NULLIF(public._pp_order_line_url_host(l.url), ''), 'unknown') = dg.store_host
            AND COALESCE(NULLIF(btrim(l.origin_order_number), ''), 'NO_ORDER') = dg.order_no
            AND public._pp_order_line_ar_billable_qty(p_tenant_id, l.id) > 0
        )
        AND NOT EXISTS (
          SELECT 1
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
          WHERE b.tenant_id = p_tenant_id
            AND b.status <> 'voided'
            AND b.kind = 'proxy_purchase_ar'
            AND (
              nullif(b.meta->>'pp_customer_group_id', '')::bigint = p_customer_group_id
              OR cg.id = p_customer_group_id
            )
            AND COALESCE(NULLIF(btrim(b.meta->>'pp_store_host'), ''), 'unknown') = dg.store_host
            AND COALESCE(NULLIF(btrim(b.meta->>'pp_origin_order_number'), ''), 'NO_ORDER') = dg.order_no
        )
      )
    )
  ),
  paged_groups AS (
    SELECT fg.store_host, fg.order_no, fg.is_no_order
    FROM filtered_groups fg
    WHERE (
      p_cursor_store_host IS NULL
      OR (fg.store_host, fg.is_no_order, fg.order_no) > (
        p_cursor_store_host,
        (COALESCE(p_cursor_order_no, '') = 'NO_ORDER'),
        COALESCE(p_cursor_order_no, '')
      )
    )
    ORDER BY fg.store_host ASC, fg.is_no_order ASC, fg.order_no ASC
    LIMIT v_limit + 1
  )
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'key', pg.store_host || '::' || pg.order_no,
        'store_host', pg.store_host,
        'order_no', pg.order_no,
        'order_lines', COALESCE(ol_agg.order_lines_json, '[]'::jsonb),
        'billable_lines', COALESCE(bl_agg.billable_lines_json, '[]'::jsonb),
        'bills', COALESCE(b_agg.bills_json, '[]'::jsonb),
        'has_charges_bill', COALESCE(b_agg.has_charges_bill, false)
      )
      ORDER BY pg.store_host ASC, pg.is_no_order ASC, pg.order_no ASC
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
    ) AS order_lines_json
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
      AND l.pp_customer_group_id = p_customer_group_id
      AND COALESCE(NULLIF(public._pp_order_line_url_host(l.url), ''), 'unknown') = pg.store_host
      AND COALESCE(NULLIF(btrim(l.origin_order_number), ''), 'NO_ORDER') = pg.order_no
  ) ol_agg ON true
  LEFT JOIN LATERAL (
    SELECT COALESCE(
      jsonb_agg(
        public._pp_order_line_to_json(l, ship.shipment_id, ship.shipment_status)
        || jsonb_build_object(
          'customer_group_name', cg.name,
          'supplier_group_name', sg.name,
          'request_number', req.request_number,
          'request_bucket_instructions', req.bucket_instructions,
          'ar_billable_qty', public._pp_order_line_ar_billable_qty(p_tenant_id, l.id),
          'ar_billed_qty', public._pp_order_line_billed_qty(p_tenant_id, l.id, 'proxy_purchase_ar'),
          'shipment_allocations', public._pp_order_line_shipments_json(p_tenant_id, l.id),
          'purchase_batches', public._pp_order_line_purchase_batches_json(p_tenant_id, l.id)
        )
        ORDER BY l.id ASC
      ),
      '[]'::jsonb
    ) AS billable_lines_json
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
      AND l.pp_customer_group_id = p_customer_group_id
      AND COALESCE(NULLIF(public._pp_order_line_url_host(l.url), ''), 'unknown') = pg.store_host
      AND COALESCE(NULLIF(btrim(l.origin_order_number), ''), 'NO_ORDER') = pg.order_no
      AND public._pp_order_line_ar_billable_qty(p_tenant_id, l.id) > 0
  ) bl_agg ON true
  LEFT JOIN LATERAL (
    SELECT
      COALESCE(
        jsonb_agg(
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
          )
          ORDER BY b.id DESC
        ),
        '[]'::jsonb
      ) AS bills_json,
      COALESCE(bool_or(COALESCE((b.meta->>'pp_is_group_charges_bill')::boolean, false)), false) AS has_charges_bill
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
      AND b.kind = 'proxy_purchase_ar'
      AND (
        nullif(b.meta->>'pp_customer_group_id', '')::bigint = p_customer_group_id
        OR cg.id = p_customer_group_id
      )
      AND COALESCE(NULLIF(btrim(b.meta->>'pp_store_host'), ''), 'unknown') = pg.store_host
      AND COALESCE(NULLIF(btrim(b.meta->>'pp_origin_order_number'), ''), 'NO_ORDER') = pg.order_no
  ) b_agg ON true;

  v_fetched := COALESCE(jsonb_array_length(v_rows), 0);
  IF v_fetched > v_limit THEN
    v_has_more := true;
    v_rows := COALESCE(
      (
        SELECT jsonb_agg(
          elem
          ORDER BY (elem->>'store_host') ASC, ((elem->>'order_no') = 'NO_ORDER') ASC, (elem->>'order_no') ASC
        )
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
    v_next_cursor := jsonb_build_object(
      'store_host', v_rows->(jsonb_array_length(v_rows) - 1)->>'store_host',
      'order_no', v_rows->(jsonb_array_length(v_rows) - 1)->>'order_no'
    );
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

ALTER FUNCTION "public"."list_pp_ar_store_order_groups_page"(bigint, bigint, integer, text, text, text) OWNER TO "postgres";
REVOKE ALL ON FUNCTION "public"."list_pp_ar_store_order_groups_page"(bigint, bigint, integer, text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION "public"."list_pp_ar_store_order_groups_page"(bigint, bigint, integer, text, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION "public"."list_pp_ar_store_order_groups_page"(bigint, bigint, integer, text, text, text) TO service_role;
