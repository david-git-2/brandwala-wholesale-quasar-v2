-- Fix dropship lifecycle bugs uncovered by dropship_lifecycle_bug_hunt.sql:
-- 1. post_sales_invoice: update money_kernel.bills instead of public.bills view.
-- 2. _kernel_post_commission_payout: allow owner/manager/staff/admin roles and books-tenant managers.
-- 3. apply_dropship_payout_settlement_fifo: track cumulative profit_paid_out across all partial payouts.
-- 4. advance_dropship_order_status: enforce is_tenant_staff and block cancelling/rolling back delivered/payment_received/returned orders.
-- 5. preview_dropship_courier_payin_settlement: enforce is_tenant_staff.
-- 6. update_dropship_consignment: reject negative amounts.
-- 7. finalize_dropship_return: fix duplicate tenant_id on global_return_items, reject negative return charge, allow owner/manager, support partial returns.

-- 1. Fix post_sales_invoice
CREATE OR REPLACE FUNCTION public.post_sales_invoice(p_invoice_id bigint) RETURNS void
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
  v_invoice public.bills;
  v_item public.global_invoice_items%rowtype;
  v_unit_cost numeric;
  v_mov_id bigint;
  v_mov_no text;
  v_parent_id bigint;
  v_eff_tenant_id bigint;
  v_stock record;
  v_qty integer;
  v_delivery_kind text;
  v_held_stock_id bigint;
begin
  select * into v_invoice from public.bills where id = p_invoice_id for update;
  if v_invoice.id is null then raise exception 'invoice not found'; end if;
  if v_invoice.invoice_status not in ('draft'::public.global_invoice_status, 'proforma_generated'::public.global_invoice_status) then
    raise exception 'only draft or proforma invoices can be posted/issued';
  end if;

  if not exists (select 1 from public.global_invoice_items where invoice_id = p_invoice_id) then
    raise exception 'cannot post an empty invoice';
  end if;

  v_eff_tenant_id := coalesce(v_invoice.issued_by_tenant_id, v_invoice.tenant_id);
  v_parent_id := coalesce(v_invoice.tenant_id, v_invoice.issued_by_tenant_id);

  if v_invoice.invoice_type = 'wholesale'::public.global_invoice_type then
    if v_invoice.profile_id is null then
      raise exception 'billing profile is required for wholesale invoices';
    end if;
  elsif v_invoice.invoice_type = 'retail'::public.global_invoice_type then
    if v_invoice.retail_billing_mode = 'account'::public.retail_billing_mode then
      if v_invoice.profile_id is null then
        raise exception 'billing profile is required for retail account invoices';
      end if;
    elsif v_invoice.retail_billing_mode = 'direct'::public.retail_billing_mode then
      if v_invoice.profile_id is not null then
        raise exception 'billing profile must be null for retail direct invoices';
      end if;
    end if;
    if nullif(trim(v_invoice.recipient_name), '') is null or
       nullif(trim(v_invoice.recipient_phone), '') is null or
       nullif(trim(v_invoice.recipient_address), '') is null then
      raise exception 'recipient name, phone, and address are required for retail invoices';
    end if;
  elsif v_invoice.invoice_type = 'dropship'::public.global_invoice_type then
    if v_invoice.profile_id is null then
      raise exception 'billing profile is required for dropship invoices';
    end if;
    if nullif(trim(v_invoice.recipient_name), '') is null or
       nullif(trim(v_invoice.recipient_phone), '') is null or
       nullif(trim(v_invoice.recipient_address), '') is null then
      raise exception 'recipient name, phone, and address are required for dropship invoices';
    end if;
  end if;

  v_delivery_kind := lower(trim(coalesce(v_invoice.channel_meta->>'delivery_kind', 'take')));
  if v_delivery_kind not in ('take', 'condition') then
    v_delivery_kind := 'take';
  end if;

  if v_invoice.invoice_type = 'wholesale'::public.global_invoice_type
     and v_delivery_kind = 'condition' then
    for v_item in select * from public.global_invoice_items where invoice_id = p_invoice_id loop
      v_qty := ceil(v_item.quantity)::integer;

      select * into v_stock from public.global_stocks where id = v_item.global_stock_id for update;
      if v_stock.id is null then
        continue;
      end if;

      if v_stock.quantity < v_qty then
        raise exception 'insufficient stock quantity on stock % (requested %, available %)',
          v_item.global_stock_id, v_qty, v_stock.quantity;
      end if;

      if v_stock.availability = 'sellable'::public.stock_availability then
        perform public.create_and_post_stock_movement(
          p_tenant_id => v_parent_id,
          p_stock_id => v_item.global_stock_id,
          p_quantity => v_qty,
          p_to_availability => 'held'::public.stock_availability,
          p_movement_type => 'availability_transfer'::public.stock_movement_type,
          p_notes => 'Condition bill #' || coalesce(v_invoice.invoice_no, p_invoice_id::text),
          p_reference_type => 'sales_invoice',
          p_reference_id => p_invoice_id::text
        );

        select gs.id
        into v_held_stock_id
        from public.global_stocks gs
        where gs.shipment_item_id = v_stock.shipment_item_id
          and gs.availability = 'held'::public.stock_availability
          and gs.location_id = v_stock.location_id
          and gs.grade_tag_id = coalesce(v_stock.grade_tag_id, public.default_stock_grade_tag_id())
        order by gs.id desc
        limit 1;

        if v_held_stock_id is null then
          raise exception 'held stock not found after condition transfer for line %', v_item.id;
        end if;

        update public.bill_lines
        set line_meta = jsonb_set(
          coalesce(line_meta, '{}'::jsonb),
          '{stock_ref}',
          jsonb_build_object('global_stock_id', v_held_stock_id),
          true
        )
        where id = v_item.id;
      elsif v_stock.availability <> 'held'::public.stock_availability then
        raise exception 'condition bill stock % must be sellable or held (current: %)',
          v_item.global_stock_id, v_stock.availability;
      end if;
    end loop;
  else
    perform public.commit_sales_bill_stock(p_invoice_id);
  end if;

  update money_kernel.bills
  set status = 'issued',
      updated_at = now()
  where id = p_invoice_id;

  perform public._kernel_freeze_bill_txn_face(p_invoice_id);
  perform public.recompute_global_invoice_payment_status(p_invoice_id);

  if v_invoice.invoice_type = 'retail'::public.global_invoice_type
     and v_invoice.profile_id is not null
     and coalesce(v_invoice.total_amount, 0) > 0
  then
    if not exists (
      select 1 from public.cashbook_entries
      where source_type = 'sales_invoice'
        and source_id = p_invoice_id::text
        and entity_type = 'customer'
        and entity_id = v_invoice.profile_id
        and metadata->>'transaction_type' = 'invoice_billed'
    ) then
      perform public.record_ledger_transaction(
        p_tenant_id => v_eff_tenant_id,
        p_entity_type => 'customer',
        p_entity_id => v_invoice.profile_id,
        p_type => 'debit',
        p_amount => v_invoice.total_amount,
        p_currency_code => 'BDT',
        p_exchange_rate => 1.000000,
        p_source_type => 'sales_invoice',
        p_source_id => p_invoice_id::text,
        p_metadata => jsonb_build_object(
          'section', 'invoices',
          'purpose', 'invoice_billed',
          'transaction_type', 'invoice_billed',
          'label', 'Invoice Billed',
          'invoice_no', v_invoice.invoice_no,
          'invoice_id', v_invoice.id,
          'invoice_type', v_invoice.invoice_type
        )
      );
    end if;
  end if;
