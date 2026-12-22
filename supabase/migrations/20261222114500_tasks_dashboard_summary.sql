-- Migration: Tasks Dashboard Summary RPC + Partial Covering Index on public.tasks

CREATE INDEX IF NOT EXISTS idx_tasks_tenant_open_dashboard
  ON public.tasks (tenant_id, status, due_date)
  WHERE deleted_at IS NULL
    AND entry_type = 'task'
    AND status IN ('todo', 'in_progress');

CREATE OR REPLACE FUNCTION public.rpc_tasks_dashboard_summary(
  p_tenant_id bigint
) RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_today       date := CURRENT_DATE;
  v_open_total  integer := 0;
  v_overdue     integer := 0;
  v_due_today   integer := 0;
  v_in_progress integer := 0;
BEGIN
  IF p_tenant_id IS NULL THEN
    RAISE EXCEPTION 'access denied';
  END IF;

  IF NOT (
    public.is_superadmin()
    OR public.has_active_app_tenant_membership(p_tenant_id)
  ) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  SELECT
    count(*)::integer,
    count(*) FILTER (WHERE t.due_date IS NOT NULL AND t.due_date < v_today)::integer,
    count(*) FILTER (WHERE t.due_date = v_today)::integer,
    count(*) FILTER (WHERE t.status = 'in_progress')::integer
  INTO v_open_total, v_overdue, v_due_today, v_in_progress
  FROM public.tasks t
  WHERE t.tenant_id = p_tenant_id
    AND t.deleted_at IS NULL
    AND t.entry_type = 'task'
    AND t.status IN ('todo', 'in_progress');

  RETURN jsonb_build_object(
    'open_total',  COALESCE(v_open_total, 0),
    'overdue',     COALESCE(v_overdue, 0),
    'due_today',   COALESCE(v_due_today, 0),
    'in_progress', COALESCE(v_in_progress, 0)
  );
END;
$$;

ALTER FUNCTION public.rpc_tasks_dashboard_summary(bigint) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.rpc_tasks_dashboard_summary(bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_tasks_dashboard_summary(bigint) TO authenticated, service_role;
