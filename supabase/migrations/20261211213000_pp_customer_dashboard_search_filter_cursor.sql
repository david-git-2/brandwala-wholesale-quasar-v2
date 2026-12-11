-- Customer Portal Dashboard: search, status filtering, and keyset cursor pagination
-- for Requests, Order Lines, and AR Bills tabs.

CREATE OR REPLACE FUNCTION "public"."list_pp_purchase_requests_for_customer_page"(
    "p_tenant_id" bigint,
    "p_search" "text" DEFAULT NULL::"text",
    "p_status" "text" DEFAULT NULL::"text",
    "p_limit" integer DEFAULT 25,
    "p_cursor_created_at" timestamp with time zone DEFAULT NULL::timestamp with time zone,
    "p_cursor_id" bigint DEFAULT NULL::bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_group_id bigint;
  v_limit integer;
  v_search text;
  v_status text;
  v_data jsonb;
  v_fetched integer;
  v_has_more boolean := false;
  v_next_cursor jsonb := NULL;
BEGIN
  SELECT r.people_group_id INTO v_group_id
  FROM public._pp_resolve_proxy_customer_member(p_tenant_id) r
  LIMIT 1;

  IF v_group_id IS NULL THEN
    RAISE EXCEPTION 'Proxy customer membership required' USING ERRCODE = '42501';
  END IF;

  v_limit := greatest(1, least(COALESCE(p_limit, 25), 100));
  v_search := nullif(btrim(COALESCE(p_search, '')), '');
  v_status := nullif(lower(btrim(COALESCE(p_status, ''))), '');
  IF v_status = 'all' THEN
    v_status := NULL;
  END IF;

  IF v_status IS NOT NULL AND v_status NOT IN ('draft', 'requested', 'processing', 'done', 'cancelled') THEN
    RAISE EXCEPTION 'invalid_arguments: status must be draft, requested, processing, done, cancelled, or all';
  END IF;

  SELECT COALESCE(
    jsonb_agg(q.row_json ORDER BY q.created_at DESC, q.id DESC),
    '[]'::jsonb
  )
  INTO v_data
  FROM (
    SELECT
      computed.id,
      computed.created_at,
      computed.row_json
    FROM (
      SELECT
        req.id,
        req.created_at,
        CASE
          WHEN req.status = 'draft' THEN 'draft'
          WHEN COALESCE(agg.line_count, 0) = 0 THEN 'requested'
          WHEN agg.cancelled_count = agg.line_count THEN 'cancelled'
          WHEN (agg.done_count + agg.cancelled_count) = agg.line_count AND agg.done_count > 0 THEN 'done'
          WHEN agg.processing_count > 0 OR agg.done_count > 0 OR agg.cancelled_count > 0 THEN 'processing'
          ELSE 'requested'
        END AS progress_status,
        jsonb_build_object(
          'id', req.id,
          'request_number', req.request_number,
          'status', req.status,
          'progress_status', CASE
            WHEN req.status = 'draft' THEN 'draft'
            WHEN COALESCE(agg.line_count, 0) = 0 THEN 'requested'
            WHEN agg.cancelled_count = agg.line_count THEN 'cancelled'
            WHEN (agg.done_count + agg.cancelled_count) = agg.line_count AND agg.done_count > 0 THEN 'done'
            WHEN agg.processing_count > 0 OR agg.done_count > 0 OR agg.cancelled_count > 0 THEN 'processing'
            ELSE 'requested'
          END,
          'created_at', req.created_at,
          'updated_at', req.updated_at,
          'line_count', COALESCE(agg.line_count, 0),
          'line_summary', jsonb_build_object(
            'requested', COALESCE(agg.requested_count, 0),
            'processing', COALESCE(agg.processing_count, 0),
            'done', COALESCE(agg.done_count, 0),
            'cancelled', COALESCE(agg.cancelled_count, 0)
          ),
          'qty_summary', jsonb_build_object(
            'needed', COALESCE(agg.needed_qty, 0),
            'placed', COALESCE(agg.placed_qty, 0),
            'local_warehouse', COALESCE(agg.local_warehouse_qty, 0),
            'delivered', COALESCE(agg.delivered_qty, 0),
            'cancelled', COALESCE(agg.cancelled_qty, 0)
          )
        ) AS row_json
      FROM public.pp_purchase_requests req
      LEFT JOIN LATERAL (
        SELECT
          count(*)::bigint AS line_count,
          count(*) FILTER (WHERE l.status IN ('draft', 'requested'))::bigint AS requested_count,
          count(*) FILTER (WHERE l.status = 'processing')::bigint AS processing_count,
          count(*) FILTER (WHERE l.status = 'done')::bigint AS done_count,
          count(*) FILTER (WHERE l.status = 'cancelled')::bigint AS cancelled_count,
          COALESCE(SUM(l.needed_qty), 0) AS needed_qty,
          COALESCE(SUM(COALESCE(l.placed_qty, 0)), 0) AS placed_qty,
          COALESCE(SUM(l.local_warehouse_qty), 0) AS local_warehouse_qty,
          COALESCE(SUM(l.delivered_qty), 0) AS delivered_qty,
          COALESCE(SUM(l.cancelled_qty), 0) AS cancelled_qty
        FROM public.pp_order_lines l
        WHERE l.tenant_id = p_tenant_id
          AND l.purchase_request_id = req.id
          AND l.deleted_at IS NULL
      ) agg ON true
      WHERE req.tenant_id = p_tenant_id
        AND req.people_group_id = v_group_id
        AND req.deleted_at IS NULL
        AND (
          v_search IS NULL
          OR COALESCE(req.request_number, '') ILIKE '%' || v_search || '%'
          OR ('Request #' || req.id::text) ILIKE '%' || v_search || '%'
          OR EXISTS (
            SELECT 1
            FROM public.pp_order_lines l2
            WHERE l2.tenant_id = p_tenant_id
              AND l2.purchase_request_id = req.id
              AND l2.deleted_at IS NULL
              AND (
                l2.url ILIKE '%' || v_search || '%'
                OR COALESCE(l2.product_name, '') ILIKE '%' || v_search || '%'
              )
          )
        )
        AND (
          p_cursor_created_at IS NULL
          OR p_cursor_id IS NULL
          OR (req.created_at, req.id) < (p_cursor_created_at, p_cursor_id)
        )
    ) computed
    WHERE v_status IS NULL OR computed.progress_status = v_status
    ORDER BY computed.created_at DESC, computed.id DESC
    LIMIT v_limit + 1
  ) q;

  v_fetched := COALESCE(jsonb_array_length(v_data), 0);
  IF v_fetched > v_limit THEN
    v_has_more := true;
    v_data := COALESCE(
      (
        SELECT jsonb_agg(
          elem
          ORDER BY (elem->>'created_at')::timestamptz DESC, (elem->>'id')::bigint DESC
        )
        FROM (
          SELECT elem
          FROM jsonb_array_elements(v_data) AS elem
          LIMIT v_limit
        ) trimmed
      ),
      '[]'::jsonb
    );
  END IF;

  IF v_has_more AND COALESCE(jsonb_array_length(v_data), 0) > 0 THEN
    v_next_cursor := jsonb_build_object(
      'created_at', v_data->(jsonb_array_length(v_data) - 1)->>'created_at',
      'id', (v_data->(jsonb_array_length(v_data) - 1)->>'id')::bigint
    );
  END IF;

  RETURN jsonb_build_object(
    'data', v_data,
    'meta', jsonb_build_object(
      'has_more', v_has_more,
      'next_cursor', v_next_cursor
    )
  );
END;
$$;

ALTER FUNCTION "public"."list_pp_purchase_requests_for_customer_page"(
    bigint, text, text, integer, timestamp with time zone, bigint
) OWNER TO "postgres";

GRANT ALL ON FUNCTION "public"."list_pp_purchase_requests_for_customer_page"(
    bigint, text, text, integer, timestamp with time zone, bigint
) TO "anon", "authenticated", "service_role";


CREATE OR REPLACE FUNCTION "public"."list_pp_order_lines_for_customer_page"(
    "p_tenant_id" bigint,
    "p_search" "text" DEFAULT NULL::"text",
    "p_status" "text" DEFAULT NULL::"text",
    "p_limit" integer DEFAULT 25,
    "p_cursor_created_at" timestamp with time zone DEFAULT NULL::timestamp with time zone,
    "p_cursor_id" bigint DEFAULT NULL::bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_group_id bigint;
  v_limit integer;
  v_search text;
  v_status text;
  v_data jsonb;
  v_fetched integer;
  v_has_more boolean := false;
  v_next_cursor jsonb := NULL;
BEGIN
  SELECT r.people_group_id INTO v_group_id
  FROM public._pp_resolve_proxy_customer_member(p_tenant_id) r
  LIMIT 1;

  IF v_group_id IS NULL THEN
    RAISE EXCEPTION 'Proxy customer membership required' USING ERRCODE = '42501';
  END IF;

  v_limit := greatest(1, least(COALESCE(p_limit, 25), 100));
  v_search := nullif(btrim(COALESCE(p_search, '')), '');
  v_status := nullif(lower(btrim(COALESCE(p_status, ''))), '');
  IF v_status = 'all' THEN
    v_status := NULL;
  END IF;

  IF v_status IS NOT NULL AND v_status NOT IN ('draft', 'requested', 'processing', 'done', 'cancelled') THEN
    RAISE EXCEPTION 'invalid_arguments: status must be draft, requested, processing, done, cancelled, or all';
  END IF;

  SELECT COALESCE(
    jsonb_agg(q.row_json ORDER BY q.created_at DESC, q.id DESC),
    '[]'::jsonb
  )
  INTO v_data
  FROM (
    SELECT
      l.id,
      l.created_at,
      public._pp_order_line_to_json(l, ship.shipment_id, ship.shipment_status) AS row_json
    FROM public.pp_order_lines l
    LEFT JOIN public.pp_purchase_requests req
      ON req.id = l.purchase_request_id
      AND req.tenant_id = l.tenant_id
      AND req.deleted_at IS NULL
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
    WHERE l.tenant_id = p_tenant_id
      AND l.pp_customer_group_id = v_group_id
      AND l.deleted_at IS NULL
      AND (v_status IS NULL OR l.status = v_status)
      AND (
        v_search IS NULL
        OR l.url ILIKE '%' || v_search || '%'
        OR COALESCE(l.product_name, '') ILIKE '%' || v_search || '%'
        OR COALESCE(req.request_number, '') ILIKE '%' || v_search || '%'
        OR ('Request #' || l.purchase_request_id::text) ILIKE '%' || v_search || '%'
      )
      AND (
        p_cursor_created_at IS NULL
        OR p_cursor_id IS NULL
        OR (l.created_at, l.id) < (p_cursor_created_at, p_cursor_id)
      )
    ORDER BY l.created_at DESC, l.id DESC
    LIMIT v_limit + 1
  ) q;

  v_fetched := COALESCE(jsonb_array_length(v_data), 0);
  IF v_fetched > v_limit THEN
    v_has_more := true;
    v_data := COALESCE(
      (
        SELECT jsonb_agg(
          elem
          ORDER BY (elem->>'created_at')::timestamptz DESC, (elem->>'id')::bigint DESC
        )
        FROM (
          SELECT elem
          FROM jsonb_array_elements(v_data) AS elem
          LIMIT v_limit
        ) trimmed
      ),
      '[]'::jsonb
    );
  END IF;

  IF v_has_more AND COALESCE(jsonb_array_length(v_data), 0) > 0 THEN
    v_next_cursor := jsonb_build_object(
      'created_at', v_data->(jsonb_array_length(v_data) - 1)->>'created_at',
      'id', (v_data->(jsonb_array_length(v_data) - 1)->>'id')::bigint
    );
  END IF;

  RETURN jsonb_build_object(
    'data', v_data,
    'meta', jsonb_build_object(
      'has_more', v_has_more,
      'next_cursor', v_next_cursor
    )
  );
END;
$$;

ALTER FUNCTION "public"."list_pp_order_lines_for_customer_page"(
    bigint, text, text, integer, timestamp with time zone, bigint
) OWNER TO "postgres";

GRANT ALL ON FUNCTION "public"."list_pp_order_lines_for_customer_page"(
    bigint, text, text, integer, timestamp with time zone, bigint
) TO "anon", "authenticated", "service_role";


CREATE OR REPLACE FUNCTION "public"."list_pp_ar_bills_for_customer_page"(
    "p_tenant_id" bigint,
    "p_search" "text" DEFAULT NULL::"text",
    "p_status_bucket" "text" DEFAULT NULL::"text",
    "p_kind" "text" DEFAULT 'all'::"text",
    "p_limit" integer DEFAULT 25,
    "p_cursor_id" bigint DEFAULT NULL::bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_group_id bigint;
  v_limit integer;
  v_search text;
  v_bucket text;
  v_kind text;
  v_data jsonb;
  v_fetched integer;
  v_has_more boolean := false;
  v_next_cursor bigint := NULL;
BEGIN
  SELECT r.people_group_id INTO v_group_id
  FROM public._pp_resolve_proxy_customer_member(p_tenant_id) r
  LIMIT 1;

  IF v_group_id IS NULL THEN
    RAISE EXCEPTION 'Proxy customer membership required' USING ERRCODE = '42501';
  END IF;

  v_limit := greatest(1, least(COALESCE(p_limit, 25), 100));
  v_search := nullif(btrim(COALESCE(p_search, '')), '');
  v_bucket := nullif(lower(btrim(COALESCE(p_status_bucket, ''))), '');
  IF v_bucket = 'all' THEN
    v_bucket := NULL;
  END IF;
  v_kind := nullif(lower(btrim(COALESCE(p_kind, 'all'))), '');

  IF v_bucket IS NOT NULL AND v_bucket NOT IN ('draft', 'issued', 'paid') THEN
    RAISE EXCEPTION 'invalid_arguments: status_bucket must be draft, issued, paid, or all';
  END IF;

  IF v_kind IS NOT NULL AND v_kind NOT IN ('all', 'proxy_purchase_ar', 'proxy_purchase_ar_cargo') THEN
    RAISE EXCEPTION 'invalid_arguments: p_kind must be all, proxy_purchase_ar, or proxy_purchase_ar_cargo';
  END IF;

  SELECT COALESCE(jsonb_agg(q.row_json ORDER BY q.bill_id DESC), '[]'::jsonb)
  INTO v_data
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
        nullif(b.meta->>'pp_customer_group_id', '')::bigint = v_group_id
        OR cg.id = v_group_id
      )
      AND (
        v_bucket IS NULL
        OR (v_bucket = 'draft' AND b.status = 'draft')
        OR (v_bucket = 'issued' AND b.status IN ('issued', 'partial'))
        OR (v_bucket = 'paid' AND b.status IN ('paid', 'written_off'))
      )
      AND (
        v_search IS NULL
        OR COALESCE(b.invoice_no, '') ILIKE '%' || v_search || '%'
        OR ('Bill #' || b.id::text) ILIKE '%' || v_search || '%'
        OR COALESCE(b.meta->>'pp_origin_order_number', '') ILIKE '%' || v_search || '%'
        OR COALESCE(b.meta->>'pp_store_host', '') ILIKE '%' || v_search || '%'
        OR EXISTS (
          SELECT 1
          FROM money_kernel.bill_bundle_items bi2
          JOIN money_kernel.bill_bundles bb2
            ON bb2.id = bi2.bundle_id
            AND bb2.tenant_id = bi2.tenant_id
            AND bb2.status <> 'voided'
          WHERE bi2.tenant_id = b.tenant_id
            AND bi2.bill_id = b.id
            AND COALESCE(bb2.bundle_no, '') ILIKE '%' || v_search || '%'
        )
        OR EXISTS (
          SELECT 1
          FROM money_kernel.bill_lines bl2
          JOIN public.pp_order_lines ol2
            ON bl2.source_id ~ '^[0-9]+$'
            AND ol2.id = bl2.source_id::bigint
            AND ol2.tenant_id = b.tenant_id
            AND ol2.deleted_at IS NULL
          LEFT JOIN public.pp_purchase_requests req2
            ON req2.id = ol2.purchase_request_id
            AND req2.tenant_id = b.tenant_id
            AND req2.deleted_at IS NULL
          WHERE bl2.tenant_id = b.tenant_id
            AND bl2.bill_id = b.id
            AND bl2.source_entity = 'pp_order_line'
            AND (
              ol2.url ILIKE '%' || v_search || '%'
              OR COALESCE(req2.request_number, '') ILIKE '%' || v_search || '%'
            )
        )
      )
      AND (p_cursor_id IS NULL OR b.id < p_cursor_id)
    ORDER BY b.id DESC
    LIMIT v_limit + 1
  ) q;

  v_fetched := COALESCE(jsonb_array_length(v_data), 0);
  IF v_fetched > v_limit THEN
    v_has_more := true;
    v_data := COALESCE(
      (
        SELECT jsonb_agg(elem ORDER BY (elem->>'bill_id')::bigint DESC)
        FROM (
          SELECT elem
          FROM jsonb_array_elements(v_data) AS elem
          LIMIT v_limit
        ) trimmed
      ),
      '[]'::jsonb
    );
  END IF;

  IF v_has_more AND COALESCE(jsonb_array_length(v_data), 0) > 0 THEN
    v_next_cursor := (v_data->(jsonb_array_length(v_data) - 1)->>'bill_id')::bigint;
  END IF;

  RETURN jsonb_build_object(
    'data', v_data,
    'meta', jsonb_build_object(
      'has_more', v_has_more,
      'next_cursor', v_next_cursor
    )
  );
END;
$$;

ALTER FUNCTION "public"."list_pp_ar_bills_for_customer_page"(
    bigint, text, text, text, integer, bigint
) OWNER TO "postgres";

GRANT ALL ON FUNCTION "public"."list_pp_ar_bills_for_customer_page"(
    bigint, text, text, text, integer, bigint
) TO "anon", "authenticated", "service_role";
