-- Forward migration:
-- 1. _kernel_upsert_compose_draft_json: allow vendor_catalog shop_order_id for wholesale draft bills
-- 2. finalize_dropship_return: type v_invoice as public.bills so v_invoice.id is safe when unassigned
-- 3. transfer_dropship_reseller_profit: transition order to reseller_paid & stamp merchant_payout_at even if remittance already confirmed settlement

CREATE OR REPLACE FUNCTION public._kernel_upsert_compose_draft_json(p_payload jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'money_kernel', 'public', 'pg_temp'
AS $function$
declare
  v_tenant_id bigint;
  v_books_tenant_id bigint;
  v_tenant_self_profile bigint;
  v_inv jsonb;
  v_items jsonb;
  v_issue boolean;
  v_shop_order_id bigint;
  v_invoice_type public.global_invoice_type;
  v_kind text;
  v_channel_meta jsonb;
  v_delivery_kind text;
  v_kernel_lines jsonb;
  v_rpc jsonb;
  v_invoice_id bigint;
  v_discount numeric(12, 2);
  v_shipping numeric(12, 2);
  v_print numeric(12, 2);
  v_wrapping numeric(12, 2);
  v_cod numeric(12, 2);
  v_invoice public.bills;
  v_line_subtotal numeric(12, 2) := 0;
  v_elem jsonb;
  v_profile_id bigint;
begin
  v_tenant_id := nullif(p_payload->>'tenant_id', '')::bigint;
  if v_tenant_id is null then
    return jsonb_build_object('success', false, 'error', 'tenant_id required');
  end if;

  if not public.is_tenant_staff(v_tenant_id) then
    return jsonb_build_object('success', false, 'error', 'access denied');
  end if;

  v_inv := coalesce(p_payload->'invoice', '{}'::jsonb);
  v_items := coalesce(p_payload->'items', '[]'::jsonb);
  v_issue := coalesce((p_payload->>'issue')::boolean, false);
  v_shop_order_id := nullif(p_payload->>'shop_order_id', '')::bigint;

  if v_inv->>'invoice_type' is null or trim(v_inv->>'invoice_type') = '' then
    return jsonb_build_object('success', false, 'error', 'invoice.invoice_type is required');
  end if;

  v_invoice_type := (v_inv->>'invoice_type')::public.global_invoice_type;
  v_kind := public._kernel_invoice_type_to_bill_kind(v_invoice_type);
  if v_kind is null then
    return jsonb_build_object('success', false, 'error', format('unsupported invoice_type %s', v_invoice_type));
  end if;

  if v_issue and jsonb_array_length(v_items) = 0 then
    return jsonb_build_object('success', false, 'error', 'at least one item is required when issue is true');
  end if;

  v_books_tenant_id := public.resolve_books_tenant_id(v_tenant_id);
  v_tenant_self_profile := public._kernel_tenant_mirror_profile_id(v_books_tenant_id);
  if v_tenant_self_profile is null then
    return jsonb_build_object('success', false, 'error', 'tenant billing profile is required');
  end if;

  v_profile_id := nullif(v_inv->>'profile_id', '')::bigint;
  if v_profile_id is null and v_kind <> 'dropship_courier_ap' then
    return jsonb_build_object('success', false, 'error', 'invoice.profile_id is required');
  end if;

  v_channel_meta := coalesce(v_inv->'channel_meta', '{}'::jsonb);
  v_delivery_kind := lower(trim(coalesce(v_channel_meta->>'delivery_kind', 'take')));
  if v_invoice_type = 'ap'::public.global_invoice_type then
    v_delivery_kind := 'take';
  elsif v_delivery_kind not in ('take', 'condition') then
    return jsonb_build_object('success', false, 'error', 'channel_meta.delivery_kind must be take or condition');
  end if;
  v_channel_meta := v_channel_meta || jsonb_build_object('delivery_kind', v_delivery_kind);

  v_kernel_lines := public._compose_legacy_items_to_kernel_lines(v_items);
  if jsonb_array_length(v_kernel_lines) = 0 then
    return jsonb_build_object('success', false, 'error', 'at least one billable line is required');
  end if;

  v_shipping := coalesce(nullif(v_inv->>'shipping_charge', '')::numeric, 0);
  v_print := coalesce(nullif(v_inv->>'print_charge', '')::numeric, 0);
  v_wrapping := coalesce(nullif(v_inv->>'wrapping_charge', '')::numeric, 0);
  v_discount := coalesce(nullif(v_inv->>'discount_amount', '')::numeric, 0);
  v_cod := coalesce(
    nullif(v_inv->>'cod_charge_amount', '')::numeric,
    nullif(v_inv->>'cod_charge', '')::numeric,
    0
  );

  if v_shipping > 0 then
    v_kernel_lines := v_kernel_lines || jsonb_build_array(jsonb_build_object(
      'item_kind', 'charge', 'description', 'Delivery charge',
      'quantity', 1, 'unit_price', v_shipping, 'line_total', v_shipping,
      'meta', jsonb_build_object('charge_type', 'delivery')
    ));
  end if;
  if v_print > 0 then
    v_kernel_lines := v_kernel_lines || jsonb_build_array(jsonb_build_object(
      'item_kind', 'charge', 'description', 'Print charge',
      'quantity', 1, 'unit_price', v_print, 'line_total', v_print,
      'meta', jsonb_build_object('charge_type', 'print')
    ));
  end if;
  if v_wrapping > 0 then
    v_kernel_lines := v_kernel_lines || jsonb_build_array(jsonb_build_object(
      'item_kind', 'charge', 'description', 'Packing charge',
      'quantity', 1, 'unit_price', v_wrapping, 'line_total', v_wrapping,
      'meta', jsonb_build_object('charge_type', 'packing')
    ));
  end if;

  for v_elem in select value from jsonb_array_elements(v_kernel_lines) as t(value) loop
    v_line_subtotal := v_line_subtotal + coalesce(
      nullif(v_elem->>'line_total', '')::numeric,
      coalesce((v_elem->>'quantity')::numeric, 1) * coalesce((v_elem->>'unit_price')::numeric, 0),
      0
    );
  end loop;

  v_rpc := public.rpc_create_bill(jsonb_strip_nulls(jsonb_build_object(
    'tenant_id', v_books_tenant_id,
    'kind', v_kind,
    'source_entity', case when v_shop_order_id is not null then 'public.shop_orders' else null end,
    'source_type', case when v_shop_order_id is not null then 'shop_order' else null end,
    'source_id', v_shop_order_id::text,
    'source_key', format('compose:%s:%s', v_kind, coalesce(v_shop_order_id::text, 'adhoc')),
    'idempotency_key', case when v_shop_order_id is not null
      then format('shop-order-compose-%s-%s', v_shop_order_id, v_kind) else null end,
    'currency_code', 'BDT',
    'from_profile_id', v_profile_id,
    'to_profile_id', v_tenant_self_profile,
    'counterparty_profile_id', v_profile_id,
    'note', nullif(trim(v_inv->>'note'), ''),
    'invoice_date', nullif(v_inv->>'invoice_date', '')::date,
    'due_date', nullif(v_inv->>'due_date', '')::date,
    'auto_issue', v_issue,
    'meta', jsonb_strip_nulls(jsonb_build_object(
      'delivery_kind', v_delivery_kind,
      'shop_order_id', v_shop_order_id,
      'discount_amount', v_discount,
      'shipping_charge', v_shipping,
      'print_charge', v_print,
      'wrapping_charge', v_wrapping,
      'cod_charge_amount', case when v_cod > 0 then v_cod else null end,
      'retail_billing_mode', nullif(trim(v_inv->>'retail_billing_mode'), ''),
      'recipient_name', nullif(trim(v_inv->>'recipient_name'), ''),
      'recipient_phone', nullif(trim(v_inv->>'recipient_phone'), ''),
      'recipient_address', nullif(trim(v_inv->>'recipient_address'), ''),
      'channel_meta', v_channel_meta,
      'subtotal_amount', v_line_subtotal
    )) || v_channel_meta,
    'lines', v_kernel_lines
  )));

  v_invoice_id := nullif(v_rpc->>'bill_id', '')::bigint;
  if v_invoice_id is null then
    return coalesce(v_rpc, jsonb_build_object('success', false, 'error', 'rpc_create_bill failed'));
  end if;

  if v_discount > 0 then
    update money_kernel.bills kb
    set
      total_amount = greatest(kb.total_amount - v_discount, 0),
      due_amount = greatest(kb.due_amount - v_discount, 0),
      meta = coalesce(kb.meta, '{}'::jsonb) || jsonb_build_object('discount_amount', v_discount),
      updated_at = now()
    where kb.id = v_invoice_id
      and kb.tenant_id = v_books_tenant_id;
  end if;

  perform public.stamp_bill_kernel_fields(v_invoice_id);

  if v_issue and coalesce(v_rpc->>'auto_issued', 'false') <> 'true' then
    perform public.post_sales_invoice(v_invoice_id);
  end if;

  if v_shop_order_id is not null then
    if not exists (
      select 1 from public.shop_orders o
      where o.id = v_shop_order_id
        and o.tenant_id = v_tenant_id
        and (
          o.shop_type_snapshot = 'dropship'
          or (v_invoice_type = 'wholesale'::public.global_invoice_type and o.shop_type_snapshot = 'vendor_catalog')
        )
    ) then
      return jsonb_build_object('success', false, 'error', 'shop_order_id must be a dropship or vendor_catalog order for this tenant');
    end if;

    if v_invoice_type = 'dropship'::public.global_invoice_type then
      update public.shop_orders
      set global_invoice_id = v_invoice_id, updated_at = now()
      where id = v_shop_order_id
        and tenant_id = v_tenant_id
        and global_invoice_id is null;
    end if;
  end if;

  select * into v_invoice from public.bills where id = v_invoice_id;

  return jsonb_build_object(
    'success', true,
    'invoice_id', v_invoice.id,
    'invoice_no', v_invoice.invoice_no,
    'invoice_type', v_invoice.invoice_type,
    'invoice_status', v_invoice.invoice_status,
    'payment_status', v_invoice.payment_status,
    'subtotal_amount', v_invoice.subtotal_amount,
    'discount_amount', v_invoice.discount_amount,
    'shipping_charge', v_invoice.shipping_charge,
    'cod_charge_amount', coalesce((v_invoice.channel_meta->>'cod_charge_amount')::numeric, 0),
    'print_charge', v_invoice.print_charge,
    'wrapping_charge', v_invoice.wrapping_charge,
    'total_amount', v_invoice.total_amount,
    'paid_amount', v_invoice.paid_amount,
    'due_amount', v_invoice.due_amount,
    'profile_id', v_invoice.profile_id,
    'collection_source', v_invoice.collection_source,
    'issued', v_issue,
    'shop_order_id', v_shop_order_id
  );
exception
  when others then
    return jsonb_build_object('success', false, 'error', sqlerrm);
end;
$function$;

CREATE OR REPLACE FUNCTION public.finalize_dropship_return(p_order_id bigint, p_items jsonb, p_actual_return_charge numeric DEFAULT 0.00, p_deduct_from_middle_man boolean DEFAULT true, p_override_reason text DEFAULT NULL::text, p_return_ref text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_order record;
  v_invoice public.bills;
  v_books_tenant_id bigint;
  v_ref text;
  v_item_elem jsonb;
  v_order_item_id bigint;
  v_returned_qty numeric;
  v_total_returned_qty numeric := 0;
  v_condition text;
  v_order_item record;
  v_invoice_item record;
  v_stock record;
  v_target_stock_type_id bigint;
  v_target_stock_id bigint;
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
  v_return_ratio numeric := 1.0;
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
    where tenant_id = public.resolve_books_tenant_id(v_order.tenant_id)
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

  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'At least one returned item is required';
  end if;

  if v_order.global_invoice_id is not null then
    select * into v_invoice from public.bills where id = v_order.global_invoice_id for update;
  end if;

  v_profile_id := v_order.profile_id;
  if v_profile_id is null and v_order.customer_group_id is not null then
    select id into v_profile_id
    from public.profiles
    where tenant_id = public.resolve_books_tenant_id(v_order.tenant_id)
      and customer_group_id = v_order.customer_group_id
    order by is_default desc, created_at asc
    limit 1;
  end if;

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

    v_total_returned_qty := v_total_returned_qty + v_returned_qty;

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

  if v_total_returned_qty <= 0 then
    raise exception 'Total returned quantity must be greater than 0';
  end if;

  select coalesce(sum(greatest(coalesce(confirmed_quantity, quantity) - coalesce(returned_quantity, 0), 0)), 0)
  into v_remaining_qty
  from public.shop_order_items
  where order_id = p_order_id;

  v_is_partial_return := (v_remaining_qty > 0);
  if v_is_partial_return and coalesce(v_invoice.total_amount, 0) > 0 and v_return_credit_total > 0 then
    v_return_ratio := least(greatest(v_return_credit_total / v_invoice.total_amount, 0), 1);
  end if;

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
    where tenant_id = public.resolve_books_tenant_id(v_order.tenant_id)
      and source_type = 'shop_order'
      and source_id = p_order_id::text
      and metadata->>'purpose' = 'tenant_remittance_received'
  ) into v_is_remitted;

  select coalesce(sum(case when type = 'credit' then base_amount else -base_amount end), 0)
  into v_billed
  from public.cashbook_entries
  where tenant_id = public.resolve_books_tenant_id(v_order.tenant_id)
    and source_type = 'shop_order'
    and source_id = p_order_id::text
    and entity_type = 'customer'
    and entity_id = v_profile_id
    and metadata->>'transaction_type' in ('invoice_billed', 'return_reversal', 'invoice_collection');

  v_billed := greatest(-v_billed, 0);
  v_has_billed := v_billed > 0 or exists (
    select 1 from public.cashbook_entries
    where tenant_id = public.resolve_books_tenant_id(v_order.tenant_id)
      and source_type = 'shop_order'
      and source_id = p_order_id::text
      and metadata->>'transaction_type' = 'invoice_billed'
  );

  select coalesce(sum(case when type = 'credit' then base_amount else -base_amount end), 0)
  into v_profit
  from public.cashbook_entries
  where tenant_id = public.resolve_books_tenant_id(v_order.tenant_id)
    and source_type = 'shop_order'
    and source_id = p_order_id::text
    and entity_type in ('customer', 'middleman')
    and entity_id = v_profile_id
    and metadata->>'section' = 'payout_earned';

  v_profit := greatest(v_profit, 0);
  v_has_profit := v_profit > 0;

  if v_is_partial_return then
    v_billed := round(v_billed * v_return_ratio, 2);
    v_profit := round(v_profit * v_return_ratio, 2);
  end if;

  if v_profile_id is not null and v_has_billed and v_billed > 0 then
    perform public.record_ledger_transaction(
      v_books_tenant_id,
      v_order.tenant_id,
      'customer',
      v_profile_id,
      'credit',
      v_billed,
      v_currency,
      1.000000,
      'shop_order',
      p_order_id::text,
      jsonb_build_object(
        'transaction_type', 'return_reversal',
        'label', 'Order Return Reversal (Sales Reversed)',
        'order_no', v_order.order_no,
        'order_id', p_order_id,
        'profile_id', v_profile_id,
        'partial', v_is_partial_return
      )
    );
  end if;

  if v_profile_id is not null and v_has_profit and v_profit > 0 then
    perform public.record_ledger_transaction(
      v_books_tenant_id,
      v_order.tenant_id,
      'customer',
      v_profile_id,
      'debit',
      v_profit,
      v_currency,
      1.000000,
      'shop_order',
      p_order_id::text,
      jsonb_build_object(
        'section', 'payout_earned',
        'transaction_type', 'profit_clawback',
        'label', 'Profit Reversal (Order Returned)',
        'order_no', v_order.order_no,
        'order_id', p_order_id,
        'profile_id', v_profile_id,
        'partial', v_is_partial_return
      )
    );
  end if;

  if not v_is_partial_return and v_is_remitted then
    select coalesce(sum(case when type = 'credit' then base_amount else -base_amount end), 0)
    into v_remit_net
    from public.cashbook_entries
    where tenant_id = v_books_tenant_id
      and source_type = 'shop_order'
      and source_id = p_order_id::text
      and entity_type = 'tenant'
      and metadata->>'purpose' = 'tenant_remittance_received';

    select coalesce(sum(case when type = 'credit' then base_amount else -base_amount end), 0)
    into v_courier_charge
    from public.cashbook_entries
    where tenant_id = v_books_tenant_id
      and source_type = 'shop_order'
      and source_id = p_order_id::text
      and entity_type = 'courier'
      and metadata->>'purpose' = 'courier_fee_deducted';

    v_revenue := coalesce(v_remit_net, 0) + coalesce(v_courier_charge, 0);

    if v_revenue > 0 then
      perform public.record_ledger_transaction(
        v_books_tenant_id,
        v_order.tenant_id,
        'tenant',
        v_books_tenant_id,
        'debit',
        v_revenue,
        v_currency,
        1.000000,
        'shop_order',
        p_order_id::text,
        jsonb_build_object(
          'transaction_type', 'return_reversal',
          'label', 'Tenant Revenue Reversal (Order Returned)',
          'order_no', v_order.order_no,
          'order_id', p_order_id
        )
      );
    end if;
  end if;

  if v_profile_id is not null and coalesce(p_actual_return_charge, 0) > 0 and p_deduct_from_middle_man then
    perform public.record_ledger_transaction(
      v_books_tenant_id,
      v_order.tenant_id,
      'customer',
      v_profile_id,
      'debit',
      p_actual_return_charge,
      v_currency,
      1.000000,
      'shop_order',
      p_order_id::text,
      jsonb_build_object(
        'section', 'payout_earned',
        'transaction_type', 'return_charge_deduction',
        'label', 'Return Shipping Fee Deduction',
        'order_no', v_order.order_no,
        'order_id', p_order_id,
        'profile_id', v_profile_id
      )
    );
  end if;

  update public.shop_orders
  set
    status = case when v_is_partial_return then status else 'returned'::public.shop_order_status end,
    return_sub_state = case when v_is_partial_return then return_sub_state else 'return_finalized' end,
    returned_at = case when v_is_partial_return then returned_at else coalesce(returned_at, now()) end,
    return_charge_amount = coalesce(return_charge_amount, 0) + coalesce(p_actual_return_charge, 0),
    deduct_return_charge_from_middle_man = p_deduct_from_middle_man,
    return_override_reason = coalesce(nullif(trim(coalesce(p_override_reason, '')), ''), return_override_reason),
    return_ref = coalesce(v_ref, return_ref),
    updated_at = now()
  where id = p_order_id;

  return jsonb_build_object(
    'success', true,
    'order_id', p_order_id,
    'status', case when v_is_partial_return then v_order.status::text else 'returned' end,
    'partial_return', v_is_partial_return,
    'remaining_qty', v_remaining_qty,
    'return_credit_total', v_return_credit_total,
    'return_sub_state', case when v_is_partial_return then v_order.return_sub_state else 'return_finalized' end
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.transfer_dropship_reseller_profit(
  p_tenant_id bigint,
  p_order_id bigint,
  p_payload jsonb DEFAULT '{}'::jsonb
)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_order public.shop_orders;
  v_settlement public.dropship_order_settlements;
  v_save jsonb;
  v_profile_id bigint;
  v_amount numeric(15,2);
  v_books_tenant_id bigint;
  v_already_credited boolean := false;
begin
  if not public.is_tenant_staff(p_tenant_id) then
    raise exception 'access denied';
  end if;

  select * into v_order
  from public.shop_orders
  where id = p_order_id
  for update;

  if not found then
    raise exception 'order not found';
  end if;

  if v_order.tenant_id is distinct from p_tenant_id then
    raise exception 'order not found';
  end if;

  select * into v_settlement
  from public.dropship_order_settlements
  where shop_order_id = p_order_id;

  if not found then
    raise exception 'settlement draft is required before crediting reseller profit';
  end if;

  if v_order.status = 'reseller_paid'::public.shop_order_status
     or v_settlement.merchant_payout_at is not null then
    return jsonb_build_object(
      'success', true,
      'already_recorded', true,
      'message', 'Reseller profit already credited to merchant wallet',
      'order_id', p_order_id,
      'status', coalesce(v_order.status::text, 'reseller_paid')
    );
  end if;

  if v_order.courier_remittance_ref is null
     and v_settlement.remittance_at is null
     and v_order.status <> 'payment_received'::public.shop_order_status then
    raise exception 'Courier remittance must be recorded before crediting reseller profit (current: %)', v_order.status;
  end if;

  if p_payload is not null and p_payload <> '{}'::jsonb then
    v_save := public.save_dropship_settlement_draft(p_tenant_id, p_order_id, p_payload);
    if coalesce(v_save->>'success', 'false') <> 'true' then
      return v_save;
    end if;

    select * into v_settlement
    from public.dropship_order_settlements
    where shop_order_id = p_order_id;
  end if;

  v_profile_id := coalesce(v_order.profile_id, v_settlement.profile_id);
  if v_profile_id is null then
    raise exception 'billing profile is required for reseller profit credit';
  end if;

  v_amount := coalesce(v_settlement.reseller_profit, 0);
  if v_amount <= 0 then
    return jsonb_build_object(
      'success', true,
      'skipped', true,
      'message', 'No reseller profit to credit',
      'order_id', p_order_id,
      'amount', 0
    );
  end if;

  v_books_tenant_id := public.resolve_books_tenant_id(v_order.tenant_id);

  select exists (
    select 1
    from public.cashbook_entries u
    where u.tenant_id = v_books_tenant_id
      and u.source_type = 'shop_order'
      and u.source_id = p_order_id::text
      and u.entity_type in ('middleman', 'customer')
      and u.entity_id = v_profile_id
      and u.type = 'credit'
      and coalesce(u.metadata->>'transaction_type', '') = 'dropship_profit'
  ) into v_already_credited;

  if not v_already_credited then
    perform public.record_ledger_transaction(
      p_tenant_id => v_books_tenant_id,
      p_operating_tenant_id => v_order.tenant_id,
      p_entity_type => 'customer',
      p_entity_id => v_profile_id,
      p_type => 'credit',
      p_amount => v_amount,
      p_currency_code => 'BDT',
      p_exchange_rate => 1.000000,
      p_source_type => 'shop_order',
      p_source_id => p_order_id::text,
      p_metadata => jsonb_build_object(
        'section', 'payout_earned',
        'transaction_type', 'dropship_profit',
        'label', 'Dropship profit earned',
        'order_no', v_order.order_no,
        'order_id', p_order_id,
        'shop_order_id', p_order_id::text,
        'invoice_id', v_order.global_invoice_id,
        'notes', coalesce(
          nullif(trim(p_payload->>'reference_notes'), ''),
          'Dropship reseller profit for order #' || v_order.order_no
        )
      )
    );
  end if;

  update public.dropship_order_settlements
  set
    status = 'confirmed',
    confirmed_at = coalesce(confirmed_at, now()),
    confirmed_by = coalesce(confirmed_by, auth.uid()),
    merchant_payout_at = now(),
    updated_at = now()
  where id = v_settlement.id;

  update public.shop_orders
  set
    status = 'reseller_paid'::public.shop_order_status,
    payout_settlement_status = 'paid',
    updated_at = now()
  where id = p_order_id;

  return jsonb_build_object(
    'success', true,
    'message', 'Reseller profit credited to merchant wallet',
    'order_id', p_order_id,
    'amount', v_amount,
    'status', 'reseller_paid',
    'profile_id', v_profile_id
  );
end;
$function$;
