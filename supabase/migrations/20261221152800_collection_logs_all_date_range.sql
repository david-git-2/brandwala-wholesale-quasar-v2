-- Add optional p_from_date / p_to_date filtering to rpc_list_collection_logs for the All tab
DROP FUNCTION IF EXISTS public.rpc_list_collection_logs(bigint, text, text);
CREATE OR REPLACE FUNCTION public.rpc_list_collection_logs(
  p_tenant_id bigint,
  p_tab       text DEFAULT 'today_overdue',
  p_search    text DEFAULT NULL,
  p_from_date date DEFAULT NULL,
  p_to_date   date DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_today  date := money_kernel.fn_tenant_payment_date(p_tenant_id);
  v_tab    text := btrim(coalesce(p_tab, 'today_overdue'));
  v_search text := nullif(btrim(coalesce(p_search, '')), '');
  v_from   date := p_from_date;
  v_to     date := coalesce(p_to_date, p_from_date);
  v_tmp    date;
  v_items  jsonb;
BEGIN
  PERFORM money_kernel.assert_kernel_money_read(p_tenant_id);

  IF v_from IS NOT NULL AND v_to IS NOT NULL AND v_from > v_to THEN
    v_tmp := v_from;
    v_from := v_to;
    v_to := v_tmp;
  END IF;

  SELECT coalesce(jsonb_agg(row_to_json(t) ORDER BY t.sort_date ASC NULLS LAST, t.id DESC), '[]'::jsonb)
  INTO v_items
  FROM (
    SELECT
      cl.id,
      cl.tenant_id,
      cl.entry_kind,
      cl.status,
      cl.profile_id,
      pr.name AS profile_name,
      pr.phone AS profile_phone,
      cl.external_name,
      cl.external_phone,
      cl.currency_code,
      cl.expected_amount,
      cl.collected_amount,
      cl.instrument_type,
      cl.cheque_number,
      cl.bank_name,
      cl.cheque_date,
      cl.submitted_at,
      cl.reminder_action,
      cl.scheduled_date,
      cl.assigned_to,
      cl.collection_method,
      cl.collected_at,
      cl.deposit_pays_id,
      cl.payment_pays_id,
      cl.parent_log_id,
      cl.attempt_count,
      cl.notes,
      cl.meta,
      cl.created_at,
      coalesce(cl.cheque_date, cl.scheduled_date, (cl.collected_at AT TIME ZONE 'Asia/Dhaka')::date) AS sort_date
    FROM money_kernel.collection_logs cl
    LEFT JOIN public.profiles pr ON pr.id = cl.profile_id
    WHERE cl.tenant_id = p_tenant_id
      AND (
        (v_tab = 'today_overdue' AND (
          (cl.entry_kind = 'cheque' AND cl.status IN ('in_hand', 'submitted') AND cl.cheque_date <= v_today)
          OR
          (cl.entry_kind = 'cash_reminder' AND cl.status IN ('scheduled', 'rescheduled') AND cl.scheduled_date <= v_today)
        ))
        OR
        (v_tab = 'uncashed_cheques' AND cl.entry_kind = 'cheque' AND cl.status IN ('in_hand', 'submitted', 'bounced'))
        OR
        (v_tab = 'all' AND (
          v_from IS NULL
          OR coalesce(cl.cheque_date, cl.scheduled_date, (cl.collected_at AT TIME ZONE 'Asia/Dhaka')::date) BETWEEN v_from AND v_to
        ))
      )
      AND (
        v_search IS NULL
        OR pr.name ILIKE '%' || v_search || '%'
        OR cl.external_name ILIKE '%' || v_search || '%'
        OR cl.cheque_number ILIKE '%' || v_search || '%'
        OR cl.bank_name ILIKE '%' || v_search || '%'
      )
  ) t;

  RETURN jsonb_build_object('items', v_items);
END;
$$;

REVOKE ALL ON FUNCTION public.rpc_list_collection_logs(bigint, text, text, date, date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_list_collection_logs(bigint, text, text, date, date) TO authenticated, service_role;
