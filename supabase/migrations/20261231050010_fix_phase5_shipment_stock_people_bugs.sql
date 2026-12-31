-- Phase 5 bug fixes: shipment lifecycle/returns, stock FIFO & allocation RPCs, people/vendor RPCs

-- 1. public.return_shipment_to_vendor:
--    - Fix record_ledger_transaction named parameter p_parent_tenant_id -> p_tenant_id
--    - Validate that caller-supplied global_stock_id belongs to p_shipment_id and v_ship.tenant_id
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
        p_metadata => jsonb_build_object('outcome', 'cash_refund', 'movement_id', v_mov_id)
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

-- 2. public.apply_global_shipment_weight_balance:
--    - Enforce explicit authorization (prevent silent no-op + SECURITY DEFINER restamp by unprivileged viewers)
--    - Reject negative package_weight values
CREATE OR REPLACE FUNCTION public.apply_global_shipment_weight_balance(
  p_shipment_id bigint,
  p_adjustments jsonb,
  p_transaction_rate numeric DEFAULT NULL::numeric
)
RETURNS jsonb
LANGUAGE plpgsql
AS $function$
declare
  v_shipment public.global_shipments%rowtype;
  v_adjustment_count int;
  v_valid_count int;
  v_estimated_kg numeric;
  v_actual_kg numeric;
begin
  if p_adjustments is null or jsonb_typeof(p_adjustments) <> 'array' or jsonb_array_length(p_adjustments) = 0 then
    raise exception 'At least one package weight adjustment is required.';
  end if;

  if exists (
    select 1
    from jsonb_to_recordset(p_adjustments) as a(item_id bigint, package_weight numeric)
    where a.package_weight is not null and a.package_weight < 0
  ) then
    raise exception 'Package weight cannot be negative.';
  end if;

  select *
  into v_shipment
  from public.global_shipments
  where id = p_shipment_id;

  if not found then
    raise exception 'Shipment not found.';
  end if;

  if not public.user_can_manage_books_tenant(v_shipment.tenant_id)
     and not public.is_superadmin() then
    raise exception 'Not authorized to apply shipment weight balance.';
  end if;

  v_actual_kg := round(coalesce(v_shipment.received_weight, 0), 2);

  if v_actual_kg <= 0 then
    raise exception 'Cargo Invoice Weight must be saved before applying weight balance.';
  end if;

  select count(*)
  into v_adjustment_count
  from jsonb_to_recordset(p_adjustments) as a(item_id bigint, package_weight numeric);

  select count(*)
  into v_valid_count
  from jsonb_to_recordset(p_adjustments) as a(item_id bigint, package_weight numeric)
  inner join public.global_shipment_items gsi
    on gsi.id = a.item_id
   and gsi.shipment_id = p_shipment_id;

  if v_adjustment_count <> v_valid_count then
    raise exception 'One or more adjustment rows do not belong to this shipment.';
  end if;

  if public.global_shipment_costs_are_locked(v_shipment) then
    raise exception 'shipment costs are locked';
  end if;

  perform set_config('app.skip_item_landed_restamp', '1', true);

  update public.global_shipment_items gsi
  set
    package_weight = adj.package_weight,
    updated_at = now()
  from jsonb_to_recordset(p_adjustments) as adj(item_id bigint, package_weight numeric)
  where gsi.id = adj.item_id
    and gsi.shipment_id = p_shipment_id;

  perform set_config('app.skip_item_landed_restamp', '0', true);

  perform public.stamp_global_shipment_landed_costs(p_shipment_id);

  update public.global_shipments
  set updated_at = now()
  where id = p_shipment_id;

  select coalesce(
    sum((coalesce(gsi.product_weight, 0) + coalesce(gsi.package_weight, 0)) * gsi.ordered_quantity),
    0
  ) / 1000.0
  into v_estimated_kg
  from public.global_shipment_items gsi
  where gsi.shipment_id = p_shipment_id;

  return jsonb_build_object(
    'estimated_kg', v_estimated_kg,
    'actual_kg', v_actual_kg,
    'delta_kg', v_actual_kg - v_estimated_kg
  );
