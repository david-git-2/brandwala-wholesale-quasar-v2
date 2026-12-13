-- Staff cancel for vendor_catalog / fixed_price orders: reason, terminal guard, draft bill cleanup.

CREATE OR REPLACE FUNCTION public.cancel_shop_order(
  p_order_id bigint,
  p_reason text DEFAULT NULL,
  p_keep_draft_bills boolean DEFAULT false
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
declare
  v_order public.shop_orders%rowtype;
  v_books_tenant_id bigint;
  v_bill money_kernel.bills%rowtype;
  v_pick_id bigint;
  v_deleted_bill_ids bigint[] := array[]::bigint[];
  v_pick_rows_released integer := 0;
begin
  select * into v_order from public.shop_orders where id = p_order_id for update;
  if v_order.id is null then
    return jsonb_build_object('success', false, 'error', 'order not found');
  end if;

  if v_order.shop_type_snapshot not in (
    'vendor_catalog'::public.shop_type_enum,
    'fixed_price'::public.shop_type_enum
  ) then
    return jsonb_build_object('success', false, 'error', 'not a catalog shop order');
  end if;

  if not public.is_tenant_staff(v_order.tenant_id) then
    return jsonb_build_object('success', false, 'error', 'access denied');
  end if;

  if v_order.status = 'cancelled'::public.shop_order_status then
    return jsonb_build_object('success', false, 'error', 'order is already cancelled');
  end if;

  if v_order.status in (
    'delivered'::public.shop_order_status,
    'closed'::public.shop_order_status
  ) then
    return jsonb_build_object(
      'success', false,
      'error', format('cannot cancel order in status %s', v_order.status)
    );
  end if;

  v_books_tenant_id := public.resolve_books_tenant_id(v_order.tenant_id);

  if exists (
    select 1
    from money_kernel.bills b
    where b.tenant_id = v_books_tenant_id
      and (
        (b.source_type = 'shop_order' and b.source_id = p_order_id::text)
        or nullif(b.meta->>'shop_order_id', '')::bigint = p_order_id
      )
      and b.status not in ('draft', 'voided')
  ) then
    return jsonb_build_object(
      'success', false,
      'error', 'order has a non-draft bill; cancel or void the bill before cancelling the order'
    );
  end if;

  if not p_keep_draft_bills then
    for v_bill in
      select b.*
      from money_kernel.bills b
      where b.tenant_id = v_books_tenant_id
        and (
          (b.source_type = 'shop_order' and b.source_id = p_order_id::text)
          or nullif(b.meta->>'shop_order_id', '')::bigint = p_order_id
        )
        and b.status = 'draft'
      for update
    loop
      perform public.delete_catalog_shop_order_draft_bill(v_bill.id);
      v_deleted_bill_ids := array_append(v_deleted_bill_ids, v_bill.id);
    end loop;
  end if;

  if v_order.global_invoice_id is not null then
    select * into v_bill from money_kernel.bills where id = v_order.global_invoice_id for update;
    if found and v_bill.status = 'draft' and not p_keep_draft_bills then
      perform public.delete_catalog_shop_order_draft_bill(v_bill.id);
      v_deleted_bill_ids := array_append(v_deleted_bill_ids, v_bill.id);
      update public.shop_orders set global_invoice_id = null, updated_at = now() where id = p_order_id;
    elsif found and v_bill.status not in ('draft', 'voided') then
      return jsonb_build_object(
        'success', false,
        'error', 'order has a non-draft invoice linked on the order row'
      );
    end if;
  end if;

  for v_pick_id in
    select p.id
    from public.shop_order_item_stock_picks p
    where p.order_id = p_order_id
    order by p.id
  loop
    perform public.remove_shop_order_item_stock_pick(v_pick_id, null::text, 50, 0);
    v_pick_rows_released := v_pick_rows_released + 1;
  end loop;

  delete from public.shop_order_item_stock_picks where order_id = p_order_id;

  update public.shop_order_items
  set
    is_fulfillment_unavailable = false,
    unavailable_reason = null,
    unavailable_at = null,
    unavailable_by_email = null,
    confirmed_quantity = 0,
    global_stock_id = null,
    updated_at = now()
  where order_id = p_order_id;

  update public.shop_orders
  set
    status = 'cancelled'::public.shop_order_status,
    cancel_reason = nullif(trim(p_reason), ''),
    updated_at = now()
  where id = p_order_id;

  return jsonb_build_object(
    'success', true,
    'new_status', 'cancelled',
    'cancel_reason', nullif(trim(p_reason), ''),
    'deleted_draft_bill_ids', to_jsonb(v_deleted_bill_ids),
    'restock_summary', jsonb_build_object(
      'pick_rows_released', v_pick_rows_released,
      'reason', nullif(trim(p_reason), '')
    )
  );
end;
$$;

REVOKE ALL ON FUNCTION public.cancel_shop_order(bigint, text, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cancel_shop_order(bigint, text, boolean) TO authenticated, service_role;