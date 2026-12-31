-- Follow-up forward migration for Phase 5 fixes:
-- 1. return_shipment_to_vendor: pass p_allow_overdraft => true on cash_refund vendor debit
--    (vendor AP bills live in money_kernel.bills, so legacy vendor cashbook_account may be at 0).
-- 2. record_vendor_payment_outflow: standardize auth error message to 'Unauthorized'.

CREATE OR REPLACE FUNCTION public.return_shipment_to_vendor(
  p_shipment_id bigint,
  p_items_qty jsonb,
  p_outcome text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
declare
  v_ship public.global_shipments%rowtype;
  v_item jsonb;
  v_stock_id bigint;
  v_shipment_item_id bigint;
  v_qty numeric;
  v_mov_id bigint;
  v_amount numeric := 0;
  v_ledger jsonb;
  v_vendor_id bigint;
begin
  select * into v_ship
  from public.global_shipments
  where id = p_shipment_id
  for update;

  if not found then
    raise exception 'shipment not found';
  end if;

  if v_ship.status is distinct from 'received' then
    raise exception 'shipment must be received before return';
  end if;

  if p_outcome not in ('cash_refund', 'store_credit') then
    raise exception 'outcome must be cash_refund or store_credit';
  end if;

  if not public.has_active_tenant_membership(v_ship.tenant_id)
     and not public.is_superadmin() then
    raise exception 'not authorized';
  end if;

  v_vendor_id := v_ship.vendor_id;

  insert into public.stock_movements (
    tenant_id, movement_no, movement_type, reference_type, reference_id, notes, created_by_email
  ) values (
    v_ship.tenant_id,
    'VR-' || to_char(now(), 'YYYYMMDD') || '-' || lpad(nextval('stock_movements_id_seq')::text, 6, '0'),
    'vendor_return'::public.stock_movement_type,
    'shipment_return',
    p_shipment_id::text,
    'Vendor return outcome: ' || p_outcome,
    public.current_user_email()
  )
  returning id into v_mov_id;

  for v_item in select value from jsonb_array_elements(coalesce(p_items_qty, '[]'::jsonb))
  loop
    v_stock_id := (v_item->>'global_stock_id')::bigint;
    v_shipment_item_id := (v_item->>'shipment_item_id')::bigint;
    v_qty := coalesce((v_item->>'quantity')::numeric, 0);

    if v_stock_id is null and v_shipment_item_id is not null then
      select gs.id into v_stock_id
      from public.global_stocks gs
      join public.global_stock_types gst on gst.id = gs.stock_type_id
      join public.global_shipment_items gsi on gsi.id = gs.shipment_item_id
      where gs.shipment_item_id = v_shipment_item_id
        and gsi.shipment_id = p_shipment_id
        and gs.tenant_id = v_ship.tenant_id
        and gst.is_sellable = true
        and gs.availability = 'sellable'::public.stock_availability
      order by gs.quantity desc, gs.id
      limit 1;
    end if;

    if v_stock_id is null or v_qty <= 0 then
      continue;
    end if;

    if not exists (
      select 1
      from public.global_stocks gs
      join public.global_shipment_items gsi on gsi.id = gs.shipment_item_id
      where gs.id = v_stock_id
        and gs.tenant_id = v_ship.tenant_id
        and gsi.shipment_id = p_shipment_id
    ) then
      raise exception 'stock % does not belong to shipment %', v_stock_id, p_shipment_id;
    end if;

    insert into public.stock_movement_lines (
      movement_id, stock_id, quantity, from_availability, to_availability
    ) values (
      v_mov_id, v_stock_id, v_qty, 'sellable'::public.stock_availability, 'held'::public.stock_availability
    );

    v_amount := v_amount + (v_qty * coalesce(
      (select gsi.landed_cost_bdt from public.global_stocks gs
       join public.global_shipment_items gsi on gsi.id = gs.shipment_item_id
       where gs.id = v_stock_id),
      0
    ));
  end loop;

  perform public.post_stock_movement(v_mov_id);

  if v_amount <= 0 then
    v_amount := coalesce((
      select sum(coalesce(e.amount, 0))
      from public.global_shipment_cost_entries e
      where e.shipment_id = p_shipment_id and e.cost_bucket = 'material'::public.global_shipment_cost_bucket
    ), 0);
  end if;

  if p_outcome = 'cash_refund' then
    v_ledger := public.record_ledger_transaction(
      p_tenant_id => v_ship.tenant_id,
      p_operating_tenant_id => coalesce(v_ship.assigned_child_tenant_id, v_ship.tenant_id),
      p_entity_type => 'tenant',
      p_entity_id => v_ship.tenant_id,
      p_type => 'credit',
      p_amount => v_amount,
      p_currency_code => 'BDT',
      p_source_type => 'shipment_return',
      p_source_id => p_shipment_id::text,
      p_metadata => jsonb_build_object('outcome', 'cash_refund', 'movement_id', v_mov_id)
    );
    if v_vendor_id is not null then
      perform public.record_ledger_transaction(
        p_tenant_id => v_ship.tenant_id,
        p_operating_tenant_id => coalesce(v_ship.assigned_child_tenant_id, v_ship.tenant_id),
        p_entity_type => 'vendor',
        p_entity_id => v_vendor_id,
        p_type => 'debit',
        p_amount => v_amount,
        p_currency_code => 'BDT',
        p_source_type => 'shipment_return',
        p_source_id => p_shipment_id::text,
        p_metadata => jsonb_build_object('outcome', 'cash_refund', 'movement_id', v_mov_id),
        p_allow_overdraft => true
      );
    end if;
  else
    v_ledger := public.record_ledger_transaction(
      p_tenant_id => v_ship.tenant_id,
      p_operating_tenant_id => coalesce(v_ship.assigned_child_tenant_id, v_ship.tenant_id),
      p_entity_type => 'vendor',
      p_entity_id => v_vendor_id,
      p_type => 'credit',
      p_amount => v_amount,
      p_currency_code => 'BDT',
      p_source_type => 'shipment_return',
      p_source_id => p_shipment_id::text,
      p_metadata => jsonb_build_object('outcome', 'store_credit', 'movement_id', v_mov_id)
    );
  end if;

  return jsonb_build_object(
    'shipment_id', p_shipment_id,
    'outcome', p_outcome,
    'movement_id', v_mov_id,
    'return_processed', true,
    'wallet_posted', true,
    'amount_bdt', v_amount
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.record_vendor_payment_outflow(
  p_tenant_id bigint,
  p_vendor_id bigint,
  p_amount numeric,
  p_payment_method text DEFAULT 'bank_transfer'::text,
  p_reference text DEFAULT NULL::text,
  p_note text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
declare
  v_payment_id text;
  v_vendor_res jsonb;
  v_tenant_res jsonb;
begin
  if p_tenant_id is null or p_vendor_id is null then
    raise exception 'Tenant ID and Vendor ID are required.';
  end if;
  if coalesce(p_amount, 0) <= 0 then
    raise exception 'Vendor payment amount must be positive.';
  end if;

  if auth.uid() is null and not public.is_superadmin() then
    raise exception 'Unauthorized';
  end if;

  if not public.user_is_tenant_admin(p_tenant_id)
     and not public.user_can_manage_books_tenant(p_tenant_id)
     and not public.is_superadmin() then
    raise exception 'Unauthorized';
  end if;

  if not exists (
    select 1
    from public.vendors v
    where v.id = p_vendor_id
      and v.tenant_id = p_tenant_id
  ) then
    raise exception 'Vendor not found for this tenant.';
  end if;

  v_payment_id := 'VP-' || gen_random_uuid()::text;

  -- Leg 1: Debit Vendor AP (reduces vendor payable balance)
  v_vendor_res := public.record_ledger_transaction(
    p_tenant_id => p_tenant_id,
    p_operating_tenant_id => p_tenant_id,
    p_entity_type => 'vendor',
    p_entity_id => p_vendor_id,
    p_type => 'debit',
    p_amount => p_amount,
    p_currency_code => 'BDT',
    p_exchange_rate => 1.000000,
    p_source_type => 'vendor_purchase',
    p_source_id => v_payment_id,
    p_metadata => jsonb_build_object(
      'section', 'vendor_payments',
      'purpose', 'vendor_ap_settlement',
      'transaction_type', 'vendor_payment_paid',
      'label', 'Vendor Payment Settled',
      'payment_method', p_payment_method,
      'reference', p_reference,
      'notes', p_note
    )
  );

  -- Leg 2: Debit Tenant Cash (cash outflow from bank/cash account)
  v_tenant_res := public.record_ledger_transaction(
    p_tenant_id => p_tenant_id,
    p_operating_tenant_id => p_tenant_id,
    p_entity_type => 'tenant',
    p_entity_id => p_tenant_id,
    p_type => 'debit',
    p_amount => p_amount,
    p_currency_code => 'BDT',
    p_exchange_rate => 1.000000,
    p_source_type => 'vendor_purchase',
    p_source_id => v_payment_id,
    p_metadata => jsonb_build_object(
      'section', 'vendor_payments',
      'purpose', 'tenant_vendor_cash_outflow',
      'transaction_type', 'vendor_payment_paid',
      'label', 'Cash Outflow (Vendor Payment)',
      'vendor_id', p_vendor_id,
      'payment_method', p_payment_method,
      'reference', p_reference,
      'notes', p_note
    )
  );

  return jsonb_build_object(
    'success', true,
    'payment_id', v_payment_id,
    'vendor_entry', v_vendor_res,
    'tenant_entry', v_tenant_res
  );
end;
$function$;