end;
$$;

-- 2. Fix _kernel_post_commission_payout role check
CREATE OR REPLACE FUNCTION public._kernel_post_commission_payout(
  p_tenant_id bigint,
  p_profile_id bigint,
  p_paid_on date,
  p_amount numeric,
  p_note text DEFAULT NULL,
  p_reference text DEFAULT NULL,
  p_payout_method text DEFAULT 'bank_transfer',
  p_cashbook_point_id bigint DEFAULT NULL,
  p_cashbook_point_pot_id bigint DEFAULT NULL,
  p_source_id text DEFAULT NULL,
  p_idempotency_key text DEFAULT NULL
) RETURNS public.pays
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $$
declare
  v_profile public.profiles;
  v_books_tenant_id bigint;
  v_pot_id bigint := p_cashbook_point_pot_id;
  v_pay public.pays;
  v_existing public.pays;
  v_ledger_source_id text;
  v_method text := coalesce(nullif(btrim(p_payout_method), ''), 'bank_transfer');
  v_paid_on date := coalesce(p_paid_on, current_date);
begin
  if p_tenant_id is null then
    raise exception 'Tenant ID is required';
  end if;
  if p_profile_id is null then
    raise exception 'Billing profile ID is required';
  end if;
  if coalesce(p_amount, 0) <= 0 then
    raise exception 'Payout amount must be greater than 0';
  end if;

  v_books_tenant_id := public.resolve_books_tenant_id(p_tenant_id);

  if not (
    public.is_superadmin()
    or public.user_can_manage_books_tenant(v_books_tenant_id)
    or exists (
      select 1 from public.memberships m
      where m.tenant_id = p_tenant_id
        and lower(trim(m.email)) = public.current_user_email()
        and m.is_active = true
        and m.role in ('owner', 'manager', 'staff', 'admin')
    )
  ) then
    raise exception 'Permission denied for tenant %', p_tenant_id;
  end if;

  v_existing := public._kernel_claim_pay_idempotency(v_books_tenant_id, p_idempotency_key);
  if v_existing.id is not null then
    return v_existing;
  end if;

  select * into v_profile
  from public.profiles
  where id = p_profile_id
    and profile_type = 'customer'::public.profile_party_type;

  if v_profile.id is null or not public.profile_valid_for_issuer(p_profile_id, p_tenant_id) then
    raise exception 'Customer profile #% not found for tenant %', p_profile_id, p_tenant_id;
  end if;

  if p_cashbook_point_id is null then
    raise exception 'Choose a cash point for this pay out';
  end if;

  if not exists (
    select 1
    from public.cashbook_points cp
    join public.cashbook_accounts ca on ca.id = cp.cashbook_account_id
    where cp.id = p_cashbook_point_id
      and cp.is_active = true
      and ca.tenant_id = v_books_tenant_id
      and ca.entity_type = 'tenant'
      and ca.entity_id = v_books_tenant_id
  ) then
    raise exception 'Invalid cash point for this tenant';
  end if;

  if v_pot_id is null then
    select cpp.id
    into v_pot_id
    from public.cashbook_point_pots cpp
    where cpp.cashbook_point_id = p_cashbook_point_id
      and cpp.tenant_id = v_books_tenant_id
    order by case when upper(cpp.currency_code) = 'BDT' then 0 else 1 end, cpp.id
    limit 1;
  end if;

  if v_pot_id is null then
    raise exception 'No currency pot at this cash point';
  end if;

  perform public._kernel_lock_cashbook_point_pots(p_cashbook_point_id);

  insert into public.pays (
    tenant_id,
    profile_id,
    source,
    amount,
    unallocated_amount,
    payment_date,
    method,
    reference,
    note,
    settlement_currency_code,
    foreign_amount,
    exchange_rate,
    quote_currency_code,
    cashbook_point_id,
    cashbook_point_pot_id
  ) values (
    v_books_tenant_id,
    p_profile_id,
    'commission',
    round(p_amount, 2),
    0.00,
    v_paid_on,
    v_method,
    coalesce(nullif(btrim(p_reference), ''), nullif(btrim(p_source_id), '')),
    p_note,
    'BDT',
    null,
    1.000000,
    'BDT',
    p_cashbook_point_id,
    v_pot_id
  ) returning * into v_pay;

  v_ledger_source_id := coalesce(nullif(btrim(p_source_id), ''), v_pay.id::text);

  perform public.record_ledger_transaction(
    p_tenant_id => v_books_tenant_id,
    p_operating_tenant_id => p_tenant_id,
    p_entity_type => 'tenant',
    p_entity_id => v_books_tenant_id,
    p_type => 'debit',
    p_amount => round(p_amount, 2),
    p_currency_code => 'BDT',
    p_exchange_rate => 1.000000,
    p_source_type => 'payout',
    p_source_id => v_ledger_source_id,
    p_metadata => jsonb_build_object(
      'section', 'payout_earned',
      'purpose', 'middleman_payout_tenant_debit',
      'transaction_type', 'profit_paid_out',
      'label', 'Profit Paid Out',
      'profile_id', p_profile_id,
      'profile_name', v_profile.name,
      'payout_method', v_method,
      'notes', p_note,
      'cashbook_point_pot_id', v_pot_id,
      'pay_id', v_pay.id,
      'commission_source_id', nullif(btrim(p_source_id), '')
    ),
    p_cashbook_point_id => p_cashbook_point_id
  );

  perform public.record_ledger_transaction(
    p_tenant_id => v_books_tenant_id,
    p_operating_tenant_id => p_tenant_id,
    p_entity_type => 'customer',
    p_entity_id => p_profile_id,
    p_type => 'debit',
    p_amount => round(p_amount, 2),
    p_currency_code => 'BDT',
    p_exchange_rate => 1.000000,
    p_source_type => 'payout',
    p_source_id => v_ledger_source_id,
    p_metadata => jsonb_build_object(
      'section', 'payout_earned',
      'purpose', 'middleman_payout_debit',
      'transaction_type', 'profit_paid_out',
      'label', 'Profit Paid Out',
      'payout_method', v_method,
      'notes', p_note,
      'pay_id', v_pay.id
    )
  );

  perform public.apply_dropship_payout_settlement_fifo(
    p_tenant_id,
    p_profile_id,
    round(p_amount, 2)
  );

  return public._kernel_finalize_pay_idempotency(v_pay.id, v_books_tenant_id, p_idempotency_key);
