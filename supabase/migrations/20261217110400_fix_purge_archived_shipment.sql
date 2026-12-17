-- Fix purge_archived_shipment:
-- 1. Void linked shipment AP bills & vendor credit notes (reversing payments/settlements via rpc_void_bill).
-- 2. Replace broken UPDATE on read-only public.bill_lines view with draft-only cleanup on money_kernel.bill_lines.
-- 3. Delete stock_physical_count_lines referencing the shipment's global_stocks (NO ACTION FK).

CREATE OR REPLACE FUNCTION public.purge_archived_shipment(p_id bigint)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'money_kernel', 'pg_temp'
AS $$
declare
  v_ship public.global_shipments%rowtype;
  v_bill_id bigint;
begin
  select * into v_ship
  from public.global_shipments
  where id = p_id
  for update;

  if not found then
    raise exception 'shipment not found';
  end if;

  if not public.user_can_manage_books_tenant(v_ship.tenant_id) then
    raise exception 'not allowed';
  end if;

  if v_ship.is_archived is not true then
    raise exception 'shipment must be archived before it can be permanently deleted';
  end if;

  -- Void linked vendor credit notes first, then shipment AP bills (reversing payments/settlements).
  for v_bill_id in
    with ap_ids as (
      select b.id
      from money_kernel.bills b
      where b.tenant_id = v_ship.tenant_id
        and b.kind = 'shipment_cost_ap'
        and (
          (b.source_type = 'shipment_cost' and b.source_id = p_id::text)
          or (b.meta->>'shipment_id')::bigint = p_id
        )
    )
    select b.id
    from money_kernel.bills b
    where b.tenant_id = v_ship.tenant_id
      and b.status <> 'voided'
      and (
        b.id in (select id from ap_ids)
        or (
          b.kind = 'credit_note'
          and (
            b.parent_bill_id in (select id from ap_ids)
            or (b.meta->>'shipment_id')::bigint = p_id
          )
        )
      )
    order by case when b.kind = 'credit_note' then 0 else 1 end, b.id
  loop
    perform public.rpc_void_bill(
      v_ship.tenant_id,
      v_bill_id,
      'Archived shipment #' || p_id::text || ' permanently deleted',
      true
    );
  end loop;

  delete from public.shop_order_item_stock_picks sp
  where sp.shipment_id = p_id
     or sp.shipment_item_id in (
       select id from public.global_shipment_items where shipment_id = p_id
     )
     or sp.global_stock_id in (
       select gs.id
       from public.global_stocks gs
       inner join public.global_shipment_items gsi on gsi.id = gs.shipment_item_id
       where gsi.shipment_id = p_id
     )
     or sp.held_stock_id in (
       select gs.id
       from public.global_stocks gs
       inner join public.global_shipment_items gsi on gsi.id = gs.shipment_item_id
       where gsi.shipment_id = p_id
     );

  -- Detach draft money_kernel.bill_lines pointing at this shipment's items/stocks.
  -- Posted/immutable bill lines keep their historical snapshot and have no FK to global_stocks.
  update money_kernel.bill_lines bl
  set
    shipment_item_id = null,
    global_stock_id = null,
    meta = coalesce(bl.meta, '{}'::jsonb)
      - 'stock_ref'
      - 'shipment_ref'
      - 'source_global_stock_id'
      - 'shop_order_item_stock_pick_id'
  from money_kernel.bills b
  where b.id = bl.bill_id
    and b.status = 'draft'
    and (
      bl.shipment_item_id in (
        select id from public.global_shipment_items where shipment_id = p_id
      )
      or bl.global_stock_id in (
        select gs.id
        from public.global_stocks gs
        inner join public.global_shipment_items gsi on gsi.id = gs.shipment_item_id
        where gsi.shipment_id = p_id
      )
    );

  update public.sales_return_items sri
  set
    global_stock_id = null,
    updated_at = now()
  where sri.global_stock_id in (
    select gs.id
    from public.global_stocks gs
    inner join public.global_shipment_items gsi on gsi.id = gs.shipment_item_id
    where gsi.shipment_id = p_id
  );

  delete from public.stock_physical_count_lines spcl
  where spcl.global_stock_id in (
    select gs.id
    from public.global_stocks gs
    inner join public.global_shipment_items gsi on gsi.id = gs.shipment_item_id
    where gsi.shipment_id = p_id
  );

  delete from public.global_shipments where id = p_id;
end;
$$;
