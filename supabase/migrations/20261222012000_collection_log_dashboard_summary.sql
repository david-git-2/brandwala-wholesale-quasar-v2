-- Migration: Collection Log Dashboard Summary RPC + Active Cheque Date Partial Index
-- Spec: docs/features/collection_log/dashboard-card-api.md

CREATE INDEX IF NOT EXISTS idx_collection_logs_tenant_active_cheque_date
  ON money_kernel.collection_logs (tenant_id, cheque_date)
  WHERE entry_kind = 'cheque' AND status IN ('in_hand', 'submitted');

CREATE OR REPLACE FUNCTION public.rpc_collection_log_dashboard_summary(
  p_tenant_id bigint
) RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_today     date := money_kernel.fn_tenant_payment_date(p_tenant_id);
  v_yesterday date := v_today - 1;
  v_tomorrow  date := v_today + 1;
  v_overdue   integer := 0;
  v_yest_cnt  integer := 0;
  v_today_cnt integer := 0;
  v_tom_cnt   integer := 0;
BEGIN
  PERFORM money_kernel.assert_kernel_money_read(p_tenant_id);

  WITH active_items AS (
    SELECT cl.cheque_date AS target_date
    FROM money_kernel.collection_logs cl
    WHERE cl.tenant_id = p_tenant_id
      AND cl.entry_kind = 'cheque'
      AND cl.status IN ('in_hand', 'submitted')
      AND cl.cheque_date IS NOT NULL
      AND cl.cheque_date <= v_tomorrow

    UNION ALL

    SELECT cl.scheduled_date AS target_date
    FROM money_kernel.collection_logs cl
    WHERE cl.tenant_id = p_tenant_id
      AND cl.entry_kind = 'cash_reminder'
      AND cl.status IN ('scheduled', 'rescheduled')
      AND cl.scheduled_date IS NOT NULL
      AND cl.scheduled_date <= v_tomorrow
  )
  SELECT
    count(*) FILTER (WHERE target_date <  v_yesterday)::integer,
    count(*) FILTER (WHERE target_date =  v_yesterday)::integer,
    count(*) FILTER (WHERE target_date =  v_today)::integer,
    count(*) FILTER (WHERE target_date =  v_tomorrow)::integer
  INTO v_overdue, v_yest_cnt, v_today_cnt, v_tom_cnt
  FROM active_items;

  RETURN jsonb_build_object(
    'as_of_date', v_today,
    'overdue',    coalesce(v_overdue, 0),
    'yesterday',  coalesce(v_yest_cnt, 0),
    'today',      coalesce(v_today_cnt, 0),
    'tomorrow',   coalesce(v_tom_cnt, 0)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.rpc_collection_log_dashboard_summary(bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_collection_log_dashboard_summary(bigint) TO authenticated, service_role;