end;
$$;

-- 3. Fix apply_dropship_payout_settlement_fifo to track cumulative profit_paid_out
CREATE OR REPLACE FUNCTION public.apply_dropship_payout_settlement_fifo(
  p_tenant_id bigint,
  p_profile_id bigint,
  p_amount numeric
) RETURNS void
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
  v_books_tenant_id bigint;
  v_total_paid numeric := 0;
  v_cum_hold numeric := 0;
  r record;
  v_hold numeric;
  v_new_status text;
begin
  if coalesce(p_amount, 0) <= 0 then
    return;
  end if;

  v_books_tenant_id := public.resolve_books_tenant_id(p_tenant_id);

  select coalesce(sum(u.amount), 0)
  into v_total_paid
  from public.cashbook_entries u
  where u.tenant_id = v_books_tenant_id
    and u.entity_type in ('middleman', 'customer')
    and u.entity_id = p_profile_id
    and u.type = 'debit'
    and coalesce(u.metadata->>'transaction_type', '') = 'profit_paid_out';

  for r in
    select o.id, o.payout_settlement_status
    from public.shop_orders o
    where o.profile_id = p_profile_id
      and o.shop_type_snapshot = 'dropship'
      and o.global_invoice_id is not null
      and (
        o.tenant_id = p_tenant_id
        or o.tenant_id = v_books_tenant_id
      )
    order by o.created_at asc, o.id asc
  loop
    select coalesce(sum(u.amount), 0)
    into v_hold
    from public.cashbook_entries u
    where u.tenant_id = v_books_tenant_id
      and u.source_type = 'shop_order'
      and u.source_id = r.id::text
      and u.entity_type in ('middleman', 'customer')
      and u.type = 'credit'
      and coalesce(u.metadata->>'transaction_type', '') = 'dropship_profit';

    if v_hold <= 0 then
      continue;
    end if;

    if v_total_paid >= (v_cum_hold + v_hold - 0.005) then
      v_new_status := 'paid';
    elsif v_total_paid > (v_cum_hold + 0.005) then
      v_new_status := 'partial';
    else
      v_new_status := 'unpaid';
    end if;

    v_cum_hold := v_cum_hold + v_hold;

    if coalesce(r.payout_settlement_status, 'unpaid') is distinct from v_new_status then
      update public.shop_orders
      set payout_settlement_status = v_new_status,
          updated_at = now()
      where id = r.id;
    end if;
  end loop;
end;
$$;

-- 4. Fix advance_dropship_order_status: add is_tenant_staff check + block cancelling/rolling back delivered/payment_received/returned
CREATE OR REPLACE FUNCTION public.advance_dropship_order_status(
  p_order_id bigint,
  p_target_status public.shop_order_status,
  p_remittance_ref text DEFAULT NULL::text,
  p_bank_trx_id text DEFAULT NULL::text
) RETURNS jsonb
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
  v_order public.shop_orders;
  v_invoice public.bills;
  v_current_status public.shop_order_status;
  v_is_valid boolean := false;
begin
  select * into v_order from public.shop_orders where id = p_order_id for update;
  if v_order.id is null then
    return jsonb_build_object('success', false, 'error', 'Order not found');
  end if;

  if not public.is_tenant_staff(v_order.tenant_id) then
    return jsonb_build_object('success', false, 'error', 'access denied');
  end if;

  if v_order.shop_type_snapshot <> 'dropship' then
    return jsonb_build_object('success', false, 'error', 'Order is not a dropship order');
  end if;

  v_current_status := v_order.status;

  if v_current_status = p_target_status then
    return jsonb_build_object('success', true, 'message', 'Status unchanged', 'new_status', p_target_status);
  end if;

  if p_target_status in ('shipped'::public.shop_order_status, 'delivered'::public.shop_order_status) then
    return jsonb_build_object(
      'success', false,
      'error', format(
        'Use ship_dropship_order_and_issue_merchant_bill or mark_dropship_order_delivered instead of advance to %s',
        p_target_status
      )
    );
  end if;

  if v_current_status in ('submitted', 'draft', 'placed', 'confirmed')
     and p_target_status in ('processing', 'cancelled') then
    v_is_valid := true;
  elsif v_current_status in ('processing', 'ready_for_pickup', 'shipped')
     and p_target_status in ('processing', 'ready_for_pickup', 'returned', 'cancelled') then
    v_is_valid := true;
  elsif v_current_status = 'delivered'
     and p_target_status in ('returned', 'payment_received') then
    v_is_valid := true;
  elsif v_current_status = 'payment_received'
     and p_target_status = 'returned' then
    v_is_valid := true;
  end if;

  if not v_is_valid then
    return jsonb_build_object(
      'success', false,
      'error', format(
        'Invalid status transition for dropship order from %s to %s',
        v_current_status,
        p_target_status
      )
    );
  end if;

  if p_target_status = 'processing' and v_order.global_invoice_id is not null then
    select * into v_invoice from public.bills where id = v_order.global_invoice_id;
    if v_invoice.payment_status in ('paid', 'partially_paid') then
      return jsonb_build_object(
        'success', false,
        'error', 'Cannot rollback: merchant bill has payments allocated'
      );
    end if;
  end if;

  if p_target_status = 'processing'::public.shop_order_status
     and v_current_status = 'confirmed'::public.shop_order_status
     and v_order.recipient_verified_at is null then
    return jsonb_build_object(
      'success', false,
      'error', 'Recipient must confirm by phone before processing'
    );
  end if;

  update public.shop_orders
  set
    status = p_target_status,
    courier_remittance_ref = coalesce(p_remittance_ref, courier_remittance_ref),
    courier_bank_trx_id = coalesce(p_bank_trx_id, courier_bank_trx_id),
    updated_at = now()
  where id = p_order_id;

  select * into v_order from public.shop_orders where id = p_order_id;

  if p_target_status = 'cancelled' then
    perform public.release_dropship_order_stock(p_order_id, true);
  end if;

  if p_target_status = 'processing' and v_order.global_invoice_id is not null then
    select * into v_invoice from public.bills where id = v_order.global_invoice_id;
    if v_invoice.invoice_status = 'issued'::public.global_invoice_status then
      perform public.unpost_global_invoice(v_order.global_invoice_id);
    end if;

    delete from public.cashbook_entries
    where source_type = 'shop_order'
      and (
        source_id = p_order_id::text
        or source_id = v_order.order_no
        or source_id = v_invoice.invoice_no
      )
      and tenant_id = v_order.tenant_id;

    update public.shop_orders
    set global_invoice_id = null, updated_at = now()
    where id = p_order_id;

    delete from public.global_return_items where invoice_id = v_order.global_invoice_id;
    delete from public.global_invoice_items where invoice_id = v_order.global_invoice_id;
    delete from public.bills where id = v_order.global_invoice_id;
  end if;

  if p_target_status = 'processing'::public.shop_order_status then
    perform public.apply_shop_auto_gift_items(p_order_id);
  end if;

  return jsonb_build_object('success', true, 'new_status', p_target_status);
