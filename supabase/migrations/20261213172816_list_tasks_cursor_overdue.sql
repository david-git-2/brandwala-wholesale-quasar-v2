-- Add p_overdue to list_tasks_cursor (due_date < current_date, status todo/in_progress).

DROP FUNCTION IF EXISTS "public"."list_tasks_cursor"(
    bigint,
    "text",
    "text",
    "text",
    "uuid",
    "text",
    "text",
    timestamp with time zone,
    bigint,
    integer
);

CREATE OR REPLACE FUNCTION "public"."list_tasks_cursor"(
    "p_tenant_id" bigint,
    "p_entry_type" "text" DEFAULT NULL::"text",
    "p_status" "text" DEFAULT NULL::"text",
    "p_priority" "text" DEFAULT NULL::"text",
    "p_assigned_user_id" "uuid" DEFAULT NULL::"uuid",
    "p_project_slug" "text" DEFAULT NULL::"text",
    "p_search" "text" DEFAULT NULL::"text",
    "p_cursor_created_at" timestamp with time zone DEFAULT NULL::timestamp with time zone,
    "p_cursor_id" bigint DEFAULT NULL::bigint,
    "p_limit" integer DEFAULT 30,
    "p_overdue" boolean DEFAULT false
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_uid "uuid";
  v_limit integer;
  v_entry_type "text";
  v_status "text";
  v_priority "text";
  v_project_slug "text";
  v_search "text";
  v_items "jsonb";
  v_has_more boolean;
  v_next_cursor "jsonb";
BEGIN
  IF NOT "public"."has_active_app_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  v_uid := "auth"."uid"();
  v_limit := LEAST(GREATEST(COALESCE("p_limit", 30), 1), 100);
  v_entry_type := NULLIF(lower(TRIM(BOTH FROM COALESCE("p_entry_type", ''))), '');
  v_status := NULLIF(lower(TRIM(BOTH FROM COALESCE("p_status", ''))), '');
  v_priority := NULLIF(lower(TRIM(BOTH FROM COALESCE("p_priority", ''))), '');
  v_project_slug := NULLIF(lower(TRIM(BOTH FROM COALESCE("p_project_slug", ''))), '');
  v_search := NULLIF(TRIM(BOTH FROM COALESCE("p_search", '')), '');

  WITH "matched" AS (
    SELECT
      "t"."id",
      "t"."tenant_id",
      "t"."entry_type",
      "t"."title",
      "t"."description",
      "t"."status",
      "t"."priority",
      "t"."due_date",
      "t"."project_slug",
      "t"."created_by_user_id",
      "t"."created_by",
      "t"."assigned_user_ids",
      "t"."created_at",
      "t"."updated_at"
    FROM "public"."tasks" "t"
    WHERE "t"."tenant_id" = "p_tenant_id"
      AND "t"."deleted_at" IS NULL
      AND (v_entry_type IS NULL OR "t"."entry_type" = v_entry_type)
      AND (v_status IS NULL OR "t"."status" = v_status)
      AND (v_priority IS NULL OR "t"."priority" = v_priority)
      AND ("p_assigned_user_id" IS NULL OR "p_assigned_user_id" = ANY ("t"."assigned_user_ids"))
      AND (
        COALESCE("p_overdue", false) IS FALSE
        OR (
          "t"."due_date" IS NOT NULL
          AND "t"."due_date" < CURRENT_DATE
          AND "t"."status" IN ('todo', 'in_progress')
        )
      )
      AND (v_project_slug IS NULL OR "t"."project_slug" = v_project_slug)
      AND (
        v_search IS NULL
        OR "t"."title" ILIKE ('%' || v_search || '%')
        OR COALESCE("t"."description", '') ILIKE ('%' || v_search || '%')
      )
      AND (
        "p_cursor_created_at" IS NULL
        OR "p_cursor_id" IS NULL
        OR ("t"."created_at", "t"."id") < ("p_cursor_created_at", "p_cursor_id")
      )
    ORDER BY "t"."created_at" DESC, "t"."id" DESC
    LIMIT v_limit + 1
  ),
  "numbered" AS (
    SELECT *, row_number() OVER () AS "rn"
    FROM "matched"
  ),
  "page" AS (
    SELECT *
    FROM "numbered"
    WHERE "rn" <= v_limit
  )
  SELECT
    COALESCE(
      (
        SELECT jsonb_agg(
          jsonb_build_object(
            'id', "p"."id",
            'tenant_id', "p"."tenant_id",
            'entry_type', "p"."entry_type",
            'title', "p"."title",
            'description', "p"."description",
            'status', "p"."status",
            'priority', "p"."priority",
            'due_date', "p"."due_date",
            'project_slug', "p"."project_slug",
            'created_by_user_id', "p"."created_by_user_id",
            'created_by', "p"."created_by",
            'assigned_user_ids', "p"."assigned_user_ids",
            'created_at', "p"."created_at",
            'updated_at', "p"."updated_at"
          )
          ORDER BY "p"."rn" ASC
        )
        FROM "page" "p"
      ),
      '[]'::"jsonb"
    ),
    EXISTS (SELECT 1 FROM "numbered" WHERE "rn" > v_limit),
    (
      SELECT jsonb_build_object('created_at', "p"."created_at", 'id', "p"."id")
      FROM "page" "p"
      ORDER BY "p"."rn" DESC
      LIMIT 1
    )
  INTO v_items, v_has_more, v_next_cursor;

  RETURN jsonb_build_object(
    'items', v_items,
    'nextCursor', CASE WHEN v_has_more THEN v_next_cursor ELSE NULL END
  );
END;
$$;

ALTER FUNCTION "public"."list_tasks_cursor"(
    "p_tenant_id" bigint,
    "p_entry_type" "text",
    "p_status" "text",
    "p_priority" "text",
    "p_assigned_user_id" "uuid",
    "p_project_slug" "text",
    "p_search" "text",
    "p_cursor_created_at" timestamp with time zone,
    "p_cursor_id" bigint,
    "p_limit" integer,
    "p_overdue" boolean
) OWNER TO "postgres";

GRANT ALL ON FUNCTION "public"."list_tasks_cursor"(
    "p_tenant_id" bigint,
    "p_entry_type" "text",
    "p_status" "text",
    "p_priority" "text",
    "p_assigned_user_id" "uuid",
    "p_project_slug" "text",
    "p_search" "text",
    "p_cursor_created_at" timestamp with time zone,
    "p_cursor_id" bigint,
    "p_limit" integer,
    "p_overdue" boolean
) TO "anon";
GRANT ALL ON FUNCTION "public"."list_tasks_cursor"(
    "p_tenant_id" bigint,
    "p_entry_type" "text",
    "p_status" "text",
    "p_priority" "text",
    "p_assigned_user_id" "uuid",
    "p_project_slug" "text",
    "p_search" "text",
    "p_cursor_created_at" timestamp with time zone,
    "p_cursor_id" bigint,
    "p_limit" integer,
    "p_overdue" boolean
) TO "authenticated";
GRANT ALL ON FUNCTION "public"."list_tasks_cursor"(
    "p_tenant_id" bigint,
    "p_entry_type" "text",
    "p_status" "text",
    "p_priority" "text",
    "p_assigned_user_id" "uuid",
    "p_project_slug" "text",
    "p_search" "text",
    "p_cursor_created_at" timestamp with time zone,
    "p_cursor_id" bigint,
    "p_limit" integer,
    "p_overdue" boolean
) TO "service_role";
