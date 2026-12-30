-- ISO 8601 / RFC 3339 compliance: pin calendar-date reporting boundaries to
-- business books timezone (Asia/Dhaka, UTC+06:00) instead of session/UTC casts.

CREATE OR REPLACE FUNCTION "public"."get_tenant_courier_cod_report"(
  "p_tenant_id" bigint,
  "p_start_date" "date" DEFAULT NULL::"date",
  "p_end_date" "date" DEFAULT NULL::"date",
  "p_courier_service_id" "uuid" DEFAULT NULL::"uuid",
  "p_page" integer DEFAULT 1,
  "p_page_size" integer DEFAULT 50,
  "p_skip_count" boolean DEFAULT true
) RETURNS "jsonb"
    LANGUAGE "plpgsql" STABLE SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_books_id bigint;
  v_totals jsonb;
  v_rows jsonb;
  v_orders jsonb := NULL;
  v_total_count bigint;
  v_page integer := greatest(coalesce(p_page, 1), 1);
  v_page_size integer := greatest(least(coalesce(p_page_size, 50), 200), 1);
  v_offset integer := (greatest(coalesce(p_page, 1), 1) - 1) * greatest(least(coalesce(p_page_size, 50), 200), 1);
  v_start_ts timestamptz := CASE
    WHEN p_start_date IS NULL THEN NULL
    ELSE (p_start_date::timestamp AT TIME ZONE 'Asia/Dhaka')
  END;
  v_end_ts timestamptz := CASE
    WHEN p_end_date IS NULL THEN NULL
    ELSE (((p_end_date + 1)::timestamp AT TIME ZONE 'Asia/Dhaka') - interval '1 microsecond')
  END;
BEGIN
  IF p_tenant_id IS NULL THEN RAISE EXCEPTION 'Tenant ID is required'; END IF;
  v_books_id := public.resolve_books_tenant_id(p_tenant_id);
  IF NOT (
    public.membership_has_module_action(p_tenant_id, 'reporting_treasury', 'view')
    OR public.membership_has_module_action(v_books_id, 'reporting_treasury', 'view')
  ) THEN RAISE EXCEPTION 'Not authorized'; END IF;

  WITH delivered_orders AS (
    SELECT
      so.id AS order_id,
      so.order_no,
      coalesce(so.courier_awb_number, so.courier_tracking_number) AS awb,
      coalesce(so.cod_collect_amount, 0)::numeric(12,2) AS cod_collect_amount,
      so.courier_remittance_ref AS remittance_ref,
      so.delivered_at,
      so.courier_service_id,
      coalesce(cs.name, so.courier_name, 'Unassigned') AS courier_name,
      round(coalesce((
        SELECT l.amount
        FROM public.cashbook_entries l
        WHERE l.tenant_id = v_books_id
          AND l.entity_type = 'tenant'
          AND l.source_type = 'shop_order'
          AND l.source_id = so.id::text
          AND coalesce(l.metadata->>'purpose', '') = 'tenant_remittance_received'
        LIMIT 1
      ), 0), 2) AS remitted_amount
    FROM public.shop_orders so
    LEFT JOIN public.courier_services cs ON cs.id = so.courier_service_id
    WHERE public.resolve_books_tenant_id(so.tenant_id) = v_books_id
      AND so.status IN ('delivered'::public.shop_order_status, 'payment_received'::public.shop_order_status)
      AND so.shop_type_snapshot = 'dropship'::public.shop_type_enum
      AND coalesce(so.cod_collect_amount, 0) > 0
      AND (v_start_ts IS NULL OR so.delivered_at >= v_start_ts)
      AND (v_end_ts IS NULL OR so.delivered_at <= v_end_ts)
      AND (p_courier_service_id IS NULL OR so.courier_service_id = p_courier_service_id)
  ),
  order_amounts AS (
    SELECT *,
      remitted_amount AS remitted,
      round(greatest(cod_collect_amount - remitted_amount, 0), 2) AS unremitted,
      round(remitted_amount - cod_collect_amount, 2) AS short_over
    FROM delivered_orders
  ),
  courier_rows AS (
    SELECT
      courier_service_id,
      courier_name,
      round(coalesce(sum(cod_collect_amount), 0), 2) AS delivered_cod,
      round(coalesce(sum(remitted), 0), 2) AS remitted,
      round(coalesce(sum(unremitted), 0), 2) AS unremitted,
      round(coalesce(sum(short_over), 0), 2) AS short_over,
      count(*)::bigint AS order_count
    FROM order_amounts
    GROUP BY courier_service_id, courier_name
  ),
  totals_calc AS (
    SELECT round(coalesce(sum(delivered_cod), 0), 2) AS delivered_cod,
      round(coalesce(sum(remitted), 0), 2) AS remitted,
      round(coalesce(sum(unremitted), 0), 2) AS unremitted,
      round(coalesce(sum(short_over), 0), 2) AS short_over,
      coalesce(sum(order_count), 0)::bigint AS order_count
    FROM courier_rows
  ),
  paged AS (
    SELECT * FROM courier_rows ORDER BY delivered_cod DESC, courier_name ASC OFFSET v_offset LIMIT v_page_size
  )
  SELECT (SELECT count(*) FROM courier_rows),
    (SELECT jsonb_build_object('delivered_cod', delivered_cod, 'remitted', remitted, 'unremitted', unremitted,
      'short_over', short_over, 'order_count', order_count) FROM totals_calc),
    coalesce((SELECT jsonb_agg(jsonb_build_object(
      'courier_service_id', courier_service_id, 'courier_name', courier_name,
      'delivered_cod', delivered_cod, 'remitted', remitted, 'unremitted', unremitted,
      'short_over', short_over, 'order_count', order_count
    ) ORDER BY delivered_cod DESC, courier_name ASC) FROM paged), '[]'::jsonb)
  INTO v_total_count, v_totals, v_rows;

  IF p_courier_service_id IS NOT NULL THEN
    SELECT coalesce(jsonb_agg(jsonb_build_object(
      'order_id', order_id, 'order_no', order_no, 'awb', awb,
      'cod_collect_amount', cod_collect_amount, 'remittance_ref', remittance_ref, 'delivered_at', delivered_at,
      'remitted', remitted
    ) ORDER BY delivered_at DESC NULLS LAST, order_id DESC), '[]'::jsonb)
    INTO v_orders
    FROM order_amounts;
  END IF;

  RETURN jsonb_build_object('totals', coalesce(v_totals, '{}'::jsonb), 'rows', coalesce(v_rows, '[]'::jsonb),
    'orders', v_orders, 'page', v_page, 'page_size', v_page_size,
    'total_count', CASE WHEN coalesce(p_skip_count, true) THEN NULL ELSE v_total_count END);