end;
$$;

-- 5. Fix preview_dropship_courier_payin_settlement: add is_tenant_staff check
CREATE OR REPLACE FUNCTION public.preview_dropship_courier_payin_settlement(
  p_order_id bigint,
  p_delivery_charge numeric,
  p_cod_charge numeric,
  p_net_amount numeric
) RETURNS jsonb
    LANGUAGE "plpgsql" STABLE SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
  v_order public.shop_orders;
  v_books_tenant_id bigint;
  v_ar public.bills;
  v_ap public.bills;
  v_notes jsonb;
  v_net numeric(12, 2);
  v_charge numeric(12, 2);
  v_invoice_due_after numeric(12, 2);
  v_invoice_allocated numeric(12, 2);
  v_ap_due_after numeric(12, 2);
  v_ap_settled numeric(12, 2);
  v_merchant_remainder numeric(12, 2);
  v_ar_adj jsonb;
  v_ap_adj jsonb;
  v_ap_id bigint;
begin
  v_net := round(greatest(coalesce(p_net_amount, 0), 0), 2);
  v_charge := round(greatest(coalesce(p_delivery_charge, 0) + coalesce(p_cod_charge, 0), 0), 2);

  select * into v_order from public.shop_orders where id = p_order_id;
  if v_order.id is null then
    return jsonb_build_object('success', false, 'error', 'order not found');
  end if;

  if not public.is_tenant_staff(v_order.tenant_id) then
    return jsonb_build_object('success', false, 'error', 'access denied');
  end if;

  v_books_tenant_id := public.resolve_books_tenant_id(v_order.tenant_id);

  v_notes := public.preview_dropship_issued_bill_notes_at_deliver(
    p_order_id,
    p_delivery_charge,
    p_cod_charge
  );

  if coalesce(v_notes->>'success', 'false') <> 'true' then
    return v_notes;
  end if;

  select * into v_ar from public.bills where id = v_order.global_invoice_id;
  if v_ar.id is null then
    return jsonb_build_object('success', false, 'error', 'customer invoice not found');
  end if;

  v_ar_adj := v_notes->'customer_invoice';
  if v_ar_adj is not null and v_ar_adj <> 'null'::jsonb then
    v_invoice_due_after := greatest(coalesce((v_ar_adj->>'wanted_net')::numeric, 0), 0)
      - greatest(coalesce(v_ar.paid_amount, 0), 0);
  else
    v_invoice_due_after := greatest(coalesce(v_ar.due_amount, 0), 0);
  end if;

  v_invoice_due_after := greatest(v_invoice_due_after, 0);
  v_invoice_allocated := least(v_net, v_invoice_due_after);

  v_ap_id := public.resolve_dropship_courier_ap_bill_id(p_order_id, v_books_tenant_id);
  if v_ap_id is not null then
    select * into v_ap from public.bills where id = v_ap_id;
    v_ap_adj := v_notes->'courier_ap';
    if v_ap_adj is not null and v_ap_adj <> 'null'::jsonb then
      v_ap_due_after := greatest(
        coalesce((v_ap_adj->>'wanted_net')::numeric, 0) - greatest(coalesce(v_ap.paid_amount, 0), 0),
        0
      );
    else
      v_ap_due_after := greatest(coalesce(v_ap.due_amount, 0), 0);
    end if;
    v_ap_settled := least(v_ap_due_after, v_charge);
  else
    v_ap_due_after := 0;
    v_ap_settled := 0;
  end if;

  v_merchant_remainder := greatest(v_net - v_invoice_allocated, 0);

  return v_notes || jsonb_build_object(
    'net_amount', v_net,
    'courier_charge', v_charge,
    'invoice_due_after_notes', v_invoice_due_after,
    'invoice_allocated', v_invoice_allocated,
    'courier_ap_bill_id', v_ap_id,
    'courier_ap_due_after_notes', v_ap_due_after,
    'courier_ap_settled', v_ap_settled,
    'merchant_remainder', v_merchant_remainder
  );
end;
$$;

-- 6. Fix update_dropship_consignment: reject negative amounts
CREATE OR REPLACE FUNCTION public.update_dropship_consignment(
  p_order_id bigint,
  p_cod_collect_amount numeric DEFAULT 0.00,
  p_package_weight_band text DEFAULT 'under_1kg'::text,
  p_item_category text DEFAULT NULL::text,
  p_parcel_description text DEFAULT NULL::text,
  p_courier_order_ref text DEFAULT NULL::text,
  p_delivery_zone text DEFAULT 'inside_dhaka'::text,
  p_sender_name text DEFAULT NULL::text,
  p_pickup_phone text DEFAULT NULL::text,
  p_pickup_address text DEFAULT NULL::text,
  p_payout_account_type text DEFAULT 'bank'::text,
  p_payout_account_info text DEFAULT NULL::text,
  p_allow_open_box boolean DEFAULT false,
  p_delivery_instruction_notes text DEFAULT NULL::text,
  p_courier_service_id uuid DEFAULT NULL::uuid,
  p_courier_tracking_number text DEFAULT NULL::text,
  p_courier_awb_number text DEFAULT NULL::text,
  p_courier_consignment_id text DEFAULT NULL::text,
  p_tracking_url text DEFAULT NULL::text,
  p_courier_cost_amount numeric DEFAULT 0.00,
  p_recipient_name text DEFAULT NULL::text,
  p_recipient_phone text DEFAULT NULL::text,
  p_recipient_phone_secondary text DEFAULT NULL::text,
  p_shipping_address text DEFAULT NULL::text,
  p_shipping_district text DEFAULT NULL::text,
  p_shipping_thana text DEFAULT NULL::text,
  p_delivery_charge_amount numeric DEFAULT NULL::numeric,
  p_cod_charge_amount numeric DEFAULT NULL::numeric
) RETURNS jsonb
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
  v_order public.shop_orders%rowtype;
  v_profile jsonb;
  v_recipient_profile_id bigint;
  v_delivery_charge numeric;
  v_cod_charge numeric;
