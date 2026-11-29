-- Tasks domain tables (Bullet Journal-style internal work tracking)

CREATE TABLE IF NOT EXISTS "public"."task_projects" (
    "id" bigserial NOT NULL,
    "tenant_id" bigint NOT NULL,
    "name" "text" NOT NULL,
    "slug" "text" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "task_projects_pkey" PRIMARY KEY ("id"),
    CONSTRAINT "task_projects_tenant_slug_key" UNIQUE ("tenant_id", "slug"),
    CONSTRAINT "task_projects_name_not_blank" CHECK (("length"(TRIM(BOTH FROM "name")) > 0)),
    CONSTRAINT "task_projects_slug_not_blank" CHECK (("length"(TRIM(BOTH FROM "slug")) > 0)),
    CONSTRAINT "task_projects_tenant_id_fkey" FOREIGN KEY ("tenant_id") REFERENCES "public"."tenants"("id") ON DELETE CASCADE
);

ALTER TABLE "public"."task_projects" OWNER TO "postgres";

CREATE TABLE IF NOT EXISTS "public"."tasks" (
    "id" bigserial NOT NULL,
    "tenant_id" bigint NOT NULL,
    "entry_type" "text" DEFAULT 'task'::"text" NOT NULL,
    "title" "text" NOT NULL,
    "description" "text",
    "status" "text" DEFAULT 'todo'::"text",
    "priority" "text" DEFAULT 'medium'::"text",
    "due_date" date,
    "project_slug" "text",
    "created_by_user_id" "uuid" DEFAULT "auth"."uid"() NOT NULL,
    "created_by" "text" DEFAULT "public"."current_user_email"() NOT NULL,
    "assigned_user_ids" "uuid"[] DEFAULT '{}'::"uuid"[] NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "deleted_at" timestamp with time zone,
    CONSTRAINT "tasks_pkey" PRIMARY KEY ("id"),
    CONSTRAINT "tasks_entry_type_check" CHECK (("entry_type" = ANY (ARRAY['task'::"text", 'event'::"text", 'note'::"text"]))),
    CONSTRAINT "tasks_title_not_blank" CHECK (("length"(TRIM(BOTH FROM "title")) > 0)),
    CONSTRAINT "tasks_status_check" CHECK ((("status" IS NULL) OR ("status" = ANY (ARRAY['todo'::"text", 'in_progress'::"text", 'done'::"text"])))),
    CONSTRAINT "tasks_priority_check" CHECK ((("priority" IS NULL) OR ("priority" = ANY (ARRAY['low'::"text", 'medium'::"text", 'high'::"text"])))),
    CONSTRAINT "tasks_entry_type_status_priority_check" CHECK ((("entry_type" = 'task'::"text" AND "status" IS NOT NULL AND "priority" IS NOT NULL) OR ("entry_type" = ANY (ARRAY['event'::"text", 'note'::"text"]) AND "status" IS NULL AND "priority" IS NULL))),
    CONSTRAINT "tasks_tenant_id_fkey" FOREIGN KEY ("tenant_id") REFERENCES "public"."tenants"("id") ON DELETE CASCADE,
    CONSTRAINT "tasks_tenant_project_slug_fkey" FOREIGN KEY ("tenant_id", "project_slug") REFERENCES "public"."task_projects"("tenant_id", "slug") ON UPDATE CASCADE ON DELETE SET NULL ("project_slug")
);

ALTER TABLE "public"."tasks" OWNER TO "postgres";

CREATE INDEX IF NOT EXISTS "tasks_tenant_cursor_active_idx"
    ON "public"."tasks" USING "btree" ("tenant_id", "created_at" DESC, "id" DESC)
    WHERE ("deleted_at" IS NULL);

CREATE INDEX IF NOT EXISTS "tasks_assigned_user_ids_gin_idx"
    ON "public"."tasks" USING "gin" ("assigned_user_ids")
    WHERE ("deleted_at" IS NULL);

CREATE OR REPLACE TRIGGER "trg_tasks_updated_at"
    BEFORE UPDATE ON "public"."tasks"
    FOR EACH ROW EXECUTE FUNCTION "public"."set_updated_at"();
-- Tasks domain RPCs and membership helpers

