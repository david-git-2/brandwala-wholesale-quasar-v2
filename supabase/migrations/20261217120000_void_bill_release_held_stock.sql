-- Void of a sales bill returns held lots to sellable and drops the shop-order pick.

CREATE OR REPLACE FUNCTION public.reverse_committed_sales_bill_stock(p_bill_id bigint)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public, money_kernel
AS $$
declare
  v_issue_mov_id bigint;
  v_void_mov_id bigint;
  v_mov_no text;
  v_parent_id bigint;
  v_invoice_no text;
  v_line record;
  v_stock record;
  v_pick record;
  v_qty integer;
  v_to_avail public.stock_availability;
  v_item_id bigint;
  v_item_ids bigint[] := '{}';
  v_sibling_id bigint;
  v_release_qty integer;
begin
  select sm.id
  into v_void_mov_id
  from public.stock_movements sm
  where sm.reference_type = 'sales_invoice_void'
    and sm.reference_id = p_bill_id::text
    and sm.is_posted = true
  order by sm.id desc
  limit 1;

  if v_void_mov_id is not null then
    if exists (
      select 1 from public.stock_movement_lines sml
      where sml.movement_id = v_void_mov_id
    ) then
      return v_void_mov_id;
    end if;
    delete from public.stock_movements where id = v_void_mov_id;
    v_void_mov_id := null;
  end if;

  select sm.id, sm.tenant_id
  into v_issue_mov_id, v_parent_id
  from public.stock_movements sm
  where sm.reference_type = 'sales_invoice'
    and sm.reference_id = p_bill_id::text
    and sm.movement_type = 'adjustment'::public.stock_movement_type
    and sm.is_posted = true
  order by sm.id desc
  limit 1;

  if v_issue_mov_id is null then
    return null;
  end if;

  select coalesce(kb.invoice_no, p_bill_id::text)
  into v_invoice_no
  from money_kernel.bills kb
  where kb.id = p_bill_id;

  if v_invoice_no is null then
    v_invoice_no := p_bill_id::text;
  end if;

  v_mov_no := public.next_stock_movement_number(v_parent_id, 'stock_movement');

  insert into public.stock_movements (
    tenant_id,
    movement_no,
    movement_type,
    reference_type,
    reference_id,
    notes,
    created_by_email,
    is_posted,
    posted_at
  ) values (
    v_parent_id,
    v_mov_no,
    'adjustment'::public.stock_movement_type,
    'sales_invoice_void',
    p_bill_id::text,
    'Voided sales invoice #' || v_invoice_no,
    public.current_user_email(),
    true,
    now()
  ) returning id into v_void_mov_id;

  for v_line in
    select sml.*
    from public.stock_movement_lines sml
    where sml.movement_id = v_issue_mov_id
    order by sml.id
  loop
    v_qty := ceil(v_line.quantity)::integer;

    if v_line.stock_id is null or v_qty <= 0 then
      continue;
    end if;

    select * into v_stock from public.global_stocks where id = v_line.stock_id for update;
    if v_stock.id is null then
      continue;
    end if;

    v_to_avail := v_stock.availability;
    if v_stock.availability = 'held'::public.stock_availability
       and not exists (
         select 1
         from money_kernel.bill_lines bl
         join money_kernel.bills b on b.id = bl.bill_id
         where bl.global_stock_id = v_line.stock_id
           and b.id <> p_bill_id
           and b.status in ('issued', 'partial', 'paid', 'written_off')
       )
    then
      v_to_avail := 'sellable'::public.stock_availability;
    end if;

    update public.global_stocks
    set quantity = quantity + v_qty,
        updated_at = now()
    where id = v_line.stock_id;

    v_sibling_id := null;
    if v_to_avail = 'sellable'::public.stock_availability
       and v_stock.availability = 'held'::public.stock_availability
    then
      select gs.id
      into v_sibling_id
      from public.global_stocks gs
      where gs.id <> v_line.stock_id
        and gs.outcome_id is not distinct from v_stock.outcome_id
        and gs.availability = 'sellable'::public.stock_availability
        and gs.location_id is not distinct from v_stock.location_id
        and gs.grade_tag_id is not distinct from v_stock.grade_tag_id
      for update;

      select quantity into v_release_qty
      from public.global_stocks
      where id = v_line.stock_id;

      if v_sibling_id is not null then
        update public.global_stocks
        set quantity = quantity + v_release_qty,
            updated_at = now()
        where id = v_sibling_id;

        update public.global_stocks
        set quantity = 0,
            updated_at = now()
        where id = v_line.stock_id;
      else
        update public.global_stocks
        set availability = 'sellable'::public.stock_availability,
            updated_at = now()
        where id = v_line.stock_id;
      end if;
    end if;

    insert into public.stock_movement_lines (
      movement_id, stock_id, quantity,
      from_location_id, to_location_id, from_availability, to_availability
    ) values (
      v_void_mov_id,
      coalesce(v_sibling_id, v_line.stock_id),
      v_qty,
      coalesce(v_line.from_location_id, v_stock.location_id),
      coalesce(v_line.to_location_id, v_stock.location_id),
      coalesce(v_line.from_availability, v_stock.availability),
      v_to_avail
    );

    if v_to_avail = 'sellable'::public.stock_availability
       and v_stock.availability = 'held'::public.stock_availability
    then
      for v_pick in
        select sp.id, sp.order_item_id, sp.order_id
        from public.shop_order_item_stock_picks sp
        where sp.held_stock_id = v_line.stock_id
           or sp.global_stock_id = v_line.stock_id
      loop
        if exists (
          select 1
          from money_kernel.bills b
          where b.source_type = 'shop_order'
            and b.source_id = v_pick.order_id::text
            and b.status in ('issued', 'partial', 'paid', 'written_off')
        ) then
          continue;
        end if;

        delete from public.shop_order_item_stock_picks where id = v_pick.id;
        if not v_pick.order_item_id = any(v_item_ids) then
          v_item_ids := v_item_ids || v_pick.order_item_id;
        end if;
      end loop;
    end if;
  end loop;

  foreach v_item_id in array v_item_ids loop
    perform public._recompute_shop_order_item_fulfillment(v_item_id);
  end loop;

  if not exists (
    select 1 from public.stock_movement_lines sml
    where sml.movement_id = v_void_mov_id
  ) then
    delete from public.stock_movements where id = v_void_mov_id;
    return null;
  end if;

  return v_void_mov_id;