begin
  select * into v_order from public.shop_orders where id = p_order_id;
  if v_order.id is null then
    raise exception 'Order not found';
  end if;

  if not public.is_tenant_staff(v_order.tenant_id) then
    raise exception 'access denied';
  end if;

  if coalesce(p_cod_collect_amount, 0) < 0
     or coalesce(p_courier_cost_amount, 0) < 0
     or coalesce(p_delivery_charge_amount, 0) < 0
     or coalesce(p_cod_charge_amount, 0) < 0 then
    raise exception 'Consignment amounts cannot be negative';
  end if;

  v_delivery_charge := coalesce(p_delivery_charge_amount, p_courier_cost_amount, 0.00);
  v_cod_charge := coalesce(p_cod_charge_amount, 0.00);

  update public.shop_orders
  set
    cod_collect_amount = p_cod_collect_amount,
    package_weight_band = p_package_weight_band,
    item_category = p_item_category,
    parcel_description = p_parcel_description,
    courier_order_ref = coalesce(p_courier_order_ref, order_no),
    delivery_zone = p_delivery_zone,
    sender_name = p_sender_name,
    pickup_phone = p_pickup_phone,
    pickup_address = p_pickup_address,
    payout_account_type = p_payout_account_type,
    payout_account_info = p_payout_account_info,
    allow_open_box = p_allow_open_box,
    delivery_instruction_notes = p_delivery_instruction_notes,
    courier_service_id = p_courier_service_id,
    courier_tracking_number = p_courier_tracking_number,
    courier_awb_number = p_courier_awb_number,
    courier_consignment_id = p_courier_consignment_id,
    tracking_url = p_tracking_url,
    courier_cost_amount = p_courier_cost_amount,
    delivery_charge_amount = v_delivery_charge,
    cod_charge_amount = v_cod_charge,
    updated_at = now()
  where id = p_order_id;

  if nullif(trim(coalesce(p_recipient_phone, '')), '') is not null then
    v_profile := public.upsert_recipient_profile_by_phone(
      v_order.tenant_id,
      coalesce(nullif(trim(coalesce(p_recipient_name, '')), ''), v_order.recipient_name, 'Recipient'),
      p_recipient_phone,
      p_recipient_phone_secondary,
      coalesce(nullif(trim(coalesce(p_shipping_address, '')), ''), v_order.shipping_address, 'Address pending'),
      p_shipping_district,
      p_shipping_thana
    );
    v_recipient_profile_id := (v_profile->>'id')::bigint;

    update public.shop_orders
    set
      recipient_name = coalesce(nullif(trim(coalesce(p_recipient_name, '')), ''), recipient_name),
      recipient_phone = v_profile->>'phone',
      recipient_phone_secondary = coalesce(nullif(trim(coalesce(p_recipient_phone_secondary, '')), ''), recipient_phone_secondary),
      shipping_address = coalesce(nullif(trim(coalesce(p_shipping_address, '')), ''), shipping_address),
      shipping_district = coalesce(nullif(trim(coalesce(p_shipping_district, '')), ''), shipping_district),
      shipping_thana = coalesce(nullif(trim(coalesce(p_shipping_thana, '')), ''), shipping_thana),
      recipient_profile_id = v_recipient_profile_id,
      updated_at = now()
    where id = p_order_id;
  end if;

  return jsonb_build_object('success', true);
end;
$$;

-- 7. Fix finalize_dropship_return
CREATE OR REPLACE FUNCTION public."finalize_dropship_return"(
  p_order_id bigint,
  "p_items" jsonb,
  "p_actual_return_charge" numeric DEFAULT 0.00,
  "p_deduct_from_middle_man" boolean DEFAULT true,
  "p_override_reason" text DEFAULT NULL::text,
  "p_return_ref" text DEFAULT NULL::text
) RETURNS jsonb
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
  v_order record;
  v_invoice record;
  v_books_tenant_id bigint;
  v_ref text;
  v_item_elem jsonb;
  v_order_item_id bigint;
  v_returned_qty numeric;
  v_condition text;
  v_order_item record;
  v_invoice_item record;
  v_stock record;
  v_net_delivered numeric;
  v_currency text;
  v_profile_id bigint;
  v_is_remitted boolean := false;
  v_existing_ref_order_id bigint;
  v_profit numeric(12,2) := 0;
  v_revenue numeric(12,2) := 0;
  v_billed numeric(12,2) := 0;
  v_remit_net numeric(12,2) := 0;
  v_courier_charge numeric(12,2) := 0;
  v_has_billed boolean := false;
  v_has_profit boolean := false;
  v_grade_tag_id bigint;
  v_to_availability public.stock_availability;
  v_to_availability_raw text;
  v_use_explicit_targets boolean := false;
  v_return_credit_total numeric(12,2) := 0.00;
  v_line_credit numeric(12,2);
  v_cn_lines jsonb := '[]'::jsonb;
  v_remaining_qty numeric := 0;
  v_is_partial_return boolean := false;