end;
$function$;

-- 3. public.check_shipment_bill_references:
--    - Enforce auth & tenant membership check; revoke anon/PUBLIC execute
CREATE OR REPLACE FUNCTION public.check_shipment_bill_references(p_shipment_id bigint)
RETURNS text[]
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'money_kernel', 'public', 'pg_temp'
AS $function$
declare
  v_tenant_id bigint;
  v_refs text[];
begin
  if auth.uid() is null and not public.is_superadmin() then
    raise exception 'not authorized';
  end if;

  select gs.tenant_id
  into v_tenant_id
  from public.global_shipments gs
  where gs.id = p_shipment_id;

  if found then
    if not public.has_active_tenant_membership(v_tenant_id)
       and not public.is_superadmin() then
      raise exception 'not authorized';
    end if;
  end if;

  select coalesce(array_agg(distinct b.invoice_no order by b.invoice_no), array[]::text[])
  into v_refs
  from money_kernel.bill_lines bl
  join money_kernel.bills b on b.id = bl.bill_id
  join public.global_shipment_items gsi on gsi.id = bl.shipment_item_id
  where gsi.shipment_id = p_shipment_id
    and b.status <> 'voided'
    and b.invoice_no is not null;

  return coalesce(v_refs, array[]::text[]);
end;
$function$;

