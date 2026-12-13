-- Bulk soft-delete done tasks in one transaction. Rejects todo/event/note ids.

CREATE OR REPLACE FUNCTION "public"."soft_delete_tasks_for_staff"(
    "p_tenant_id" bigint,
    "p_task_ids" bigint[]
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_ids bigint[];
  v_found integer;
  v_invalid integer;
  v_updated integer;
BEGIN
  IF NOT "public"."can_write_app_tenant_tasks"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  SELECT COALESCE(array_agg(DISTINCT "uid"), '{}'::bigint[])
  INTO v_ids
  FROM unnest(COALESCE("p_task_ids", '{}'::bigint[])) AS "uid"
  WHERE "uid" IS NOT NULL;

  IF cardinality(v_ids) = 0 THEN
    RETURN jsonb_build_object('ok', true, 'ids', '[]'::jsonb);
  END IF;

  PERFORM 1
  FROM "public"."tasks" "t"
  WHERE "t"."id" = ANY (v_ids)
    AND "t"."tenant_id" = "p_tenant_id"
  FOR UPDATE;

  SELECT count(*)::integer
  INTO v_found
  FROM "public"."tasks" "t"
  WHERE "t"."id" = ANY (v_ids)
    AND "t"."tenant_id" = "p_tenant_id"
    AND "t"."deleted_at" IS NULL;

  IF v_found <> cardinality(v_ids) THEN
    RAISE EXCEPTION 'Task not found or not allowed to delete' USING ERRCODE = '42501';
  END IF;

  SELECT count(*)::integer
  INTO v_invalid
  FROM "public"."tasks" "t"
  WHERE "t"."id" = ANY (v_ids)
    AND "t"."tenant_id" = "p_tenant_id"
    AND "t"."deleted_at" IS NULL
    AND NOT ("t"."entry_type" = 'task' AND "t"."status" = 'done');

  IF v_invalid > 0 THEN
    RAISE EXCEPTION 'Only done tasks can be deleted' USING ERRCODE = '22023';
  END IF;

  UPDATE "public"."tasks" "t"
  SET "deleted_at" = "now"()
  WHERE "t"."id" = ANY (v_ids)
    AND "t"."tenant_id" = "p_tenant_id"
    AND "t"."deleted_at" IS NULL
    AND "t"."entry_type" = 'task'
    AND "t"."status" = 'done';

  GET DIAGNOSTICS v_updated = ROW_COUNT;

  IF v_updated <> cardinality(v_ids) THEN
    RAISE EXCEPTION 'Task not found or not allowed to delete' USING ERRCODE = '42501';
  END IF;

  RETURN jsonb_build_object('ok', true, 'ids', to_jsonb(v_ids));
END;
$$;

ALTER FUNCTION "public"."soft_delete_tasks_for_staff"("p_tenant_id" bigint, "p_task_ids" bigint[]) OWNER TO "postgres";

GRANT ALL ON FUNCTION "public"."soft_delete_tasks_for_staff"("p_tenant_id" bigint, "p_task_ids" bigint[]) TO "authenticated";
GRANT ALL ON FUNCTION "public"."soft_delete_tasks_for_staff"("p_tenant_id" bigint, "p_task_ids" bigint[]) TO "service_role";