CREATE OR REPLACE FUNCTION "public"."has_active_app_tenant_membership"(
    "p_tenant_id" bigint
) RETURNS boolean
    LANGUAGE "sql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
  SELECT
    "public"."is_superadmin"()
    OR "public"."is_network_owner"("p_tenant_id")
    OR EXISTS (
      SELECT 1
      FROM "public"."memberships" "m"
      LEFT JOIN "public"."tenant_roles" "tr" ON "tr"."id" = "m"."tenant_role_id"
      WHERE "m"."tenant_id" = "p_tenant_id"
        AND "public"."membership_email_matches_current_user"("m"."email")
        AND "m"."is_active" = true
        AND "m"."role" = ANY (ARRAY['owner'::"public"."app_role", 'manager'::"public"."app_role", 'staff'::"public"."app_role", 'viewer'::"public"."app_role"])
        AND ("m"."tenant_role_id" IS NULL OR "tr"."scope" = 'app'::"text")
    );
$$;

ALTER FUNCTION "public"."has_active_app_tenant_membership"("p_tenant_id" bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."is_app_tenant_owner"(
    "p_tenant_id" bigint
) RETURNS boolean
    LANGUAGE "sql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
  SELECT
    "public"."is_superadmin"()
    OR "public"."is_network_owner"("p_tenant_id")
    OR EXISTS (
      SELECT 1
      FROM "public"."memberships" "m"
      LEFT JOIN "public"."tenant_roles" "tr" ON "tr"."id" = "m"."tenant_role_id"
      WHERE "m"."tenant_id" = "p_tenant_id"
        AND "public"."membership_email_matches_current_user"("m"."email")
        AND "m"."is_active" = true
        AND "m"."role" = 'owner'::"public"."app_role"
        AND ("m"."tenant_role_id" IS NULL OR "tr"."scope" = 'app'::"text")
    );
$$;

ALTER FUNCTION "public"."is_app_tenant_owner"("p_tenant_id" bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."list_app_tenant_members"(
    "p_tenant_id" bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public', 'auth'
    AS $$
BEGIN
  IF NOT "public"."has_active_app_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  RETURN (
    SELECT COALESCE(
      jsonb_agg(
        jsonb_build_object(
          'user_id', "sub"."user_id",
          'email', "sub"."email",
          'name', "sub"."name",
          'role', "sub"."role",
          'tenant_role_id', "sub"."tenant_role_id",
          'tenant_role_name', "sub"."tenant_role_name"
        )
        ORDER BY COALESCE(NULLIF(TRIM(BOTH FROM "sub"."name"), ''), "sub"."email") ASC, "sub"."user_id" ASC
      ),
      '[]'::"jsonb"
    )
    FROM (
      SELECT DISTINCT ON ("u"."id")
        "u"."id" AS "user_id",
        lower(TRIM(BOTH FROM "m"."email")) AS "email",
        COALESCE(
          NULLIF(TRIM(BOTH FROM "m"."name"), ''),
          NULLIF(TRIM(BOTH FROM "u"."raw_user_meta_data"->>'full_name'), ''),
          NULLIF(TRIM(BOTH FROM "u"."raw_user_meta_data"->>'name'), '')
        ) AS "name",
        "m"."role"::"text" AS "role",
        "m"."tenant_role_id" AS "tenant_role_id",
        "tr"."name" AS "tenant_role_name"
      FROM "public"."memberships" "m"
      INNER JOIN "auth"."users" "u" ON lower(TRIM(BOTH FROM "u"."email")) = lower(TRIM(BOTH FROM "m"."email"))
      LEFT JOIN "public"."tenant_roles" "tr" ON "tr"."id" = "m"."tenant_role_id"
      WHERE "m"."tenant_id" = "p_tenant_id"
        AND "m"."is_active" = true
        AND "m"."role" = ANY (ARRAY['owner'::"public"."app_role", 'manager'::"public"."app_role", 'staff'::"public"."app_role", 'viewer'::"public"."app_role"])
        AND ("m"."tenant_role_id" IS NULL OR "tr"."scope" = 'app'::"text")
      ORDER BY "u"."id", "m"."id" ASC
    ) "sub"
  );
END;
$$;

ALTER FUNCTION "public"."list_app_tenant_members"("p_tenant_id" bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."list_task_projects"(
    "p_tenant_id" bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
BEGIN
  IF NOT "public"."has_active_app_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  RETURN (
    SELECT COALESCE(
      jsonb_agg(
        jsonb_build_object(
          'id', "p"."id",
          'tenant_id', "p"."tenant_id",
          'name', "p"."name",
          'slug', "p"."slug",
          'created_at', "p"."created_at"
        )
        ORDER BY "p"."name" ASC, "p"."id" ASC
      ),
      '[]'::"jsonb"
    )
    FROM "public"."task_projects" "p"
    WHERE "p"."tenant_id" = "p_tenant_id"
  );
END;
$$;

ALTER FUNCTION "public"."list_task_projects"("p_tenant_id" bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."create_task_project"(
    "p_tenant_id" bigint,
    "p_name" "text",
    "p_slug" "text"
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_name "text";
  v_slug "text";
  v_row "public"."task_projects"%ROWTYPE;
BEGIN
  IF NOT "public"."is_app_tenant_owner"("p_tenant_id") THEN
    RAISE EXCEPTION 'Only tenant owners can manage task projects' USING ERRCODE = '42501';
  END IF;

  v_name := TRIM(BOTH FROM COALESCE("p_name", ''));
  v_slug := lower(TRIM(BOTH FROM COALESCE("p_slug", '')));

  IF "length"(v_name) = 0 THEN
    RAISE EXCEPTION 'Project name is required' USING ERRCODE = '22023';
  END IF;

  IF "length"(v_slug) = 0 THEN
    RAISE EXCEPTION 'Project slug is required' USING ERRCODE = '22023';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM "public"."task_projects" "p"
    WHERE "p"."tenant_id" = "p_tenant_id"
      AND "p"."slug" = v_slug
  ) THEN
    RAISE EXCEPTION 'Project slug "%" already exists for this tenant', v_slug USING ERRCODE = '23505';
  END IF;

  INSERT INTO "public"."task_projects" ("tenant_id", "name", "slug")
  VALUES ("p_tenant_id", v_name, v_slug)
  RETURNING * INTO v_row;

  RETURN jsonb_build_object(
    'id', v_row."id",
    'tenant_id', v_row."tenant_id",
    'name', v_row."name",
    'slug', v_row."slug",
    'created_at', v_row."created_at"
  );
END;
$$;

ALTER FUNCTION "public"."create_task_project"("p_tenant_id" bigint, "p_name" "text", "p_slug" "text") OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."update_task_project"(
    "p_tenant_id" bigint,
    "p_project_id" bigint,
    "p_name" "text",
    "p_slug" "text"
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_name "text";
  v_slug "text";
  v_row "public"."task_projects"%ROWTYPE;
BEGIN
  IF NOT "public"."is_app_tenant_owner"("p_tenant_id") THEN
    RAISE EXCEPTION 'Only tenant owners can manage task projects' USING ERRCODE = '42501';
  END IF;

  v_name := TRIM(BOTH FROM COALESCE("p_name", ''));
  v_slug := lower(TRIM(BOTH FROM COALESCE("p_slug", '')));

  IF "length"(v_name) = 0 THEN
    RAISE EXCEPTION 'Project name is required' USING ERRCODE = '22023';
  END IF;

  IF "length"(v_slug) = 0 THEN
    RAISE EXCEPTION 'Project slug is required' USING ERRCODE = '22023';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM "public"."task_projects" "p"
    WHERE "p"."tenant_id" = "p_tenant_id"
      AND "p"."slug" = v_slug
      AND "p"."id" <> "p_project_id"
  ) THEN
    RAISE EXCEPTION 'Project slug "%" already exists for this tenant', v_slug USING ERRCODE = '23505';
  END IF;

  UPDATE "public"."task_projects"
  SET "name" = v_name,
      "slug" = v_slug
  WHERE "id" = "p_project_id"
    AND "tenant_id" = "p_tenant_id"
  RETURNING * INTO v_row;

  IF v_row."id" IS NULL THEN
    RAISE EXCEPTION 'Project not found' USING ERRCODE = 'P0002';
  END IF;

  RETURN jsonb_build_object(
    'id', v_row."id",
    'tenant_id', v_row."tenant_id",
    'name', v_row."name",
    'slug', v_row."slug",
    'created_at', v_row."created_at"
  );
END;
$$;

ALTER FUNCTION "public"."update_task_project"("p_tenant_id" bigint, "p_project_id" bigint, "p_name" "text", "p_slug" "text") OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."delete_task_project"(
    "p_tenant_id" bigint,
    "p_project_id" bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_deleted integer;
BEGIN
  IF NOT "public"."is_app_tenant_owner"("p_tenant_id") THEN
    RAISE EXCEPTION 'Only tenant owners can manage task projects' USING ERRCODE = '42501';
  END IF;

  DELETE FROM "public"."task_projects"
  WHERE "id" = "p_project_id"
    AND "tenant_id" = "p_tenant_id";

  GET DIAGNOSTICS v_deleted = ROW_COUNT;

  IF v_deleted = 0 THEN
    RAISE EXCEPTION 'Project not found' USING ERRCODE = 'P0002';
  END IF;

  RETURN jsonb_build_object('ok', true, 'id', "p_project_id");
END;
$$;

ALTER FUNCTION "public"."delete_task_project"("p_tenant_id" bigint, "p_project_id" bigint) OWNER TO "postgres";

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
      AND (
        "t"."created_by_user_id" = v_uid
        OR v_uid = ANY ("t"."assigned_user_ids")
      )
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
    "p_limit" integer
) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."create_task"(
    "p_tenant_id" bigint,
    "p_entry_type" "text" DEFAULT 'task'::"text",
    "p_title" "text" DEFAULT NULL::"text",
    "p_description" "text" DEFAULT NULL::"text",
    "p_status" "text" DEFAULT NULL::"text",
    "p_priority" "text" DEFAULT NULL::"text",
    "p_due_date" date DEFAULT NULL::date,
    "p_project_slug" "text" DEFAULT NULL::"text",
    "p_assigned_user_ids" "uuid"[] DEFAULT '{}'::"uuid"[]
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'auth'
    AS $$
DECLARE
  v_entry_type "text";
  v_title "text";
  v_description "text";
  v_status "text";
  v_priority "text";
  v_project_slug "text";
  v_assigned_user_ids "uuid"[];
  v_invalid_user_count integer;
  v_row "public"."tasks"%ROWTYPE;
BEGIN
  IF NOT "public"."has_active_app_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  v_entry_type := lower(TRIM(BOTH FROM COALESCE("p_entry_type", 'task')));
  IF v_entry_type NOT IN ('task', 'event', 'note') THEN
    RAISE EXCEPTION 'Invalid entry_type: %', "p_entry_type" USING ERRCODE = '22023';
  END IF;

  v_title := TRIM(BOTH FROM COALESCE("p_title", ''));
  IF "length"(v_title) = 0 THEN
    RAISE EXCEPTION 'Title is required' USING ERRCODE = '22023';
  END IF;

  v_description := NULLIF(TRIM(BOTH FROM COALESCE("p_description", '')), '');

  IF v_entry_type = 'task' THEN
    v_status := COALESCE(NULLIF(lower(TRIM(BOTH FROM COALESCE("p_status", ''))), ''), 'todo');
    IF v_status NOT IN ('todo', 'in_progress', 'done') THEN
      RAISE EXCEPTION 'Invalid status: %', "p_status" USING ERRCODE = '22023';
    END IF;

    v_priority := COALESCE(NULLIF(lower(TRIM(BOTH FROM COALESCE("p_priority", ''))), ''), 'medium');
    IF v_priority NOT IN ('low', 'medium', 'high') THEN
      RAISE EXCEPTION 'Invalid priority: %', "p_priority" USING ERRCODE = '22023';
    END IF;
  ELSE
    v_status := NULL;
    v_priority := NULL;
  END IF;

  v_project_slug := NULLIF(lower(TRIM(BOTH FROM COALESCE("p_project_slug", ''))), '');
  IF v_project_slug IS NOT NULL AND NOT EXISTS (
    SELECT 1
    FROM "public"."task_projects" "p"
    WHERE "p"."tenant_id" = "p_tenant_id"
      AND "p"."slug" = v_project_slug
  ) THEN
    RAISE EXCEPTION 'Project "%" does not exist for tenant %', v_project_slug, "p_tenant_id" USING ERRCODE = '22023';
  END IF;

  SELECT COALESCE(array_agg(DISTINCT "uid"), '{}'::"uuid"[])
  INTO v_assigned_user_ids
  FROM unnest(COALESCE("p_assigned_user_ids", '{}'::"uuid"[])) AS "uid"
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

  INSERT INTO "public"."tasks" (
    "tenant_id",
    "entry_type",
    "title",
    "description",
    "status",
    "priority",
    "due_date",
    "project_slug",
    "created_by_user_id",
    "created_by",
    "assigned_user_ids"
  )
  VALUES (
    "p_tenant_id",
    v_entry_type,
    v_title,
    v_description,
    v_status,
    v_priority,
    "p_due_date",
    v_project_slug,
    "auth"."uid"(),
    "public"."current_user_email"(),
    v_assigned_user_ids
  )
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

ALTER FUNCTION "public"."create_task"(
    "p_tenant_id" bigint,
    "p_entry_type" "text",
    "p_title" "text",
    "p_description" "text",
    "p_status" "text",
    "p_priority" "text",
    "p_due_date" date,
    "p_project_slug" "text",
    "p_assigned_user_ids" "uuid"[]
) OWNER TO "postgres";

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
  v_uid "uuid";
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

  v_uid := "auth"."uid"();

  SELECT *
  INTO v_existing
  FROM "public"."tasks" "t"
  WHERE "t"."id" = "p_task_id"
    AND "t"."tenant_id" = "p_tenant_id"
    AND "t"."deleted_at" IS NULL
    AND (
      "t"."created_by_user_id" = v_uid
      OR v_uid = ANY ("t"."assigned_user_ids")
    );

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

ALTER FUNCTION "public"."update_task"(
    "p_tenant_id" bigint,
    "p_task_id" bigint,
    "p_entry_type" "text",
    "p_title" "text",
    "p_description" "text",
    "p_status" "text",
    "p_priority" "text",
    "p_due_date" date,
    "p_project_slug" "text",
    "p_assigned_user_ids" "uuid"[],
    "p_clear_description" boolean,
    "p_clear_due_date" boolean,
    "p_clear_project_slug" boolean
) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."soft_delete_task"(
    "p_tenant_id" bigint,
    "p_task_id" bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_uid "uuid";
  v_updated integer;
BEGIN
  IF NOT "public"."has_active_app_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  v_uid := "auth"."uid"();

  UPDATE "public"."tasks"
  SET "deleted_at" = "now"()
  WHERE "id" = "p_task_id"
    AND "tenant_id" = "p_tenant_id"
    AND "deleted_at" IS NULL
    AND (
      "created_by_user_id" = v_uid
      OR v_uid = ANY ("assigned_user_ids")
    );

  GET DIAGNOSTICS v_updated = ROW_COUNT;

  IF v_updated = 0 THEN
    RAISE EXCEPTION 'Task not found or not allowed to delete' USING ERRCODE = '42501';
  END IF;

  RETURN jsonb_build_object('ok', true, 'id', "p_task_id");
END;
$$;

ALTER FUNCTION "public"."soft_delete_task"("p_tenant_id" bigint, "p_task_id" bigint) OWNER TO "postgres";
-- Tasks domain RLS & grants

ALTER TABLE "public"."task_projects" ENABLE ROW LEVEL SECURITY;
ALTER TABLE "public"."tasks" ENABLE ROW LEVEL SECURITY;

-- task_projects policies: all app-scoped members can read; only tenant owners can write
CREATE POLICY "task_projects_select" ON "public"."task_projects"
    FOR SELECT TO "authenticated"
    USING ("public"."has_active_app_tenant_membership"("tenant_id"));

CREATE POLICY "task_projects_insert" ON "public"."task_projects"
    FOR INSERT TO "authenticated"
    WITH CHECK ("public"."is_app_tenant_owner"("tenant_id"));

CREATE POLICY "task_projects_update" ON "public"."task_projects"
    FOR UPDATE TO "authenticated"
    USING ("public"."is_app_tenant_owner"("tenant_id"))
    WITH CHECK ("public"."is_app_tenant_owner"("tenant_id"));

CREATE POLICY "task_projects_delete" ON "public"."task_projects"
    FOR DELETE TO "authenticated"
    USING ("public"."is_app_tenant_owner"("tenant_id"));

-- tasks policies: active app-scoped members can access only entries they created or are assigned to
CREATE POLICY "tasks_select" ON "public"."tasks"
    FOR SELECT TO "authenticated"
    USING (
        "public"."has_active_app_tenant_membership"("tenant_id")
        AND (
            "created_by_user_id" = "auth"."uid"()
            OR "auth"."uid"() = ANY ("assigned_user_ids")
        )
    );

CREATE POLICY "tasks_insert" ON "public"."tasks"
    FOR INSERT TO "authenticated"
    WITH CHECK (
        "public"."has_active_app_tenant_membership"("tenant_id")
        AND "created_by_user_id" = "auth"."uid"()
    );

CREATE POLICY "tasks_update" ON "public"."tasks"
    FOR UPDATE TO "authenticated"
    USING (
        "public"."has_active_app_tenant_membership"("tenant_id")
        AND (
            "created_by_user_id" = "auth"."uid"()
            OR "auth"."uid"() = ANY ("assigned_user_ids")
        )
    )
    WITH CHECK ("public"."has_active_app_tenant_membership"("tenant_id"));

CREATE POLICY "tasks_delete" ON "public"."tasks"
    FOR DELETE TO "authenticated"
    USING (
        "public"."has_active_app_tenant_membership"("tenant_id")
        AND (
            "created_by_user_id" = "auth"."uid"()
            OR "auth"."uid"() = ANY ("assigned_user_ids")
        )
    );

GRANT ALL ON TABLE "public"."task_projects" TO "anon";
GRANT ALL ON TABLE "public"."task_projects" TO "authenticated";
GRANT ALL ON TABLE "public"."task_projects" TO "service_role";

GRANT ALL ON SEQUENCE "public"."task_projects_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."task_projects_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."task_projects_id_seq" TO "service_role";

GRANT ALL ON TABLE "public"."tasks" TO "anon";
GRANT ALL ON TABLE "public"."tasks" TO "authenticated";
GRANT ALL ON TABLE "public"."tasks" TO "service_role";

GRANT ALL ON SEQUENCE "public"."tasks_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."tasks_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."tasks_id_seq" TO "service_role";

GRANT ALL ON FUNCTION "public"."has_active_app_tenant_membership"("p_tenant_id" bigint) TO "anon";
GRANT ALL ON FUNCTION "public"."has_active_app_tenant_membership"("p_tenant_id" bigint) TO "authenticated";
GRANT ALL ON FUNCTION "public"."has_active_app_tenant_membership"("p_tenant_id" bigint) TO "service_role";

GRANT ALL ON FUNCTION "public"."is_app_tenant_owner"("p_tenant_id" bigint) TO "anon";
GRANT ALL ON FUNCTION "public"."is_app_tenant_owner"("p_tenant_id" bigint) TO "authenticated";
GRANT ALL ON FUNCTION "public"."is_app_tenant_owner"("p_tenant_id" bigint) TO "service_role";

GRANT ALL ON FUNCTION "public"."list_app_tenant_members"("p_tenant_id" bigint) TO "anon";
GRANT ALL ON FUNCTION "public"."list_app_tenant_members"("p_tenant_id" bigint) TO "authenticated";
GRANT ALL ON FUNCTION "public"."list_app_tenant_members"("p_tenant_id" bigint) TO "service_role";

GRANT ALL ON FUNCTION "public"."list_task_projects"("p_tenant_id" bigint) TO "anon";
GRANT ALL ON FUNCTION "public"."list_task_projects"("p_tenant_id" bigint) TO "authenticated";
GRANT ALL ON FUNCTION "public"."list_task_projects"("p_tenant_id" bigint) TO "service_role";

GRANT ALL ON FUNCTION "public"."create_task_project"("p_tenant_id" bigint, "p_name" "text", "p_slug" "text") TO "anon";
GRANT ALL ON FUNCTION "public"."create_task_project"("p_tenant_id" bigint, "p_name" "text", "p_slug" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."create_task_project"("p_tenant_id" bigint, "p_name" "text", "p_slug" "text") TO "service_role";

GRANT ALL ON FUNCTION "public"."update_task_project"("p_tenant_id" bigint, "p_project_id" bigint, "p_name" "text", "p_slug" "text") TO "anon";
GRANT ALL ON FUNCTION "public"."update_task_project"("p_tenant_id" bigint, "p_project_id" bigint, "p_name" "text", "p_slug" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."update_task_project"("p_tenant_id" bigint, "p_project_id" bigint, "p_name" "text", "p_slug" "text") TO "service_role";

GRANT ALL ON FUNCTION "public"."delete_task_project"("p_tenant_id" bigint, "p_project_id" bigint) TO "anon";
GRANT ALL ON FUNCTION "public"."delete_task_project"("p_tenant_id" bigint, "p_project_id" bigint) TO "authenticated";
GRANT ALL ON FUNCTION "public"."delete_task_project"("p_tenant_id" bigint, "p_project_id" bigint) TO "service_role";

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
    "p_limit" integer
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
    "p_limit" integer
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
    "p_limit" integer
) TO "service_role";

GRANT ALL ON FUNCTION "public"."create_task"(
    "p_tenant_id" bigint,
    "p_entry_type" "text",
    "p_title" "text",
    "p_description" "text",
    "p_status" "text",
    "p_priority" "text",
    "p_due_date" date,
    "p_project_slug" "text",
    "p_assigned_user_ids" "uuid"[]
) TO "anon";
GRANT ALL ON FUNCTION "public"."create_task"(
    "p_tenant_id" bigint,
    "p_entry_type" "text",
    "p_title" "text",
    "p_description" "text",
    "p_status" "text",
    "p_priority" "text",
    "p_due_date" date,
    "p_project_slug" "text",
    "p_assigned_user_ids" "uuid"[]
) TO "authenticated";
GRANT ALL ON FUNCTION "public"."create_task"(
    "p_tenant_id" bigint,
    "p_entry_type" "text",
    "p_title" "text",
    "p_description" "text",
    "p_status" "text",
    "p_priority" "text",
    "p_due_date" date,
    "p_project_slug" "text",
    "p_assigned_user_ids" "uuid"[]
) TO "service_role";

GRANT ALL ON FUNCTION "public"."update_task"(
    "p_tenant_id" bigint,
    "p_task_id" bigint,
    "p_entry_type" "text",
    "p_title" "text",
    "p_description" "text",
    "p_status" "text",
    "p_priority" "text",
    "p_due_date" date,
    "p_project_slug" "text",
    "p_assigned_user_ids" "uuid"[],
    "p_clear_description" boolean,
    "p_clear_due_date" boolean,
    "p_clear_project_slug" boolean
) TO "anon";
GRANT ALL ON FUNCTION "public"."update_task"(
    "p_tenant_id" bigint,
    "p_task_id" bigint,
    "p_entry_type" "text",
    "p_title" "text",
    "p_description" "text",
    "p_status" "text",
    "p_priority" "text",
    "p_due_date" date,
    "p_project_slug" "text",
    "p_assigned_user_ids" "uuid"[],
    "p_clear_description" boolean,
    "p_clear_due_date" boolean,
    "p_clear_project_slug" boolean
) TO "authenticated";
GRANT ALL ON FUNCTION "public"."update_task"(
    "p_tenant_id" bigint,
    "p_task_id" bigint,
    "p_entry_type" "text",
    "p_title" "text",
    "p_description" "text",
    "p_status" "text",
    "p_priority" "text",
    "p_due_date" date,
    "p_project_slug" "text",
    "p_assigned_user_ids" "uuid"[],
    "p_clear_description" boolean,
    "p_clear_due_date" boolean,
    "p_clear_project_slug" boolean
) TO "service_role";

GRANT ALL ON FUNCTION "public"."soft_delete_task"("p_tenant_id" bigint, "p_task_id" bigint) TO "anon";
GRANT ALL ON FUNCTION "public"."soft_delete_task"("p_tenant_id" bigint, "p_task_id" bigint) TO "authenticated";
GRANT ALL ON FUNCTION "public"."soft_delete_task"("p_tenant_id" bigint, "p_task_id" bigint) TO "service_role";
