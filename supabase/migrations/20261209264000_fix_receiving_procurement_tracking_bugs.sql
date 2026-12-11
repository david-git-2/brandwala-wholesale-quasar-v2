-- Fix 8 backend bugs uncovered by receiving_procurement_tracking_bug_hunt.sql:
--   T8:  post_stock_movement preserves outcome_id when splitting/merging global_stocks
--   T9:  add_stock_movement_line & post_stock_movement enforce v_stock.tenant_id = v_mov.tenant_id
--   T10: add_stock_movement_line & post_stock_movement validate destination location (active, leaf, same tenant)
--   T11: create_stock_movement, add_stock_movement_line, and stock_movements/lines RLS deny unprivileged viewers
--   T12: add_stock_movement_line & post_stock_movement reject fractional/non-positive quantities
--   T17: set_preorder_demand_vendor_for_document validates p_vendor_id belongs to the tenant
--   T23: generate_shipment_tracking_token & revoke_shipment_tracking_token require books/shipment permission
--   T24: get_shipment_public_status excludes cancelled and archived shipments

CREATE OR REPLACE FUNCTION public.create_stock_movement(
  p_tenant_id bigint,
  p_movement_type public.stock_movement_type,
  p_notes text DEFAULT NULL::text,
  p_reference_type text DEFAULT NULL::text,
  p_reference_id text DEFAULT NULL::text
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
declare
  v_mov public.stock_movements%rowtype;
  v_no text;
begin
  if not (
    public.user_can_manage_books_tenant(p_tenant_id)
    or public.membership_has_module_action(p_tenant_id, 'global_stock', 'edit')
    or (
      coalesce(p_reference_type, '') = 'shop_order'
      and public.can_act_on_stock_movement_context(p_tenant_id, p_reference_type, p_reference_id)
    )
  ) then
    raise exception 'not authorized';
  end if;

  v_no := public.next_stock_movement_number(p_tenant_id, 'stock_movement_manual');

  insert into public.stock_movements (
    tenant_id, movement_no, movement_type, reference_type, reference_id, notes, created_by_email
  ) values (
    p_tenant_id,
    v_no,
    p_movement_type,
    p_reference_type,
    p_reference_id,
    p_notes,
    public.current_user_email()
  )
  returning * into v_mov;

  return jsonb_build_object('movement', to_jsonb(v_mov));
end;
$$;

CREATE OR REPLACE FUNCTION public.add_stock_movement_line(
  p_movement_id bigint,
  p_stock_id bigint,
  p_quantity numeric,
  p_from_location_id bigint DEFAULT NULL::bigint,
  p_to_location_id bigint DEFAULT NULL::bigint,
  p_from_availability public.stock_availability DEFAULT NULL::public.stock_availability,
  p_to_availability public.stock_availability DEFAULT NULL::public.stock_availability,
  p_from_grade_tag_id bigint DEFAULT NULL::bigint,
  p_to_grade_tag_id bigint DEFAULT NULL::bigint
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
declare
  v_mov public.stock_movements%rowtype;
  v_line public.stock_movement_lines%rowtype;
  v_stock_tenant_id bigint;
begin
  select * into v_mov from public.stock_movements where id = p_movement_id for update;
  if not found then
    raise exception 'movement not found';
  end if;
  if v_mov.is_posted then
    raise exception 'movement already posted';
  end if;
  if not (
    public.user_can_manage_books_tenant(v_mov.tenant_id)
    or public.membership_has_module_action(v_mov.tenant_id, 'global_stock', 'edit')
    or (
      coalesce(v_mov.reference_type, '') = 'shop_order'
      and public.can_act_on_stock_movement_context(v_mov.tenant_id, v_mov.reference_type, v_mov.reference_id)
    )
  ) then
    raise exception 'not authorized';
  end if;

  if p_quantity is null or p_quantity <= 0 or p_quantity <> trunc(p_quantity) then
    raise exception 'quantity must be a positive whole number';
  end if;

  if p_stock_id is not null then
    select tenant_id into v_stock_tenant_id
    from public.global_stocks
    where id = p_stock_id;

    if not found then
      raise exception 'stock % not found', p_stock_id;
    end if;

    if v_stock_tenant_id <> v_mov.tenant_id then
      raise exception 'stock % does not belong to movement tenant', p_stock_id;
    end if;
  end if;

  if p_to_location_id is not null then
    if not exists (
      select 1 from public.stock_locations sl
      where sl.id = p_to_location_id
        and sl.tenant_id = v_mov.tenant_id
        and sl.is_active = true
        and public._stock_location_is_leaf(p_to_location_id)
    ) then
      raise exception 'invalid destination location';
    end if;
  end if;

  insert into public.stock_movement_lines (
    movement_id, stock_id, from_location_id, to_location_id,
    from_availability, to_availability, from_grade_tag_id, to_grade_tag_id, quantity
  ) values (
    p_movement_id, p_stock_id, p_from_location_id, p_to_location_id,
    p_from_availability, p_to_availability, p_from_grade_tag_id, p_to_grade_tag_id, p_quantity
  )
  returning * into v_line;

  return jsonb_build_object('line', to_jsonb(v_line));
end;
$$;

CREATE OR REPLACE FUNCTION public.post_stock_movement(
  p_movement_id bigint
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
declare
  v_mov public.stock_movements%rowtype;
  v_line public.stock_movement_lines%rowtype;
  v_stock public.global_stocks%rowtype;
  v_target_stock public.global_stocks%rowtype;
  v_target_avail public.stock_availability;
  v_target_loc bigint;
  v_target_grade bigint;
  v_move_qty int;
  v_new_qty int;
begin
  select * into v_mov
  from public.stock_movements
  where id = p_movement_id
  for update;

  if not found then
    raise exception 'stock movement not found';
  end if;

  if v_mov.is_posted then
    raise exception 'stock movement already posted';
  end if;

  if not (
    public.user_can_manage_books_tenant(v_mov.tenant_id)
    or public.membership_has_module_action(v_mov.tenant_id, 'global_stock', 'edit')
    or (
      coalesce(v_mov.reference_type, '') = 'shop_order'
      and public.can_act_on_stock_movement_context(v_mov.tenant_id, v_mov.reference_type, v_mov.reference_id)
    )
  ) then
    raise exception 'not authorized';
  end if;

  for v_line in
    select * from public.stock_movement_lines where movement_id = p_movement_id
  loop
    if v_line.stock_id is null then
      continue;
    end if;

    if v_line.quantity is null or v_line.quantity <= 0 or v_line.quantity <> trunc(v_line.quantity) then
      raise exception 'invalid movement line quantity %', v_line.quantity;
    end if;

    v_move_qty := v_line.quantity::int;

    select * into v_stock
    from public.global_stocks
    where id = v_line.stock_id
    for update;

    if not found then
      raise exception 'stock % not found for movement line', v_line.stock_id;
    end if;

    if v_stock.tenant_id <> v_mov.tenant_id then
      raise exception 'stock % does not belong to movement tenant', v_line.stock_id;
    end if;

    if v_line.to_location_id is not null then
      if not exists (
        select 1 from public.stock_locations sl
        where sl.id = v_line.to_location_id
          and sl.tenant_id = v_mov.tenant_id
          and sl.is_active = true
          and public._stock_location_is_leaf(v_line.to_location_id)
      ) then
        raise exception 'invalid destination location';
      end if;
    end if;

    case v_mov.movement_type
      when 'adjustment' then
        if v_line.to_availability is not null and v_line.from_availability is null then
          v_new_qty := v_stock.quantity + v_move_qty;
        else
          v_new_qty := v_stock.quantity - v_move_qty;
        end if;

        if v_new_qty < 0 then
          raise exception 'adjustment would make stock % negative', v_line.stock_id;
        end if;

        update public.global_stocks
        set
          quantity = v_new_qty,
          location_id = coalesce(v_line.to_location_id, location_id),
          availability = coalesce(v_line.to_availability, availability),
          grade_tag_id = coalesce(v_line.to_grade_tag_id, grade_tag_id, public.default_stock_grade_tag_id()),
          updated_at = now()
        where id = v_line.stock_id;

      when 'location_transfer', 'availability_transfer', 'grade_change', 'receive_putaway' then
        v_target_avail := coalesce(v_line.to_availability, v_stock.availability);
        v_target_loc := coalesce(v_line.to_location_id, v_stock.location_id);
        v_target_grade := coalesce(v_line.to_grade_tag_id, v_stock.grade_tag_id, public.default_stock_grade_tag_id());

        if v_stock.quantity < v_move_qty then
          raise exception 'insufficient stock quantity on stock % (requested %, available %)',
            v_line.stock_id, v_move_qty, v_stock.quantity;
        end if;

        if v_target_avail = v_stock.availability
           and v_target_loc = v_stock.location_id
           and v_target_grade = coalesce(v_stock.grade_tag_id, public.default_stock_grade_tag_id()) then
          update public.global_stocks
          set updated_at = now()
          where id = v_stock.id;
        else
          select * into v_target_stock
          from public.global_stocks
          where shipment_item_id = v_stock.shipment_item_id
            and outcome_id is not distinct from v_stock.outcome_id
            and availability = v_target_avail
            and location_id = v_target_loc
            and grade_tag_id = v_target_grade
          for update;

          if found then
            update public.global_stocks
            set quantity = quantity + v_move_qty, updated_at = now()
            where id = v_target_stock.id;

            if v_stock.quantity = v_move_qty then
              delete from public.global_stocks where id = v_stock.id;
              update public.stock_movement_lines
              set stock_id = v_target_stock.id
              where id = v_line.id;
            else
              update public.global_stocks
              set quantity = quantity - v_move_qty, updated_at = now()
              where id = v_stock.id;
            end if;
          else
            if v_stock.quantity = v_move_qty then
              update public.global_stocks
              set
                availability = v_target_avail,
                location_id = v_target_loc,
                grade_tag_id = v_target_grade,
                updated_at = now()
              where id = v_stock.id;
            else
              insert into public.global_stocks (
                tenant_id,
                shipment_item_id,
                outcome_id,
                stock_type_id,
                quantity,
                is_usable,
                availability,
                location_id,
                grade_tag_id
              ) values (
                v_stock.tenant_id,
                v_stock.shipment_item_id,
                v_stock.outcome_id,
                v_stock.stock_type_id,
                v_move_qty,
                (v_target_avail = 'sellable'::public.stock_availability),
                v_target_avail,
                v_target_loc,
                v_target_grade
              );

              update public.global_stocks
              set quantity = quantity - v_move_qty, updated_at = now()
              where id = v_stock.id;
            end if;
          end if;
        end if;

      when 'return_inbound' then
        if v_mov.reference_type = 'shipment_return' then
          v_new_qty := v_stock.quantity - v_move_qty;
          if v_new_qty < 0 then
            raise exception 'return would make stock % negative', v_line.stock_id;
          end if;
          if v_new_qty = 0 then
            delete from public.global_stocks where id = v_stock.id;
          else
            update public.global_stocks
            set quantity = v_new_qty, updated_at = now()
            where id = v_stock.id;
          end if;
        else
          v_target_avail := coalesce(v_line.to_availability, 'held'::public.stock_availability);
          v_target_loc := coalesce(
            v_line.to_location_id,
            public.default_returns_stock_location_id(v_stock.tenant_id)
          );
          v_target_grade := coalesce(
            v_line.to_grade_tag_id,
            public.default_stock_grade_tag_id()
          );

          select * into v_target_stock
          from public.global_stocks
          where shipment_item_id = v_stock.shipment_item_id
            and outcome_id is not distinct from v_stock.outcome_id
            and availability = v_target_avail
            and location_id = v_target_loc
            and grade_tag_id = v_target_grade
          for update;

          if found then
            update public.global_stocks
            set quantity = quantity + v_move_qty, updated_at = now()
            where id = v_target_stock.id;
          else
            insert into public.global_stocks (
              tenant_id,
              shipment_item_id,
              outcome_id,
              stock_type_id,
              quantity,
              is_usable,
              availability,
              location_id,
              grade_tag_id
            ) values (
              v_stock.tenant_id,
              v_stock.shipment_item_id,
              v_stock.outcome_id,
              v_stock.stock_type_id,
              v_move_qty,
              (v_target_avail = 'sellable'::public.stock_availability),
              v_target_avail,
              v_target_loc,
              v_target_grade
            );
          end if;
        end if;

      when 'receive_rollback', 'vendor_return', 'issue_outbound' then
        v_new_qty := v_stock.quantity - v_move_qty;
        if v_new_qty < 0 then
          raise exception 'deduct would make stock % negative', v_line.stock_id;
        end if;
        if v_new_qty = 0 then
          delete from public.global_stocks where id = v_stock.id;
        else
          update public.global_stocks
          set quantity = v_new_qty, updated_at = now()
          where id = v_stock.id;
        end if;

      else
        raise exception 'unsupported movement type %', v_mov.movement_type;
    end case;
  end loop;

  update public.stock_movements
  set is_posted = true, posted_at = now(), updated_at = now()
  where id = p_movement_id;

  return jsonb_build_object(
    'movement_id', p_movement_id,
    'is_posted', true,
    'posted_at', now()
  );
end;
$function$;

DROP POLICY IF EXISTS "stock_movements_all" ON public.stock_movements;
CREATE POLICY "stock_movements_all" ON public.stock_movements
  TO authenticated
  USING (
    public.user_can_manage_books_tenant(tenant_id)
    OR public.membership_has_module_action(tenant_id, 'global_stock', 'edit')
  )
  WITH CHECK (
    public.user_can_manage_books_tenant(tenant_id)
    OR public.membership_has_module_action(tenant_id, 'global_stock', 'edit')
  );

DROP POLICY IF EXISTS "stock_movement_lines_all" ON public.stock_movement_lines;
CREATE POLICY "stock_movement_lines_all" ON public.stock_movement_lines
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.stock_movements m
      WHERE m.id = stock_movement_lines.movement_id
        AND (
          public.user_can_manage_books_tenant(m.tenant_id)
          OR public.membership_has_module_action(m.tenant_id, 'global_stock', 'edit')
        )
    )
  )
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.stock_movements m
      WHERE m.id = stock_movement_lines.movement_id
        AND (
          public.user_can_manage_books_tenant(m.tenant_id)
          OR public.membership_has_module_action(m.tenant_id, 'global_stock', 'edit')
        )
    )
  );

