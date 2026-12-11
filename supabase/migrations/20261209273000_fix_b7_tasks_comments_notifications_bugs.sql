-- Group B7 fixes: tasks guardrails, comments trimming & app-scope isolation,
-- and notifications opt-out enforcement + RPC privilege hardening.

-- ============================================================================
-- 1. Tasks: Guardrail trigger for assigned_user_ids & immutable fields
-- ============================================================================
CREATE OR REPLACE FUNCTION "public"."trg_fn_tasks_guardrails"()
RETURNS "trigger"
LANGUAGE "plpgsql"
SECURITY DEFINER
SET "search_path" TO 'public', 'auth'
AS $$
DECLARE
  v_invalid_user_count integer;
BEGIN
  IF TG_OP = 'UPDATE' THEN
    IF OLD."tenant_id" IS DISTINCT FROM NEW."tenant_id" THEN
      RAISE EXCEPTION 'Cannot change task tenant_id' USING ERRCODE = '42501';
    END IF;

    IF OLD."created_by_user_id" IS DISTINCT FROM NEW."created_by_user_id" THEN
      RAISE EXCEPTION 'Cannot change task created_by_user_id' USING ERRCODE = '42501';
    END IF;
  END IF;

  IF cardinality(COALESCE(NEW."assigned_user_ids", '{}'::"uuid"[])) > 0
     AND (TG_OP = 'INSERT' OR NEW."assigned_user_ids" IS DISTINCT FROM OLD."assigned_user_ids") THEN
    SELECT count(*)
    INTO v_invalid_user_count
    FROM unnest(NEW."assigned_user_ids") AS "req"("user_id")
    WHERE "req"."user_id" IS NULL
       OR NOT EXISTS (
         SELECT 1
         FROM "auth"."users" "u"
         INNER JOIN "public"."memberships" "m"
           ON lower(TRIM(BOTH FROM "m"."email")) = lower(TRIM(BOTH FROM "u"."email"))
         LEFT JOIN "public"."tenant_roles" "tr" ON "tr"."id" = "m"."tenant_role_id"
         WHERE "u"."id" = "req"."user_id"
           AND "m"."tenant_id" = NEW."tenant_id"
           AND "m"."is_active" = true
           AND "m"."role" = ANY (ARRAY['owner'::"public"."app_role", 'manager'::"public"."app_role", 'staff'::"public"."app_role", 'viewer'::"public"."app_role"])
           AND ("m"."tenant_role_id" IS NULL OR "tr"."scope" = 'app'::"text")
       );

    IF v_invalid_user_count > 0 THEN
      RAISE EXCEPTION 'All assigned users must be active app-scoped members of tenant %', NEW."tenant_id" USING ERRCODE = '22023';
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

ALTER FUNCTION "public"."trg_fn_tasks_guardrails"() OWNER TO "postgres";

DROP TRIGGER IF EXISTS "trg_tasks_guardrails" ON "public"."tasks";
CREATE TRIGGER "trg_tasks_guardrails"
  BEFORE INSERT OR UPDATE ON "public"."tasks"
  FOR EACH ROW EXECUTE FUNCTION "public"."trg_fn_tasks_guardrails"();

-- ============================================================================
-- 2. Comments: Trim entity_type/entity_id in list_comments & enforce app-scope
-- ============================================================================
DROP POLICY IF EXISTS "comments_select" ON "public"."comments";
CREATE POLICY "comments_select" ON "public"."comments"
  FOR SELECT TO "authenticated"
  USING ("public"."has_active_app_tenant_membership"("tenant_id"));

