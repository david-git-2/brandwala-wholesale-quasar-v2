-- Fix Group B1 Multi-Tenant RLS & Access Control gaps:
-- 1. Split shop_orders_customer_owner (FOR ALL) into SELECT + INSERT so customers cannot directly UPDATE/DELETE orders.
-- 2. Include is_superadmin() in is_tenant_staff(p_tenant_id).
-- 3. Allow superadmin, owner, manager (alongside admin/staff) in investors INSERT/UPDATE/DELETE policies.
-- 4. Validate p_investor_id belongs to p_tenant_id in get_investor_capital_report.
-- 5. Restrict tasks write RLS policies and mutation RPCs (create_task, update_task, soft_delete_task) to exclude read-only 'viewer' role.

-- 1. shop_orders: split customer owner policy into SELECT + INSERT
DROP POLICY IF EXISTS "shop_orders_customer_owner" ON "public"."shop_orders";
DROP POLICY IF EXISTS "shop_orders_customer_owner_select" ON "public"."shop_orders";
DROP POLICY IF EXISTS "shop_orders_customer_owner_insert" ON "public"."shop_orders";

CREATE POLICY "shop_orders_customer_owner_select" ON "public"."shop_orders"
  FOR SELECT
  USING ("public"."is_cart_owner"("customer_group_id", "tenant_id"));

CREATE POLICY "shop_orders_customer_owner_insert" ON "public"."shop_orders"
  FOR INSERT
  WITH CHECK ("public"."is_cart_owner"("customer_group_id", "tenant_id"));

-- 2. is_tenant_staff: include is_superadmin()
CREATE OR REPLACE FUNCTION "public"."is_tenant_staff"("p_tenant_id" bigint) RETURNS boolean
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
  select
    public.is_superadmin()
    or exists (
      select 1
      from public.memberships m
      where (m.tenant_id = p_tenant_id or m.tenant_id = public.resolve_books_tenant_id(p_tenant_id))
        and lower(trim(m.email)) = public.current_user_email()
        and m.is_active = true
        and (
          m.role = 'superadmin'::public.app_role
          or m.role = 'admin'::public.app_role
          or public.has_module_action(m.tenant_id, 'shop_order_mgmt', 'view')
        )
    );
$$;

-- 3. investors DML policies: include superadmin, owner, manager alongside admin/staff
DROP POLICY IF EXISTS "investors_delete" ON "public"."investors";
CREATE POLICY "investors_delete" ON "public"."investors"
  FOR DELETE TO "authenticated"
  USING (
    "public"."is_superadmin"()
    OR "public"."is_network_owner"("tenant_id")
    OR "public"."is_tenant_manager"("tenant_id")
    OR (EXISTS (
      SELECT 1
      FROM "public"."memberships" "m"
      WHERE "m"."tenant_id" = "investors"."tenant_id"
        AND lower(TRIM(BOTH FROM "m"."email")) = "public"."current_user_email"()
        AND "m"."is_active" = true
        AND "m"."role" = ANY (ARRAY['owner'::"public"."app_role", 'manager'::"public"."app_role", 'admin'::"public"."app_role", 'staff'::"public"."app_role"])
    ))
  );

DROP POLICY IF EXISTS "investors_insert" ON "public"."investors";
CREATE POLICY "investors_insert" ON "public"."investors"
  FOR INSERT TO "authenticated"
  WITH CHECK (
    "public"."is_superadmin"()
    OR "public"."is_network_owner"("tenant_id")
    OR "public"."is_tenant_manager"("tenant_id")
    OR (EXISTS (
      SELECT 1
      FROM "public"."memberships" "m"
      WHERE "m"."tenant_id" = "investors"."tenant_id"
        AND lower(TRIM(BOTH FROM "m"."email")) = "public"."current_user_email"()
        AND "m"."is_active" = true
        AND "m"."role" = ANY (ARRAY['owner'::"public"."app_role", 'manager'::"public"."app_role", 'admin'::"public"."app_role", 'staff'::"public"."app_role"])
    ))
  );