CREATE OR REPLACE FUNCTION public.set_preorder_demand_vendor_for_document(
  p_tenant_id bigint,
  p_document_type text,
  p_document_id bigint,
  p_vendor_id bigint
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
declare
  v_doc_type text := lower(trim(coalesce(p_document_type, '')));
  v_is_parent boolean;
  v_allowed boolean := false;
  v_line_tenant_id bigint;
  v_doc_status text;
  v_updated integer := 0;
begin
  if p_tenant_id is null or p_document_id is null then
    raise exception 'tenant_id and document_id are required';
  end if;
  if p_vendor_id is null then
    raise exception 'vendor_id is required';
  end if;

  select (t.parent_id is null) into v_is_parent from public.tenants t where t.id = p_tenant_id;
  if not found then
    raise exception 'tenant not found: %', p_tenant_id;
  end if;

  if v_is_parent then
    v_allowed := public.user_can_manage_books_tenant(p_tenant_id);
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
        and public.user_can_manage_books_tenant(p_tenant_id)
    ) then
      raise exception 'tenant mismatch for demand document';
    end if;
  end if;

  if not exists (
    select 1
    from public.vendors v
    where v.id = p_vendor_id
      and v.tenant_id in (p_tenant_id, v_line_tenant_id, public.resolve_books_tenant_id(v_line_tenant_id))
  ) then
    raise exception 'vendor not found for tenant';
  end if;

  if v_doc_status <> 'procuring' then
    raise exception 'document is not open for vendor updates';
  end if;

  if v_doc_type = 'shop_order' then
    with lines as (
      select
        o.tenant_id,
        oi.id as source_id
      from public.shop_order_items oi
      inner join public.shop_orders o on o.id = oi.order_id
      where o.id = p_document_id
        and o.shop_type_snapshot = 'vendor_catalog'
    ),
    upserted as (
      insert into public.preorder_demand (
        tenant_id,
        source_type,
        source_id,
        vendor_id,
        placed_quantity,
        delivered_quantity,
        stock_picks,
        updated_by_user_id
      )
      select
        l.tenant_id,
        'shop_order_item'::public.preorder_demand_source_type,
        l.source_id,
        p_vendor_id,
        0,
        0,
        '[]'::jsonb,
        auth.uid()
      from lines l
      on conflict (source_type, source_id) do update set
        vendor_id = excluded.vendor_id,
        updated_by_user_id = auth.uid(),
        updated_at = now()
      returning 1
    )
    select count(*)::integer into v_updated from upserted;
  else
    with lines as (
      select
        f.tenant_id,
        pci.id as source_id
      from public.product_based_costing_items pci
      inner join public.product_based_costing_files f on f.id = pci.product_based_costing_file_id
      where f.id = p_document_id
        and f.profile_id is not null
    ),
    upserted as (
      insert into public.preorder_demand (
        tenant_id,
        source_type,
        source_id,
        vendor_id,
        placed_quantity,
        delivered_quantity,
        stock_picks,
        updated_by_user_id
      )
      select
        l.tenant_id,
        'pbc_costing_item'::public.preorder_demand_source_type,
        l.source_id,
        p_vendor_id,
        0,
        0,
        '[]'::jsonb,
        auth.uid()
      from lines l
      on conflict (source_type, source_id) do update set
        vendor_id = excluded.vendor_id,
        updated_by_user_id = auth.uid(),
        updated_at = now()
      returning 1
    )
    select count(*)::integer into v_updated from upserted;
  end if;

  return jsonb_build_object(
    'document_type', v_doc_type,
    'document_id', p_document_id,
    'vendor_id', p_vendor_id,
    'updated_count', v_updated
  );
