CREATE OR REPLACE FUNCTION "public"."list_pp_shipments_page"(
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
  v_limit integer;
  v_search text;
  v_status text;
  v_data jsonb;
  v_fetched integer;
  v_has_more boolean := false;
  v_next_cursor jsonb := NULL;
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  v_limit := greatest(1, least(COALESCE(p_limit, 25), 100));
  v_search := nullif(btrim(COALESCE(p_search, '')), '');
  v_status := nullif(lower(btrim(COALESCE(p_status, ''))), '');
  IF v_status = 'all' THEN
    v_status := NULL;
  END IF;

  IF v_status IS NOT NULL AND v_status NOT IN ('draft', 'cargo_warehouse', 'in_flight', 'local_warehouse', 'cancelled') THEN
    RAISE EXCEPTION 'invalid_arguments: status must be draft, cargo_warehouse, in_flight, local_warehouse, cancelled, or all';
  END IF;

  SELECT COALESCE(
    jsonb_agg(q.row_json ORDER BY q.created_at DESC, q.id DESC),
    '[]'::jsonb
  )
  INTO v_data
  FROM (
    SELECT
      s.id,
      s.created_at,
      public._pp_shipment_to_json(s) AS row_json
    FROM public.pp_shipment s
    WHERE s.tenant_id = p_tenant_id
      AND s.deleted_at IS NULL
      AND (v_status IS NULL OR s.status::text = v_status)
      AND (
        v_search IS NULL
        OR s.shipment_code ILIKE '%' || v_search || '%'
        OR s.name ILIKE '%' || v_search || '%'
      )
      AND (
        p_cursor_created_at IS NULL
        OR p_cursor_id IS NULL
        OR (s.created_at, s.id) < (p_cursor_created_at, p_cursor_id)
      )
    ORDER BY s.created_at DESC, s.id DESC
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

ALTER FUNCTION "public"."list_pp_shipments_page"(
    bigint, text, text, integer, timestamp with time zone, bigint
) OWNER TO "postgres";

GRANT ALL ON FUNCTION "public"."list_pp_shipments_page"(
    bigint, text, text, integer, timestamp with time zone, bigint
) TO "anon";
GRANT ALL ON FUNCTION "public"."list_pp_shipments_page"(
    bigint, text, text, integer, timestamp with time zone, bigint
) TO "authenticated";
GRANT ALL ON FUNCTION "public"."list_pp_shipments_page"(
    bigint, text, text, integer, timestamp with time zone, bigint
) TO "service_role";
