-- BP10 + BP23: kernel read projections and list RPCs (source for migrations).

-- ---------------------------------------------------------------------------
-- _kernel_bill_open_components (shared open math for view + get_bill_net_balances)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public._kernel_bill_open_components(p_root_bill_id bigint)
RETURNS TABLE (
  credits_issued numeric(12, 2),
  debits_issued numeric(12, 2),
  settled_books numeric(12, 2),
  open_books numeric(12, 2),
  open_txn numeric(12, 2),
  credit_open numeric(12, 2)
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
declare
  v_root public.bills;
  v_kernel money_kernel.bills;
  v_credits numeric(12, 2);
  v_debits numeric(12, 2);
  v_credit_due numeric(12, 2);
  v_settled numeric(12, 2);
  v_due numeric(12, 2);
  v_open_txn numeric(12, 2);
  v_doc_settled numeric(12, 2);
  v_pub_settled numeric(12, 2);
begin
  select * into v_root from public.bills where id = p_root_bill_id;
  if v_root.id is null then
    credits_issued := 0;
    debits_issued := 0;
    settled_books := 0;
    open_books := 0;
    open_txn := 0;
    credit_open := 0;
    return next;
    return;
  end if;

  select * into v_kernel from money_kernel.bills where id = p_root_bill_id;

  select coalesce(sum(total_amount), 0.00), coalesce(sum(due_amount), 0.00)
  into v_credits, v_credit_due
  from public.bills
  where parent_bill_id = v_root.id
    and document_kind = 'credit_note'::public.bill_document_kind
    and invoice_status = 'issued'::public.global_invoice_status;

  select coalesce(sum(total_amount), 0.00) into v_debits
  from public.bills
  where parent_bill_id = v_root.id
    and document_kind = 'debit_note'::public.bill_document_kind
    and invoice_status = 'issued'::public.global_invoice_status;

  if v_kernel.id is not null and v_kernel.status not in ('voided', 'draft') then
    select coalesce(sum(bs.allocated_books_amount), 0.00) into v_settled
    from money_kernel.bill_settlements bs
    where bs.bill_id = p_root_bill_id
      and bs.settlement_kind = 'pay';

    select coalesce(sum(bs.allocated_books_amount), 0.00) into v_doc_settled
    from money_kernel.bill_settlements bs
    where bs.bill_id = p_root_bill_id
      and bs.settlement_kind = 'document';

    select coalesce(sum(pbs.allocated_books_amount), 0.00) into v_pub_settled
    from public.bill_settlements pbs
    where pbs.bill_id = p_root_bill_id;

    v_settled := v_settled + v_doc_settled + v_pub_settled + coalesce(v_kernel.written_off_amount, 0);
    v_due := greatest(coalesce(v_kernel.due_amount, 0), 0);
  else
    select coalesce(sum(bs.allocated_books_amount), 0.00) into v_settled
    from public.bill_settlements bs
    where bs.bill_id = v_root.id;

    v_due := greatest(coalesce(v_root.total_amount, 0) - v_settled - v_credits + v_debits, 0);
  end if;

  v_open_txn := case
    when coalesce(v_root.txn_total_amount, v_root.total_amount) is not null
      and coalesce(v_root.books_exchange_rate, 1) > 0
    then greatest(
      coalesce(v_root.txn_total_amount, v_root.total_amount)
        - coalesce((
          select sum(bs.allocated_txn_amount)
          from public.bill_settlements bs
          where bs.bill_id = v_root.id
        ), 0),
      0
    )
    else v_due
  end;

  credits_issued := v_credits;
  debits_issued := v_debits;
  settled_books := v_settled;
  open_books := v_due;
  open_txn := v_open_txn;
  credit_open := v_credit_due;
  return next;
end;
$$;

-- ---------------------------------------------------------------------------
-- v_kernel_bill_summaries (BP23)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE VIEW public.v_kernel_bill_summaries
WITH (security_invoker = true)
AS
SELECT
  kb.id AS bill_id,
  kb.tenant_id,
  kb.tenant_id AS issued_by_tenant_id,
  kb.source_type,
  kb.source_id,
  kb.source_key,
  public._kernel_bill_document_kind_enum(kb.kind) AS document_kind,
  CASE
    WHEN kb.kind IN ('credit_note', 'debit_note') AND kb.parent_bill_id IS NOT NULL
    THEN public._kernel_bill_invoice_type_enum(
      (SELECT pk.kind FROM money_kernel.bills pk WHERE pk.id = kb.parent_bill_id)
    )
    ELSE public._kernel_bill_invoice_type_enum(kb.kind)
  END AS invoice_type,
  COALESCE(kb.invoice_no, 'DRAFT-' || kb.id::text) AS invoice_no,
  COALESCE(kb.invoice_date, CURRENT_DATE) AS invoice_date,
  CASE
    WHEN kb.status = 'voided' THEN 'voided'
    WHEN kb.status = 'draft' THEN 'draft'
    ELSE 'issued'
  END AS lifecycle_status,
  public._desk_kernel_status_payment(kb.status, kb.due_amount) AS settlement_status,
  public._desk_kernel_status_payment(kb.status, kb.due_amount) AS payment_status,
  COALESCE(NULLIF(kb.meta->>'txn_currency_code', ''), kb.currency_code, 'BDT') AS txn_currency_code,
  COALESCE((kb.meta->>'txn_total_amount')::numeric(18, 4), kb.total_amount) AS txn_total_amount,
  COALESCE(kb.currency_code, 'BDT') AS currency_code,
  kb.total_amount,
  CASE
    WHEN kb.kind NOT IN ('credit_note', 'debit_note')
      AND kb.status NOT IN ('draft', 'voided')
    THEN COALESCE(oc.open_books, kb.due_amount, 0)
    ELSE COALESCE(kb.due_amount, 0)
  END AS open_books,
  CASE
    WHEN kb.kind NOT IN ('credit_note', 'debit_note')
      AND kb.status NOT IN ('draft', 'voided')
    THEN COALESCE(oc.open_txn, oc.open_books, kb.due_amount, 0)
    ELSE COALESCE(kb.due_amount, 0)
  END AS open_txn,
  kb.due_date,
  kb.from_profile_id,
  kb.to_profile_id,
  COALESCE(kb.counterparty_profile_id, kb.to_profile_id, kb.from_profile_id) AS profile_id,
  kb.parent_bill_id
FROM money_kernel.bills kb
LEFT JOIN LATERAL public._kernel_bill_open_components(COALESCE(kb.parent_bill_id, kb.id)) oc ON true;

-- ---------------------------------------------------------------------------
-- list_bills_for_source (BP10)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.list_bills_for_source(
  p_tenant_id bigint,
  p_source_type text,
  p_source_id text,
  p_source_key text DEFAULT NULL,
  p_include_voided boolean DEFAULT false,
  p_ap_shipment_buckets_only boolean DEFAULT false
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO public
AS $$
declare
  v_parent_id bigint;
  v_sid bigint;
  v_rows jsonb;
begin
  if p_tenant_id is null then
    raise exception 'tenant_id is required';
  end if;
  if nullif(trim(coalesce(p_source_type, '')), '') is null then
    raise exception 'source_type is required';
  end if;
  if nullif(trim(coalesce(p_source_id, '')), '') is null then
    raise exception 'source_id is required';
  end if;

  v_parent_id := public.resolve_books_tenant_id(p_tenant_id);
  v_sid := nullif(trim(p_source_id), '')::bigint;

  if not (
    public.user_can_manage_books_tenant(v_parent_id)
    or public.membership_has_module_action(v_parent_id, 'global_invoice', 'view')
    or (
      p_source_type = 'shipment_cost'
      and v_sid is not null
      and exists (
        select 1
        from public.global_shipments gs
        where gs.id = v_sid
          and public.resolve_books_tenant_id(gs.tenant_id) = v_parent_id
      )
      and exists (
        select 1
        from public.memberships m
        where m.tenant_id = v_parent_id
          and lower(trim(m.email)) = public.current_user_email()
          and m.is_active = true
      )
    )
  ) then
    raise exception 'not allowed';
  end if;

  select coalesce(
    jsonb_agg(
      jsonb_build_object(
        'id', b.id,
        'invoice_no', b.invoice_no,
        'invoice_type', b.invoice_type,
        'document_kind', b.document_kind,
        'ap_kind', coalesce(
          nullif(btrim(b.ap_kind), ''),
          nullif(btrim(b.channel_meta->>'ap_kind'), ''),
          nullif(split_part(coalesce(b.source_key, ''), ':', 1), '')
        ),
        'ap_shipment_id', b.ap_shipment_id,
        'source_type', b.source_type,
        'source_id', b.source_id,
        'source_key', b.source_key,
        'invoice_status', b.invoice_status,
        'payment_status', b.payment_status,
        'total_amount', b.total_amount,
        'due_amount', b.due_amount,
        'parent_bill_id', b.parent_bill_id,
        'net_balances', public.get_bill_net_balances(b.id)
      )
      ORDER BY b.id
    ),
    '[]'::jsonb
  )
  into v_rows
  from public.bills b
  where b.tenant_id = v_parent_id
    and (p_include_voided or b.invoice_status <> 'voided'::public.global_invoice_status)
    and (
      (b.source_type = p_source_type and b.source_id = p_source_id)
      or (
        p_source_type = 'shipment_cost'
        and b.invoice_type = 'ap'::public.global_invoice_type
        and b.document_kind = 'standard'::public.bill_document_kind
        and (
          (b.source_type = 'shipment_cost' and b.source_id = p_source_id)
          or (v_sid is not null and b.ap_shipment_id = v_sid)
        )
      )
      or (
        p_source_type = 'shop_order'
        and v_sid is not null
        and b.shop_order_id = v_sid
      )
      or (
        p_source_type = 'shop_order'
        and b.source_type = 'shop_order'
        and b.source_id = p_source_id
      )
      or (
        p_source_type = 'shop_order'
        and b.source_type = 'delivery_close'
        and coalesce(b.channel_meta->>'document_type', '') = 'shop_order'
        and coalesce(b.channel_meta->>'document_id', '') = p_source_id
      )
    )
    and (p_source_key is null or b.source_key = p_source_key)
    and (
      not p_ap_shipment_buckets_only
      or (
        p_source_type = 'shipment_cost'
        and v_sid is not null
        and b.invoice_type = 'ap'::public.global_invoice_type
        and b.document_kind = 'standard'::public.bill_document_kind
        and b.ap_shipment_id = v_sid
      )
      or coalesce(
        nullif(btrim(b.ap_kind), ''),
        nullif(btrim(b.channel_meta->>'ap_kind'), ''),
        nullif(btrim(b.source_key), ''),
        split_part(coalesce(b.source_key, ''), ':', 1)
      ) in (
        'material', 'freight', 'customs', 'handling', 'finance', 'other',
        'vendor', 'cargo', 'local'
      )
      or coalesce(b.source_key, '') ~ '^(material|freight|customs|handling|finance|other|vendor|cargo|local):'
    );

  return v_rows;
end;
$$;

-- ---------------------------------------------------------------------------
-- list_pays_for_source (BP10)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.list_pays_for_source(
  p_tenant_id bigint,
  p_source_type text,
  p_source_id text
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO public
AS $$
declare
  v_parent_id bigint;
  v_order_id bigint;
  v_rows jsonb;
begin
  if p_tenant_id is null then
    raise exception 'tenant_id is required';
  end if;

  v_parent_id := public.resolve_books_tenant_id(p_tenant_id);
  v_order_id := nullif(trim(p_source_id), '')::bigint;

  if not (
    public.user_can_manage_books_tenant(v_parent_id)
    or public.membership_has_module_action(v_parent_id, 'global_invoice', 'view')
  ) then
    raise exception 'not allowed';
  end if;

  select coalesce(
    jsonb_agg(
      jsonb_build_object(
        'id', p.id,
        'amount', p.amount,
        'unallocated_amount', p.unallocated_amount,
        'payment_date', p.payment_date,
        'method', p.method,
        'source', p.source,
        'profile_id', p.profile_id,
        'shop_order_id', p.shop_order_id,
        'voided_at', p.voided_at,
        'settlement_currency_code', p.settlement_currency_code,
        'foreign_amount', p.foreign_amount,
        'exchange_rate', p.exchange_rate,
        'quote_currency_code', p.quote_currency_code,
        'source_currency_code', p.source_currency_code,
        'transaction_rate', p.transaction_rate,
        'source_amount', p.source_amount
      )
      ORDER BY p.id DESC
    ),
    '[]'::jsonb
  )
  into v_rows
  from public.pays p
  where p.tenant_id = v_parent_id
    and p.voided_at is null
    and (
      (
        p_source_type = 'shop_order'
        and v_order_id is not null
        and p.shop_order_id = v_order_id
      )
      or exists (
        select 1
        from public.bill_settlements bs
        join public.bills b on b.id = bs.bill_id
        where bs.allocator_kind = 'pay'
          and bs.allocator_id = p.id
          and b.tenant_id = v_parent_id
          and (
            (b.source_type = p_source_type and b.source_id = p_source_id)
            or (
              p_source_type = 'shipment_cost'
              and b.invoice_type = 'ap'::public.global_invoice_type
              and (
                (b.source_type = 'shipment_cost' and b.source_id = p_source_id)
                or (v_order_id is not null and b.ap_shipment_id = v_order_id)
              )
            )
          )
      )
    );

  return v_rows;
end;
$$;

-- ---------------------------------------------------------------------------
-- list_open_on_profile (BP10)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.list_open_on_profile(
  p_tenant_id bigint,
  p_profile_id bigint
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO public
AS $$
declare
  v_parent_id bigint;
  v_due_bills jsonb;
  v_open_credits jsonb;
  v_leftover jsonb;
begin
  if p_tenant_id is null or p_profile_id is null then
    raise exception 'tenant_id and profile_id are required';
  end if;

  v_parent_id := public.resolve_books_tenant_id(p_tenant_id);

  if not (
    public.user_can_manage_books_tenant(v_parent_id)
    or public.membership_has_module_action(v_parent_id, 'global_invoice', 'view')
  ) then
    raise exception 'not allowed';
  end if;

  select coalesce(
    jsonb_agg(
      jsonb_build_object(
        'bill_id', s.bill_id,
        'invoice_no', s.invoice_no,
        'total_amount', s.total_amount,
        'open_books', s.open_books,
        'due_date', s.due_date,
        'invoice_type', s.invoice_type
      )
      ORDER BY s.bill_id DESC
    ),
    '[]'::jsonb
  )
  into v_due_bills
  from public.v_kernel_bill_summaries s
  where s.tenant_id = v_parent_id
    and s.document_kind = 'standard'::public.bill_document_kind
    and s.lifecycle_status = 'issued'
    and s.open_books > 0
    and (
      s.profile_id = p_profile_id
      or s.from_profile_id = p_profile_id
      or s.to_profile_id = p_profile_id
    );

  select coalesce(
    jsonb_agg(
      jsonb_build_object(
        'bill_id', s.bill_id,
        'invoice_no', s.invoice_no,
        'due_amount', s.open_books,
        'parent_bill_id', s.parent_bill_id
      )
      ORDER BY s.bill_id DESC
    ),
    '[]'::jsonb
  )
  into v_open_credits
  from public.v_kernel_bill_summaries s
  where s.tenant_id = v_parent_id
    and s.document_kind = 'credit_note'::public.bill_document_kind
    and s.lifecycle_status = 'issued'
    and s.open_books > 0
    and (
      s.profile_id = p_profile_id
      or s.from_profile_id = p_profile_id
      or s.to_profile_id = p_profile_id
    );

  select coalesce(
    jsonb_agg(
      jsonb_build_object(
        'pay_id', p.id,
        'amount', p.amount,
        'unallocated_amount', p.unallocated_amount,
        'payment_date', p.payment_date,
        'source', p.source
      )
      ORDER BY p.id DESC
    ),
    '[]'::jsonb
  )
  into v_leftover
  from public.pays p
  where p.tenant_id = v_parent_id
    and p.profile_id = p_profile_id
    and p.voided_at is null
    and p.unallocated_amount > 0;

  return jsonb_build_object(
    'due_bills', v_due_bills,
    'open_credit_notes', v_open_credits,
    'pay_leftover', v_leftover
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- list_invoice_payment_history (settlements-first reads)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.list_invoice_payment_history(
  p_tenant_id bigint,
  p_invoice_id bigint
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $$
DECLARE
  v_parent_id bigint;
  v_result jsonb;
BEGIN
  IF p_tenant_id IS NULL OR p_invoice_id IS NULL THEN
    RAISE EXCEPTION 'Tenant and invoice are required.';
  END IF;

  v_parent_id := public.resolve_books_tenant_id(p_tenant_id);

  IF NOT EXISTS (
    SELECT 1
    FROM public.bills si
    WHERE si.id = p_invoice_id
      AND (si.tenant_id = v_parent_id OR si.issued_by_tenant_id = p_tenant_id)
  ) THEN
    RAISE EXCEPTION 'Invoice not found for this tenant.';
  END IF;

  SELECT coalesce(jsonb_agg(row_to_json(r) ORDER BY r.sort_at DESC, r.entry_id DESC), '[]'::jsonb)
  INTO v_result
  FROM (
    SELECT
      'allocation'::text AS entry_type,
      coalesce(bs.pay_allocation_id, bs.id) AS entry_id,
      gp.id AS payment_id,
      gp.payment_date,
      gp.payment_date::timestamptz AS sort_at,
      bs.allocated_books_amount AS amount,
      gp.amount AS receipt_amount,
      gp.voided_at,
      gp.method,
      gp.note,
      gp.reference AS payment_reference,
      gp.source AS payment_source,
      gp.cashbook_point_pot_id,
      gp.transaction_rate,
      gp.source_currency_code,
      NULL::text AS write_off_reason,
      coalesce(gp.settlement_currency_code, 'BDT') AS settlement_currency_code,
      gp.foreign_amount,
      coalesce(gp.exchange_rate, 1.000000) AS exchange_rate,
      coalesce(
        (
          SELECT jsonb_agg(
            jsonb_build_object(
              'id', gpi.id,
              'payment_method_code', gpi.payment_method_code,
              'amount', gpi.amount,
              'reference', gpi.reference,
              'bd_bank_id', gpi.bd_bank_id,
              'bank_name', b.name,
              'cheque_number', gpi.cheque_number,
              'cheque_date', gpi.cheque_date,
              'sort_order', gpi.sort_order
            )
            ORDER BY gpi.sort_order, gpi.id
          )
          FROM public.pay_instruments gpi
          LEFT JOIN public.bd_banks b ON b.id = gpi.bd_bank_id
          WHERE gpi.payment_id = gp.id
        ),
        '[]'::jsonb
      ) AS instruments
    FROM public.bill_settlements bs
    JOIN public.pays gp ON gp.id = bs.allocator_id AND bs.allocator_kind = 'pay'
    WHERE bs.bill_id = p_invoice_id

    UNION ALL

    SELECT
      'write_off'::text AS entry_type,
      iwo.id AS entry_id,
      iwo.payment_id,
      coalesce(gp.payment_date, iwo.created_at::date) AS payment_date,
      coalesce(gp.payment_date::timestamptz, iwo.created_at) AS sort_at,
      iwo.amount AS amount,
      coalesce(gp.amount, 0.00) AS receipt_amount,
      gp.voided_at,
      coalesce(gp.method, 'write_off') AS method,
      iwo.note,
      gp.reference AS payment_reference,
      gp.source AS payment_source,
      gp.cashbook_point_pot_id,
      gp.transaction_rate,
      gp.source_currency_code,
      iwo.reason AS write_off_reason,
      coalesce(gp.settlement_currency_code, 'BDT') AS settlement_currency_code,
      gp.foreign_amount,
      coalesce(gp.exchange_rate, 1.000000) AS exchange_rate,
      CASE
        WHEN gp.id IS NULL THEN '[]'::jsonb
        ELSE coalesce(
          (
            SELECT jsonb_agg(
              jsonb_build_object(
                'id', gpi.id,
                'payment_method_code', gpi.payment_method_code,
                'amount', gpi.amount,
                'reference', gpi.reference,
                'bd_bank_id', gpi.bd_bank_id,
                'bank_name', b.name,
                'cheque_number', gpi.cheque_number,
                'cheque_date', gpi.cheque_date,
                'sort_order', gpi.sort_order
              )
              ORDER BY gpi.sort_order, gpi.id
            )
            FROM public.pay_instruments gpi
            LEFT JOIN public.bd_banks b ON b.id = gpi.bd_bank_id
            WHERE gpi.payment_id = gp.id
          ),
          '[]'::jsonb
        )
      END AS instruments
    FROM public.invoice_write_offs iwo
    LEFT JOIN public.pays gp ON gp.id = iwo.payment_id
    WHERE iwo.invoice_id = p_invoice_id
  ) r;

  RETURN v_result;
END;
$$;

GRANT SELECT ON public.v_kernel_bill_summaries TO authenticated;
GRANT SELECT ON public.v_kernel_bill_summaries TO service_role;

GRANT EXECUTE ON FUNCTION public._kernel_bill_open_components(bigint) TO authenticated;
GRANT EXECUTE ON FUNCTION public._kernel_bill_open_components(bigint) TO service_role;

GRANT EXECUTE ON FUNCTION public.list_bills_for_source(
  bigint, text, text, text, boolean, boolean
) TO authenticated;
GRANT EXECUTE ON FUNCTION public.list_bills_for_source(
  bigint, text, text, text, boolean, boolean
) TO service_role;

GRANT EXECUTE ON FUNCTION public.list_pays_for_source(bigint, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.list_pays_for_source(bigint, text, text) TO service_role;

GRANT EXECUTE ON FUNCTION public.list_open_on_profile(bigint, bigint) TO authenticated;
GRANT EXECUTE ON FUNCTION public.list_open_on_profile(bigint, bigint) TO service_role;

GRANT EXECUTE ON FUNCTION public.list_invoice_payment_history(bigint, bigint) TO authenticated;
GRANT EXECUTE ON FUNCTION public.list_invoice_payment_history(bigint, bigint) TO service_role;

-- ---------------------------------------------------------------------------
-- list_global_invoice_items (desk / bundle stock lines; use view for global_stock_id)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.list_global_invoice_items(p_invoice_id bigint)
RETURNS TABLE(
  id bigint,
  invoice_id bigint,
  global_stock_id bigint,
  name_snapshot text,
  quantity numeric,
  sell_price_amount numeric,
  recipient_price_amount numeric,
  line_face_total_amount numeric,
  line_discount_amount numeric,
  line_total_amount numeric,
  return_quantity numeric,
  image_url text,
  shipment_id bigint,
  shipment_item_id bigint,
  purchase_price numeric,
  product_weight numeric,
  package_weight numeric,
  ordered_quantity integer,
  shipment_type text,
  product_conversion_rate numeric,
  cargo_conversion_rate numeric,
  cargo_rate numeric,
  received_weight numeric,
  transaction_rate numeric,
  available_atp numeric,
  unit_cost_price numeric
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO public, money_kernel
AS $$
DECLARE
  v_books_tenant_id bigint;
  v_status text;
BEGIN
  SELECT kb.tenant_id, kb.status
  INTO v_books_tenant_id, v_status
  FROM money_kernel.bills kb
  WHERE kb.id = p_invoice_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Invoice with ID % not found', p_invoice_id;
  END IF;

  IF NOT (
    public.user_can_manage_books_tenant(v_books_tenant_id)
    OR public.membership_has_module_action(v_books_tenant_id, 'global_invoice', 'view')
  ) THEN
    RAISE EXCEPTION 'Access denied for invoice with ID %', p_invoice_id;
  END IF;

  RETURN QUERY
  SELECT
    bl.id,
    bl.bill_id AS invoice_id,
    bl.global_stock_id,
    bl.description AS name_snapshot,
    bl.quantity,
    bl.unit_price AS sell_price_amount,
    nullif(bl.meta->>'resell_price_amount', '')::numeric AS recipient_price_amount,
    (bl.quantity * nullif(bl.meta->>'resell_price_amount', '')::numeric) AS line_face_total_amount,
    COALESCE((bl.meta->>'line_discount_amount')::numeric, 0) AS line_discount_amount,
    bl.line_total AS line_total_amount,
    0::numeric AS return_quantity,
    CASE
      WHEN bl.item_kind = 'stock' THEN coalesce(gsi.image_url, p.image_url)
      ELSE NULL::text
    END AS image_url,
    coalesce(bl.shipment_id, gsi.shipment_id) AS shipment_id,
    coalesce(bl.shipment_item_id, gsi.id) AS shipment_item_id,
    gsi.purchase_price,
    gsi.product_weight,
    gsi.package_weight,
    gsi.ordered_quantity,
    gship.type::text AS shipment_type,
    NULL::numeric AS product_conversion_rate,
    NULL::numeric AS cargo_conversion_rate,
    NULL::numeric AS cargo_rate,
    gship.received_weight,
    NULL::numeric AS transaction_rate,
    CASE
      WHEN bl.global_stock_id IS NULL THEN 0::numeric
      WHEN v_status = 'draft'
        THEN (
          coalesce(public.global_stock_atp_qty(bl.global_stock_id), gs.quantity, 0) + bl.quantity
        )::numeric
      ELSE (coalesce(public.global_stock_atp_qty(bl.global_stock_id), gs.quantity, 0))::numeric
    END AS available_atp,
    coalesce(gsi.landed_cost_bdt, gsi.purchase_price, 0)::numeric AS unit_cost_price
  FROM money_kernel.bill_lines bl
  LEFT JOIN public.global_stocks gs ON gs.id = bl.global_stock_id
  LEFT JOIN public.global_shipment_items gsi
    ON gsi.id = coalesce(
      bl.shipment_item_id,
      nullif(bl.meta->'shipment_ref'->>'shipment_item_id', '')::bigint,
      gs.shipment_item_id
    )
  LEFT JOIN public.global_shipments gship ON gship.id = coalesce(bl.shipment_id, gsi.shipment_id)
  LEFT JOIN public.products p ON p.id = bl.product_id
  WHERE bl.bill_id = p_invoice_id
    AND bl.item_kind IN ('stock', 'charge')
  ORDER BY bl.line_no, bl.id;
END;
$$;

-- Catalog create-bill page: definer read of status + settlement (desk JWT vs books tenant).
CREATE OR REPLACE FUNCTION public.get_catalog_shop_order_bill_summary(
  p_tenant_id bigint,
  p_bill_id bigint
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_books bigint;
  v_bill money_kernel.bills;
  v_kind text;
  v_invoice_status text;
BEGIN
  IF p_tenant_id IS NULL OR p_bill_id IS NULL OR p_bill_id <= 0 THEN
    RETURN jsonb_build_object('success', false, 'error', 'tenant_id and bill_id required');
  END IF;

  IF NOT public.is_tenant_staff(p_tenant_id) THEN
    RETURN jsonb_build_object('success', false, 'error', 'access denied');
  END IF;

  v_books := public.resolve_books_tenant_id(p_tenant_id);
  PERFORM public.assert_kernel_money_access(v_books, 'bills');

  SELECT * INTO v_bill
  FROM money_kernel.bills
  WHERE id = p_bill_id AND tenant_id = v_books;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'error', 'bill not found');
  END IF;

  v_kind := lower(trim(coalesce(nullif(v_bill.meta->>'delivery_kind', ''), 'take')));
  IF v_kind NOT IN ('take', 'condition') THEN
    v_kind := 'take';
  END IF;

  v_invoice_status := public._kernel_bill_invoice_status_enum(v_bill.status::text)::text;

  RETURN jsonb_build_object(
    'success', true,
    'bill_id', p_bill_id,
    'invoice_status', v_invoice_status,
    'settlement_kind', v_kind
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public.get_catalog_shop_order_bill_summary(bigint, bigint) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_catalog_shop_order_bill_summary(bigint, bigint) TO service_role;

-- Catalog shop-order draft bill: all kernel lines for merge before rpc_update_draft_bill_v2.
CREATE OR REPLACE FUNCTION public.list_catalog_draft_bill_lines(p_bill_id bigint)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_books_tenant_id bigint;
  v_lines jsonb;
BEGIN
  IF p_bill_id IS NULL OR p_bill_id <= 0 THEN
    RETURN jsonb_build_object('success', false, 'error', 'bill_id required');
  END IF;

  SELECT kb.tenant_id
  INTO v_books_tenant_id
  FROM money_kernel.bills kb
  WHERE kb.id = p_bill_id;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'error', 'bill not found');
  END IF;

  IF NOT (
    public.user_can_manage_books_tenant(v_books_tenant_id)
    OR public.membership_has_module_action(v_books_tenant_id, 'global_invoice', 'view')
  ) THEN
    RETURN jsonb_build_object('success', false, 'error', 'access denied');
  END IF;

  SELECT coalesce(
    jsonb_agg(
      jsonb_build_object(
        'id', bl.id,
        'item_kind', bl.item_kind::text,
        'global_stock_id', bl.global_stock_id,
        'name_snapshot', bl.description,
        'quantity', bl.quantity,
        'sell_price_amount', bl.unit_price,
        'line_total_amount', bl.line_total,
        'shipment_item_id', bl.shipment_item_id,
        'shipment_id', coalesce(bl.shipment_id, gsi.shipment_id),
        'shipment_name', gship.name,
        'product_id', bl.product_id,
        'source_entity', bl.source_entity,
        'source_id', bl.source_id,
        'line_meta', coalesce(bl.meta, '{}'::jsonb)
      )
      ORDER BY bl.line_no, bl.id
    ),
    '[]'::jsonb
  )
  INTO v_lines
  FROM money_kernel.bill_lines bl
  LEFT JOIN public.global_stocks gs ON gs.id = bl.global_stock_id
  LEFT JOIN public.global_shipment_items gsi
    ON gsi.id = coalesce(bl.shipment_item_id, gs.shipment_item_id)
  LEFT JOIN public.global_shipments gship
    ON gship.id = coalesce(bl.shipment_id, gsi.shipment_id)
  WHERE bl.bill_id = p_bill_id
    AND bl.tenant_id = v_books_tenant_id
    AND bl.item_kind IN ('stock', 'charge');

  RETURN jsonb_build_object(
    'success', true,
    'bill_id', p_bill_id,
    'lines', v_lines
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public.list_catalog_draft_bill_lines(bigint) TO authenticated;
GRANT EXECUTE ON FUNCTION public.list_catalog_draft_bill_lines(bigint) TO service_role;

-- Shop-order bills: lines matching product + sellable stock lot (all non-voided order bills).
CREATE OR REPLACE FUNCTION public.list_shop_order_bill_lines_for_product_stock(
  p_tenant_id bigint,
  p_order_id bigint,
  p_product_id bigint,
  p_global_stock_id bigint
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_order public.shop_orders%rowtype;
  v_parent_id bigint;
  v_lines jsonb;
  v_total numeric := 0;
  v_stock_id bigint;
BEGIN
  IF p_tenant_id IS NULL OR p_order_id IS NULL OR p_product_id IS NULL OR p_global_stock_id IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'tenant_id, order_id, product_id, and global_stock_id required');
  END IF;

  v_stock_id := p_global_stock_id;
  IF v_stock_id <= 0 OR p_product_id <= 0 OR p_order_id <= 0 THEN
    RETURN jsonb_build_object('success', false, 'error', 'invalid ids');
  END IF;

  IF NOT public.is_tenant_staff(p_tenant_id) THEN
    RETURN jsonb_build_object('success', false, 'error', 'access denied');
  END IF;

  SELECT * INTO v_order FROM public.shop_orders o WHERE o.id = p_order_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'error', 'order not found');
  END IF;

  IF v_order.tenant_id IS DISTINCT FROM p_tenant_id THEN
    RETURN jsonb_build_object('success', false, 'error', 'tenant mismatch');
  END IF;

  v_parent_id := public.resolve_books_tenant_id(p_tenant_id);

  SELECT coalesce(
    jsonb_agg(
      jsonb_build_object(
        'bill_id', b.id,
        'line_id', bl.id,
        'product_id', bl.product_id,
        'global_stock_id', bl.global_stock_id,
        'quantity', bl.quantity,
        'invoice_status', CASE b.status
          WHEN 'draft' THEN 'draft'
          WHEN 'voided' THEN 'voided'
          WHEN 'proforma_generated' THEN 'draft'
          ELSE 'issued'
        END,
        'line_meta', coalesce(bl.meta, '{}'::jsonb)
      )
      ORDER BY b.id, bl.line_no, bl.id
    ),
    '[]'::jsonb
  ),
  coalesce(sum(bl.quantity), 0)
  INTO v_lines, v_total
  FROM money_kernel.bills b
  JOIN money_kernel.bill_lines bl ON bl.bill_id = b.id AND bl.tenant_id = b.tenant_id
  WHERE b.tenant_id = v_parent_id
    AND b.status IS DISTINCT FROM 'voided'
    AND (
      nullif(b.meta->>'shop_order_id', '')::bigint = p_order_id
      OR (b.source_type = 'shop_order' AND b.source_id = p_order_id::text)
    )
    AND bl.product_id = p_product_id
    AND (
      bl.global_stock_id = v_stock_id
      OR nullif(bl.meta->>'source_global_stock_id', '')::bigint = v_stock_id
    );

  RETURN jsonb_build_object(
    'success', true,
    'order_id', p_order_id,
    'product_id', p_product_id,
    'global_stock_id', v_stock_id,
    'lines', v_lines,
    'total_quantity', coalesce(v_total, 0)
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public.list_shop_order_bill_lines_for_product_stock(
  bigint, bigint, bigint, bigint
) TO authenticated;
GRANT EXECUTE ON FUNCTION public.list_shop_order_bill_lines_for_product_stock(
  bigint, bigint, bigint, bigint
) TO service_role;
