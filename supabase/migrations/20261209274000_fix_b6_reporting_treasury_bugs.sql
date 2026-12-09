-- Fix Group B6 Reporting & Treasury SQL bugs:
-- 1. get_shipment_pnl: enforce auth.uid() + module permission, revoke anon from shipment report RPCs.
-- 2. get_tenant_cash_in_report: exclude ap_payout & store_credit, align +06:00 (Asia/Dhaka) boundaries.
-- 3. get_tenant_month_snapshot_report: align +06:00 boundaries, exclude ap/voided, net credit_note, compute COGS from landed_cost_bdt, exclude ap_payout & store_credit from cash_collected.
-- 4. get_tenant_invoice_book_report: exclude ap & credit_note, recognize store_credit in wallet_applied.
-- 5. list_customers_report & get_customer_report_header: prevent customer_group row duplication across multiple profiles; exclude voided/ap bills from collected_cash.
-- 6. get_tenant_shipment_profit_report: value unsold_stock_value from sellable_qty only (not receive-loss), and net out customer credit_notes.

REVOKE ALL ON FUNCTION public.get_shipment_pnl(bigint, bigint) FROM anon;
REVOKE ALL ON FUNCTION public.get_tenant_shipment_profit_report(bigint, bigint, text, timestamptz, timestamptz, integer, integer) FROM anon;
REVOKE ALL ON FUNCTION public.get_tenant_shipment_report_detail(bigint, bigint) FROM anon;

CREATE OR REPLACE FUNCTION public.get_shipment_pnl(p_tenant_id bigint, p_shipment_id bigint)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public'
AS $$
declare
  v_books_id bigint;
  v_shipment jsonb;
  v_items jsonb;
  v_total_landed_cost numeric(12,2) := 0;
  v_total_sold_cost numeric(12,2) := 0;
  v_total_revenue numeric(12,2) := 0;
  v_total_gross_profit numeric(12,2) := 0;
  v_total_sellable_on_hand_value numeric(12,2) := 0;
  v_total_shrinkage_value numeric(12,2) := 0;
  v_total_stolen_value numeric(12,2) := 0;
  v_total_box_damage_value numeric(12,2) := 0;
  v_total_expired_value numeric(12,2) := 0;
  v_total_reconciliation_gap bigint := 0;
  v_disposition_available boolean := false;