DROP POLICY IF EXISTS "investors_update" ON "public"."investors";
CREATE POLICY "investors_update" ON "public"."investors"
  FOR UPDATE TO "authenticated"
  USING (
    "public"."is_superadmin"()
    OR "public"."is_network_owner"("tenant_id")
    OR "public"."is_tenant_manager"("tenant_id")
    OR (EXISTS (
      SELECT 1
      FROM "public"."memberships" "m"
      WHERE "m"."tenant_id" = "investors"."tenant_id"
        AND lower(TRIM(BOTH FROM "m"."email")) = "public"."current_user_email"()
        AND "m"."is_active" = true
        AND "m"."role" = ANY (ARRAY['owner'::"public"."app_role", 'manager'::"public"."app_role", 'admin'::"public"."app_role", 'staff'::"public"."app_role"])
    ))
  )
  WITH CHECK (
    "public"."is_superadmin"()
    OR "public"."is_network_owner"("tenant_id")
    OR "public"."is_tenant_manager"("tenant_id")
    OR (EXISTS (
      SELECT 1
      FROM "public"."memberships" "m"
      WHERE "m"."tenant_id" = "investors"."tenant_id"
        AND lower(TRIM(BOTH FROM "m"."email")) = "public"."current_user_email"()
        AND "m"."is_active" = true
        AND "m"."role" = ANY (ARRAY['owner'::"public"."app_role", 'manager'::"public"."app_role", 'admin'::"public"."app_role", 'staff'::"public"."app_role"])
    ))
  );

-- 4. get_investor_capital_report: verify p_investor_id belongs to p_tenant_id
CREATE OR REPLACE FUNCTION "public"."get_investor_capital_report"("p_tenant_id" bigint, "p_investor_id" bigint, "p_start_date" "date", "p_end_date" "date") RETURNS "jsonb"
    LANGUAGE "plpgsql" STABLE SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
  v_deposits numeric(12,2);
  v_withdrawals numeric(12,2);
  v_profit numeric(12,2);
  v_starting_balance numeric(12,2);
  v_ending_balance numeric(12,2);
  v_starting_deposits numeric(12,2);
  v_starting_withdrawals numeric(12,2);
  v_starting_profit numeric(12,2);
  v_books_id bigint;
begin
  if not exists (
    select 1
    from public.investors i
    where i.id = p_investor_id
      and i.tenant_id = p_tenant_id
  ) then
    raise exception 'investor not found in tenant';
  end if;

  if not (
    public.membership_has_module_action(p_tenant_id, 'investor_reports', 'view')
    or (public.auth_investor_id() = p_investor_id)
  ) then
    raise exception 'not allowed';
  end if;

  v_books_id := public.resolve_books_tenant_id(p_tenant_id);

  v_deposits := public.investor_uwl_flow_total_range(p_tenant_id, p_investor_id, 'in', p_start_date, p_end_date);
  v_withdrawals := public.investor_uwl_flow_total_range(p_tenant_id, p_investor_id, 'out', p_start_date, p_end_date);

  select coalesce(sum(si.computed_profit), 0) into v_profit
  from public.shipment_investments si
  where si.investor_id = p_investor_id
    and si.tenant_id = v_books_id
    and si.status = 'active'
    and si.profit_status = 'realized'
    and si.updated_at::date >= p_start_date and si.updated_at::date <= p_end_date;

  v_starting_deposits := public.investor_uwl_flow_total_range(
    p_tenant_id, p_investor_id, 'in', '1970-01-01'::date, p_start_date - 1
  );
  v_starting_withdrawals := public.investor_uwl_flow_total_range(
    p_tenant_id, p_investor_id, 'out', '1970-01-01'::date, p_start_date - 1
  );

  select coalesce(sum(si.computed_profit), 0) into v_starting_profit
  from public.shipment_investments si
  where si.investor_id = p_investor_id
    and si.tenant_id = v_books_id
    and si.status = 'active'
    and si.profit_status = 'realized'
    and si.updated_at::date < p_start_date;

  v_starting_balance := v_starting_deposits + v_starting_profit - v_starting_withdrawals;
  v_ending_balance := v_starting_balance + v_deposits + v_profit - v_withdrawals;

  return jsonb_build_object(
    'investor_id', p_investor_id,
    'start_date', p_start_date,
    'end_date', p_end_date,
    'starting_balance', v_starting_balance,
    'deposits_sum', v_deposits,
    'withdrawals_sum', v_withdrawals,
    'profit_earned_sum', v_profit,
    'ending_balance', v_ending_balance
  );
