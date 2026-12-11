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

CREATE OR REPLACE TRIGGER "trg_tasks_guardrails"
    BEFORE INSERT OR UPDATE ON "public"."tasks"
    FOR EACH ROW EXECUTE FUNCTION "public"."trg_fn_tasks_guardrails"();
