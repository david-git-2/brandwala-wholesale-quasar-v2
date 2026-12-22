-- Migration: Fallback to collection_logs & collection_method/bank_name/notes in customer report RPCs.

CREATE OR REPLACE FUNCTION public.recalculate_customer_report_snapshot(
  p_tenant_id bigint,
  p_customer_group_id bigint
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public, money_kernel
AS $$
DECLARE
  v_books_id bigint;
  v_group public.customer_groups;
  v_profile_ids bigint[];
  v_primary_profile_id bigint;
  v_still_due numeric(14,2) := 0;
  v_overdue_amount numeric(14,2) := 0;
  v_open_bill_count integer := 0;
  v_overdue_bill_count integer := 0;
  v_paid_bill_count integer := 0;
  v_voided_bill_count integer := 0;
  v_total_billed numeric(14,2) := 0;
  v_collected_cash numeric(14,2) := 0;
  v_credit_applied numeric(14,2) := 0;
  v_settlement_writeoff numeric(14,2) := 0;
  v_store_credit numeric(15,4) := 0;
  v_unallocated numeric(14,2) := 0;
  v_credit_limit numeric(14,2);
  v_total_orders integer := 0;
  v_avg_order_value numeric(14,2) := 0;
  v_last_order_date date;
  v_avg_days_to_pay numeric(6,1);
  v_on_time_pay_rate numeric(5,2);
  v_payment_mix jsonb := '[]'::jsonb;
  v_snap public.customer_report_snapshots;
BEGIN
  IF p_tenant_id IS NULL OR p_customer_group_id IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'tenant and customer group are required');
  END IF;

  v_books_id := public.resolve_books_tenant_id(p_tenant_id);

  IF NOT (
    public.membership_has_module_action(p_tenant_id, 'reporting_treasury', 'view')
    OR public.membership_has_module_action(v_books_id, 'reporting_treasury', 'view')
  ) THEN
    RETURN jsonb_build_object('success', false, 'error', 'Not authorized');
  END IF;

  SELECT *
    INTO v_group
    FROM public.customer_groups cg
   WHERE cg.id = p_customer_group_id
     AND cg.tenant_id = v_books_id
     AND cg.deleted_at IS NULL;

  IF v_group.id IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'customer group not found');
  END IF;

  SELECT
    coalesce(array_agg(pr.id ORDER BY pr.id), '{}'::bigint[]),
    (array_agg(pr.id ORDER BY pr.id))[1]
    INTO v_profile_ids, v_primary_profile_id
    FROM public.profiles pr
   WHERE pr.customer_group_id = p_customer_group_id
     AND pr.tenant_id = v_books_id
     AND pr.profile_type = 'customer'::public.profile_party_type
     AND pr.deleted_at IS NULL;

  IF coalesce(cardinality(v_profile_ids), 0) > 0 THEN
    -- Bills summary from money_kernel.bills
    SELECT
      round(coalesce(sum(kb.due_amount) FILTER (WHERE kb.status IN ('issued', 'partial') AND kb.due_amount > 0), 0), 2),
      round(coalesce(sum(kb.due_amount) FILTER (
        WHERE kb.status IN ('issued', 'partial')
          AND kb.due_amount > 0
          AND kb.due_date IS NOT NULL
          AND kb.due_date < current_date
      ), 0), 2),
      count(*) FILTER (WHERE kb.status IN ('issued', 'partial') AND kb.due_amount > 0)::integer,
      count(*) FILTER (
        WHERE kb.status IN ('issued', 'partial')
          AND kb.due_amount > 0
          AND kb.due_date IS NOT NULL
          AND kb.due_date < current_date
      )::integer,
      count(*) FILTER (WHERE kb.status = 'paid')::integer,
      count(*) FILTER (WHERE kb.status = 'voided')::integer,
      round(coalesce(sum(kb.total_amount) FILTER (WHERE kb.status IN ('issued', 'partial', 'paid', 'written_off')), 0), 2),
      round(coalesce(sum(kb.written_off_amount) FILTER (WHERE kb.status IN ('issued', 'partial', 'paid', 'written_off')), 0), 2)
      INTO
        v_still_due,
        v_overdue_amount,
        v_open_bill_count,
        v_overdue_bill_count,
        v_paid_bill_count,
        v_voided_bill_count,
        v_total_billed,
        v_settlement_writeoff
      FROM money_kernel.bills kb
     WHERE kb.tenant_id = v_books_id
       AND kb.currency_code = 'BDT'
       AND kb.kind IN (
         'sales_invoice_wholesale',
         'sales_invoice_retail',
         'sales_invoice_dropship',
         'proxy_purchase_ar',
         'proxy_purchase_ar_cargo',
         'debit_note'
       )
       AND (
         kb.from_profile_id = ANY(v_profile_ids)
         OR kb.counterparty_profile_id = ANY(v_profile_ids)
       );

    -- Cash collected & payment mix from money_kernel.bill_settlements + money_kernel.pays
    SELECT
      round(coalesce(sum(bs.allocated_books_amount) FILTER (WHERE bs.settlement_kind = 'pay' AND py.voided_at IS NULL), 0), 2),
      round(coalesce(sum(bs.allocated_books_amount) FILTER (WHERE bs.settlement_kind IN ('credit_note', 'store_credit', 'wallet')), 0), 2)
      INTO v_collected_cash, v_credit_applied
      FROM money_kernel.bill_settlements bs
      JOIN money_kernel.bills kb ON kb.id = bs.bill_id
      LEFT JOIN money_kernel.pays py ON py.id = bs.pays_id
     WHERE kb.tenant_id = v_books_id
       AND kb.currency_code = 'BDT'
       AND kb.status <> 'voided'
       AND kb.kind IN (
         'sales_invoice_wholesale',
         'sales_invoice_retail',
         'sales_invoice_dropship',
         'proxy_purchase_ar',
         'proxy_purchase_ar_cargo',
         'debit_note'
       )
       AND (
         kb.from_profile_id = ANY(v_profile_ids)
         OR kb.counterparty_profile_id = ANY(v_profile_ids)
       );

    -- Fallback: include legacy public.pays store_credit allocations if credit_applied = 0
    IF v_credit_applied = 0 THEN
      SELECT round(coalesce(sum(pa.amount), 0), 2)
        INTO v_credit_applied
        FROM public.pay_allocations pa
        JOIN public.pays py ON py.id = pa.payment_id
        JOIN public.bills b ON b.id = coalesce(pa.bill_id, pa.global_invoice_id)
       WHERE b.profile_id = ANY(v_profile_ids)
         AND py.voided_at IS NULL
         AND (coalesce(py.method, '') = 'store_credit' OR coalesce(py.source, '') = 'store_credit');
    END IF;

    -- Payment mix JSONB (from customer's actual deposits; fallback to bill settlements)
    WITH mix_rows AS (
      SELECT
        coalesce(
          nullif(py.meta->>'method_code', ''),
          nullif(py.meta->>'collection_method', ''),
          nullif(py.meta->>'instrument_type', ''),
          'other'
        ) AS key,
        round(sum(py.books_amount), 2) AS amount
        FROM money_kernel.pays py
       WHERE py.tenant_id = v_books_id
         AND py.to_profile_id = ANY(v_profile_ids)
         AND py.kind = 'deposit'
         AND py.status = 'posted'
         AND py.voided_at IS NULL
         AND NOT (py.meta ? 'reverted_at')
       GROUP BY 1
    ),
    mix_fallback AS (
      SELECT
        coalesce(
          nullif(py.meta->>'method_code', ''),
          nullif(py.meta->>'collection_method', ''),
          nullif(py.meta->>'instrument_type', ''),
          'other'
        ) AS key,
        round(sum(bs.allocated_books_amount), 2) AS amount
        FROM money_kernel.bill_settlements bs
        JOIN money_kernel.bills kb ON kb.id = bs.bill_id
        JOIN money_kernel.pays py ON py.id = bs.pays_id
       WHERE NOT EXISTS (SELECT 1 FROM mix_rows)
         AND kb.tenant_id = v_books_id
         AND kb.currency_code = 'BDT'
         AND kb.status <> 'voided'
         AND bs.settlement_kind = 'pay'
         AND py.voided_at IS NULL
         AND (
           kb.from_profile_id = ANY(v_profile_ids)
           OR kb.counterparty_profile_id = ANY(v_profile_ids)
         )
       GROUP BY 1
    ),
    mix_all AS (
      SELECT key, amount FROM mix_rows
      UNION ALL
      SELECT key, amount FROM mix_fallback
    ),
    mix_total AS (
      SELECT nullif(sum(amount), 0) AS grand_total FROM mix_all
    )
    SELECT coalesce(jsonb_agg(
      jsonb_build_object(
        'key', r.key,
        'label', initcap(replace(r.key, '_', ' ')),
        'amount', r.amount,
        'pct', round((r.amount / coalesce(t.grand_total, r.amount)) * 100, 1)
      )
      ORDER BY r.amount DESC
    ), '[]'::jsonb)
      INTO v_payment_mix
      FROM mix_all r
      CROSS JOIN mix_total t;

    -- Unallocated payments on money_kernel.pays
    SELECT round(coalesce(sum(greatest(py.books_amount - coalesce(alloc.used_amt, 0), 0)), 0), 2)
      INTO v_unallocated
      FROM money_kernel.pays py
      LEFT JOIN (
        SELECT pays_id, sum(allocated_books_amount) AS used_amt
          FROM money_kernel.bill_settlements
         GROUP BY pays_id
      ) alloc ON alloc.pays_id = py.id
     WHERE py.tenant_id = v_books_id
       AND py.from_profile_id = ANY(v_profile_ids)
       AND py.kind = 'payment'
       AND py.voided_at IS NULL
       AND py.status = 'posted';

    -- Store credit balance (cashbook_accounts)
    SELECT coalesce(sum(wa.available_balance), 0.0000)
      INTO v_store_credit
      FROM public.cashbook_accounts wa
     WHERE wa.tenant_id = v_books_id
       AND wa.entity_type = 'customer'
       AND wa.profile_id = ANY(v_profile_ids)
       AND wa.currency_code = 'BDT';

    -- Payment velocity (avg days to pay & on-time rate)
    SELECT
      round(avg((bs.created_at::date - kb.invoice_date))::numeric, 1),
      round(
        (count(*) FILTER (WHERE kb.due_date IS NOT NULL AND bs.created_at::date <= kb.due_date))::numeric
        / nullif(count(*) FILTER (WHERE kb.due_date IS NOT NULL), 0) * 100,
        2
      )
      INTO v_avg_days_to_pay, v_on_time_pay_rate
      FROM money_kernel.bill_settlements bs
      JOIN money_kernel.bills kb ON kb.id = bs.bill_id
      JOIN money_kernel.pays py ON py.id = bs.pays_id
     WHERE kb.tenant_id = v_books_id
       AND kb.status <> 'voided'
       AND py.voided_at IS NULL
       AND bs.settlement_kind = 'pay'
       AND kb.invoice_date IS NOT NULL
       AND (
         kb.from_profile_id = ANY(v_profile_ids)
         OR kb.counterparty_profile_id = ANY(v_profile_ids)
       );
  END IF;

  -- Shop orders summary
  SELECT
    count(*)::integer,
    max(so.created_at::date)
    INTO v_total_orders, v_last_order_date
    FROM public.shop_orders so
   WHERE so.tenant_id = v_books_id
     AND so.customer_group_id = p_customer_group_id;

  IF (v_open_bill_count + v_paid_bill_count) > 0 THEN
    v_avg_order_value := round(v_total_billed / (v_open_bill_count + v_paid_bill_count), 2);
  END IF;

  -- Sum configured shop credit limits (NULL if none configured)
  SELECT sum(scga.credit_limit_amount)
    INTO v_credit_limit
    FROM public.shop_customer_group_access scga
   WHERE scga.customer_group_id = p_customer_group_id
     AND scga.status = true
     AND scga.credit_limit_amount IS NOT NULL;

  INSERT INTO public.customer_report_snapshots (
    customer_group_id, tenant_id,
    still_due, overdue_amount, open_bill_count, overdue_bill_count,
    paid_bill_count, voided_bill_count, total_billed,
    collected_cash, credit_applied, settlement_writeoff,
    store_credit_balance, unallocated_payments,
    credit_limit, total_orders, avg_order_value, last_order_date,
    avg_days_to_pay, on_time_pay_rate, payment_mix,
    last_computed_at, is_stale, computed_by
  )
  VALUES (
    p_customer_group_id, v_books_id,
    v_still_due, v_overdue_amount, v_open_bill_count, v_overdue_bill_count,
    v_paid_bill_count, v_voided_bill_count, v_total_billed,
    v_collected_cash, v_credit_applied, v_settlement_writeoff,
    v_store_credit, v_unallocated,
    v_credit_limit, v_total_orders, v_avg_order_value, v_last_order_date,
    v_avg_days_to_pay, v_on_time_pay_rate, v_payment_mix,
    now(), false, auth.uid()
  )
  ON CONFLICT (customer_group_id) DO UPDATE SET
    tenant_id            = excluded.tenant_id,
    still_due            = excluded.still_due,
    overdue_amount       = excluded.overdue_amount,
    open_bill_count      = excluded.open_bill_count,
    overdue_bill_count   = excluded.overdue_bill_count,
    paid_bill_count      = excluded.paid_bill_count,
    voided_bill_count    = excluded.voided_bill_count,
    total_billed         = excluded.total_billed,
    collected_cash       = excluded.collected_cash,
    credit_applied       = excluded.credit_applied,
    settlement_writeoff  = excluded.settlement_writeoff,
    store_credit_balance = excluded.store_credit_balance,
    unallocated_payments = excluded.unallocated_payments,
    credit_limit         = excluded.credit_limit,
    total_orders         = excluded.total_orders,
    avg_order_value      = excluded.avg_order_value,
    last_order_date      = excluded.last_order_date,
    avg_days_to_pay      = excluded.avg_days_to_pay,
    on_time_pay_rate     = excluded.on_time_pay_rate,
    payment_mix          = excluded.payment_mix,
    last_computed_at     = now(),
    is_stale             = false,
    computed_by          = auth.uid()
  RETURNING * INTO v_snap;

  RETURN jsonb_build_object(
    'success', true,
    'snapshot', to_jsonb(v_snap)
  );
END;
$$;


CREATE OR REPLACE FUNCTION public.list_customer_report_section(
  p_tenant_id bigint,
  p_customer_group_id bigint,
  p_kind text,
  p_limit integer DEFAULT 30,
  p_cursor text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO public, money_kernel
AS $$
DECLARE
  v_books_id bigint;
  v_lim integer;
  v_profile_ids bigint[];
  v_items jsonb := '[]'::jsonb;
  v_next_cursor text;
  v_cursor_id bigint;
  v_cursor_date date;
  v_cursor_uuid uuid;
  v_kind text;
BEGIN
  IF p_tenant_id IS NULL OR p_customer_group_id IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'tenant and customer group are required');
  END IF;

  v_kind := lower(trim(coalesce(p_kind, '')));
  IF v_kind NOT IN ('payments', 'deposits', 'withdrawals', 'orders', 'bills', 'ledger') THEN
    RETURN jsonb_build_object('success', false, 'error', 'invalid kind');
  END IF;

  v_books_id := public.resolve_books_tenant_id(p_tenant_id);

  IF NOT (
    public.membership_has_module_action(p_tenant_id, 'reporting_treasury', 'view')
    OR public.membership_has_module_action(v_books_id, 'reporting_treasury', 'view')
  ) THEN
    RETURN jsonb_build_object('success', false, 'error', 'Not authorized');
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM public.customer_groups cg
    WHERE cg.id = p_customer_group_id
      AND cg.tenant_id = v_books_id
      AND cg.deleted_at IS NULL
  ) THEN
    RETURN jsonb_build_object('success', false, 'error', 'customer group not found');
  END IF;

  SELECT coalesce(array_agg(pr.id ORDER BY pr.id), '{}'::bigint[])
  INTO v_profile_ids
  FROM public.profiles pr
  WHERE pr.customer_group_id = p_customer_group_id
    AND pr.tenant_id = v_books_id
    AND pr.profile_type = 'customer'::public.profile_party_type
    AND pr.deleted_at IS NULL;

  v_lim := greatest(least(coalesce(p_limit, 30), 100), 1);

  IF v_kind = 'payments' THEN
    v_cursor_id := nullif(trim(coalesce(p_cursor, '')), '')::bigint;

    IF coalesce(cardinality(v_profile_ids), 0) = 0 THEN
      v_items := '[]'::jsonb;
    ELSE
      SELECT coalesce(jsonb_agg(row_json ORDER BY sort_payment_date DESC, sort_id DESC), '[]'::jsonb)
      INTO v_items
      FROM (
        SELECT
          py.payment_date AS sort_payment_date,
          py.id AS sort_id,
          jsonb_build_object(
            'payment_id', py.id,
            'payment_date', py.payment_date,
            'method', coalesce(
              nullif(py.meta->>'method_code', ''),
              nullif(py.meta->>'collection_method', ''),
              nullif(py.meta->>'instrument_type', ''),
              py.kind
            ),
            'amount', py.books_amount,
            'unallocated_amount', greatest(py.books_amount - coalesce(alloc.used_amt, 0), 0),
            'purpose_code', py.meta->>'source',
            'source', cl.name,
            'deposit_to', cl.name,
            'voided_at', py.voided_at,
            'note', coalesce(
              nullif(py.meta->>'note', ''),
              nullif(py.meta->>'notes', ''),
              CASE
                WHEN nullif(py.meta->>'cheque_number', '') IS NOT NULL
                THEN 'Cheque #' || (py.meta->>'cheque_number')
                ELSE NULL
              END
            )
          ) AS row_json
        FROM money_kernel.pays py
        LEFT JOIN money_kernel.cash_bundles cb ON cb.id = py.to_cash_bundle_id
        LEFT JOIN money_kernel.cash_locations cl ON cl.id = cb.cash_location_id
        LEFT JOIN (
          SELECT pays_id, sum(allocated_books_amount) AS used_amt
            FROM money_kernel.bill_settlements
           GROUP BY pays_id
        ) alloc ON alloc.pays_id = py.id
        WHERE py.from_profile_id = ANY(v_profile_ids)
          AND py.tenant_id = v_books_id
          AND py.kind = 'payment'
          AND py.voided_at IS NULL
          AND py.status = 'posted'
          AND (v_cursor_id IS NULL OR py.id < v_cursor_id)
        ORDER BY py.payment_date DESC, py.id DESC
        LIMIT v_lim
      ) q;

      IF jsonb_array_length(v_items) = v_lim THEN
        v_next_cursor := (v_items->(v_lim - 1)->>'payment_id');
      END IF;
    END IF;
  ELSIF v_kind = 'deposits' THEN
    IF nullif(trim(coalesce(p_cursor, '')), '') IS NOT NULL THEN
      IF position('|' in p_cursor) > 0 THEN
        v_cursor_date := split_part(trim(p_cursor), '|', 1)::date;
        v_cursor_id := split_part(trim(p_cursor), '|', 2)::bigint;
      ELSE
        v_cursor_id := trim(p_cursor)::bigint;
        SELECT py.payment_date INTO v_cursor_date
          FROM money_kernel.pays py
         WHERE py.id = v_cursor_id;
      END IF;
    END IF;

    IF coalesce(cardinality(v_profile_ids), 0) = 0 THEN
      v_items := '[]'::jsonb;
    ELSE
      SELECT coalesce(jsonb_agg(row_json ORDER BY sort_date DESC, sort_id DESC), '[]'::jsonb)
      INTO v_items
      FROM (
        SELECT
          py.payment_date AS sort_date,
          py.id AS sort_id,
          jsonb_build_object(
            'deposit_id', py.id,
            'deposit_date', py.payment_date,
            'record_date', py.payment_date,
            'paid_date', coalesce(
              nullif(py.meta->>'cheque_date', ''),
              nullif(py.meta->>'instrument_date', ''),
              nullif(py.meta->>'paid_on', ''),
              cl_log.cheque_date::text,
              (cl_log.collected_at AT TIME ZONE 'Asia/Dhaka')::date::text
            ),
            'method', coalesce(
              nullif(py.meta->>'method_code', ''),
              nullif(py.meta->>'collection_method', ''),
              nullif(py.meta->>'instrument_type', ''),
              py.kind
            ),
            'amount', py.books_amount,
            'deposit_to', cl.name,
            'bank_name', coalesce(bk.name, nullif(py.meta->>'bank_name', ''), cl_log.bank_name),
            'cheque_number', coalesce(nullif(py.meta->>'cheque_number', ''), cl_log.cheque_number),
            'cheque_date', coalesce(nullif(py.meta->>'cheque_date', ''), cl_log.cheque_date::text),
            'note', coalesce(nullif(py.meta->>'note', ''), nullif(py.meta->>'notes', ''), cl_log.notes)
          ) AS row_json
        FROM money_kernel.pays py
        LEFT JOIN money_kernel.cash_bundles cb ON cb.id = py.to_cash_bundle_id
        LEFT JOIN money_kernel.cash_locations cl ON cl.id = cb.cash_location_id
        LEFT JOIN public.bd_banks bk ON bk.id = nullif(py.meta->>'bd_bank_id', '')::bigint
        LEFT JOIN money_kernel.collection_logs cl_log ON cl_log.id = nullif(py.meta->>'collection_log_id', '')::bigint
        WHERE py.to_profile_id = ANY(v_profile_ids)
          AND py.tenant_id = v_books_id
          AND py.kind = 'deposit'
          AND py.status = 'posted'
          AND py.voided_at IS NULL
          AND NOT (py.meta ? 'reverted_at')
          AND (
            v_cursor_id IS NULL
            OR (py.payment_date, py.id) < (v_cursor_date, v_cursor_id)
          )
        ORDER BY py.payment_date DESC, py.id DESC
        LIMIT v_lim
      ) q;

      IF jsonb_array_length(v_items) = v_lim THEN
        v_next_cursor := (v_items->(v_lim - 1)->>'record_date') || '|' || (v_items->(v_lim - 1)->>'deposit_id');
      END IF;
    END IF;
  ELSIF v_kind = 'withdrawals' THEN
    IF nullif(trim(coalesce(p_cursor, '')), '') IS NOT NULL THEN
      IF position('|' in p_cursor) > 0 THEN
        v_cursor_date := split_part(trim(p_cursor), '|', 1)::date;
        v_cursor_id := split_part(trim(p_cursor), '|', 2)::bigint;
      ELSE
        v_cursor_id := trim(p_cursor)::bigint;
        SELECT py.payment_date INTO v_cursor_date
          FROM money_kernel.pays py
         WHERE py.id = v_cursor_id;
      END IF;
    END IF;

    IF coalesce(cardinality(v_profile_ids), 0) = 0 THEN
      v_items := '[]'::jsonb;
    ELSE
      SELECT coalesce(jsonb_agg(row_json ORDER BY sort_date DESC, sort_id DESC), '[]'::jsonb)
      INTO v_items
      FROM (
        SELECT
          py.payment_date AS sort_date,
          py.id AS sort_id,
          jsonb_build_object(
            'withdrawal_id', py.id,
            'record_date', py.payment_date,
            'paid_date', coalesce(
              nullif(py.meta->>'cheque_date', ''),
              nullif(py.meta->>'instrument_date', ''),
              nullif(py.meta->>'paid_on', '')
            ),
            'method', coalesce(nullif(py.meta->>'method_code', ''), py.kind),
            'amount', py.books_amount,
            'withdrawn_from', cl.name,
            'note', coalesce(nullif(py.meta->>'note', ''), nullif(py.meta->>'revert_reason', ''))
          ) AS row_json
        FROM money_kernel.pays py
        LEFT JOIN money_kernel.cash_bundles cb ON cb.id = py.from_cash_bundle_id
        LEFT JOIN money_kernel.cash_locations cl ON cl.id = cb.cash_location_id
        WHERE py.from_profile_id = ANY(v_profile_ids)
          AND py.tenant_id = v_books_id
          AND py.kind = 'withdrawal'
          AND py.status = 'posted'
          AND py.voided_at IS NULL
          AND NOT coalesce((py.meta->>'reversal')::boolean, false)
          AND (
            v_cursor_id IS NULL
            OR (py.payment_date, py.id) < (v_cursor_date, v_cursor_id)
          )
        ORDER BY py.payment_date DESC, py.id DESC
        LIMIT v_lim
      ) q;

      IF jsonb_array_length(v_items) = v_lim THEN
        v_next_cursor := (v_items->(v_lim - 1)->>'record_date') || '|' || (v_items->(v_lim - 1)->>'withdrawal_id');
      END IF;
    END IF;
  ELSIF v_kind = 'orders' THEN
    v_cursor_id := nullif(trim(coalesce(p_cursor, '')), '')::bigint;

    SELECT coalesce(jsonb_agg(row_json ORDER BY sort_id DESC), '[]'::jsonb)
    INTO v_items
    FROM (
      SELECT
        so.id AS sort_id,
        jsonb_build_object(
          'order_id', so.id,
          'order_no', so.order_no,
          'name', so.name,
          'status', so.status,
          'shop_id', so.shop_id,
          'shop_name', sh.name,
          'cod_collect_amount', so.cod_collect_amount,
          'payout_settlement_status', so.payout_settlement_status,
          'recipient_name', so.recipient_name,
          'recipient_phone', so.recipient_phone,
          'created_at', so.created_at
        ) AS row_json
      FROM public.shop_orders so
      LEFT JOIN public.shops sh ON sh.id = so.shop_id
      WHERE so.customer_group_id = p_customer_group_id
        AND so.tenant_id = v_books_id
        AND (v_cursor_id IS NULL OR so.id < v_cursor_id)
      ORDER BY so.id DESC
      LIMIT v_lim
    ) q;

    IF jsonb_array_length(v_items) = v_lim THEN
      v_next_cursor := (v_items->(v_lim - 1)->>'order_id');
    END IF;
  ELSIF v_kind = 'bills' THEN
    v_cursor_id := nullif(trim(coalesce(p_cursor, '')), '')::bigint;

    IF coalesce(cardinality(v_profile_ids), 0) = 0 THEN
      v_items := '[]'::jsonb;
    ELSE
      SELECT coalesce(jsonb_agg(row_json ORDER BY sort_id DESC), '[]'::jsonb)
      INTO v_items
      FROM (
        SELECT
          kb.id AS sort_id,
          jsonb_build_object(
            'bill_id', kb.id,
            'invoice_no', kb.invoice_no,
            'invoice_status', kb.status,
            'payment_status', kb.status,
            'total_amount', kb.total_amount,
            'paid_amount', kb.paid_amount,
            'due_amount', kb.due_amount,
            'written_off_amount', kb.written_off_amount,
            'shop_order_id', NULL,
            'invoice_date', kb.invoice_date,
            'due_date', kb.due_date,
            'spine', 'kernel'
          ) AS row_json
        FROM money_kernel.bills kb
        WHERE kb.tenant_id = v_books_id
          AND kb.currency_code = 'BDT'
          AND kb.status IN ('issued', 'partial', 'paid', 'written_off')
          AND kb.kind IN (
            'sales_invoice_wholesale',
            'sales_invoice_retail',
            'sales_invoice_dropship',
            'proxy_purchase_ar',
            'proxy_purchase_ar_cargo',
            'debit_note'
          )
          AND (
            kb.from_profile_id = ANY(v_profile_ids)
            OR kb.counterparty_profile_id = ANY(v_profile_ids)
          )
          AND (v_cursor_id IS NULL OR kb.id < v_cursor_id)
        ORDER BY kb.id DESC
        LIMIT v_lim
      ) q;
    END IF;

    IF jsonb_array_length(v_items) = v_lim THEN
      v_next_cursor := (v_items->(v_lim - 1)->>'bill_id');
    END IF;
  ELSIF v_kind = 'ledger' THEN
    v_cursor_uuid := nullif(trim(coalesce(p_cursor, '')), '')::uuid;

    IF coalesce(cardinality(v_profile_ids), 0) = 0 THEN
      v_items := '[]'::jsonb;
    ELSE
      SELECT coalesce(jsonb_agg(row_json ORDER BY sort_created DESC, sort_id DESC), '[]'::jsonb)
      INTO v_items
      FROM (
        SELECT
          l.created_at AS sort_created,
          l.id AS sort_id,
          jsonb_build_object(
            'entry_id', l.id,
            'type', l.type,
            'amount', l.amount,
            'balance_after', l.balance_after,
            'currency_code', l.currency_code,
            'source_type', l.source_type,
            'source_id', l.source_id,
            'created_at', l.created_at,
            'label', coalesce(
              l.metadata->>'label',
              l.metadata->>'purpose',
              l.metadata->>'transaction_type',
              'Entry'
            ),
            'payment_id', l.metadata->>'payment_id'
          ) AS row_json
        FROM public.cashbook_entries l
        WHERE l.tenant_id = v_books_id
          AND l.entity_type = 'customer'
          AND l.entity_id = ANY(v_profile_ids)
          AND (
            v_cursor_uuid IS NULL
            OR l.created_at < (SELECT l2.created_at FROM public.cashbook_entries l2 WHERE l2.id = v_cursor_uuid)
            OR (
              l.created_at = (SELECT l2.created_at FROM public.cashbook_entries l2 WHERE l2.id = v_cursor_uuid)
              AND l.id::text < v_cursor_uuid::text
            )
          )
        ORDER BY l.created_at DESC, l.id DESC
        LIMIT v_lim
      ) q;
    END IF;

    IF jsonb_array_length(v_items) = v_lim THEN
      v_next_cursor := (v_items->(v_lim - 1)->>'entry_id');
    END IF;
  END IF;

  RETURN jsonb_build_object(
    'success', true,
    'kind', v_kind,
    'items', v_items,
    'next_cursor', v_next_cursor
  );
END;
$$;

