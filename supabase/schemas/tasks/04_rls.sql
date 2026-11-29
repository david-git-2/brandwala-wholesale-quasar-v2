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