REVOKE ALL ON FUNCTION public.check_shipment_bill_references(bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.check_shipment_bill_references(bigint) TO authenticated, service_role;

-- 4. public.reorder_shipment_progress_tags:
--    - Guard against NULL or empty p_tag_ids array
CREATE OR REPLACE FUNCTION public.reorder_shipment_progress_tags(p_tenant_id bigint, p_tag_ids bigint[])
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
declare
  v_idx integer;
  v_id  bigint;
begin
  if not public.has_active_tenant_membership(p_tenant_id)
     and not public.is_superadmin() then
    raise exception 'not authorized';
  end if;

  if p_tag_ids is null or coalesce(array_length(p_tag_ids, 1), 0) = 0 then
    return;
  end if;

  for v_idx in 1..array_length(p_tag_ids, 1) loop
    v_id := p_tag_ids[v_idx];

    update public.tags
    set sort_order = v_idx
    where id = v_id
      and tenant_id = p_tenant_id
      and group_name = 'shipment_progress';
  end loop;
end;
$function$;

-- 5. public.set_shipment_progress_stage:
--    - Reject archived (is_active = false) stage tags
CREATE OR REPLACE FUNCTION public.set_shipment_progress_stage(p_shipment_id bigint, p_tag_id bigint DEFAULT NULL::bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
declare
  v_ship public.global_shipments%rowtype;
  v_tag public.tags%rowtype;
  v_progress jsonb := null;
begin
  select * into v_ship
  from public.global_shipments
  where id = p_shipment_id
  for update;

  if not found then
    raise exception 'shipment not found';
  end if;

  if not public.has_active_tenant_membership(v_ship.tenant_id)
     and not public.is_superadmin() then
    raise exception 'not authorized';
  end if;

  if p_tag_id is null then
    update public.global_shipments
    set progress_tag_id = null, updated_at = now()
    where id = p_shipment_id;

    return jsonb_build_object(
      'shipment_id', p_shipment_id,
      'progress_tag', null
    );
  end if;

  select * into v_tag from public.tags where id = p_tag_id;
  if not found then
    raise exception 'tag not found';
  end if;

  if not coalesce(v_tag.is_active, false) then
    raise exception 'tag is archived';
  end if;

  if v_tag.group_name is distinct from 'shipment_progress' then
    raise exception 'tag must be in group shipment_progress';
  end if;

  if not exists (
    select 1
    from public.shipment_progress_flow_stages s
    where s.flow_id = v_ship.progress_flow_id
      and s.tag_id = p_tag_id
  ) then
    raise exception 'tag does not belong to shipment flow';
  end if;

  update public.global_shipments
  set progress_tag_id = p_tag_id, updated_at = now()
  where id = p_shipment_id;

  v_progress := jsonb_build_object(
    'id', v_tag.id,
    'name', v_tag.name,
    'slug', v_tag.slug,
    'group_name', v_tag.group_name,
    'sort_order', v_tag.sort_order,
    'color', v_tag.color
  );

  return jsonb_build_object(
    'shipment_id', p_shipment_id,
    'progress_tag', v_progress
  );
end;
$function$;

-- 6. public.set_shipment_progress_flow:
--    - Reject archived (is_active = false) flows
CREATE OR REPLACE FUNCTION public.set_shipment_progress_flow(p_shipment_id bigint, p_flow_id bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
declare
  v_ship public.global_shipments%rowtype;
  v_flow public.shipment_progress_flows%rowtype;
  v_first_stage_tag_id bigint;
begin
  select * into v_ship
  from public.global_shipments
  where id = p_shipment_id
  for update;

  if not found then
    raise exception 'shipment not found';
  end if;

  select * into v_flow
  from public.shipment_progress_flows
  where id = p_flow_id;

  if not found then
    raise exception 'flow not found';
  end if;

  if not coalesce(v_flow.is_active, false) then
    raise exception 'flow is archived';
  end if;

  if v_flow.tenant_id <> v_ship.tenant_id then
    raise exception 'flow tenant mismatch';
  end if;

  if not public.has_active_tenant_membership(v_ship.tenant_id)
     and not public.is_superadmin() then
    raise exception 'not authorized';
  end if;

  if v_ship.progress_tag_id is not null and not exists (
    select 1
    from public.shipment_progress_flow_stages s
    where s.flow_id = p_flow_id
      and s.tag_id = v_ship.progress_tag_id
  ) then
    select s.tag_id into v_first_stage_tag_id
    from public.shipment_progress_flow_stages s
    join public.tags t on t.id = s.tag_id
    where s.flow_id = p_flow_id
      and t.is_active = true
    order by s.sort_order asc
    limit 1;

    update public.global_shipments
    set
      progress_flow_id = p_flow_id,
      progress_tag_id = v_first_stage_tag_id,
      updated_at = now()
    where id = p_shipment_id;
  else
    update public.global_shipments
    set
      progress_flow_id = p_flow_id,
      updated_at = now()
    where id = p_shipment_id;
  end if;

  return jsonb_build_object(
    'shipment_id', p_shipment_id,
    'progress_flow_id', p_flow_id
  );
end;
$function$;

-- 7. public.fill_preorder_demand_oldest_stock_for_document:
--    - Fix double-subtraction of intra-run FIFO reservations (v_db_reserved already reflects prior lines persisted to preorder_demand in the same transaction)
CREATE OR REPLACE FUNCTION public.fill_preorder_demand_oldest_stock_for_document(
  p_tenant_id bigint,
  p_document_type text,
  p_document_id bigint
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
declare
  v_doc_type text := lower(trim(coalesce(p_document_type, '')));
  v_is_parent boolean;
  v_allowed boolean := false;
  v_line_tenant_id bigint;
  v_doc_status text;
  v_parent_tenant_id bigint;
  v_updated integer := 0;
  v_skipped integer := 0;
  r record;
  v_stock record;
  v_total_avail integer := 0;
  v_remaining integer;
  v_avail integer;
  v_take integer;
  v_picks jsonb;
  v_delivered integer;
  v_db_reserved integer;
begin
  if p_tenant_id is null or p_document_id is null then
    raise exception 'tenant_id and document_id are required';
  end if;

  select (t.parent_id is null) into v_is_parent from public.tenants t where t.id = p_tenant_id;
  if not found then
    raise exception 'tenant not found: %', p_tenant_id;
  end if;

  if v_is_parent then
    v_allowed := public.user_can_manage_parent_tenant(p_tenant_id);
  else
    v_allowed := public.is_tenant_staff(p_tenant_id);
  end if;
  if not coalesce(v_allowed, false) then
    raise exception 'access denied';
  end if;

  if v_doc_type = 'shop_order' then
    select
      o.tenant_id,
      public.normalize_shop_order_procurement_status(o.status)
    into v_line_tenant_id, v_doc_status
    from public.shop_orders o
    where o.id = p_document_id
      and o.shop_type_snapshot = 'vendor_catalog';

    if v_line_tenant_id is null then
      raise exception 'shop order not found or not vendor catalog';
    end if;
  elsif v_doc_type = 'pbc_costing_file' then
    select
      f.tenant_id,
      public.normalize_pbc_procurement_status(f.status)
    into v_line_tenant_id, v_doc_status
    from public.product_based_costing_files f
    where f.id = p_document_id
      and f.profile_id is not null;

    if v_line_tenant_id is null then
      raise exception 'costing file not found';
    end if;
  else
    raise exception 'invalid document_type: %', p_document_type;
  end if;

  if not public.can_access_preorder_demand_tenant(p_tenant_id)
    and not public.can_access_preorder_demand_tenant(v_line_tenant_id) then
    raise exception 'access denied';
  end if;

  if v_line_tenant_id <> p_tenant_id then
    if not exists (
      select 1
      from public.tenants t
      where t.id = v_line_tenant_id
        and t.parent_id = p_tenant_id
        and public.user_can_manage_parent_tenant(p_tenant_id)
    ) then
      raise exception 'tenant mismatch for demand document';
    end if;
  end if;

  if v_doc_status not in ('procuring', 'packed') then
    raise exception 'document is not open for stock pick updates';
  end if;

  select coalesce(t.parent_id, t.id) into v_parent_tenant_id
  from public.tenants t
  where t.id = v_line_tenant_id;

  for r in
    select
      q.source_type,
      q.source_id,
      q.tenant_id,
      q.product_id,
      q.need_qty
    from (
      select
        'shop_order_item'::public.preorder_demand_source_type as source_type,
        oi.id as source_id,
        o.tenant_id,
        oi.product_id,
        greatest(coalesce(oi.confirmed_quantity, oi.quantity, 0), 0)::integer as need_qty
      from public.shop_order_items oi
      inner join public.shop_orders o on o.id = oi.order_id
      where v_doc_type = 'shop_order'
        and o.id = p_document_id
        and o.shop_type_snapshot = 'vendor_catalog'
      union all
      select
        'pbc_costing_item'::public.preorder_demand_source_type,
        pci.id,
        f.tenant_id,
        pci.product_id,
        greatest(
          case
            when pci.assigned_shipment_id is not null then 0
            else coalesce(pci.confirmed_quantity, pci.quantity::integer, 0)
          end,
          0
        )::integer
      from public.product_based_costing_items pci
      inner join public.product_based_costing_files f on f.id = pci.product_based_costing_file_id
      where v_doc_type = 'pbc_costing_file'
        and f.id = p_document_id
        and f.profile_id is not null
    ) q
    order by q.source_id
  loop
    if r.product_id is null or r.need_qty <= 0 then
      v_skipped := v_skipped + 1;
      continue;
    end if;

    if exists (
      select 1
      from public.preorder_demand pd
      where pd.source_type = r.source_type
        and pd.source_id = r.source_id
        and public.sum_preorder_stock_picks(pd.stock_picks) > 0
    ) then
      v_skipped := v_skipped + 1;
      continue;
    end if;

    v_total_avail := 0;
    for v_stock in
      select
        gs.id as global_stock_id,
        floor(public.global_stock_atp_qty(gs.id))::integer as atp
      from public.global_stocks gs
      inner join public.global_shipment_items gsi on gsi.id = gs.shipment_item_id
      left join public.stock_locations sl on sl.id = gs.location_id
      where gs.tenant_id = v_parent_tenant_id
        and gs.is_archived = false
        and gsi.product_id = r.product_id
        and gs.availability = 'sellable'::public.stock_availability
        and (gs.location_id is null or sl.is_pickable = true)
      order by gs.created_at, gs.id
    loop
      select coalesce(sum((e.value->>'quantity')::integer), 0)::integer
      into v_db_reserved
      from public.preorder_demand pd
      cross join jsonb_array_elements(coalesce(pd.stock_picks, '[]'::jsonb)) e(value)
      where nullif(e.value->>'global_stock_id', '')::bigint = v_stock.global_stock_id;

      v_avail := greatest(v_stock.atp - v_db_reserved, 0);
      v_total_avail := v_total_avail + v_avail;
    end loop;

    if v_total_avail < r.need_qty then
      v_skipped := v_skipped + 1;
      continue;
    end if;

    v_picks := '[]'::jsonb;
    v_remaining := r.need_qty;

    for v_stock in
      select
        gs.id as global_stock_id,
        sh.name as shipment_name,
        sl.name as location_name,
        floor(public.global_stock_atp_qty(gs.id))::integer as atp
      from public.global_stocks gs
      inner join public.global_shipment_items gsi on gsi.id = gs.shipment_item_id
      inner join public.global_shipments sh on sh.id = gsi.shipment_id
      left join public.stock_locations sl on sl.id = gs.location_id
      where gs.tenant_id = v_parent_tenant_id
        and gs.is_archived = false
        and gsi.product_id = r.product_id
        and gs.availability = 'sellable'::public.stock_availability
        and (gs.location_id is null or sl.is_pickable = true)
      order by gs.created_at, gs.id
    loop
      select coalesce(sum((e.value->>'quantity')::integer), 0)::integer
      into v_db_reserved
      from public.preorder_demand pd
      cross join jsonb_array_elements(coalesce(pd.stock_picks, '[]'::jsonb)) e(value)
      where nullif(e.value->>'global_stock_id', '')::bigint = v_stock.global_stock_id;

      v_avail := greatest(v_stock.atp - v_db_reserved, 0);
      if v_avail <= 0 then
        continue;
      end if;

      v_take := least(v_avail, v_remaining);
      v_picks := v_picks || jsonb_build_array(
        jsonb_build_object(
          'global_stock_id', v_stock.global_stock_id,
          'quantity', v_take,
          'shipment_name', coalesce(v_stock.shipment_name, ''),
          'location_name', coalesce(v_stock.location_name, '')
        )
      );

      v_remaining := v_remaining - v_take;
      if v_remaining <= 0 then
        exit;
      end if;
    end loop;

    if v_remaining > 0 then
      v_skipped := v_skipped + 1;
      continue;
    end if;

    v_delivered := public.sum_preorder_stock_picks(v_picks);

    insert into public.preorder_demand (
      tenant_id,
      source_type,
      source_id,
      placed_quantity,
      delivered_quantity,
      stock_picks,
      updated_by_user_id
    ) values (
      r.tenant_id,
      r.source_type,
      r.source_id,
      0,
      v_delivered,
      v_picks,
      auth.uid()
    )
    on conflict (source_type, source_id) do update set
      delivered_quantity = excluded.delivered_quantity,
      stock_picks = excluded.stock_picks,
      updated_by_user_id = auth.uid(),
      updated_at = now();

    v_updated := v_updated + 1;
  end loop;

  return jsonb_build_object(
    'document_type', v_doc_type,
    'document_id', p_document_id,
    'updated_count', v_updated,
    'skipped_count', v_skipped
  );
end;
$function$;

-- 8. public.get_allocation_reconciliation:
--    - Remove query against retired/dropped public.global_stock_allocations table
--    - Enforce auth & tenant membership check; revoke anon/PUBLIC execute
CREATE OR REPLACE FUNCTION public.get_allocation_reconciliation(p_stock_id bigint)
RETURNS TABLE(stock_id bigint, global_qty integer, allocated_qty integer, unallocated_qty integer, is_reconciled boolean)
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $function$
declare
  v_tenant_id bigint;
  v_global_qty integer;
  v_allocated_qty integer := 0;
begin
  if auth.uid() is null and not public.is_superadmin() then
    raise exception 'not authorized';
  end if;

  select gs.tenant_id, gs.quantity
  into v_tenant_id, v_global_qty
  from public.global_stocks gs
  where gs.id = p_stock_id;

  if found then
    if not public.has_active_tenant_membership(v_tenant_id)
       and not public.is_superadmin() then
      raise exception 'not authorized';
    end if;
  end if;

  return query
  select
    p_stock_id,
    coalesce(v_global_qty, 0),
    v_allocated_qty,
    greatest(coalesce(v_global_qty, 0) - v_allocated_qty, 0),
    v_allocated_qty <= coalesce(v_global_qty, 0);
end;
$function$;

REVOKE ALL ON FUNCTION public.get_allocation_reconciliation(bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_allocation_reconciliation(bigint) TO authenticated, service_role;

-- 9. public.upsert_global_stock_allocation:
--    - Enforce auth check and revoke anon/PUBLIC execute on retired stub
CREATE OR REPLACE FUNCTION public.upsert_global_stock_allocation(
  p_tenant_id bigint,
  p_child_tenant_id bigint,
  p_stock_id bigint,
  p_quantity integer
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null and not public.is_superadmin() then
    raise exception 'not authorized';
  end if;

  return jsonb_build_object('status', 'retired');
end;
$function$;

REVOKE ALL ON FUNCTION public.upsert_global_stock_allocation(bigint, bigint, bigint, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.upsert_global_stock_allocation(bigint, bigint, bigint, integer) TO authenticated, service_role;

-- 10. public.record_vendor_payment_outflow:
--     - Enforce auth, tenant admin/books permission, and vendor ownership
--     - Pass required p_operating_tenant_id to record_ledger_transaction
--     - Revoke anon/PUBLIC execute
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
    raise exception 'not authorized';
  end if;

  if not public.user_is_tenant_admin(p_tenant_id)
     and not public.user_can_manage_books_tenant(p_tenant_id)
     and not public.is_superadmin() then
    raise exception 'not authorized';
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

REVOKE ALL ON FUNCTION public.record_vendor_payment_outflow(bigint, bigint, numeric, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.record_vendor_payment_outflow(bigint, bigint, numeric, text, text, text) TO authenticated, service_role;

-- 11. public.assign_membership_role:
--     - Reject inactive tenant_roles
--     - Prevent managers from assigning is_admin = true roles (owner or superadmin only)
CREATE OR REPLACE FUNCTION public.assign_membership_role(p_membership_id bigint, p_tenant_role_id bigint)
RETURNS memberships
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
declare
  v_member public.memberships;
  v_role public.tenant_roles;
  v_caller_is_owner boolean := false;
begin
  select * into v_member from public.memberships where id = p_membership_id;
  if v_member.id is null then
    raise exception 'Membership not found';
  end if;

  if not public.user_is_tenant_admin(v_member.tenant_id) then
    raise exception 'Unauthorized';
  end if;

  select * into v_role from public.tenant_roles where id = p_tenant_role_id;
  if v_role.id is null then
    raise exception 'Role not found';
  end if;

  if not coalesce(v_role.is_active, false) then
    raise exception 'Role is inactive';
  end if;

  if v_role.tenant_id <> v_member.tenant_id then
    raise exception 'Role and Membership must belong to the same tenant';
  end if;

  if v_role.scope <> 'app' then
    raise exception 'Role scope must be app for internal memberships';
  end if;

  if coalesce(v_role.is_admin, false) and not public.is_superadmin() then
    select exists (
      select 1
      from public.memberships m
      where m.tenant_id = public.resolve_books_tenant_id(v_member.tenant_id)
        and lower(trim(m.email)) = lower(trim(public.current_user_email()))
        and m.role = 'owner'::public.app_role
        and m.is_active = true
    ) into v_caller_is_owner;

    if not v_caller_is_owner then
      raise exception 'Only tenant owner or superadmin can assign an admin role';
    end if;
  end if;

  update public.memberships
  set
    tenant_role_id = p_tenant_role_id,
    updated_at = now()
  where id = p_membership_id
  returning * into v_member;

  return v_member;
end;
$function$;