END;
$$;


CREATE OR REPLACE FUNCTION "public"."get_tenant_wallet_liability_report"(
  "p_tenant_id" bigint,
  "p_start_date" "date" DEFAULT NULL::"date",
  "p_end_date" "date" DEFAULT NULL::"date",
  "p_search" "text" DEFAULT NULL::"text",
  "p_page" integer DEFAULT 1,
  "p_page_size" integer DEFAULT 50,
  "p_skip_count" boolean DEFAULT true
) RETURNS "jsonb"
    LANGUAGE "plpgsql" STABLE SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_books_id bigint;
  v_totals jsonb;
  v_rows jsonb;
  v_total_count bigint;
  v_page integer := greatest(coalesce(p_page, 1), 1);
  v_page_size integer := greatest(least(coalesce(p_page_size, 50), 200), 1);
  v_offset integer := (greatest(coalesce(p_page, 1), 1) - 1) * greatest(least(coalesce(p_page_size, 50), 200), 1);
  v_start_ts timestamptz := CASE
    WHEN p_start_date IS NULL THEN NULL
    ELSE (p_start_date::timestamp AT TIME ZONE 'Asia/Dhaka')
  END;
  v_end_ts timestamptz := CASE
    WHEN p_end_date IS NULL THEN NULL
    ELSE (((p_end_date + 1)::timestamp AT TIME ZONE 'Asia/Dhaka') - interval '1 microsecond')
  END;
  v_customer_store_credit numeric(18,4) := 0;
  v_merchant_payable numeric(18,4) := 0;
  v_courier numeric(18,4) := 0;