begin
  if auth.uid() is null then
    raise exception 'Not authorized';
  end if;

  if p_tenant_id is null or p_shipment_id is null then
    raise exception 'tenant_id and shipment_id are required';
  end if;

  v_books_id := public.resolve_books_tenant_id(p_tenant_id);

  if not (
    public.membership_has_module_action(p_tenant_id, 'reporting_treasury', 'view')
    or public.membership_has_module_action(v_books_id, 'reporting_treasury', 'view')
    or public.membership_has_module_action(p_tenant_id, 'global_shipment', 'view')
    or public.membership_has_module_action(v_books_id, 'global_shipment', 'view')
  ) then
    raise exception 'Not authorized';
  end if;

  if v_books_id <> (select tenant_id from public.global_shipments where id = p_shipment_id) then
    raise exception 'unauthorized tenant access to shipment';
  end if;

  select row_to_json(s)::jsonb
  into v_shipment
  from public.global_shipments s
  where s.id = p_shipment_id;

  select exists (
    select 1
    from public.global_stocks gs
    inner join public.global_shipment_items gsi on gs.shipment_item_id = gsi.id
    where gsi.shipment_id = p_shipment_id
  ) into v_disposition_available;

  select coalesce(jsonb_agg(row_to_json(r)), '[]'::jsonb)
  into v_items
  from (
    select
      si.*,
      public.calculate_landed_unit_cost(si.id) as landed_unit_cost,
      coalesce(sum(ii.quantity - ii.return_quantity), 0) as sold_qty,
      coalesce(public.calculate_landed_unit_cost(si.id), 0) * coalesce(sum(ii.quantity - ii.return_quantity), 0) as sold_cost,
      coalesce(sum(
        ii.sell_price_amount * (ii.quantity - coalesce(ii.return_quantity, 0))
        - case
          when inv.invoice_type = 'dropship'::public.global_invoice_type then 0.00
          else (coalesce(inv.discount_amount, 0.00) + coalesce(inv.written_off_amount, 0.00))
            * (ii.line_total_amount / nullif(invagg.inv_line_subtotal, 0.00))
        end
      ), 0) as revenue,
      coalesce(disp.sellable_qty, 0) as sellable_qty,
      coalesce(disp.stolen_qty, 0) as stolen_qty,
      coalesce(disp.box_damage_qty, 0) as box_damage_qty,
      coalesce(disp.expired_qty, 0) as expired_qty,
      coalesce(disp.reserved_qty, 0) as reserved_qty,
      (coalesce(disp.sellable_qty, 0) * public.calculate_landed_unit_cost(si.id))::numeric(12,2) as sellable_value,
      ((coalesce(disp.stolen_qty, 0) + coalesce(disp.box_damage_qty, 0) + coalesce(disp.expired_qty, 0)) * public.calculate_landed_unit_cost(si.id))::numeric(12,2) as shrinkage_value,
      (coalesce(disp.stolen_qty, 0) * public.calculate_landed_unit_cost(si.id))::numeric(12,2) as stolen_value,
      (coalesce(disp.box_damage_qty, 0) * public.calculate_landed_unit_cost(si.id))::numeric(12,2) as box_damage_value,
      (coalesce(disp.expired_qty, 0) * public.calculate_landed_unit_cost(si.id))::numeric(12,2) as expired_value,
      (si.ordered_quantity - coalesce(sum(ii.quantity - ii.return_quantity), 0) - coalesce(disp.sellable_qty, 0) - coalesce(disp.stolen_qty, 0) - coalesce(disp.box_damage_qty, 0) - coalesce(disp.expired_qty, 0) - coalesce(disp.reserved_qty, 0)) as reconciliation_gap
    from public.global_shipment_items si
    left join public.global_invoice_items ii on ii.shipment_item_id = si.id
    left join public.bills inv on inv.id = ii.invoice_id and inv.invoice_status = 'issued'::public.global_invoice_status
    left join lateral (
      select coalesce(sum(x.line_total_amount), 0.00) as inv_line_subtotal
      from public.global_invoice_items x
      where x.invoice_id = ii.invoice_id
    ) invagg on true
    left join lateral (
      select
        coalesce(sum(gs.quantity) filter (where gst.is_sellable = true), 0) as sellable_qty,
        coalesce(sum(gs.quantity) filter (where lower(trim(gst.description)) = 'stolen'), 0) as stolen_qty,
        coalesce(sum(gs.quantity) filter (where lower(trim(gst.description)) = 'box damage'), 0) as box_damage_qty,
        coalesce(sum(gs.quantity) filter (where lower(trim(gst.description)) = 'expired'), 0) as expired_qty,
        coalesce(sum(gs.quantity) filter (where lower(trim(gst.description)) = 'reserved'), 0) as reserved_qty
      from public.global_stocks gs
      inner join public.global_stock_types gst on gst.id = gs.stock_type_id
      where gs.shipment_item_id = si.id
    ) disp on true
    where si.shipment_id = p_shipment_id
    group by si.id, disp.sellable_qty, disp.stolen_qty, disp.box_damage_qty, disp.expired_qty, disp.reserved_qty
  ) r;

  select
    coalesce(sum(landed_unit_cost * received_qty), 0),
    coalesce(sum(sold_cost), 0),
    coalesce(sum(revenue), 0),
    coalesce(sum(sellable_qty * landed_unit_cost), 0),
    coalesce(sum((stolen_qty + box_damage_qty + expired_qty) * landed_unit_cost), 0),
    coalesce(sum(stolen_qty * landed_unit_cost), 0),
    coalesce(sum(box_damage_qty * landed_unit_cost), 0),
    coalesce(sum(expired_qty * landed_unit_cost), 0),
    coalesce(sum(reconciliation_gap), 0)
  into
    v_total_landed_cost,
    v_total_sold_cost,
    v_total_revenue,
    v_total_sellable_on_hand_value,
    v_total_shrinkage_value,
    v_total_stolen_value,
    v_total_box_damage_value,
    v_total_expired_value,
    v_total_reconciliation_gap
  from (
    select
      public.calculate_landed_unit_cost(si.id) as landed_unit_cost,
      si.ordered_quantity as received_qty,
      coalesce(sum(ii.quantity - ii.return_quantity), 0) as sold_qty,
      coalesce(public.calculate_landed_unit_cost(si.id), 0) * coalesce(sum(ii.quantity - ii.return_quantity), 0) as sold_cost,
      coalesce(sum(
        ii.sell_price_amount * (ii.quantity - coalesce(ii.return_quantity, 0))
        - case
          when inv.invoice_type = 'dropship'::public.global_invoice_type then 0.00
          else (coalesce(inv.discount_amount, 0.00) + coalesce(inv.written_off_amount, 0.00))
            * (ii.line_total_amount / nullif(invagg.inv_line_subtotal, 0.00))
        end
      ), 0) as revenue,
      coalesce(disp.sellable_qty, 0) as sellable_qty,
      coalesce(disp.stolen_qty, 0) as stolen_qty,
      coalesce(disp.box_damage_qty, 0) as box_damage_qty,
      coalesce(disp.expired_qty, 0) as expired_qty,
      coalesce(disp.reserved_qty, 0) as reserved_qty,
      (si.ordered_quantity - coalesce(sum(ii.quantity - ii.return_quantity), 0) - coalesce(disp.sellable_qty, 0) - coalesce(disp.stolen_qty, 0) - coalesce(disp.box_damage_qty, 0) - coalesce(disp.expired_qty, 0) - coalesce(disp.reserved_qty, 0)) as reconciliation_gap
    from public.global_shipment_items si
    left join public.global_invoice_items ii on ii.shipment_item_id = si.id
    left join public.bills inv on inv.id = ii.invoice_id and inv.invoice_status = 'issued'::public.global_invoice_status
    left join lateral (
      select coalesce(sum(x.line_total_amount), 0.00) as inv_line_subtotal
      from public.global_invoice_items x
      where x.invoice_id = ii.invoice_id
    ) invagg on true
    left join lateral (
      select
        coalesce(sum(gs.quantity) filter (where gst.is_sellable = true), 0) as sellable_qty,
        coalesce(sum(gs.quantity) filter (where lower(trim(gst.description)) = 'stolen'), 0) as stolen_qty,
        coalesce(sum(gs.quantity) filter (where lower(trim(gst.description)) = 'box damage'), 0) as box_damage_qty,
        coalesce(sum(gs.quantity) filter (where lower(trim(gst.description)) = 'expired'), 0) as expired_qty,
        coalesce(sum(gs.quantity) filter (where lower(trim(gst.description)) = 'reserved'), 0) as reserved_qty
      from public.global_stocks gs
      inner join public.global_stock_types gst on gst.id = gs.stock_type_id
      where gs.shipment_item_id = si.id
    ) disp on true
    where si.shipment_id = p_shipment_id
    group by si.id, disp.sellable_qty, disp.stolen_qty, disp.box_damage_qty, disp.expired_qty, disp.reserved_qty
  ) totals;

  v_total_gross_profit := v_total_revenue - v_total_sold_cost;

  return jsonb_build_object(
    'shipment', v_shipment,
    'items', v_items,
    'summary', jsonb_build_object(
      'total_landed_cost', v_total_landed_cost,
      'total_sold_cost', v_total_sold_cost,
      'total_revenue', v_total_revenue,
      'total_gross_profit', v_total_gross_profit,
      'total_sellable_on_hand_value', v_total_sellable_on_hand_value,
      'total_shrinkage_value', v_total_shrinkage_value,
      'total_stolen_value', v_total_stolen_value,
      'total_box_damage_value', v_total_box_damage_value,
      'total_expired_value', v_total_expired_value,
      'total_reconciliation_gap', v_total_reconciliation_gap,
      'disposition_available', v_disposition_available
    )
  );