end;
$$;

-- 5. tasks: exclude read-only 'viewer' role from tasks write RLS and mutation RPCs
CREATE OR REPLACE FUNCTION "public"."can_write_app_tenant_tasks"(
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
        AND "m"."role" = ANY (ARRAY['owner'::"public"."app_role", 'manager'::"public"."app_role", 'staff'::"public"."app_role"])
        AND ("m"."tenant_role_id" IS NULL OR "tr"."scope" = 'app'::"text")
    );
$$;

ALTER FUNCTION "public"."can_write_app_tenant_tasks"("p_tenant_id" bigint) OWNER TO "postgres";
GRANT ALL ON FUNCTION "public"."can_write_app_tenant_tasks"("p_tenant_id" bigint) TO "authenticated";
GRANT ALL ON FUNCTION "public"."can_write_app_tenant_tasks"("p_tenant_id" bigint) TO "service_role";

DROP POLICY IF EXISTS "tasks_insert" ON "public"."tasks";
CREATE POLICY "tasks_insert" ON "public"."tasks"
    FOR INSERT TO "authenticated"
    WITH CHECK (
        "public"."can_write_app_tenant_tasks"("tenant_id")
        AND "created_by_user_id" = "auth"."uid"()
    );

DROP POLICY IF EXISTS "tasks_update" ON "public"."tasks";
CREATE POLICY "tasks_update" ON "public"."tasks"
    FOR UPDATE TO "authenticated"
    USING ("public"."can_write_app_tenant_tasks"("tenant_id"))
    WITH CHECK ("public"."can_write_app_tenant_tasks"("tenant_id"));

DROP POLICY IF EXISTS "tasks_delete" ON "public"."tasks";
CREATE POLICY "tasks_delete" ON "public"."tasks"
    FOR DELETE TO "authenticated"
    USING ("public"."can_write_app_tenant_tasks"("tenant_id"));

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
  IF NOT "public"."can_write_app_tenant_tasks"("p_tenant_id") THEN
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
      RAISE EXCEPTION 'One or more assigned users are not active app members of tenant %', "p_tenant_id" USING ERRCODE = '22023';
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
  IF NOT "public"."can_write_app_tenant_tasks"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  v_uid := "auth"."uid"();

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
  IF NOT "public"."can_write_app_tenant_tasks"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  v_uid := "auth"."uid"();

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

-- 6. investor_tenant_can_view: include is_superadmin() so superadmin can SELECT investors (and INSERT ... RETURNING)
CREATE OR REPLACE FUNCTION "public"."investor_tenant_can_view"("p_tenant_id" bigint) RETURNS boolean
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
  select
    public.is_superadmin()
    or public.membership_has_module_action(p_tenant_id, 'investor_profiles', 'view')
    or public.membership_has_module_action(p_tenant_id, 'investor_capital_ledger', 'view')
    or public.membership_has_module_action(p_tenant_id, 'investor_shipment_share', 'view')
    or public.membership_has_module_action(p_tenant_id, 'investor_reports', 'view');
$$;
