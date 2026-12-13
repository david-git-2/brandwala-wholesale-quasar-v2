-- Snapshot + invoice book from kernel lots, bills, settlements.

-- Month snapshot & invoice book (reporting_treasury).

CREATE OR REPLACE FUNCTION public.get_tenant_invoice_book_report(
  p_tenant_id bigint,
  p_start_date date DEFAULT NULL::date,
  p_end_date date DEFAULT NULL::date,
  p_search text DEFAULT NULL::text,
  p_invoice_type text DEFAULT NULL::text,
  p_payment_status text DEFAULT NULL::text,
  p_issued_by_tenant_id bigint DEFAULT NULL::bigint,
  p_page integer DEFAULT 1,
  p_page_size integer DEFAULT 50,
  p_skip_count boolean DEFAULT true
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', money_kernel
AS $$
DECLARE
  v_books_id bigint;
  v_totals jsonb;
  v_rows jsonb;
  v_total_count bigint;
  v_page integer := greatest(coalesce(p_page, 1), 1);
  v_page_size integer := greatest(least(coalesce(p_page_size, 50), 200), 1);
  v_offset integer := (greatest(coalesce(p_page, 1), 1) - 1) * greatest(least(coalesce(p_page_size, 50), 200), 1);
BEGIN
  IF p_tenant_id IS NULL THEN RAISE EXCEPTION 'Tenant ID is required'; END IF;
  v_books_id := public.resolve_books_tenant_id(p_tenant_id);
  IF NOT (
    public.membership_has_module_action(p_tenant_id, 'reporting_treasury', 'view')
    OR public.membership_has_module_action(v_books_id, 'reporting_treasury', 'view')
  ) THEN RAISE EXCEPTION 'Not authorized'; END IF;

  WITH invoice_returned AS (
    SELECT sii.invoice_id, coalesce(sum(sii.return_quantity * sii.sell_price_amount), 0)::numeric(12,2) AS returned
    FROM public.bill_lines sii GROUP BY sii.invoice_id
  ),
  legacy_payments AS (
    SELECT coalesce(ip.global_invoice_id, ip.bill_id) AS invoice_id,
      coalesce(sum(CASE
        WHEN coalesce(gp.method, '') NOT IN ('wallet_credit', 'store_credit')
         AND coalesce(gp.source, '') NOT IN ('store_credit', 'ap_payout')
        THEN ip.amount ELSE 0 END), 0)::numeric(12,2) AS collected_cash,
      coalesce(sum(CASE
        WHEN coalesce(gp.method, '') IN ('wallet_credit', 'store_credit')
          OR coalesce(gp.source, '') = 'store_credit'
        THEN ip.amount ELSE 0 END), 0)::numeric(12,2) AS wallet_applied
    FROM public.pay_allocations ip
    JOIN public.pays gp ON gp.id = ip.payment_id
    WHERE coalesce(ip.global_invoice_id, ip.bill_id) IS NOT NULL
      AND gp.voided_at IS NULL
    GROUP BY coalesce(ip.global_invoice_id, ip.bill_id)
  ),
  kernel_payments AS (
    SELECT bs.bill_id AS invoice_id,
      coalesce(sum(CASE
        WHEN coalesce(py.meta->>'source', '') NOT IN ('store_credit', 'ap_payout')
         AND coalesce(py.meta->>'method', py.meta->>'method_code', '') NOT IN ('wallet_credit', 'store_credit')
        THEN bs.allocated_books_amount ELSE 0 END), 0)::numeric(12,2) AS collected_cash,
      coalesce(sum(CASE
        WHEN coalesce(py.meta->>'source', '') = 'store_credit'
          OR coalesce(py.meta->>'method', py.meta->>'method_code', '') IN ('wallet_credit', 'store_credit')
        THEN bs.allocated_books_amount ELSE 0 END), 0)::numeric(12,2) AS wallet_applied
    FROM money_kernel.bill_settlements bs
    JOIN money_kernel.pays py
      ON py.id = bs.pays_id AND py.tenant_id = bs.tenant_id
    WHERE bs.tenant_id = v_books_id
      AND bs.settlement_kind = 'pay'
      AND py.status = 'posted'
    GROUP BY bs.bill_id
  ),
  invoice_payments_agg AS (
    SELECT invoice_id,
      round(sum(collected_cash), 2) AS collected_cash,
      round(sum(wallet_applied), 2) AS wallet_applied
    FROM (
      SELECT invoice_id, collected_cash, wallet_applied FROM legacy_payments
      UNION ALL
      SELECT invoice_id, collected_cash, wallet_applied FROM kernel_payments
    ) merged
    GROUP BY invoice_id
  ),
  base AS (
    SELECT
      si.id, si.invoice_no, si.invoice_date, si.invoice_type::text AS invoice_type,
      si.payment_status, si.profile_id AS profile_id, si.due_amount,
      coalesce(nullif(trim(bp.name), ''), nullif(trim(si.recipient_name), ''), 'Unknown') AS customer_name,
      coalesce(child.name, parent.name) AS issued_by_name,
      round((si.total_amount + coalesce(ir.returned, 0)), 2) AS billed,
      round(coalesce(ir.returned, 0), 2) AS returned,
      round(coalesce(ipa.collected_cash, 0), 2) AS collected_cash,
      round(coalesce(ipa.wallet_applied, 0), 2) AS wallet_applied,
      round(coalesce(si.written_off_amount, 0), 2) AS settlement,
      round(coalesce(si.due_amount, 0), 2) AS still_due
    FROM public.bills si
    LEFT JOIN public.profiles bp ON bp.id = si.profile_id
    LEFT JOIN public.tenants child ON child.id = si.issued_by_tenant_id
    LEFT JOIN public.tenants parent ON parent.id = si.tenant_id
    LEFT JOIN invoice_returned ir ON ir.invoice_id = si.id
    LEFT JOIN invoice_payments_agg ipa ON ipa.invoice_id = si.id
    WHERE si.tenant_id = v_books_id
      AND si.invoice_status = 'issued'::public.global_invoice_status
      AND si.invoice_type <> 'ap'::public.global_invoice_type
      AND si.document_kind = 'standard'::public.bill_document_kind
      AND (p_start_date IS NULL OR si.invoice_date >= p_start_date)
      AND (p_end_date IS NULL OR si.invoice_date <= p_end_date)
      AND (p_invoice_type IS NULL OR btrim(p_invoice_type) = '' OR si.invoice_type::text = p_invoice_type)
      AND (p_payment_status IS NULL OR btrim(p_payment_status) = '' OR si.payment_status = p_payment_status)
      AND (p_issued_by_tenant_id IS NULL OR si.issued_by_tenant_id = p_issued_by_tenant_id)
      AND (
        p_search IS NULL OR btrim(p_search) = ''
        OR si.invoice_no ILIKE ('%' || btrim(p_search) || '%')
        OR bp.name ILIKE ('%' || btrim(p_search) || '%')
        OR si.recipient_name ILIKE ('%' || btrim(p_search) || '%')
      )
  ),
  totals_calc AS (
    SELECT round(coalesce(sum(billed), 0), 2) AS billed, round(coalesce(sum(returned), 0), 2) AS returned,
      round(coalesce(sum(collected_cash), 0), 2) AS collected_cash, round(coalesce(sum(wallet_applied), 0), 2) AS wallet_applied,
      round(coalesce(sum(settlement), 0), 2) AS settlement, round(coalesce(sum(still_due), 0), 2) AS still_due,
      count(*)::bigint AS invoice_count FROM base
  ),
  paged AS (
    SELECT * FROM base ORDER BY invoice_date DESC, id DESC OFFSET v_offset LIMIT v_page_size
  )
  SELECT (SELECT count(*) FROM base),
    (SELECT jsonb_build_object('billed', billed, 'returned', returned, 'collected_cash', collected_cash,
      'wallet_applied', wallet_applied, 'settlement', settlement, 'still_due', still_due, 'invoice_count', invoice_count) FROM totals_calc),
    coalesce((SELECT jsonb_agg(jsonb_build_object(
      'id', id, 'invoice_no', invoice_no, 'invoice_date', invoice_date, 'invoice_type', invoice_type,
      'payment_status', payment_status, 'customer_name', customer_name, 'profile_id', profile_id,
      'issued_by_name', issued_by_name, 'billed', billed, 'returned', returned, 'collected_cash', collected_cash,
      'wallet_applied', wallet_applied, 'settlement', settlement, 'still_due', still_due
    ) ORDER BY invoice_date DESC, id DESC) FROM paged), '[]'::jsonb)
  INTO v_total_count, v_totals, v_rows;

  RETURN jsonb_build_object('totals', coalesce(v_totals, '{}'::jsonb), 'rows', coalesce(v_rows, '[]'::jsonb),
    'page', v_page, 'page_size', v_page_size,
    'total_count', CASE WHEN coalesce(p_skip_count, true) THEN NULL ELSE v_total_count END);
END;
$$;

CREATE OR REPLACE FUNCTION public.get_tenant_month_snapshot_report(p_tenant_id bigint, p_month date)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', money_kernel
AS $$
DECLARE
  v_books_id bigint;
  v_tenant_prof bigint;
  v_start date;
  v_end date;
  v_start_ts timestamptz;
  v_end_ts timestamptz;
  v_net_sales numeric(18,4) := 0;
  v_cogs numeric(18,4) := 0;
  v_gross_profit numeric(18,4) := 0;
  v_cash_collected numeric(18,4) := 0;
  v_ar_outstanding numeric(18,4) := 0;
  v_merchant_payable numeric(18,4) := 0;
  v_tenant_cash numeric(18,4) := 0;
  v_courier_holding numeric(18,4) := 0;
  v_cod_unremitted numeric(18,4) := 0;
  v_ap_payable numeric(18,4) := 0;
  v_customer_store_credit numeric(18,4) := 0;
  v_merchant_leftover numeric(18,4) := 0;
  v_net_buffer numeric(18,4) := 0;
  v_sales_by_invoice_type jsonb := '{}'::jsonb;
BEGIN
  IF p_tenant_id IS NULL OR p_month IS NULL THEN
    RAISE EXCEPTION 'Tenant ID and month are required';
  END IF;

  v_books_id := public.resolve_books_tenant_id(p_tenant_id);
  v_start := date_trunc('month', p_month)::date;
  v_end := (date_trunc('month', p_month) + interval '1 month' - interval '1 day')::date;
  v_start_ts := (v_start::timestamp AT TIME ZONE 'Asia/Dhaka');
  v_end_ts := ((v_end + 1)::timestamp AT TIME ZONE 'Asia/Dhaka') - interval '1 microsecond';

  IF NOT (
    public.membership_has_module_action(p_tenant_id, 'reporting_treasury', 'view')
    OR public.membership_has_module_action(v_books_id, 'reporting_treasury', 'view')
  ) THEN RAISE EXCEPTION 'Not authorized'; END IF;

  WITH month_invoices AS (
    SELECT
      si.id,
      si.invoice_type::text AS invoice_type,
      CASE
        WHEN si.document_kind = 'credit_note'::public.bill_document_kind THEN -si.total_amount
        ELSE si.total_amount
      END AS signed_total_amount
    FROM public.bills si
    WHERE si.tenant_id = v_books_id
      AND si.invoice_status = 'issued'::public.global_invoice_status
      AND si.invoice_type <> 'ap'::public.global_invoice_type
      AND si.document_kind IN ('standard'::public.bill_document_kind, 'credit_note'::public.bill_document_kind)
      AND si.invoice_date BETWEEN v_start AND v_end
  ),
  line_metrics AS (
    SELECT
      round(coalesce(sum(
        CASE
          WHEN si.document_kind = 'credit_note'::public.bill_document_kind THEN
            -(sii.quantity * sii.sell_price_amount - coalesce(sii.line_discount_amount, 0))
          ELSE
            greatest(sii.quantity - sii.return_quantity, 0) * sii.sell_price_amount
            - coalesce(sii.line_discount_amount, 0) * (greatest(sii.quantity - sii.return_quantity, 0) / nullif(sii.quantity, 0))
        END
      ), 0), 2) AS net_revenue,
      round(coalesce(sum(
        CASE
          WHEN si.document_kind = 'credit_note'::public.bill_document_kind THEN
            -(sii.quantity * coalesce(gsi.landed_cost_bdt, 0))
          ELSE
            greatest(sii.quantity - sii.return_quantity, 0) * coalesce(gsi.landed_cost_bdt, 0)
        END
      ), 0), 2) AS cogs
    FROM public.bill_lines sii
    JOIN public.bills si ON si.id = sii.invoice_id
    LEFT JOIN public.global_stocks gs ON gs.id = sii.global_stock_id
    LEFT JOIN public.global_shipment_items gsi ON gsi.id = coalesce(sii.shipment_item_id, gs.shipment_item_id)
    WHERE si.tenant_id = v_books_id
      AND si.invoice_status = 'issued'::public.global_invoice_status
      AND si.invoice_type <> 'ap'::public.global_invoice_type
      AND si.document_kind IN ('standard'::public.bill_document_kind, 'credit_note'::public.bill_document_kind)
      AND si.invoice_date BETWEEN v_start AND v_end
  ),
  sales_by_type AS (
    SELECT invoice_type, round(coalesce(sum(signed_total_amount), 0), 2) AS sales
    FROM month_invoices
    GROUP BY invoice_type
  )
  SELECT
    round(coalesce((SELECT net_revenue FROM line_metrics), 0), 2),
    round(coalesce((SELECT cogs FROM line_metrics), 0), 2),
    coalesce((SELECT jsonb_object_agg(invoice_type, sales) FROM sales_by_type), '{}'::jsonb)
  INTO v_net_sales, v_cogs, v_sales_by_invoice_type;

  v_gross_profit := round(v_net_sales - v_cogs, 2);

  SELECT round(coalesce(sum(x.amt), 0), 2)
  INTO v_cash_collected
  FROM (
    SELECT gp.amount AS amt
    FROM public.pays gp
    WHERE gp.tenant_id = v_books_id
      AND gp.voided_at IS NULL
      AND coalesce(gp.method::text, '') NOT IN ('wallet_credit', 'store_credit')
      AND coalesce(gp.source::text, '') NOT IN ('store_credit', 'ap_payout')
      AND coalesce((gp.payment_date::timestamp AT TIME ZONE 'Asia/Dhaka'), gp.created_at)
        BETWEEN v_start_ts AND v_end_ts

    UNION ALL

    SELECT py.books_amount AS amt
    FROM money_kernel.pays py
    WHERE py.tenant_id = v_books_id
      AND py.status = 'posted'
      AND py.kind IN ('deposit', 'payment')
      AND coalesce(py.meta->>'source', '') NOT IN ('store_credit', 'ap_payout')
      AND coalesce(py.meta->>'method', py.meta->>'method_code', '') NOT IN ('wallet_credit', 'store_credit')
      AND coalesce(
        (py.payment_date::timestamp AT TIME ZONE 'Asia/Dhaka'),
        py.created_at
      ) BETWEEN v_start_ts AND v_end_ts
  ) x;

  SELECT round(coalesce(sum(kb.due_amount), 0), 2)
  INTO v_ar_outstanding
  FROM money_kernel.bills kb
  WHERE kb.tenant_id = v_books_id
    AND kb.status IN ('issued', 'partial')
    AND kb.due_amount > 0
    AND kb.currency_code = 'BDT'
    AND public._desk_kernel_kind_invoice_type(kb.kind) <> 'ap'
    AND kb.kind NOT IN ('credit_note', 'debit_note');

  SELECT round(
    coalesce(sum(CASE WHEN entity_type IN ('customer', 'middleman') THEN pending_balance ELSE 0 END), 0)
    + coalesce(sum(CASE WHEN entity_type IN ('customer', 'middleman') THEN available_balance ELSE 0 END), 0),
    2
  )
  INTO v_merchant_payable
  FROM public.cashbook_accounts
  WHERE tenant_id = v_books_id;

  v_tenant_prof := public._kernel_cashbook_money_profile_id(v_books_id, 'tenant', v_books_id);
  v_tenant_cash := public._kernel_open_lot_sum(v_books_id, v_tenant_prof, 'BDT');

  SELECT round(coalesce(sum(pending_balance + available_balance), 0), 2)
  INTO v_courier_holding
  FROM public.cashbook_accounts
  WHERE tenant_id = v_books_id
    AND entity_type = 'courier';

  WITH delivered_orders AS (
    SELECT
      coalesce(so.cod_collect_amount, 0)::numeric(12,2) AS cod_collect_amount,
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
    WHERE public.resolve_books_tenant_id(so.tenant_id) = v_books_id
      AND so.status IN ('delivered'::public.shop_order_status, 'payment_received'::public.shop_order_status)
      AND so.shop_type_snapshot = 'dropship'::public.shop_type_enum
      AND coalesce(so.cod_collect_amount, 0) > 0
  )
  SELECT round(coalesce(sum(greatest(cod_collect_amount - remitted_amount, 0)), 0), 2)
  INTO v_cod_unremitted
  FROM delivered_orders;

  SELECT round(coalesce(sum(kb.due_amount), 0), 2)
  INTO v_ap_payable
  FROM money_kernel.bills kb
  WHERE kb.tenant_id = v_books_id
    AND kb.status IN ('issued', 'partial')
    AND kb.due_amount > 0
    AND kb.currency_code = 'BDT'
    AND public._desk_kernel_kind_invoice_type(kb.kind) = 'ap';

  SELECT
    round(coalesce(sum(CASE WHEN entity_type = 'customer' THEN available_balance ELSE 0 END), 0), 2),
    round(coalesce(sum(CASE WHEN entity_type = 'middleman' THEN pending_balance + available_balance ELSE 0 END), 0), 2)
  INTO v_customer_store_credit, v_merchant_leftover
  FROM public.cashbook_accounts
  WHERE tenant_id = v_books_id;

  v_net_buffer := round(
    coalesce(v_tenant_cash, 0)
    + coalesce(v_courier_holding, 0)
    + coalesce(v_ar_outstanding, 0)
    + coalesce(v_cod_unremitted, 0)
    - coalesce(v_ap_payable, 0)
    - coalesce(v_merchant_leftover, 0)
    - coalesce(v_customer_store_credit, 0),
    2
  );

  RETURN jsonb_build_object(
    'tenant_id', v_books_id,
    'month', v_start,
    'start_date', v_start,
    'end_date', v_end,
    'sales_by_invoice_type', v_sales_by_invoice_type,
    'kpis', jsonb_build_object(
      'net_sales', v_net_sales,
      'cogs', v_cogs,
      'gross_profit', v_gross_profit,
      'cash_collected', v_cash_collected,
      'ar_outstanding', v_ar_outstanding,
      'merchant_payable', v_merchant_payable
    ),
    'position', jsonb_build_object(
      'tenant_cash', round(coalesce(v_tenant_cash, 0), 2),
      'courier_holding', coalesce(v_courier_holding, 0),
      'ar_outstanding', v_ar_outstanding,
      'cod_unremitted', coalesce(v_cod_unremitted, 0),
      'ap_payable', coalesce(v_ap_payable, 0),
      'merchant_payable', coalesce(v_merchant_leftover, 0),
      'customer_store_credit', coalesce(v_customer_store_credit, 0),
      'net_buffer', v_net_buffer
    )
  );
END;
$$;