end;
$$;

CREATE OR REPLACE FUNCTION public.generate_shipment_tracking_token(
  p_shipment_id bigint
) RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
declare
  v_ship public.global_shipments%rowtype;
  v_token text;
begin
  select * into v_ship
  from public.global_shipments
  where id = p_shipment_id
  for update;

  if not found then
    raise exception 'shipment not found';
  end if;

  if not (
    public.user_can_manage_books_tenant(v_ship.tenant_id)
    or public.membership_has_module_action(v_ship.tenant_id, 'global_shipment', 'edit')
  ) then
    raise exception 'not authorized';
  end if;

  v_token := replace(gen_random_uuid()::text, '-', '');

  update public.global_shipments
  set public_tracking_token = v_token, updated_at = now()
  where id = p_shipment_id;

  return v_token;
end;
$$;

CREATE OR REPLACE FUNCTION public.revoke_shipment_tracking_token(
  p_shipment_id bigint
) RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
declare
  v_ship public.global_shipments%rowtype;
begin
  select * into v_ship
  from public.global_shipments
  where id = p_shipment_id
  for update;

  if not found then
    raise exception 'shipment not found';
  end if;

  if not (
    public.user_can_manage_books_tenant(v_ship.tenant_id)
    or public.membership_has_module_action(v_ship.tenant_id, 'global_shipment', 'edit')
  ) then
    raise exception 'not authorized';
  end if;

  update public.global_shipments
  set public_tracking_token = null, updated_at = now()
  where id = p_shipment_id;