CREATE OR REPLACE FUNCTION "public"."list_comments"(
    "p_tenant_id" bigint,
    "p_entity_type" "text",
    "p_entity_id" "text"
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_entity_type "text";
  v_entity_id "text";
BEGIN
  IF NOT "public"."has_active_app_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  v_entity_type := TRIM(BOTH FROM COALESCE("p_entity_type", ''));
  v_entity_id := TRIM(BOTH FROM COALESCE("p_entity_id", ''));

  RETURN (
    SELECT COALESCE(
      jsonb_agg(
        jsonb_build_object(
          'id', "c"."id",
          'tenant_id', "c"."tenant_id",
          'entity_type', "c"."entity_type",
          'entity_id', "c"."entity_id",
          'body', "c"."body",
          'created_by', "c"."created_by",
          'created_at', "c"."created_at"
        )
        ORDER BY "c"."created_at" ASC
      ),
      '[]'::"jsonb"
    )
    FROM "public"."comments" "c"
    WHERE "c"."tenant_id" = "p_tenant_id"
      AND "c"."entity_type" = v_entity_type
      AND "c"."entity_id" = v_entity_id
      AND "c"."deleted_at" IS NULL
  );
END;
$$;

CREATE OR REPLACE FUNCTION "public"."add_comment"(
    "p_tenant_id" bigint,
    "p_entity_type" "text",
    "p_entity_id" "text",
    "p_body" "text"
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_body "text";
  v_row "public"."comments"%ROWTYPE;
BEGIN
  IF NOT "public"."has_active_app_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  v_body := TRIM(BOTH FROM COALESCE("p_body", ''));
  IF "length"(v_body) = 0 THEN
    RAISE EXCEPTION 'Comment body is required' USING ERRCODE = '22023';
  END IF;

  INSERT INTO "public"."comments" (
    "tenant_id",
    "entity_type",
    "entity_id",
    "body",
    "created_by"
  )
  VALUES (
    "p_tenant_id",
    TRIM(BOTH FROM "p_entity_type"),
    TRIM(BOTH FROM "p_entity_id"),
    v_body,
    "public"."current_user_email"()
  )
  RETURNING * INTO v_row;

  RETURN jsonb_build_object(
    'id', v_row."id",
    'tenant_id', v_row."tenant_id",
    'entity_type', v_row."entity_type",
    'entity_id', v_row."entity_id",
    'body', v_row."body",
    'created_by', v_row."created_by",
    'created_at', v_row."created_at"
  );
END;
$$;

CREATE OR REPLACE FUNCTION "public"."soft_delete_comment"(
    "p_tenant_id" bigint,
    "p_comment_id" bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_email "text";
  v_updated integer;
BEGIN
  IF NOT "public"."has_active_app_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  v_email := "public"."current_user_email"();

  UPDATE "public"."comments"
  SET "deleted_at" = "now"()
  WHERE "id" = "p_comment_id"
    AND "tenant_id" = "p_tenant_id"
    AND "created_by" = v_email
    AND "deleted_at" IS NULL;

  GET DIAGNOSTICS v_updated = ROW_COUNT;

  IF v_updated = 0 THEN
    RAISE EXCEPTION 'Comment not found or not allowed to delete' USING ERRCODE = '42501';
  END IF;

  RETURN jsonb_build_object('ok', true, 'id', "p_comment_id");
END;
$$;

-- ============================================================================
-- 3. Notifications: Opt-out enforcement & RPC privilege hardening
-- ============================================================================
CREATE OR REPLACE FUNCTION "public"."enqueue_notification"(
    "p_tenant_id" bigint,
    "p_operating_tenant_id" bigint,
    "p_audience" "public"."notification_audience",
    "p_event_type" "text",
    "p_title" "text",
    "p_body" "text" DEFAULT NULL::"text",
    "p_link_path" "text" DEFAULT NULL::"text",
    "p_entity_type" "text" DEFAULT NULL::"text",
    "p_entity_id" "text" DEFAULT NULL::"text",
    "p_recipient_user_ids" "uuid"[] DEFAULT NULL::"uuid"[],
    "p_module_key" "text" DEFAULT NULL::"text",
    "p_action" "text" DEFAULT 'view'::"text"
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_books_tenant_id bigint;
  v_notification_id uuid;
  v_recipient_user_ids uuid[];
  v_title text := trim(coalesce(p_title, ''));
  v_event_type text := trim(coalesce(p_event_type, ''));
BEGIN
  IF p_tenant_id IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'p_tenant_id is required');
  END IF;

  IF v_title = '' THEN
    RETURN jsonb_build_object('success', false, 'error', 'p_title is required');
  END IF;

  IF v_event_type = '' THEN
    RETURN jsonb_build_object('success', false, 'error', 'p_event_type is required');
  END IF;

  IF p_audience = 'assignee_only'
     AND (p_recipient_user_ids IS NULL OR cardinality(p_recipient_user_ids) = 0) THEN
    RETURN jsonb_build_object('success', false, 'error', 'assignee_only requires p_recipient_user_ids');
  END IF;

  v_books_tenant_id := public.resolve_books_tenant_id(p_tenant_id);

  v_recipient_user_ids := public.resolve_notification_recipient_user_ids(
    v_books_tenant_id,
    p_operating_tenant_id,
    p_audience,
    p_recipient_user_ids,
    p_module_key,
    p_action
  );

  -- Enforce per-user event opt-out preferences
  SELECT COALESCE(array_agg(DISTINCT u_id), ARRAY[]::uuid[])
  INTO v_recipient_user_ids
  FROM unnest(COALESCE(v_recipient_user_ids, ARRAY[]::uuid[])) AS u_id
  WHERE NOT EXISTS (
    SELECT 1
    FROM public.user_notification_preferences pref
    WHERE pref.user_id = u_id
      AND lower(coalesce(pref.event_preferences ->> v_event_type, 'true')) = 'false'
  );

  IF v_recipient_user_ids IS NULL OR cardinality(v_recipient_user_ids) = 0 THEN
    RETURN jsonb_build_object(
      'success', true,
      'notification_id', NULL,
      'tenant_id', v_books_tenant_id,
      'operating_tenant_id', p_operating_tenant_id,
      'recipient_count', 0,
      'recipient_user_ids', '[]'::jsonb
    );
  END IF;

  INSERT INTO public.notifications (
    tenant_id,
    operating_tenant_id,
    event_type,
    title,
    body,
    link_path,
    entity_type,
    entity_id
  )
  VALUES (
    v_books_tenant_id,
    p_operating_tenant_id,
    v_event_type,
    v_title,
    nullif(trim(coalesce(p_body, '')), ''),
    nullif(trim(coalesce(p_link_path, '')), ''),
    nullif(trim(coalesce(p_entity_type, '')), ''),
    nullif(trim(coalesce(p_entity_id, '')), '')
  )
  RETURNING id INTO v_notification_id;

  INSERT INTO public.notification_recipients (notification_id, user_id)
  SELECT v_notification_id, recipient_user_id
  FROM unnest(v_recipient_user_ids) AS recipient_user_id
  ON CONFLICT (notification_id, user_id) DO NOTHING;

  RETURN jsonb_build_object(
    'success', true,
    'notification_id', v_notification_id,
    'tenant_id', v_books_tenant_id,
    'operating_tenant_id', p_operating_tenant_id,
    'recipient_count', cardinality(v_recipient_user_ids),
    'recipient_user_ids', to_jsonb(v_recipient_user_ids)
  );
END;
$$;

REVOKE ALL ON FUNCTION "public"."enqueue_notification"(
  bigint, bigint, "public"."notification_audience", "text", "text", "text", "text", "text", "text", "uuid"[], "text", "text"
) FROM PUBLIC, "anon", "authenticated";

GRANT EXECUTE ON FUNCTION "public"."enqueue_notification"(
  bigint, bigint, "public"."notification_audience", "text", "text", "text", "text", "text", "text", "uuid"[], "text", "text"
) TO "service_role";

CREATE OR REPLACE FUNCTION "public"."set_notification_dispatch_settings"(
    "p_functions_url" "text",
    "p_service_role_key" "text"
) RETURNS "void"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
BEGIN
  INSERT INTO public.notification_dispatch_settings (id, functions_url, service_role_key)
  VALUES (
    1,
    coalesce(nullif(trim(p_functions_url), ''), 'http://kong:8000'),
    nullif(trim(p_service_role_key), '')
  )
  ON CONFLICT (id) DO UPDATE SET
    functions_url = EXCLUDED.functions_url,
    service_role_key = EXCLUDED.service_role_key;
END;
$$;

REVOKE ALL ON FUNCTION "public"."set_notification_dispatch_settings"("p_functions_url" "text", "p_service_role_key" "text") FROM PUBLIC, "anon", "authenticated";
GRANT EXECUTE ON FUNCTION "public"."set_notification_dispatch_settings"("p_functions_url" "text", "p_service_role_key" "text") TO "service_role";
