CREATE OR REPLACE FUNCTION "public"."list_pp_purchase_requests"("p_tenant_id" bigint)
RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  RETURN (
    SELECT COALESCE(
      jsonb_agg(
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
          'people_group_id', req.people_group_id,
          'people_group_name', g.name,
          'bucket_instructions', req.bucket_instructions,
          'line_count', COALESCE(agg.line_count, 0),
          'line_summary', jsonb_build_object(
            'requested', COALESCE(agg.requested_count, 0),
            'processing', COALESCE(agg.processing_count, 0),
            'done', COALESCE(agg.done_count, 0),
            'cancelled', COALESCE(agg.cancelled_count, 0)
          ),
          'store_hosts', to_jsonb(COALESCE(agg.store_hosts, '{}'::text[]))
        )
        ORDER BY req.created_at DESC, req.id DESC
      ),
      '[]'::jsonb
    )
    FROM public.pp_purchase_requests req
    INNER JOIN public.pp_people_group g ON g.id = req.people_group_id AND g.deleted_at IS NULL
    LEFT JOIN LATERAL (
      SELECT
        count(*)::bigint AS line_count,
        count(*) FILTER (WHERE l.status IN ('draft', 'requested'))::bigint AS requested_count,
        count(*) FILTER (WHERE l.status = 'processing')::bigint AS processing_count,
        count(*) FILTER (WHERE l.status = 'done')::bigint AS done_count,
        count(*) FILTER (WHERE l.status = 'cancelled')::bigint AS cancelled_count,
        COALESCE(
          array_agg(DISTINCT public._pp_order_line_url_host(l.url))
            FILTER (WHERE length(public._pp_order_line_url_host(l.url)) > 0),
          '{}'::text[]
        ) AS store_hosts
      FROM public.pp_order_lines l
      WHERE l.tenant_id = p_tenant_id
        AND l.purchase_request_id = req.id
        AND l.deleted_at IS NULL
    ) agg ON true
    WHERE req.tenant_id = p_tenant_id
      AND req.deleted_at IS NULL
      AND req.status = 'requested'
  );
END;
$$;

ALTER FUNCTION "public"."list_pp_purchase_requests"("p_tenant_id" bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION public.list_pp_purchase_requests_for_staff_page(
  p_tenant_id bigint,
  p_limit integer DEFAULT 25,
  p_cursor_created_at timestamp with time zone DEFAULT NULL,
  p_cursor_id bigint DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO public
AS $$
DECLARE
  v_limit integer;
  v_data jsonb;
  v_fetched integer;
  v_has_more boolean := false;
  v_next_cursor jsonb := NULL;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  v_limit := greatest(1, least(COALESCE(p_limit, 25), 100));

  SELECT COALESCE(
    jsonb_agg(page.row_json ORDER BY page.created_at DESC, page.id DESC),
    '[]'::jsonb
  )
  INTO v_data
  FROM (
    SELECT
      req.id,
      req.created_at,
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
        'people_group_id', req.people_group_id,
        'people_group_name', g.name,
        'bucket_instructions', req.bucket_instructions,
        'line_count', COALESCE(agg.line_count, 0),
        'line_summary', jsonb_build_object(
          'requested', COALESCE(agg.requested_count, 0),
          'processing', COALESCE(agg.processing_count, 0),
          'done', COALESCE(agg.done_count, 0),
          'cancelled', COALESCE(agg.cancelled_count, 0)
        ),
        'store_hosts', to_jsonb(COALESCE(agg.store_hosts, '{}'::text[]))
      ) AS row_json
    FROM public.pp_purchase_requests req
    INNER JOIN public.pp_people_group g ON g.id = req.people_group_id AND g.deleted_at IS NULL
    LEFT JOIN LATERAL (
      SELECT
        count(*)::bigint AS line_count,
        count(*) FILTER (WHERE l.status IN ('draft', 'requested'))::bigint AS requested_count,
        count(*) FILTER (WHERE l.status = 'processing')::bigint AS processing_count,
        count(*) FILTER (WHERE l.status = 'done')::bigint AS done_count,
        count(*) FILTER (WHERE l.status = 'cancelled')::bigint AS cancelled_count,
        COALESCE(
          array_agg(DISTINCT public._pp_order_line_url_host(l.url))
            FILTER (WHERE length(public._pp_order_line_url_host(l.url)) > 0),
          '{}'::text[]
        ) AS store_hosts
      FROM public.pp_order_lines l
      WHERE l.tenant_id = p_tenant_id
        AND l.purchase_request_id = req.id
        AND l.deleted_at IS NULL
    ) agg ON true
    WHERE req.tenant_id = p_tenant_id
      AND req.deleted_at IS NULL
      AND req.status = 'requested'
      AND (
        p_cursor_created_at IS NULL
        OR p_cursor_id IS NULL
        OR (req.created_at, req.id) < (p_cursor_created_at, p_cursor_id)
      )
    ORDER BY req.created_at DESC, req.id DESC
    LIMIT v_limit + 1
  ) page;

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

ALTER FUNCTION public.list_pp_purchase_requests_for_staff_page(
  bigint, integer, timestamp with time zone, bigint
) OWNER TO postgres;
