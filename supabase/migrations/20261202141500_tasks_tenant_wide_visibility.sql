-- Allow all active app-scoped members in a tenant to view, update, and soft-delete any task in the tenant.

DROP POLICY IF EXISTS "tasks_select" ON "public"."tasks";
CREATE POLICY "tasks_select" ON "public"."tasks"
    FOR SELECT TO "authenticated"
    USING ("public"."has_active_app_tenant_membership"("tenant_id"));

DROP POLICY IF EXISTS "tasks_update" ON "public"."tasks";
CREATE POLICY "tasks_update" ON "public"."tasks"
    FOR UPDATE TO "authenticated"
    USING ("public"."has_active_app_tenant_membership"("tenant_id"))
    WITH CHECK ("public"."has_active_app_tenant_membership"("tenant_id"));

DROP POLICY IF EXISTS "tasks_delete" ON "public"."tasks";
CREATE POLICY "tasks_delete" ON "public"."tasks"
    FOR DELETE TO "authenticated"
    USING ("public"."has_active_app_tenant_membership"("tenant_id"));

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
    "p_limit" integer DEFAULT 30
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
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

CREATE OR REPLACE FUNCTION "public"."update_task"(
    "p_tenant_id" bigint,
    "p_task_id" bigint,
    "p_entry_type" "text" DEFAULT NULL::"text",
    "p_title" "text" DEFAULT NULL::"text",
    "p_description" "text" DEFAULT NULL::"text",
    "p_status" "text" DEFAULT NULL::"text",
    "p_priority" "text" DEFAULT NULL::"text",
    "p_due_date" date DEFAULT NULL::date,
    "p_project_slug" "text" DEFAULT NULL::"text",
    "p_assigned_user_ids" "uuid"[] DEFAULT NULL::"uuid"[],
    "p_clear_description" boolean DEFAULT false,
    "p_clear_due_date" boolean DEFAULT false,
    "p_clear_project_slug" boolean DEFAULT false
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'auth'
    AS $$
DECLARE
  v_existing "public"."tasks"%ROWTYPE;
  v_entry_type "text";
  v_title "text";
  v_description "text";
  v_status "text";
  v_priority "text";
  v_due_date date;
  v_project_slug "text";
  v_assigned_user_ids "uuid"[];
  v_invalid_user_count integer;
  v_row "public"."tasks"%ROWTYPE;
BEGIN
  IF NOT "public"."has_active_app_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  SELECT *
  INTO v_existing
  FROM "public"."tasks" "t"
  WHERE "t"."id" = "p_task_id"
    AND "t"."tenant_id" = "p_tenant_id"
    AND "t"."deleted_at" IS NULL;

  IF v_existing."id" IS NULL THEN
    RAISE EXCEPTION 'Task not found or not allowed to update' USING ERRCODE = '42501';
  END IF;

  v_entry_type := COALESCE(NULLIF(lower(TRIM(BOTH FROM COALESCE("p_entry_type", ''))), ''), v_existing."entry_type");
  IF v_entry_type NOT IN ('task', 'event', 'note') THEN
    RAISE EXCEPTION 'Invalid entry_type: %', "p_entry_type" USING ERRCODE = '22023';
  END IF;

  IF "p_title" IS NOT NULL THEN
    v_title := TRIM(BOTH FROM "p_title");
    IF "length"(v_title) = 0 THEN
      RAISE EXCEPTION 'Title is required' USING ERRCODE = '22023';
    END IF;
  ELSE
    v_title := v_existing."title";
  END IF;

  IF "p_clear_description" THEN
    v_description := NULL;
  ELSIF "p_description" IS NOT NULL THEN
    v_description := NULLIF(TRIM(BOTH FROM "p_description"), '');
  ELSE
    v_description := v_existing."description";
  END IF;

  IF v_entry_type = 'task' THEN
    v_status := COALESCE(
      NULLIF(lower(TRIM(BOTH FROM COALESCE("p_status", ''))), ''),
      v_existing."status",
      'todo'
    );
    IF v_status NOT IN ('todo', 'in_progress', 'done') THEN
      RAISE EXCEPTION 'Invalid status: %', "p_status" USING ERRCODE = '22023';
    END IF;

    v_priority := COALESCE(
      NULLIF(lower(TRIM(BOTH FROM COALESCE("p_priority", ''))), ''),
      v_existing."priority",
      'medium'
    );
    IF v_priority NOT IN ('low', 'medium', 'high') THEN
      RAISE EXCEPTION 'Invalid priority: %', "p_priority" USING ERRCODE = '22023';
    END IF;
  ELSE
    v_status := NULL;
    v_priority := NULL;
  END IF;

  IF "p_clear_due_date" THEN
    v_due_date := NULL;
  ELSIF "p_due_date" IS NOT NULL THEN
    v_due_date := "p_due_date";
  ELSE
    v_due_date := v_existing."due_date";
  END IF;

  IF "p_clear_project_slug" THEN
    v_project_slug := NULL;
  ELSIF "p_project_slug" IS NOT NULL THEN
    v_project_slug := NULLIF(lower(TRIM(BOTH FROM "p_project_slug")), '');
  ELSE
    v_project_slug := v_existing."project_slug";
  END IF;

  IF v_project_slug IS NOT NULL AND NOT EXISTS (
    SELECT 1
    FROM "public"."task_projects" "p"
    WHERE "p"."tenant_id" = "p_tenant_id"
      AND "p"."slug" = v_project_slug
  ) THEN
    RAISE EXCEPTION 'Project "%" does not exist for tenant %', v_project_slug, "p_tenant_id" USING ERRCODE = '22023';
  END IF;

  IF "p_assigned_user_ids" IS NOT NULL THEN
    SELECT COALESCE(array_agg(DISTINCT "uid"), '{}'::"uuid"[])
    INTO v_assigned_user_ids
    FROM unnest("p_assigned_user_ids") AS "uid"
    WHERE "uid" IS NOT NULL;

    IF cardinality(v_assigned_user_ids) > 0 THEN
      SELECT count(*)
      INTO v_invalid_user_count
      FROM unnest(v_assigned_user_ids) AS "req"("user_id")
      WHERE NOT EXISTS (
        SELECT 1
        FROM "auth"."users" "u"
        INNER JOIN "public"."memberships" "m"
          ON lower(TRIM(BOTH FROM "m"."email")) = lower(TRIM(BOTH FROM "u"."email"))
        LEFT JOIN "public"."tenant_roles" "tr" ON "tr"."id" = "m"."tenant_role_id"
        WHERE "u"."id" = "req"."user_id"
          AND "m"."tenant_id" = "p_tenant_id"
          AND "m"."is_active" = true
          AND "m"."role" = ANY (ARRAY['owner'::"public"."app_role", 'manager'::"public"."app_role", 'staff'::"public"."app_role", 'viewer'::"public"."app_role"])
          AND ("m"."tenant_role_id" IS NULL OR "tr"."scope" = 'app'::"text")
      );

      IF v_invalid_user_count > 0 THEN
        RAISE EXCEPTION 'All assigned users must be active app-scoped members of tenant %', "p_tenant_id" USING ERRCODE = '22023';
      END IF;
    END IF;
  ELSE
    v_assigned_user_ids := v_existing."assigned_user_ids";
  END IF;

  UPDATE "public"."tasks"
  SET "entry_type" = v_entry_type,
      "title" = v_title,
      "description" = v_description,
      "status" = v_status,
      "priority" = v_priority,
      "due_date" = v_due_date,
      "project_slug" = v_project_slug,
      "assigned_user_ids" = v_assigned_user_ids
  WHERE "id" = "p_task_id"
    AND "tenant_id" = "p_tenant_id"
  RETURNING * INTO v_row;

  RETURN jsonb_build_object(
    'id', v_row."id",
    'tenant_id', v_row."tenant_id",
    'entry_type', v_row."entry_type",
    'title', v_row."title",
    'description', v_row."description",
    'status', v_row."status",
    'priority', v_row."priority",
    'due_date', v_row."due_date",
    'project_slug', v_row."project_slug",
    'created_by_user_id', v_row."created_by_user_id",
    'created_by', v_row."created_by",
    'assigned_user_ids', v_row."assigned_user_ids",
    'created_at', v_row."created_at",
    'updated_at', v_row."updated_at"
  );
END;
$$;

CREATE OR REPLACE FUNCTION "public"."soft_delete_task"(
    "p_tenant_id" bigint,
    "p_task_id" bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_updated integer;
BEGIN
  IF NOT "public"."has_active_app_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  UPDATE "public"."tasks"
  SET "deleted_at" = "now"()
  WHERE "id" = "p_task_id"
    AND "tenant_id" = "p_tenant_id"
    AND "deleted_at" IS NULL;

  GET DIAGNOSTICS v_updated = ROW_COUNT;

  IF v_updated = 0 THEN
    RAISE EXCEPTION 'Task not found or not allowed to delete' USING ERRCODE = '42501';
  END IF;

  RETURN jsonb_build_object('ok', true, 'id', "p_task_id");
END;
$$;
