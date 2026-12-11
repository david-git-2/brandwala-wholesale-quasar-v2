CREATE OR REPLACE FUNCTION "public"."list_pp_order_lines_for_supplier_page"(
    "p_tenant_id" bigint,
    "p_people_group_member_id" bigint DEFAULT NULL::bigint,
    "p_exclude_placement_statuses" "text"[] DEFAULT NULL::"text"[],
    "p_placement_statuses" "text"[] DEFAULT NULL::"text"[],
    "p_only_ordered" boolean DEFAULT false,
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
  v_data jsonb;
  v_fetched integer;
  v_has_more boolean := false;
  v_next_cursor jsonb := NULL;
BEGIN
  SELECT r.people_group_id INTO v_group_id
  FROM public._pp_resolve_proxy_supplier_member(p_tenant_id, p_people_group_member_id) r
  LIMIT 1;

  IF v_group_id IS NULL THEN
    RAISE EXCEPTION 'Proxy supplier membership required' USING ERRCODE = '42501';
  END IF;

  v_limit := greatest(1, least(COALESCE(p_limit, 25), 100));

  SELECT COALESCE(
    jsonb_agg(q.row_json ORDER BY q.created_at DESC, q.id DESC),
    '[]'::jsonb
  )
  INTO v_data
  FROM (
    SELECT
      l.id,
      l.created_at,
      public._pp_order_line_to_json(l, ship.shipment_id, ship.shipment_status)
      || jsonb_build_object(
        'customer_group_name', cg.name,
        'supplier_group_name', sg.name,
        'request_number', req.request_number,
        'request_bucket_instructions', req.bucket_instructions,
        'purchase_batches', public._pp_order_line_purchase_batches_json(p_tenant_id, l.id)
      ) AS row_json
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
      AND l.pp_supplier_group_id IS NOT NULL
      AND l.pp_supplier_group_id = v_group_id
      AND l.deleted_at IS NULL
      AND (
        p_exclude_placement_statuses IS NULL
        OR cardinality(p_exclude_placement_statuses) = 0
        OR NOT (l.placement_status = ANY (p_exclude_placement_statuses))
      )
      AND (
        p_placement_statuses IS NULL
        OR cardinality(p_placement_statuses) = 0
        OR l.placement_status = ANY (p_placement_statuses)
      )
      AND (
        p_only_ordered IS NOT TRUE
        OR COALESCE(l.placed_qty, 0) > 0
        OR EXISTS (
          SELECT 1
          FROM public.pp_purchase_batches b
          WHERE b.tenant_id = p_tenant_id
            AND b.order_line_id = l.id
            AND b.deleted_at IS NULL
            AND b.placed_qty > 0
        )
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

ALTER FUNCTION "public"."list_pp_order_lines_for_supplier_page"(
  "p_tenant_id" bigint, "p_people_group_member_id" bigint,
  "p_exclude_placement_statuses" "text"[], "p_placement_statuses" "text"[],
  "p_only_ordered" boolean, integer, timestamp with time zone, bigint
) OWNER TO "postgres";

GRANT ALL ON FUNCTION "public"."list_pp_order_lines_for_supplier_page"(
  bigint, bigint, text[], text[], boolean, integer, timestamp with time zone, bigint
) TO "anon", "authenticated", "service_role";

CREATE OR REPLACE FUNCTION "public"."list_pp_order_lines_page"(
    "p_tenant_id" bigint,
    "p_pp_customer_group_id" bigint DEFAULT NULL::bigint,
    "p_pp_supplier_group_id" bigint DEFAULT NULL::bigint,
    "p_shipment_id" bigint DEFAULT NULL::bigint,
    "p_purchase_request_id" bigint DEFAULT NULL::bigint,
    "p_placement_statuses" "text"[] DEFAULT NULL::"text"[],
    "p_url_hosts" "text"[] DEFAULT NULL::"text"[],
    "p_unbilled_ap" boolean DEFAULT NULL::boolean,
    "p_unbilled_ar" boolean DEFAULT NULL::boolean,
    "p_stages" "text"[] DEFAULT NULL::"text"[],
    "p_statuses" "text"[] DEFAULT NULL::"text"[],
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
  v_limit integer;
  v_data jsonb;
  v_fetched integer;
  v_has_more boolean := false;
  v_next_cursor jsonb := NULL;
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  v_limit := greatest(1, least(COALESCE(p_limit, 25), 100));

  SELECT COALESCE(
    jsonb_agg(q.row_json ORDER BY q.created_at DESC, q.id DESC),
    '[]'::jsonb
  )
  INTO v_data
  FROM (
    SELECT
      l.id,
      l.created_at,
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
      ) AS row_json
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
      AND (p_pp_customer_group_id IS NULL OR l.pp_customer_group_id = p_pp_customer_group_id)
      AND (p_pp_supplier_group_id IS NULL OR l.pp_supplier_group_id = p_pp_supplier_group_id)
      AND (
        p_shipment_id IS NULL
        OR EXISTS (
          SELECT 1
          FROM public.pp_shipment_line slf
          WHERE slf.tenant_id = p_tenant_id
            AND slf.order_line_id = l.id
            AND slf.shipment_id = p_shipment_id
            AND slf.deleted_at IS NULL
        )
      )
      AND (p_purchase_request_id IS NULL OR l.purchase_request_id = p_purchase_request_id)
      AND (
        p_placement_statuses IS NULL
        OR cardinality(p_placement_statuses) = 0
        OR l.placement_status = ANY(p_placement_statuses)
      )
      AND (
        p_url_hosts IS NULL
        OR cardinality(p_url_hosts) = 0
        OR public._pp_order_line_url_host(l.url) = ANY(p_url_hosts)
      )
      AND (
        p_unbilled_ap IS NOT TRUE
        OR public._pp_order_line_ap_billable_qty(p_tenant_id, l.id) > 0
      )
      AND (
        p_unbilled_ar IS NOT TRUE
        OR public._pp_order_line_ar_billable_qty(p_tenant_id, l.id) > 0
      )
      AND (
        p_stages IS NULL
        OR cardinality(p_stages) = 0
        OR EXISTS (
          SELECT 1
          FROM unnest(p_stages) AS st(stage)
          WHERE public._pp_order_line_matches_stage(p_tenant_id, l, st.stage)
        )
      )
      AND (
        p_statuses IS NULL
        OR cardinality(p_statuses) = 0
        OR l.status = ANY (p_statuses)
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

ALTER FUNCTION "public"."list_pp_order_lines_page"(
  "p_tenant_id" bigint,
  "p_pp_customer_group_id" bigint,
  "p_pp_supplier_group_id" bigint,
  "p_shipment_id" bigint,
  "p_purchase_request_id" bigint,
  "p_placement_statuses" "text"[],
  "p_url_hosts" "text"[],
  "p_unbilled_ap" boolean,
  "p_unbilled_ar" boolean,
  "p_stages" "text"[],
  "p_statuses" "text"[],
  integer,
  timestamp with time zone,
  bigint
) OWNER TO "postgres";

GRANT ALL ON FUNCTION "public"."list_pp_order_lines_page"(
  bigint, bigint, bigint, bigint, bigint, text[], text[], boolean, boolean, text[], text[], integer, timestamp with time zone, bigint
) TO "anon", "authenticated", "service_role";