end;
$$;

CREATE OR REPLACE FUNCTION public.get_tenant_cash_in_report(
  p_tenant_id bigint,
  p_start_date timestamp with time zone DEFAULT NULL::timestamp with time zone,
  p_end_date timestamp with time zone DEFAULT NULL::timestamp with time zone
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public'
AS $$
declare
  v_books_id bigint;
  v_cash_in numeric(18,4) := 0.0000;
  v_count integer := 0;
  v_by_method jsonb;
  v_entries jsonb;
begin
  if p_tenant_id is null then
    raise exception 'Tenant ID is required';
  end if;

  select coalesce(t.parent_id, t.id)
  into v_books_id
  from public.tenants t
  where t.id = p_tenant_id;

  if v_books_id is null then
    raise exception 'Tenant not found';
  end if;

  if not (
    public.membership_has_module_action(p_tenant_id, 'cashbook', 'view')
    or public.membership_has_module_action(v_books_id, 'cashbook', 'view')
  ) then
    raise exception 'Not authorized';
  end if;

  with receipt_invoice as (
    select
      ip.payment_id,
      min(ip.global_invoice_id) as invoice_id
    from public.pay_allocations ip
    group by ip.payment_id
  ),
  receipt_lines as (
    select
      gp.id as payment_id,
      gp.id::text || '-' || coalesce(gpi.id::text, 'h') as line_id,
      coalesce(gpi.amount, gp.amount) as amount,
      case
        when gp.collection_source = 'recipient'::public.collection_source_type then 'courier_remittance'
        else 'buyer_receipt'
      end as source_type,
      gp.id::text as source_id,
      nullif(trim(gp.note), '') as label,
      ri.invoice_id,
      gp.created_at,
      coalesce(gpi.payment_method_code, nullif(trim(gp.method::text), ''), 'other') as method,
      gpi.reference as instrument_reference,
      gpi.cheque_number,
      bb.name as bank_name
    from public.pays gp
    left join public.pay_instruments gpi on gpi.payment_id = gp.id
    left join public.bd_banks bb on bb.id = gpi.bd_bank_id
    left join receipt_invoice ri on ri.payment_id = gp.id
    where gp.tenant_id = v_books_id
      and gp.voided_at is null
      and coalesce(gp.method::text, '') not in ('wallet_credit', 'store_credit')
      and coalesce(gp.source::text, '') not in ('store_credit', 'ap_payout')
      and (p_start_date is null or coalesce((gp.payment_date::timestamp at time zone 'Asia/Dhaka'), gp.created_at) >= p_start_date)
      and (p_end_date is null or coalesce((gp.payment_date::timestamp at time zone 'Asia/Dhaka'), gp.created_at) <= p_end_date)
  ),
  lined as (
    select distinct on (line_id)
      line_id as id,
      amount,
      source_type,
      source_id,
      case
        when bank_name is not null and cheque_number is not null then
          coalesce(label, '') || ' Cheque ' || cheque_number || ' @ ' || bank_name
        when instrument_reference is not null then coalesce(label, instrument_reference)
        else label
      end as label,
      invoice_id,
      created_at,
      method
    from receipt_lines
    order by line_id, amount desc
  )
  select
    coalesce(sum(amount), 0.0000),
    count(*)::integer,
    coalesce(
      (
        select jsonb_agg(jsonb_build_object(
          'method', m.method,
          'amount', m.amt,
          'count', m.cnt
        ) order by m.amt desc)
        from (
          select method, sum(amount) as amt, count(*)::integer as cnt
          from lined
          group by method
        ) m
      ),
      '[]'::jsonb
    ),
    coalesce(
      (
        select jsonb_agg(jsonb_build_object(
          'id', e.id,
          'amount', e.amount,
          'method', e.method,
          'source_type', e.source_type,
          'source_id', e.source_id,
          'label', e.label,
          'invoice_id', e.invoice_id,
          'created_at', e.created_at
        ) order by e.created_at desc, e.id desc)
        from lined e
      ),
      '[]'::jsonb
    )
  into v_cash_in, v_count, v_by_method, v_entries
  from lined;

  return jsonb_build_object(
    'tenant_id', v_books_id,
    'start_date', p_start_date,
    'end_date', p_end_date,
    'cash_in_total', v_cash_in,
    'entry_count', v_count,
    'by_method', v_by_method,
    'entries', v_entries
  );
end;
$$;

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
SET search_path TO 'public'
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
  invoice_payments_agg AS (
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
SET search_path TO 'public'
AS $$
DECLARE
  v_books_id bigint;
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
  v_ledger_cash numeric(18,4);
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

  SELECT round(coalesce(sum(gp.amount), 0), 2)
  INTO v_cash_collected
  FROM public.pays gp
  WHERE gp.tenant_id = v_books_id
    AND gp.voided_at IS NULL
    AND coalesce(gp.method::text, '') NOT IN ('wallet_credit', 'store_credit')
    AND coalesce(gp.source::text, '') NOT IN ('store_credit', 'ap_payout')
    AND coalesce((gp.payment_date::timestamp AT TIME ZONE 'Asia/Dhaka'), gp.created_at) BETWEEN v_start_ts AND v_end_ts;

  SELECT round(coalesce(sum(si.due_amount), 0), 2)
  INTO v_ar_outstanding
  FROM public.bills si
  WHERE si.tenant_id = v_books_id
    AND si.invoice_status = 'issued'::public.global_invoice_status
    AND si.invoice_type <> 'ap'::public.global_invoice_type
    AND si.document_kind = 'standard'::public.bill_document_kind
    AND si.profile_id IS NOT NULL
    AND si.due_amount > 0;

  SELECT round(
    coalesce(sum(CASE WHEN entity_type IN ('customer', 'middleman') THEN pending_balance ELSE 0 END), 0)
    + coalesce(sum(CASE WHEN entity_type IN ('customer', 'middleman') THEN available_balance ELSE 0 END), 0),
    2
  )
  INTO v_merchant_payable
  FROM public.cashbook_accounts
  WHERE tenant_id = v_books_id;

  SELECT coalesce(w.available_balance, 0.0000)
  INTO v_tenant_cash
  FROM public.cashbook_accounts w
  WHERE w.tenant_id = v_books_id
    AND w.entity_type = 'tenant'
    AND w.entity_id = v_books_id
    AND w.currency_code = 'BDT'
  LIMIT 1;

  SELECT l.balance_after
  INTO v_ledger_cash
  FROM public.cashbook_entries l
  WHERE l.tenant_id = v_books_id
    AND l.entity_type = 'tenant'
    AND l.entity_id = v_books_id
    AND coalesce(l.currency_code, 'BDT') = 'BDT'
  ORDER BY l.id DESC
  LIMIT 1;

  IF coalesce(v_tenant_cash, 0) = 0 AND coalesce(v_ledger_cash, 0) <> 0 THEN
    v_tenant_cash := v_ledger_cash;
  END IF;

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

  SELECT round(coalesce(sum(si.due_amount), 0), 2)
  INTO v_ap_payable
  FROM public.bills si
  WHERE si.tenant_id = v_books_id
    AND si.invoice_type = 'ap'::public.global_invoice_type
    AND si.invoice_status = 'issued'::public.global_invoice_status
    AND si.due_amount > 0;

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

CREATE OR REPLACE FUNCTION public.list_customers_report(
  p_tenant_id bigint,
  p_search text DEFAULT NULL,
  p_limit integer DEFAULT 30,
  p_cursor text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO public
AS $$
DECLARE
  v_books_id bigint;
  v_lim integer;
  v_search text;
  v_cursor_id bigint;
  v_items jsonb := '[]'::jsonb;
  v_next_cursor text;
BEGIN
  IF p_tenant_id IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'tenant_id is required');
  END IF;

  v_books_id := public.resolve_books_tenant_id(p_tenant_id);

  IF NOT (
    public.membership_has_module_action(p_tenant_id, 'reporting_treasury', 'view')
    OR public.membership_has_module_action(v_books_id, 'reporting_treasury', 'view')
  ) THEN
    RETURN jsonb_build_object('success', false, 'error', 'Not authorized');
  END IF;

  v_lim := greatest(least(coalesce(p_limit, 30), 100), 1);
  v_search := nullif(trim(coalesce(p_search, '')), '');
  v_cursor_id := nullif(trim(coalesce(p_cursor, '')), '')::bigint;

  SELECT coalesce(jsonb_agg(row_json ORDER BY sort_id DESC), '[]'::jsonb)
  INTO v_items
  FROM (
    SELECT
      cg.id AS sort_id,
      jsonb_build_object(
        'customer_group_id', cg.id,
        'profile_id', bp.id,
        'name', cg.name,
        'phone', nullif(concat_ws(' ', bp.phone_country_code, bp.phone), ''),
        'is_active', cg.is_active,
        'member_count', coalesce(mem.cnt, 0::bigint),
        'still_due', coalesce(due.still_due, 0.00),
        'store_credit_balance', coalesce(wa.available_balance, 0.00),
        'created_at', cg.created_at
      ) AS row_json
    FROM public.customer_groups cg
    LEFT JOIN LATERAL (
      SELECT pr.id, pr.name, pr.phone_country_code, pr.phone, pr.email
      FROM public.profiles pr
      WHERE pr.customer_group_id = cg.id
        AND pr.tenant_id = v_books_id
        AND pr.profile_type = 'customer'::public.profile_party_type
        AND pr.deleted_at IS NULL
      ORDER BY pr.id ASC
      LIMIT 1
    ) bp ON true
    LEFT JOIN (
      SELECT cgm.customer_group_id AS c_group_id, count(*)::bigint AS cnt
      FROM public.customer_group_members cgm
      GROUP BY cgm.customer_group_id
    ) mem ON mem.c_group_id = cg.id
    LEFT JOIN public.cashbook_accounts wa
      ON wa.tenant_id = v_books_id
     AND wa.entity_type = 'customer'
     AND wa.profile_id = bp.id
     AND wa.currency_code = 'BDT'
    LEFT JOIN LATERAL (
      SELECT round(coalesce(sum(b.due_amount), 0), 2)::numeric(12, 2) AS still_due
      FROM public.profiles pr
      JOIN public.bills b ON b.profile_id = pr.id
      WHERE pr.customer_group_id = cg.id
        AND pr.tenant_id = v_books_id
        AND pr.profile_type = 'customer'::public.profile_party_type
        AND b.invoice_status = 'issued'::public.global_invoice_status
        AND b.document_kind = 'standard'::public.bill_document_kind
    ) due ON true
    WHERE cg.tenant_id = v_books_id
      AND cg.deleted_at IS NULL
      AND (
        v_search IS NULL
        OR cg.name ILIKE '%' || v_search || '%'
        OR EXISTS (
          SELECT 1
          FROM public.profiles pr_s
          WHERE pr_s.customer_group_id = cg.id
            AND pr_s.tenant_id = v_books_id
            AND pr_s.profile_type = 'customer'::public.profile_party_type
            AND pr_s.deleted_at IS NULL
            AND (
              pr_s.name ILIKE '%' || v_search || '%'
              OR pr_s.phone ILIKE '%' || v_search || '%'
              OR pr_s.email ILIKE '%' || v_search || '%'
            )
        )
      )
      AND (v_cursor_id IS NULL OR cg.id < v_cursor_id)
    ORDER BY cg.id DESC
    LIMIT v_lim
  ) q;

  IF jsonb_array_length(v_items) = v_lim THEN
    v_next_cursor := (v_items->(v_lim - 1)->>'customer_group_id');
  END IF;

  RETURN jsonb_build_object(
    'success', true,
    'items', v_items,
    'next_cursor', v_next_cursor
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.get_tenant_shipment_profit_report(
  p_tenant_id bigint,
  p_shipment_id bigint DEFAULT NULL::bigint,
  p_search text DEFAULT NULL::text,
  p_start_date timestamp with time zone DEFAULT NULL::timestamp with time zone,
  p_end_date timestamp with time zone DEFAULT NULL::timestamp with time zone,
  p_page integer DEFAULT 1,
  p_page_size integer DEFAULT 20
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_books_id bigint;
  v_summary jsonb;
  v_rows jsonb;
  v_total_count integer := 0;
  v_page integer := greatest(coalesce(p_page, 1), 1);
  v_page_size integer := greatest(coalesce(p_page_size, 20), 1);
BEGIN
  IF p_tenant_id IS NULL THEN
    RAISE EXCEPTION 'Tenant ID is required';
  END IF;

  SELECT coalesce(t.parent_id, t.id)
  INTO v_books_id
  FROM public.tenants t
  WHERE t.id = p_tenant_id;

  IF v_books_id IS NULL THEN
    RAISE EXCEPTION 'Tenant not found';
  END IF;

  IF NOT (
    public.membership_has_module_action(p_tenant_id, 'reporting_treasury', 'view')
    OR public.membership_has_module_action(v_books_id, 'reporting_treasury', 'view')
    OR public.membership_has_module_action(p_tenant_id, 'global_shipment', 'view')
    OR public.membership_has_module_action(v_books_id, 'global_shipment', 'view')
  ) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;

  WITH shipment_metrics AS (
    SELECT
      s.id AS shipment_id,
      s.name AS shipment_name,
      s.tenant_shipment_id::text AS shipment_code,
      s.status AS shipment_status,
      s.created_at,
      s.shipment_cost_currency_id AS currency_id,

      coalesce(sum(gsi.ordered_quantity), 0)::int AS inbound_quantity,
      coalesce(sum(gsi.ordered_quantity * coalesce(gsi.landed_cost_bdt, 0)), 0)::numeric(18,4) AS total_landed_cost,

      coalesce(sum(sales.sold_qty), 0)::int AS sold_quantity,
      coalesce(sum(sales.returned_qty), 0)::int AS returned_quantity,
      coalesce(sum(sales.net_sold_qty), 0)::int AS net_sold_quantity,
      coalesce(sum(sales.sold_revenue), 0)::numeric(18,4) AS gross_sold_revenue,
      coalesce(sum(sales.cogs), 0)::numeric(18,4) AS cogs_amount,
      coalesce(sum(sales.sold_revenue - sales.cogs), 0)::numeric(18,4) AS realized_gross_profit,

      coalesce(sum(inv.sellable_qty), 0)::int AS sellable_stock_qty,
      coalesce(sum(inv.held_qty), 0)::int AS held_stock_qty,
      coalesce(sum(inv.unsellable_qty), 0)::int AS damaged_stock_qty,
      coalesce(sum(coalesce(inv.sellable_qty, 0) * coalesce(gsi.landed_cost_bdt, 0)), 0)::numeric(18,4) AS unsold_stock_value,
      coalesce(sum(inv.unsellable_qty * coalesce(gsi.landed_cost_bdt, 0)), 0)::numeric(18,4) AS damage_loss_value,

      CASE WHEN p_shipment_id IS NOT NULL THEN
        coalesce(
          jsonb_agg(
            jsonb_build_object(
              'item_id', gsi.id,
              'product_name', coalesce(gsi.name, 'Item #' || gsi.id),
              'barcode', gsi.barcode,
              'inbound_qty', gsi.ordered_quantity,
              'unit_cost_bdt', gsi.landed_cost_bdt,
              'total_cost_bdt', (gsi.ordered_quantity * coalesce(gsi.landed_cost_bdt, 0)),
              'sold_qty', coalesce(sales.net_sold_qty, 0),
              'sold_revenue', coalesce(sales.sold_revenue, 0),
              'cogs', coalesce(sales.cogs, 0),
              'gross_profit', coalesce(sales.sold_revenue - sales.cogs, 0),
              'sellable_qty', coalesce(inv.sellable_qty, 0),
              'unsold_stock_value', coalesce(coalesce(inv.sellable_qty, 0) * coalesce(gsi.landed_cost_bdt, 0), 0),
              'damaged_qty', coalesce(inv.unsellable_qty, 0),
              'damage_loss_value', coalesce(inv.unsellable_qty * coalesce(gsi.landed_cost_bdt, 0), 0)
            )
          ) FILTER (WHERE gsi.id IS NOT NULL),
          '[]'::jsonb
        )
      ELSE NULL END AS items

    FROM public.global_shipments s
    LEFT JOIN public.global_shipment_items gsi ON gsi.shipment_id = s.id

    LEFT JOIN LATERAL (
      SELECT
        coalesce(sum(CASE WHEN si.document_kind = 'standard'::public.bill_document_kind THEN gii.quantity ELSE 0 END), 0) AS sold_qty,
        coalesce(sum(CASE
          WHEN si.document_kind = 'credit_note'::public.bill_document_kind THEN gii.quantity
          ELSE gii.return_quantity
        END), 0) AS returned_qty,
        coalesce(sum(CASE
          WHEN si.document_kind = 'credit_note'::public.bill_document_kind THEN -gii.quantity
          ELSE (gii.quantity - coalesce(gii.return_quantity, 0))
        END), 0) AS net_sold_qty,
        coalesce(sum(CASE
          WHEN si.document_kind = 'credit_note'::public.bill_document_kind THEN
            -(gii.sell_price_amount * gii.quantity - coalesce(gii.line_discount_amount, 0))
          ELSE
            gii.sell_price_amount * (gii.quantity - coalesce(gii.return_quantity, 0))
            - coalesce(gii.line_discount_amount, 0) * (greatest(gii.quantity - coalesce(gii.return_quantity, 0), 0) / nullif(gii.quantity, 0))
            - CASE
              WHEN si.invoice_type = 'dropship'::public.global_invoice_type THEN 0.00
              ELSE (coalesce(si.discount_amount, 0.00) + coalesce(si.written_off_amount, 0.00))
                * (gii.line_total_amount / nullif(invagg.inv_line_subtotal, 0.00))
            END
        END), 0) AS sold_revenue,
        coalesce(sum(CASE
          WHEN si.document_kind = 'credit_note'::public.bill_document_kind THEN
            -(gii.quantity * coalesce(gsi.landed_cost_bdt, 0))
          ELSE
            ((gii.quantity - coalesce(gii.return_quantity, 0)) * coalesce(gsi.landed_cost_bdt, 0))
        END), 0) AS cogs
      FROM public.global_invoice_items gii
      JOIN public.bills si ON si.id = gii.invoice_id
      LEFT JOIN LATERAL (
        SELECT coalesce(sum(x.line_total_amount), 0.00) AS inv_line_subtotal
        FROM public.global_invoice_items x
        WHERE x.invoice_id = gii.invoice_id
      ) invagg ON true
      WHERE gii.shipment_item_id = gsi.id
        AND si.invoice_status = 'issued'::public.global_invoice_status
        AND si.invoice_type <> 'ap'::public.global_invoice_type
        AND si.document_kind IN ('standard'::public.bill_document_kind, 'credit_note'::public.bill_document_kind)
    ) sales ON true

    LEFT JOIN LATERAL (
      SELECT
        coalesce(sum(CASE WHEN gs.availability = 'sellable' THEN gs.quantity ELSE 0 END), 0) AS sellable_qty,
        coalesce(sum(CASE WHEN gs.availability = 'held' THEN gs.quantity ELSE 0 END), 0) AS held_qty,
        coalesce(sum(CASE WHEN gs.availability = 'unsellable' THEN gs.quantity ELSE 0 END), 0) AS unsellable_qty
      FROM public.global_stocks gs
      WHERE gs.shipment_item_id = gsi.id
    ) inv ON true

    WHERE s.tenant_id = v_books_id
      AND (p_shipment_id IS NULL OR s.id = p_shipment_id)
      AND (p_start_date IS NULL OR s.created_at >= p_start_date)
      AND (p_end_date IS NULL OR s.created_at <= p_end_date)
      AND (
        p_search IS NULL
        OR btrim(p_search) = ''
        OR s.name ILIKE ('%' || btrim(p_search) || '%')
        OR (s.tenant_shipment_id IS NOT NULL AND s.tenant_shipment_id::text ILIKE ('%' || btrim(p_search) || '%'))
      )
    GROUP BY s.id, s.name, s.tenant_shipment_id, s.status, s.created_at, s.shipment_cost_currency_id
  ),
  counted AS (
    SELECT count(*) AS total_count FROM shipment_metrics
  ),
  summary_calc AS (
    SELECT
      coalesce(sum(inbound_quantity), 0)::int AS total_inbound_units,
      coalesce(sum(total_landed_cost), 0)::numeric(18,4) AS total_landed_cost,
      coalesce(sum(net_sold_quantity), 0)::int AS total_net_sold_units,
      coalesce(sum(gross_sold_revenue), 0)::numeric(18,4) AS total_gross_sold_revenue,
      coalesce(sum(cogs_amount), 0)::numeric(18,4) AS total_cogs,
      coalesce(sum(realized_gross_profit), 0)::numeric(18,4) AS total_realized_gross_profit,
      CASE
        WHEN coalesce(sum(gross_sold_revenue), 0) > 0
        THEN round((coalesce(sum(realized_gross_profit), 0) / sum(gross_sold_revenue) * 100)::numeric, 2)
        ELSE 0.00
      END AS overall_realized_gp_margin_pct,
      coalesce(sum(unsold_stock_value), 0)::numeric(18,4) AS total_unsold_stock_value,
      coalesce(sum(damage_loss_value), 0)::numeric(18,4) AS total_damage_loss_value,
      count(*)::int AS total_shipments_count
    FROM shipment_metrics
  ),
  paginated_rows AS (
    SELECT
      sm.*,
      CASE
        WHEN sm.gross_sold_revenue > 0
        THEN round((sm.realized_gross_profit / sm.gross_sold_revenue * 100)::numeric, 2)
        ELSE 0.00
      END AS realized_gp_margin_pct,
      CASE
        WHEN sm.inbound_quantity > 0
        THEN round((sm.net_sold_quantity::numeric / sm.inbound_quantity::numeric * 100)::numeric, 1)
        ELSE 0.0
      END AS batch_sold_pct
    FROM shipment_metrics sm
    ORDER BY sm.created_at DESC, sm.shipment_id DESC
    OFFSET (v_page - 1) * v_page_size
    LIMIT v_page_size
  )
  SELECT
    to_jsonb(s),
    coalesce((SELECT total_count FROM counted), 0),
    coalesce(jsonb_agg(to_jsonb(r)), '[]'::jsonb)
  INTO v_summary, v_total_count, v_rows
  FROM summary_calc s
  CROSS JOIN paginated_rows r
  GROUP BY to_jsonb(s);

  RETURN jsonb_build_object(
    'summary', coalesce(v_summary, jsonb_build_object(
      'total_inbound_units', 0,
      'total_landed_cost', 0,
      'total_net_sold_units', 0,
      'total_gross_sold_revenue', 0,
      'total_cogs', 0,
      'total_realized_gross_profit', 0,
      'overall_realized_gp_margin_pct', 0,
      'total_unsold_stock_value', 0,
      'total_damage_loss_value', 0,
      'total_shipments_count', 0
    )),
    'shipments', coalesce(v_rows, '[]'::jsonb),
    'meta', jsonb_build_object(
      'total', v_total_count,
      'page', v_page,
      'page_size', v_page_size,
      'total_pages', CASE WHEN v_total_count = 0 THEN 1 ELSE ceil(v_total_count::numeric / v_page_size::numeric)::int END
    )
  );
END;
$$;
