-- Skip legacy issue movement lines without stock_id; recover from aborted empty void movements.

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
  v_qty integer;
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

    update public.global_stocks
    set quantity = quantity + v_qty
    where id = v_line.stock_id;

    insert into public.stock_movement_lines (
      movement_id, stock_id, quantity,
      from_location_id, to_location_id, from_availability, to_availability
    ) values (
      v_void_mov_id, v_line.stock_id, v_qty,
      coalesce(v_line.from_location_id, v_stock.location_id),
      coalesce(v_line.to_location_id, v_stock.location_id),
      coalesce(v_line.from_availability, v_stock.availability),
      coalesce(v_line.to_availability, v_stock.availability)
    );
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