begin
  if coalesce(p_actual_return_charge, 0) < 0 then
    raise exception 'Return charge cannot be negative';
  end if;

  select * into v_order from public.shop_orders where id = p_order_id for update;
  if v_order.id is null then
    raise exception 'Shop order #% not found', p_order_id;
  end if;

  if v_order.shop_type_snapshot <> 'dropship' then
    raise exception 'Order #% is not a dropship order', p_order_id;
  end if;

  v_currency := 'BDT';
  v_books_tenant_id := public.resolve_books_tenant_id(v_order.tenant_id);

  if not (
    public.user_can_manage_books_tenant(v_books_tenant_id)
    or exists (
      select 1 from public.memberships m
      where m.tenant_id = v_order.tenant_id
        and lower(trim(m.email)) = public.current_user_email()
        and m.is_active = true
        and m.role in ('owner', 'manager', 'staff', 'admin')
    )
  ) then
    raise exception 'Permission denied: Staff or Admin role required';
  end if;

  v_ref := nullif(trim(coalesce(p_return_ref, '')), '');
  if v_ref is not null then
    select id into v_existing_ref_order_id
    from public.shop_orders
    where tenant_id = v_books_tenant_id
      and return_ref = v_ref;

    if v_existing_ref_order_id is not null then
      if v_existing_ref_order_id = p_order_id and v_order.return_sub_state = 'return_finalized' then
        return jsonb_build_object(
          'success', true,
          'idempotent', true,
          'message', 'Return already finalized with reference ' || v_ref,
          'order_id', p_order_id
        );
      else
        raise exception 'Duplicate return reference % already used for another return', v_ref;
      end if;
    end if;
  end if;

  if v_order.return_sub_state = 'return_finalized' then
    return jsonb_build_object(
      'success', true,
      'idempotent', true,
      'message', 'Order return is already finalized',
      'order_id', p_order_id
    );
  end if;

  if v_order.global_invoice_id is not null then
    select * into v_invoice from public.bills where id = v_order.global_invoice_id for update;
  end if;

  v_profile_id := v_order.profile_id;
  if v_profile_id is null and v_order.customer_group_id is not null then
    select id into v_profile_id
    from public.profiles
    where tenant_id = v_books_tenant_id
      and customer_group_id = v_order.customer_group_id
    order by is_default desc, created_at asc
    limit 1;
  end if;

  if p_items is not null and jsonb_array_length(p_items) > 0 then
    for v_item_elem in select * from jsonb_array_elements(p_items) loop
      v_order_item_id := (v_item_elem->>'order_item_id')::bigint;
      v_returned_qty := coalesce((v_item_elem->>'returned_qty')::numeric, 0);
      v_condition := coalesce(lower(trim(v_item_elem->>'condition')), 'perfect');
      v_grade_tag_id := nullif((v_item_elem->>'grade_tag_id')::bigint, 0);
      v_to_availability_raw := nullif(lower(trim(v_item_elem->>'to_availability')), '');
      v_use_explicit_targets := v_grade_tag_id is not null or v_to_availability_raw is not null;

      if v_returned_qty <= 0 then
        continue;
      end if;

      select * into v_order_item
      from public.shop_order_items
      where id = v_order_item_id and order_id = p_order_id for update;

      if v_order_item.id is null then
        raise exception 'Order item #% not found on order #%', v_order_item_id, p_order_id;
      end if;

      v_net_delivered := coalesce(v_order_item.confirmed_quantity, v_order_item.quantity) - coalesce(v_order_item.returned_quantity, 0);
      if v_returned_qty > v_net_delivered then
        raise exception 'Returned quantity % exceeds net delivered quantity % for item #%', v_returned_qty, v_net_delivered, v_order_item_id;
      end if;

      if v_use_explicit_targets then
        v_grade_tag_id := coalesce(
          v_grade_tag_id,
          v_order_item.grade_tag_id,
          public.default_stock_grade_tag_id()
        );
        v_to_availability := coalesce(
          v_to_availability_raw::public.stock_availability,
          'held'::public.stock_availability
        );
      else
        v_to_availability := case
          when v_condition = 'damaged' then 'unsellable'::public.stock_availability
          else 'held'::public.stock_availability
        end;
        v_grade_tag_id := public.stock_grade_tag_id_for_slug(
          case v_condition
            when 'open_box' then 'open_box'
            when 'damaged' then 'badly_damaged'
            else 'standard'
          end
        );
      end if;

      select * into v_stock from public.global_stocks where id = v_order_item.global_stock_id;

      if v_stock.id is not null then
        perform public.create_and_post_stock_movement(
          v_books_tenant_id,
          v_stock.id,
          ceil(v_returned_qty)::integer,
          public.default_returns_stock_location_id(v_books_tenant_id),
          v_to_availability,
          v_grade_tag_id,
          'return_inbound'::public.stock_movement_type,
          coalesce(p_override_reason, 'Dropship return'),
          'shop_order',
          p_order_id::text
        );
      end if;

      update public.shop_order_items
      set returned_quantity = coalesce(returned_quantity, 0) + v_returned_qty, updated_at = now()
      where id = v_order_item_id;

      if v_invoice.id is not null then
        select * into v_invoice_item
        from public.global_invoice_items
        where invoice_id = v_invoice.id
          and (global_stock_id = v_order_item.global_stock_id or product_id = v_order_item.product_id)
        limit 1;

        if v_invoice_item.id is not null then
          insert into public.global_return_items (
            tenant_id, invoice_id, invoice_item_id, global_stock_id,
            quantity, return_charge_amount, note
          )
          values (
            v_invoice.tenant_id, v_invoice.id, v_invoice_item.id, v_order_item.global_stock_id,
            v_returned_qty, 0.00, coalesce(p_override_reason, 'Dropship return finalization')
          );

          update public.global_invoice_items
          set return_quantity = coalesce(return_quantity, 0) + v_returned_qty, updated_at = now()
          where id = v_invoice_item.id;

          v_line_credit := round(
            v_returned_qty * coalesce(v_invoice_item.sell_price_amount, 0),
            2
          );
          if v_line_credit > 0 then
            v_return_credit_total := v_return_credit_total + v_line_credit;
            v_cn_lines := v_cn_lines || jsonb_build_array(
              jsonb_build_object(
                'parent_line_id', v_invoice_item.id,
                'name_snapshot', v_invoice_item.name_snapshot,
                'quantity', v_returned_qty,
                'sell_price_amount', v_invoice_item.sell_price_amount,
                'line_total_amount', v_line_credit,
                'books_amount', v_line_credit
              )
            );
          end if;
        end if;
      end if;
    end loop;
  end if;

  select coalesce(sum(greatest(coalesce(confirmed_quantity, quantity) - coalesce(returned_quantity, 0), 0)), 0)
  into v_remaining_qty
  from public.shop_order_items
  where order_id = p_order_id;

  v_is_partial_return := (v_remaining_qty > 0) and (p_items is not null and jsonb_array_length(p_items) > 0);

  if v_invoice.id is not null and v_return_credit_total > 0 then
    perform public._kernel_dropship_return_credit_note(
      v_invoice.id,
      v_return_credit_total,
      p_actual_return_charge,
      coalesce(p_override_reason, 'Dropship return finalization'),
      v_cn_lines
    );
    perform public.recompute_global_invoice_payment_status(v_invoice.id);
    select * into v_invoice from public.bills where id = v_invoice.id;
  end if;

  select exists (
    select 1 from public.cashbook_entries
    where tenant_id = v_books_tenant_id
      and source_type = 'shop_order'
      and source_id = p_order_id::text
      and metadata->>'purpose' = 'tenant_remittance_received'
  ) into v_is_remitted;

  select coalesce(sum(case when type = 'credit' then base_amount else -base_amount end), 0)
  into v_billed
  from public.cashbook_entries
  where tenant_id = v_books_tenant_id
    and source_type = 'shop_order'
    and source_id = p_order_id::text
    and entity_type = 'customer'
    and entity_id = v_profile_id
    and metadata->>'transaction_type' in ('invoice_billed', 'return_reversal', 'invoice_collection');

  v_billed := greatest(-v_billed, 0);
  v_has_billed := v_billed > 0 or exists (
    select 1 from public.cashbook_entries
    where tenant_id = v_books_tenant_id
      and source_type = 'shop_order'
      and source_id = p_order_id::text
      and metadata->>'transaction_type' = 'invoice_billed'
  );

  select coalesce(sum(case when type = 'credit' then base_amount else -base_amount end), 0)
  into v_profit
  from public.cashbook_entries
  where tenant_id = v_books_tenant_id
    and source_type = 'shop_order'
    and source_id = p_order_id::text
    and entity_type in ('customer', 'middleman')
    and entity_id = v_profile_id
    and metadata->>'section' = 'payout_earned';

  v_profit := greatest(v_profit, 0);
  v_has_profit := v_profit > 0;

  select coalesce(sum(case when type = 'credit' then base_amount else -base_amount end), 0)
  into v_revenue
  from public.cashbook_entries
  where tenant_id = v_books_tenant_id
    and source_type = 'shop_order'
    and source_id = p_order_id::text
    and entity_type = 'tenant'
    and metadata->>'transaction_type' = 'revenue';

  if v_revenue <= 0 then
    v_revenue := coalesce(v_invoice.total_amount, 0.00);
  end if;

  select coalesce((metadata->>'net_remitted')::numeric, amount, 0)
  into v_remit_net
  from public.cashbook_entries
  where tenant_id = v_books_tenant_id
    and source_type = 'shop_order'
    and source_id = p_order_id::text
    and metadata->>'purpose' = 'tenant_remittance_received'
  limit 1;

  select coalesce((metadata->>'courier_charge')::numeric, amount, 0)
  into v_courier_charge
  from public.cashbook_entries
  where tenant_id = v_books_tenant_id
    and source_type = 'shop_order'
    and source_id = p_order_id::text
    and metadata->>'purpose' = 'tenant_courier_charge'
  limit 1;

  if not v_is_partial_return then
    if v_profile_id is not null and v_has_billed and v_billed > 0
       and not exists (
         select 1 from public.cashbook_entries
         where source_type = 'shop_order' and source_id = p_order_id::text
           and metadata->>'transaction_type' = 'return_reversal'
       )
    then
      perform public.record_ledger_transaction(
        p_tenant_id => v_books_tenant_id,
        p_operating_tenant_id => v_order.tenant_id,
        p_entity_type => 'customer',
        p_entity_id => v_profile_id,
        p_type => 'credit',
        p_amount => v_billed,
        p_currency_code => v_currency,
        p_exchange_rate => 1.000000,
        p_source_type => 'shop_order',
        p_source_id => p_order_id::text,
        p_metadata => jsonb_build_object(
          'section', 'receivable',
          'transaction_type', 'return_reversal',
          'label', 'Return Billed Reversal',
          'order_no', v_order.order_no,
          'return_ref', v_ref
        )
      );
    elsif v_profile_id is not null and v_has_billed and v_billed = 0
       and exists (
         select 1 from public.cashbook_entries
         where source_type = 'shop_order' and source_id = p_order_id::text
           and metadata->>'transaction_type' = 'invoice_billed'
       )
       and not exists (
         select 1 from public.cashbook_entries
         where source_type = 'shop_order' and source_id = p_order_id::text
           and metadata->>'transaction_type' = 'return_reversal'
       )
    then
      select coalesce(base_amount, 0) into v_billed
      from public.cashbook_entries
      where source_type = 'shop_order' and source_id = p_order_id::text
        and metadata->>'transaction_type' = 'invoice_billed'
      limit 1;

      if v_billed > 0 then
        perform public.record_ledger_transaction(
          p_tenant_id => v_books_tenant_id,
          p_operating_tenant_id => v_order.tenant_id,
          p_entity_type => 'customer',
          p_entity_id => v_profile_id,
          p_type => 'credit',
          p_amount => v_billed,
          p_currency_code => v_currency,
          p_exchange_rate => 1.000000,
          p_source_type => 'shop_order',
          p_source_id => p_order_id::text,
          p_metadata => jsonb_build_object(
            'section', 'receivable',
            'transaction_type', 'return_reversal',
            'label', 'Return Billed Reversal',
            'order_no', v_order.order_no,
            'return_ref', v_ref
          )
        );

        if exists (
          select 1 from public.cashbook_entries
          where source_type = 'shop_order' and source_id = p_order_id::text
            and metadata->>'transaction_type' = 'invoice_collection'
        ) then
          perform public.record_ledger_transaction(
            p_tenant_id => v_books_tenant_id,
            p_operating_tenant_id => v_order.tenant_id,
            p_entity_type => 'customer',
            p_entity_id => v_profile_id,
            p_type => 'debit',
            p_amount => v_billed,
            p_currency_code => v_currency,
            p_exchange_rate => 1.000000,
            p_source_type => 'shop_order',
            p_source_id => p_order_id::text,
            p_metadata => jsonb_build_object(
              'section', 'receivable',
              'transaction_type', 'return_collection_reversal',
              'label', 'Return Collection Reversal',
              'order_no', v_order.order_no,
              'return_ref', v_ref
            )
          );
        end if;
      end if;
    elsif v_profile_id is not null
       and exists (
         select 1 from public.cashbook_entries
         where source_type = 'shop_order' and source_id = p_order_id::text
           and metadata->>'transaction_type' = 'invoice_collection'
       )
       and not exists (
         select 1 from public.cashbook_entries
         where source_type = 'shop_order' and source_id = p_order_id::text
           and metadata->>'transaction_type' = 'invoice_billed'
       )
       and not exists (
         select 1 from public.cashbook_entries
         where source_type = 'shop_order' and source_id = p_order_id::text
           and metadata->>'transaction_type' = 'return_collection_reversal'
       )
    then
      select coalesce(sum(base_amount), 0) into v_billed
      from public.cashbook_entries
      where tenant_id = v_books_tenant_id
        and source_type = 'shop_order'
        and source_id = p_order_id::text
        and entity_type = 'customer'
        and entity_id = v_profile_id
        and type = 'credit'
        and metadata->>'transaction_type' = 'invoice_collection';

      if v_billed > 0 then
        perform public.record_ledger_transaction(
          p_tenant_id => v_books_tenant_id,
          p_operating_tenant_id => v_order.tenant_id,
          p_entity_type => 'customer',
          p_entity_id => v_profile_id,
          p_type => 'debit',
          p_amount => v_billed,
          p_currency_code => v_currency,
          p_exchange_rate => 1.000000,
          p_source_type => 'shop_order',
          p_source_id => p_order_id::text,
          p_metadata => jsonb_build_object(
            'section', 'receivable',
            'transaction_type', 'return_collection_reversal',
            'label', 'Return Collection Reversal',
            'order_no', v_order.order_no,
            'return_ref', v_ref
          )
        );
      end if;
    end if;

    if v_profile_id is not null and v_has_profit
       and not exists (
         select 1 from public.cashbook_entries
         where source_type = 'shop_order' and source_id = p_order_id::text
           and metadata->>'transaction_type' = 'return_profit_clawback'
       )
    then
      perform public.record_ledger_transaction(
        p_tenant_id => v_books_tenant_id,
        p_operating_tenant_id => v_order.tenant_id,
        p_entity_type => 'customer',
        p_entity_id => v_profile_id,
        p_type => 'debit',
        p_amount => v_profit,
        p_currency_code => v_currency,
        p_exchange_rate => 1.000000,
        p_source_type => 'shop_order',
        p_source_id => p_order_id::text,
        p_metadata => jsonb_build_object(
          'section', 'payout_earned',
          'transaction_type', 'return_profit_clawback',
          'label', 'Return Profit Reversal',
          'order_no', v_order.order_no,
          'return_ref', v_ref
        )
      );
    end if;

    if v_revenue > 0
       and not exists (
         select 1 from public.cashbook_entries
         where source_type = 'shop_order' and source_id = p_order_id::text
           and metadata->>'transaction_type' = 'return_revenue_reversal'
       )
    then
      perform public.record_ledger_transaction(
        p_tenant_id => v_books_tenant_id,
        p_operating_tenant_id => v_order.tenant_id,
        p_entity_type => 'tenant',
        p_entity_id => v_books_tenant_id,
        p_type => 'debit',
        p_amount => v_revenue,
        p_currency_code => v_currency,
        p_exchange_rate => 1.000000,
        p_source_type => 'shop_order',
        p_source_id => p_order_id::text,
        p_metadata => jsonb_build_object(
          'section', 'revenue',
          'transaction_type', 'return_revenue_reversal',
          'label', 'Return Revenue Reversal',
          'order_no', v_order.order_no,
          'return_ref', v_ref
        )
      );
    end if;

    if v_is_remitted then
      if coalesce(v_remit_net, 0) > 0
         and not exists (
           select 1 from public.cashbook_entries
           where source_type = 'shop_order' and source_id = p_order_id::text
             and metadata->>'purpose' = 'remittance_return_reversal'
         )
      then
        perform public.record_ledger_transaction(
          p_tenant_id => v_books_tenant_id,
          p_operating_tenant_id => v_order.tenant_id,
          p_entity_type => 'tenant',
          p_entity_id => v_books_tenant_id,
          p_type => 'debit',
          p_amount => v_remit_net,
          p_currency_code => v_currency,
          p_exchange_rate => 1.000000,
          p_source_type => 'shop_order',
          p_source_id => p_order_id::text,
          p_metadata => jsonb_build_object(
            'section', 'payment_received',
            'purpose', 'remittance_return_reversal',
            'transaction_type', 'remittance_return_reversal',
            'label', 'Remittance Return Reversal',
            'order_no', v_order.order_no,
            'return_ref', v_ref
          )
        );
      end if;

      if coalesce(v_courier_charge, 0) > 0
         and not exists (
           select 1 from public.cashbook_entries
           where source_type = 'shop_order' and source_id = p_order_id::text
             and metadata->>'purpose' = 'courier_charge_return_reversal'
         )
      then
        perform public.record_ledger_transaction(
          p_tenant_id => v_books_tenant_id,
          p_operating_tenant_id => v_order.tenant_id,
          p_entity_type => 'tenant',
          p_entity_id => v_books_tenant_id,
          p_type => 'credit',
          p_amount => v_courier_charge,
          p_currency_code => v_currency,
          p_exchange_rate => 1.000000,
          p_source_type => 'shop_order',
          p_source_id => p_order_id::text,
          p_metadata => jsonb_build_object(
            'section', 'delivery_fee',
            'purpose', 'courier_charge_return_reversal',
            'transaction_type', 'courier_charge_return_reversal',
            'label', 'Courier Fee Return Reversal',
            'order_no', v_order.order_no,
            'return_ref', v_ref
          )
        );
      end if;
    end if;
  end if;

  if p_deduct_from_middle_man
     and p_actual_return_charge > 0
     and v_profile_id is not null
     and not exists (
       select 1 from public.cashbook_entries
       where source_type = 'shop_order'
         and source_id = p_order_id::text
         and metadata->>'transaction_type' = 'return_fee'
         and coalesce(metadata->>'return_ref', '') = coalesce(v_ref, '')
     )
  then
    perform public.record_ledger_transaction(
      p_tenant_id => v_books_tenant_id,
      p_operating_tenant_id => v_order.tenant_id,
      p_entity_type => 'customer',
      p_entity_id => v_profile_id,
      p_type => 'debit',
      p_amount => p_actual_return_charge,
      p_currency_code => v_currency,
      p_exchange_rate => 1.000000,
      p_source_type => 'shop_order',
      p_source_id => p_order_id::text,
      p_metadata => jsonb_build_object(
        'section', 'payout_earned',
        'transaction_type', 'return_fee',
        'label', 'Return Fee',
        'order_no', v_order.order_no,
        'return_ref', v_ref,
        'invoice_id', v_order.global_invoice_id
      )
    );
  end if;

  update public.shop_orders
  set
    status = case when v_is_partial_return then status else 'returned'::public.shop_order_status end,
    return_sub_state = case when v_is_partial_return then 'partial_return' else 'return_finalized' end,
    returned_at = coalesce(returned_at, now()),
    return_charge_amount = coalesce(return_charge_amount, 0) + coalesce(p_actual_return_charge, 0),
    deduct_return_charge_from_middle_man = p_deduct_from_middle_man,
    return_override_reason = coalesce(p_override_reason, return_override_reason),
    return_ref = v_ref,
    updated_at = now()
  where id = p_order_id;

  return jsonb_build_object(
    'success', true,
    'order_id', p_order_id,
    'status', case when v_is_partial_return then v_order.status::text else 'returned' end,
    'return_sub_state', case when v_is_partial_return then 'partial_return' else 'return_finalized' end,
    'is_partial', v_is_partial_return,
    'remaining_qty', v_remaining_qty,
    'return_ref', v_ref
  );
end;
$$;