BEGIN
  IF p_tenant_id IS NULL THEN RAISE EXCEPTION 'Tenant ID is required'; END IF;
  v_books_id := public.resolve_books_tenant_id(p_tenant_id);
  IF NOT (
    public.membership_has_module_action(p_tenant_id, 'reporting_treasury', 'view')
    OR public.membership_has_module_action(v_books_id, 'reporting_treasury', 'view')
  ) THEN RAISE EXCEPTION 'Not authorized'; END IF;

  SELECT
    round(coalesce(sum(CASE WHEN entity_type = 'customer' THEN available_balance ELSE 0 END), 0), 2),
    round(coalesce(sum(CASE WHEN entity_type IN ('customer', 'middleman') THEN pending_balance + available_balance ELSE 0 END), 0), 2),
    round(coalesce(sum(CASE WHEN entity_type = 'courier' THEN pending_balance + available_balance ELSE 0 END), 0), 2)
  INTO v_customer_store_credit, v_merchant_payable, v_courier
  FROM public.cashbook_accounts
  WHERE tenant_id = v_books_id;

  WITH ledger_agg AS (
    SELECT
      l.entity_id AS profile_id,
      round(
        coalesce(sum(CASE
          WHEN l.type = 'credit'
            AND coalesce(l.metadata->>'reversed_by', '') = ''
            AND coalesce(l.metadata->>'purpose', '') IN ('customer_ar_reduction', 'store_credit')
          THEN l.amount
          ELSE 0
        END), 0)
        - coalesce(sum(CASE
          WHEN l.type = 'debit'
            AND coalesce(l.metadata->>'purpose', '') IN ('reverse_customer_ar_reduction', 'void_store_credit')
          THEN l.amount
          ELSE 0
        END), 0),
        4
      ) AS credit_issued,
      round(coalesce(sum(CASE
        WHEN l.type = 'debit' AND coalesce(l.metadata->>'purpose', '') = 'apply_store_credit' THEN l.amount
        ELSE 0 END), 0), 4) AS credit_applied
    FROM public.cashbook_entries l
    WHERE l.tenant_id = v_books_id
      AND l.entity_type = 'customer'
      AND (v_start_ts IS NULL OR l.created_at >= v_start_ts)
      AND (v_end_ts IS NULL OR l.created_at <= v_end_ts)
    GROUP BY l.entity_id
  ),
  base AS (
    SELECT
      wa.entity_id AS profile_id,
      bp.name,
      bp.phone,
      round(coalesce(la.credit_issued, 0), 2) AS credit_issued,
      round(coalesce(la.credit_applied, 0), 2) AS credit_applied,
      round(coalesce(wa.available_balance, 0), 2) AS outstanding
    FROM public.cashbook_accounts wa
    JOIN public.profiles bp ON bp.id = wa.entity_id
    LEFT JOIN ledger_agg la ON la.profile_id = wa.entity_id
    WHERE wa.tenant_id = v_books_id
      AND wa.entity_type = 'customer'
      AND (
        coalesce(wa.available_balance, 0) > 0
        OR coalesce(la.credit_issued, 0) > 0
        OR coalesce(la.credit_applied, 0) > 0
      )
      AND (
        p_search IS NULL OR btrim(p_search) = ''
        OR bp.name ILIKE ('%' || btrim(p_search) || '%')
        OR bp.phone ILIKE ('%' || btrim(p_search) || '%')
      )
  ),
  totals_calc AS (
    SELECT round(coalesce(sum(credit_issued), 0), 2) AS credit_issued,
      round(coalesce(sum(credit_applied), 0), 2) AS credit_applied,
      round(coalesce(sum(outstanding), 0), 2) AS outstanding,
      count(*)::bigint AS customer_count
    FROM base
  ),
  paged AS (
    SELECT * FROM base ORDER BY outstanding DESC, name ASC OFFSET v_offset LIMIT v_page_size
  )
  SELECT (SELECT count(*) FROM base),
    (SELECT jsonb_build_object(
      'credit_issued', credit_issued, 'credit_applied', credit_applied,
      'outstanding', outstanding, 'customer_count', customer_count,
      'customer_store_credit', v_customer_store_credit,
      'merchant_payable', v_merchant_payable,
      'courier', v_courier
    ) FROM totals_calc),
    coalesce((SELECT jsonb_agg(jsonb_build_object(
      'profile_id', profile_id, 'name', name, 'phone', phone,
      'credit_issued', credit_issued, 'credit_applied', credit_applied, 'outstanding', outstanding
    ) ORDER BY outstanding DESC, name ASC) FROM paged), '[]'::jsonb)
  INTO v_total_count, v_totals, v_rows;

  RETURN jsonb_build_object('totals', coalesce(v_totals, '{}'::jsonb), 'rows', coalesce(v_rows, '[]'::jsonb),
    'page', v_page, 'page_size', v_page_size,
    'total_count', CASE WHEN coalesce(p_skip_count, true) THEN NULL ELSE v_total_count END);
END;
$$;


CREATE OR REPLACE FUNCTION "public"."investor_uwl_flow_total_range"(
  "p_tenant_id" bigint,
  "p_investor_id" bigint,
  "p_flow" "text",
  "p_start_date" "date",
  "p_end_date" "date"
) RETURNS numeric
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
  select coalesce(sum(abs(uwl.amount)), 0)::numeric(12,2)
  from public.cashbook_entries uwl
  inner join public.investors i on i.id = uwl.entity_id
  where i.tenant_id = p_tenant_id
    and uwl.entity_id = p_investor_id
    and uwl.entity_type = 'investor'
    and coalesce(uwl.metadata->>'section', '') = 'investor_capital'
    and (uwl.created_at AT TIME ZONE 'Asia/Dhaka')::date >= p_start_date
    and (uwl.created_at AT TIME ZONE 'Asia/Dhaka')::date <= p_end_date
    and (
      (
        p_flow = 'in'
        and uwl.type = 'credit'
        and coalesce(uwl.metadata->>'transaction_type', '') in (
          'capital_in', 'capital_adjustment', 'manual_adjustment', 'deposit'
        )
      )
      or (
        p_flow = 'out'
        and uwl.type = 'debit'
        and coalesce(uwl.metadata->>'transaction_type', '') in (
          'withdrawal_paid', 'withdrawal', 'profit_payout'
        )
      )
    );
$$;


CREATE OR REPLACE FUNCTION "public"."get_investor_capital_report"(
  "p_tenant_id" bigint,
  "p_investor_id" bigint,
  "p_start_date" "date",
  "p_end_date" "date"
) RETURNS "jsonb"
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
    and (si.updated_at AT TIME ZONE 'Asia/Dhaka')::date >= p_start_date
    and (si.updated_at AT TIME ZONE 'Asia/Dhaka')::date <= p_end_date;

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
    and (si.updated_at AT TIME ZONE 'Asia/Dhaka')::date < p_start_date;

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