end;
$$;

CREATE OR REPLACE FUNCTION public.get_shipment_public_status(
  p_token text
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
declare
  v_ship public.global_shipments%rowtype;
  v_progress_tag jsonb := null;
  v_progress_list jsonb := '[]'::jsonb;
  v_flow jsonb := null;
  v_tag public.tags%rowtype;
begin
  if p_token is null or trim(p_token) = '' then
    return null;
  end if;

  select * into v_ship
  from public.global_shipments
  where public_tracking_token = p_token
    and status <> 'cancelled'
    and coalesce(is_archived, false) = false
  limit 1;

  if not found then
    return null;
  end if;

  select jsonb_build_object(
    'id', f.id,
    'name', f.name,
    'slug', f.slug,
    'is_default', f.is_default
  )
  into v_flow
  from public.shipment_progress_flows f
  where f.id = v_ship.progress_flow_id;

  if v_ship.progress_tag_id is not null then
    select * into v_tag
    from public.tags
    where id = v_ship.progress_tag_id
      and is_active = true
    limit 1;

    if found then
      v_progress_tag := jsonb_build_object(
        'id', v_tag.id,
        'name', v_tag.name,
        'color', v_tag.color,
        'sort_order', v_tag.sort_order
      );
    end if;
  end if;

  select coalesce(
    jsonb_agg(
      jsonb_build_object(
        'id', t.id,
        'name', t.name,
        'color', t.color,
        'sort_order', s.sort_order
      )
      order by s.sort_order asc
    ),
    '[]'::jsonb
  )
  into v_progress_list
  from public.shipment_progress_flow_stages s
  join public.tags t on t.id = s.tag_id
  where s.flow_id = v_ship.progress_flow_id
    and t.is_active = true;

  return jsonb_build_object(
    'id', v_ship.id,
    'name', v_ship.name,
    'status', v_ship.status,
    'progress_flow', v_flow,
    'progress_tag', v_progress_tag,
    'progress_tags', v_progress_list,
    'updated_at', v_ship.updated_at
  );
end;
$$;
