-- Add keyset cursor pagination (p_limit, p_cursor) to rpc_list_collection_logs
DROP FUNCTION IF EXISTS public.rpc_list_collection_logs(bigint, text, text, date, date);
CREATE OR REPLACE FUNCTION public.rpc_list_collection_logs(
  p_tenant_id bigint,
  p_tab       text DEFAULT 'today_overdue',
  p_search    text DEFAULT NULL,
  p_from_date date DEFAULT NULL,
  p_to_date   date DEFAULT NULL,
  p_limit     integer DEFAULT 50,
  p_cursor    jsonb DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_today       date := money_kernel.fn_tenant_payment_date(p_tenant_id);
  v_tab         text := btrim(coalesce(p_tab, 'today_overdue'));
  v_search      text := nullif(btrim(coalesce(p_search, '')), '');
  v_from        date := p_from_date;
  v_to          date := coalesce(p_to_date, p_from_date);
  v_tmp         date;
  v_limit       integer := least(greatest(coalesce(p_limit, 50), 1), 200);
  v_cursor_date date := NULLIF(p_cursor ->> 'sort_date', '')::date;
  v_cursor_id   bigint := NULLIF(p_cursor ->> 'id', '')::bigint;
  v_items       jsonb;
  v_has_more    boolean := false;
  v_next_cursor jsonb := NULL;
BEGIN
  PERFORM money_kernel.assert_kernel_money_read(p_tenant_id);

  IF v_from IS NOT NULL AND v_to IS NOT NULL AND v_from > v_to THEN
    v_tmp := v_from;
    v_from := v_to;
    v_to := v_tmp;
  END IF;

  WITH base AS (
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
      coalesce(cl.cheque_date, cl.scheduled_date, (cl.collected_at AT TIME ZONE 'Asia/Dhaka')::date, '9999-12-31'::date) AS sort_date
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
  ),
  paged AS (
    SELECT *
    FROM base b
    WHERE (
      v_cursor_date IS NULL
      OR v_cursor_id IS NULL
      OR b.sort_date > v_cursor_date
      OR (b.sort_date = v_cursor_date AND b.id < v_cursor_id)
    )
    ORDER BY b.sort_date ASC, b.id DESC
    LIMIT v_limit + 1
  ),
  trimmed AS (
    SELECT *
    FROM paged
    LIMIT v_limit
  )
  SELECT
    coalesce(jsonb_agg(row_to_json(t) ORDER BY t.sort_date ASC, t.id DESC), '[]'::jsonb),
    (SELECT count(*) FROM paged) > v_limit,
    (
      SELECT jsonb_build_object('sort_date', t2.sort_date, 'id', t2.id)
      FROM trimmed t2
      ORDER BY t2.sort_date DESC, t2.id ASC
      LIMIT 1
    )
  INTO v_items, v_has_more, v_next_cursor
  FROM trimmed t;

  IF NOT v_has_more THEN
    v_next_cursor := NULL;
  END IF;

  RETURN jsonb_build_object(
    'items', v_items,
    'has_more', v_has_more,
    'next_cursor', v_next_cursor
  );
END;
$$;

REVOKE ALL ON FUNCTION public.rpc_list_collection_logs(bigint, text, text, date, date, integer, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_list_collection_logs(bigint, text, text, date, date, integer, jsonb) TO authenticated, service_role;
