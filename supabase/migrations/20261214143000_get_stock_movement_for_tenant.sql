-- Load a stock movement only when it belongs to the caller's company.

CREATE OR REPLACE FUNCTION "public"."get_stock_movement_for_tenant"("p_tenant_id" bigint, "p_movement_id" bigint) RETURNS "jsonb"
    LANGUAGE "plpgsql" STABLE SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
  v_movement public.stock_movements%rowtype;
  v_lines jsonb;
begin
  if p_tenant_id is null or p_movement_id is null then
    raise exception 'movement not found';
  end if;

  if not public.has_active_tenant_membership(p_tenant_id)
     and not public.is_superadmin() then
    raise exception 'not authorized';
  end if;

  select * into v_movement
  from public.stock_movements m
  where m.id = p_movement_id
    and m.tenant_id = p_tenant_id;

  if not found then
    raise exception 'movement not found';
  end if;

  select coalesce(jsonb_agg(line_json order by line_id), '[]'::jsonb)
  into v_lines
  from (
    select
      l.id as line_id,
      jsonb_build_object(
        'id', l.id,
        'movement_id', l.movement_id,
        'stock_id', l.stock_id,
        'quantity', l.quantity,
        'from_location_id', l.from_location_id,
        'to_location_id', l.to_location_id,
        'from_availability', l.from_availability,
        'to_availability', l.to_availability,
        'stock_label', coalesce(
          nullif(btrim(gsi.name), '') || case
            when nullif(btrim(gsi.product_code), '') is not null then ' (' || btrim(gsi.product_code) || ')'
            else ''
          end,
          case when l.stock_id is not null then 'Stock #' || l.stock_id::text else null end
        ),
        'from_location_label', coalesce(fl.name, fl.code),
        'to_location_label', coalesce(tl.name, tl.code)
      ) as line_json
    from public.stock_movement_lines l
    left join public.global_stocks gs on gs.id = l.stock_id
    left join public.global_shipment_items gsi on gsi.id = gs.shipment_item_id
    left join public.stock_locations fl on fl.id = l.from_location_id
    left join public.stock_locations tl on tl.id = l.to_location_id
    where l.movement_id = v_movement.id
  ) lines;

  return jsonb_build_object('movement', to_jsonb(v_movement), 'lines', v_lines);
end;
$$;

REVOKE ALL ON FUNCTION public.get_stock_movement_for_tenant(bigint, bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_stock_movement_for_tenant(bigint, bigint) TO authenticated, service_role;