end;
$$;


-- Lots already voided that stayed held, with no other open bill on that stock.
-- Merge into the existing sellable grain when one is already there.
do $$
declare
  v_tenant bigint;
  v_mov_id bigint;
  v_mov_no text;
  v_stock record;
  v_pick record;
  v_item_id bigint;
  v_item_ids bigint[] := '{}';
  v_sibling_id bigint;
begin
  for v_tenant in
    select distinct gs.tenant_id
    from public.global_stocks gs
    where gs.availability = 'held'::public.stock_availability
      and gs.quantity > 0
      and exists (
        select 1
        from public.stock_movement_lines sml
        join public.stock_movements sm on sm.id = sml.movement_id
        where sml.stock_id = gs.id
          and sm.reference_type = 'sales_invoice_void'
          and sm.is_posted = true
      )
      and not exists (
        select 1
        from money_kernel.bill_lines bl
        join money_kernel.bills b on b.id = bl.bill_id
        where bl.global_stock_id = gs.id
          and b.status in ('issued', 'partial', 'paid', 'written_off')
      )
  loop
    v_mov_no := public.next_stock_movement_number(v_tenant, 'stock_movement');
    insert into public.stock_movements (
      tenant_id, movement_no, movement_type, reference_type, reference_id,
      notes, created_by_email, is_posted, posted_at
    ) values (
      v_tenant, v_mov_no, 'availability_transfer'::public.stock_movement_type,
      'sales_invoice_void', 'backfill',
      'Release held stock after voided sales invoice',
      public.current_user_email(), true, now()
    ) returning id into v_mov_id;

    for v_stock in
      select gs.*
      from public.global_stocks gs
      where gs.tenant_id = v_tenant
        and gs.availability = 'held'::public.stock_availability
        and gs.quantity > 0
        and exists (
          select 1
          from public.stock_movement_lines sml
          join public.stock_movements sm on sm.id = sml.movement_id
          where sml.stock_id = gs.id
            and sm.reference_type = 'sales_invoice_void'
            and sm.is_posted = true
        )
        and not exists (
          select 1
          from money_kernel.bill_lines bl
          join money_kernel.bills b on b.id = bl.bill_id
          where bl.global_stock_id = gs.id
            and b.status in ('issued', 'partial', 'paid', 'written_off')
        )
      order by gs.id
      for update
    loop
      select gs.id into v_sibling_id
      from public.global_stocks gs
      where gs.id <> v_stock.id
        and gs.outcome_id is not distinct from v_stock.outcome_id
        and gs.availability = 'sellable'::public.stock_availability
        and gs.location_id is not distinct from v_stock.location_id
        and gs.grade_tag_id is not distinct from v_stock.grade_tag_id
      for update;

      if v_sibling_id is not null then
        update public.global_stocks
        set quantity = quantity + v_stock.quantity, updated_at = now()
        where id = v_sibling_id;
        update public.global_stocks
        set quantity = 0, updated_at = now()
        where id = v_stock.id;
      else
        update public.global_stocks
        set availability = 'sellable'::public.stock_availability, updated_at = now()
        where id = v_stock.id;
      end if;

      insert into public.stock_movement_lines (
        movement_id, stock_id, quantity,
        from_location_id, to_location_id, from_availability, to_availability
      ) values (
        v_mov_id, coalesce(v_sibling_id, v_stock.id), v_stock.quantity,
        v_stock.location_id, v_stock.location_id,
        'held'::public.stock_availability, 'sellable'::public.stock_availability
      );

      for v_pick in
        select sp.id, sp.order_item_id, sp.order_id
        from public.shop_order_item_stock_picks sp
        where sp.held_stock_id = v_stock.id
           or sp.global_stock_id = v_stock.id
      loop
        if exists (
          select 1
          from money_kernel.bills b
          where b.source_type = 'shop_order'
            and b.source_id = v_pick.order_id::text
            and b.status in ('issued', 'partial', 'paid', 'written_off')
        ) then
          continue;
        end if;
        delete from public.shop_order_item_stock_picks where id = v_pick.id;
        if not v_pick.order_item_id = any(v_item_ids) then
          v_item_ids := v_item_ids || v_pick.order_item_id;
        end if;
      end loop;
    end loop;

    if not exists (
      select 1 from public.stock_movement_lines sml where sml.movement_id = v_mov_id
    ) then
      delete from public.stock_movements where id = v_mov_id;
    end if;
  end loop;

  foreach v_item_id in array v_item_ids loop
    perform public._recompute_shop_order_item_fulfillment(v_item_id);
  end loop;
end $$;
