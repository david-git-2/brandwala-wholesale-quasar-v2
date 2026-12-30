-- Support scanning & searching warehouse stock by Option 1 Stock Lot SKU (e.g. S104-P552-BDM-891)
-- and bin location code (stock_locations.code) across warehouse stock list RPCs.

CREATE OR REPLACE FUNCTION "public"."parse_global_stock_sku_id"("p_sku" "text") RETURNS bigint
    LANGUAGE "plpgsql" IMMUTABLE
    SET "search_path" TO 'public'
    AS $$
declare
  v_clean text := upper(trim(coalesce(p_sku, '')));
  v_match text[];
  v_id bigint;
begin
  if v_clean = '' then
    return null;
  end if;

  v_match := regexp_match(v_clean, '^S[0-9]+-[PIX][0-9]+-[A-Z0-9]{1,8}-([0-9]+)$');
  if v_match is null then
    return null;
  end if;

  begin
    v_id := v_match[1]::bigint;
  exception when others then
    return null;
  end;

  if v_id <= 0 then
    return null;
  end if;

  return v_id;
end;
$$;

ALTER FUNCTION "public"."parse_global_stock_sku_id"("p_sku" "text") OWNER TO "postgres";
GRANT ALL ON FUNCTION "public"."parse_global_stock_sku_id"("p_sku" "text") TO "anon";
GRANT ALL ON FUNCTION "public"."parse_global_stock_sku_id"("p_sku" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."parse_global_stock_sku_id"("p_sku" "text") TO "service_role";


CREATE OR REPLACE FUNCTION "public"."list_global_stocks_cursor"(
  "p_tenant_id" bigint,
  "p_limit" integer DEFAULT 20,
  "p_cursor_id" bigint DEFAULT NULL::bigint,
  "p_search" "text" DEFAULT NULL::"text",
  "p_stock_type_id" bigint DEFAULT NULL::bigint,
  "p_is_sellable" boolean DEFAULT NULL::boolean,
  "p_shipment_status" "text" DEFAULT NULL::"text",
  "p_hide_zero_stock" boolean DEFAULT true,
  "p_location_id" bigint DEFAULT NULL::bigint,
  "p_availability" "public"."stock_availability" DEFAULT NULL::"public"."stock_availability",
  "p_shipment_id" bigint DEFAULT NULL::bigint,
  "p_include_total" boolean DEFAULT false,
  "p_grade_tag_id" bigint DEFAULT NULL::bigint,
  "p_group_by" "text" DEFAULT NULL::"text",
  "p_group_key" "text" DEFAULT NULL::"text"
) RETURNS "jsonb"
    LANGUAGE "plpgsql" STABLE SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
  v_limit integer := greatest(1, least(coalesce(p_limit, 20), 100));
  v_fetch integer := v_limit + 1;
  v_data jsonb := '[]'::jsonb;
  v_n integer := 0;
  v_has_more boolean := false;
  v_next_cursor jsonb := null;
  v_last_id bigint;
  v_total bigint := null;
  v_search text := nullif(trim(coalesce(p_search, '')), '');
  v_search_stock_id bigint := public.parse_global_stock_sku_id(p_search);
begin
  if not public._can_view_parent_warehouse_stock(p_tenant_id) then
    raise exception 'not allowed';
  end if;

  if coalesce(p_include_total, false) and p_cursor_id is null then
    select count(*)
    into v_total
    from public.global_stocks gs
    inner join public.global_shipment_items gsi on gsi.id = gs.shipment_item_id
    inner join public.global_shipments gship on gship.id = gsi.shipment_id
    left join public.stock_locations sl on sl.id = gs.location_id
    left join public.tags tg on tg.id = gs.grade_tag_id
    where gs.tenant_id = p_tenant_id
      and gs.is_archived = false
      and (p_stock_type_id is null or gs.stock_type_id = p_stock_type_id)
      and (
        p_is_sellable is null
        or (p_is_sellable = true and gs.availability = 'sellable'::public.stock_availability)
        or (p_is_sellable = false and gs.availability <> 'sellable'::public.stock_availability)
      )
      and (p_shipment_status is null or p_shipment_status = '' or p_shipment_status = '__all__' or gship.status = p_shipment_status)
      and (not coalesce(p_hide_zero_stock, true) or gs.quantity > 0)
      and public.stock_location_matches_filter(gs.location_id, p_location_id)
      and (p_availability is null or gs.availability = p_availability)
      and (p_shipment_id is null or gsi.shipment_id = p_shipment_id)
      and (p_grade_tag_id is null or gs.grade_tag_id = p_grade_tag_id)
      and (
        v_search is null or (
          (v_search_stock_id is not null and gs.id = v_search_stock_id)
          or gsi.name ilike '%' || v_search || '%'
          or gsi.product_code ilike '%' || v_search || '%'
          or gsi.barcode ilike '%' || v_search || '%'
          or gship.name ilike '%' || v_search || '%'
          or sl.code ilike '%' || v_search || '%'
          or public.format_global_stock_sku(
            gs.id, gsi.shipment_id, gsi.product_id, gs.shipment_item_id, tg.slug, tg.name, gs.grade_tag_id
          ) ilike '%' || v_search || '%'
        )
      )
      and (
        p_group_by is null or p_group_key is null or p_group_key = ''
        or case p_group_by
          when 'shipment' then gsi.shipment_id::text = p_group_key
          when 'product' then coalesce(nullif(trim(gsi.product_code), ''), 'si:' || gsi.id::text) = p_group_key
          when 'location' then gs.location_id::text = p_group_key
          when 'grade' then coalesce(gs.grade_tag_id::text, '') = p_group_key
          when 'availability' then gs.availability::text = p_group_key
          else true
        end
      );
  end if;

  select coalesce(jsonb_agg(row_to_json(r)), '[]'::jsonb)
  into v_data
  from (
    select
      gs.id,
      gs.tenant_id,
      gs.shipment_item_id,
      gsi.product_id,
      gs.stock_type_id,
      gs.quantity,
      gs.is_usable,
      gs.availability,
      gs.location_id,
      gs.grade_tag_id,
      gs.outcome_id,
      sl.name as location_name,
      sl.code as location_code,
      tg.name as grade_name,
      tg.slug as grade_slug,
      public.format_global_stock_sku(
        gs.id, gsi.shipment_id, gsi.product_id, gs.shipment_item_id, tg.slug, tg.name, gs.grade_tag_id
      ) as stock_sku,
      o.kind as outcome_kind,
      o.reason as outcome_reason,
      gsi.shipment_id,
      gsi.ordered_quantity,
      gsi.name as item_name,
      gsi.product_code,
      gsi.barcode,
      gsi.image_url,
      gsi.purchase_price,
      gsi.product_weight,
      gsi.package_weight,
      gsi.landed_cost_bdt,
      coalesce(gsi.landed_cost_bdt, public.calculate_landed_unit_cost(gsi.id)) as resolved_landed_cost_bdt,
      gship.name as shipment_name,
      gship.type as shipment_type,
      gship.status as shipment_status,
      gship.received_weight,
      coalesce(gst.description, gs.availability::text) as stock_type_description,
      (gs.availability = 'sellable'::public.stock_availability) as is_sellable,
      public.global_stock_atp_qty(gs.id) as available_atp
    from public.global_stocks gs
    inner join public.global_shipment_items gsi on gsi.id = gs.shipment_item_id
    inner join public.global_shipments gship on gship.id = gsi.shipment_id
    left join public.global_stock_types gst on gst.id = gs.stock_type_id
    left join public.stock_locations sl on sl.id = gs.location_id
    left join public.tags tg on tg.id = gs.grade_tag_id
    left join public.global_shipment_item_outcomes o on o.id = gs.outcome_id
    where gs.tenant_id = p_tenant_id
      and gs.is_archived = false
      and (p_stock_type_id is null or gs.stock_type_id = p_stock_type_id)
      and (
        p_is_sellable is null
        or (p_is_sellable = true and gs.availability = 'sellable'::public.stock_availability)
        or (p_is_sellable = false and gs.availability <> 'sellable'::public.stock_availability)
      )
      and (p_shipment_status is null or p_shipment_status = '' or p_shipment_status = '__all__' or gship.status = p_shipment_status)
      and (not coalesce(p_hide_zero_stock, true) or gs.quantity > 0)
      and public.stock_location_matches_filter(gs.location_id, p_location_id)
      and (p_availability is null or gs.availability = p_availability)
      and (p_shipment_id is null or gsi.shipment_id = p_shipment_id)
      and (p_grade_tag_id is null or gs.grade_tag_id = p_grade_tag_id)
      and (
        v_search is null or (
          (v_search_stock_id is not null and gs.id = v_search_stock_id)
          or gsi.name ilike '%' || v_search || '%'
          or gsi.product_code ilike '%' || v_search || '%'
          or gsi.barcode ilike '%' || v_search || '%'
          or gship.name ilike '%' || v_search || '%'
          or sl.code ilike '%' || v_search || '%'
          or public.format_global_stock_sku(
            gs.id, gsi.shipment_id, gsi.product_id, gs.shipment_item_id, tg.slug, tg.name, gs.grade_tag_id
          ) ilike '%' || v_search || '%'
        )
      )
      and (
        p_group_by is null or p_group_key is null or p_group_key = ''
        or case p_group_by
          when 'shipment' then gsi.shipment_id::text = p_group_key
          when 'product' then coalesce(nullif(trim(gsi.product_code), ''), 'si:' || gsi.id::text) = p_group_key
          when 'location' then gs.location_id::text = p_group_key
          when 'grade' then coalesce(gs.grade_tag_id::text, '') = p_group_key
          when 'availability' then gs.availability::text = p_group_key
          else true
        end
      )
      and (p_cursor_id is null or gs.id < p_cursor_id)
    order by gs.id desc
    limit v_fetch
  ) r;

  v_n := coalesce(jsonb_array_length(v_data), 0);

  if v_n > v_limit then
    v_has_more := true;
    v_data := (
      select coalesce(jsonb_agg(elem), '[]'::jsonb)
      from (
        select elem
        from jsonb_array_elements(v_data) with ordinality as t(elem, ord)
        where ord <= v_limit
      ) s
    );
  end if;

  if coalesce(jsonb_array_length(v_data), 0) > 0 then
    v_last_id := (v_data->(jsonb_array_length(v_data) - 1)->>'id')::bigint;
    if v_has_more then
      v_next_cursor := jsonb_build_object('id', v_last_id);
    end if;
  end if;

  return jsonb_build_object(
    'data', v_data,
    'meta', jsonb_build_object(
      'has_more', v_has_more,
      'next_cursor', v_next_cursor,
      'total', v_total
    )
  );
end;
$$;


CREATE OR REPLACE FUNCTION "public"."list_global_stocks_groups"(
  "p_tenant_id" bigint,
  "p_group_by" "text",
  "p_limit" integer DEFAULT 50,
  "p_offset" integer DEFAULT 0,
  "p_search" "text" DEFAULT NULL::"text",
  "p_stock_type_id" bigint DEFAULT NULL::bigint,
  "p_is_sellable" boolean DEFAULT NULL::boolean,
  "p_shipment_status" "text" DEFAULT NULL::"text",
  "p_hide_zero_stock" boolean DEFAULT true,
  "p_location_id" bigint DEFAULT NULL::bigint,
  "p_availability" "public"."stock_availability" DEFAULT NULL::"public"."stock_availability",
  "p_shipment_id" bigint DEFAULT NULL::bigint,
  "p_grade_tag_id" bigint DEFAULT NULL::bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql" STABLE SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
  v_limit integer := greatest(1, least(coalesce(p_limit, 50), 200));
  v_offset integer := greatest(coalesce(p_offset, 0), 0);
  v_groups jsonb;
  v_total bigint;
  v_has_more boolean;
  v_search text := nullif(trim(coalesce(p_search, '')), '');
  v_search_stock_id bigint := public.parse_global_stock_sku_id(p_search);
begin
  if not public._can_view_parent_warehouse_stock(p_tenant_id) then
    raise exception 'not allowed';
  end if;

  if p_group_by is null or p_group_by not in ('shipment', 'product', 'location', 'grade', 'availability') then
    raise exception 'invalid p_group_by';
  end if;

  with filtered as (
    select
      gs.id,
      gs.quantity,
      gs.availability,
      gs.location_id,
      gs.grade_tag_id,
      gsi.id as shipment_item_id,
      gsi.shipment_id,
      gsi.name as item_name,
      gsi.product_code,
      gship.name as shipment_name,
      sl.name as location_name,
      tg.name as grade_name
    from public.global_stocks gs
    inner join public.global_shipment_items gsi on gsi.id = gs.shipment_item_id
    inner join public.global_shipments gship on gship.id = gsi.shipment_id
    left join public.stock_locations sl on sl.id = gs.location_id
    left join public.tags tg on tg.id = gs.grade_tag_id
    where gs.tenant_id = p_tenant_id
      and gs.is_archived = false
      and (p_stock_type_id is null or gs.stock_type_id = p_stock_type_id)
      and (
        p_is_sellable is null
        or (p_is_sellable = true and gs.availability = 'sellable'::public.stock_availability)
        or (p_is_sellable = false and gs.availability <> 'sellable'::public.stock_availability)
      )
      and (p_shipment_status is null or p_shipment_status = '' or p_shipment_status = '__all__' or gship.status = p_shipment_status)
      and (not coalesce(p_hide_zero_stock, true) or gs.quantity > 0)
      and public.stock_location_matches_filter(gs.location_id, p_location_id)
      and (p_availability is null or gs.availability = p_availability)
      and (p_shipment_id is null or gsi.shipment_id = p_shipment_id)
      and (p_grade_tag_id is null or gs.grade_tag_id = p_grade_tag_id)
      and (
        v_search is null or (
          (v_search_stock_id is not null and gs.id = v_search_stock_id)
          or gsi.name ilike '%' || v_search || '%'
          or gsi.product_code ilike '%' || v_search || '%'
          or gsi.barcode ilike '%' || v_search || '%'
          or gship.name ilike '%' || v_search || '%'
          or sl.code ilike '%' || v_search || '%'
          or public.format_global_stock_sku(
            gs.id, gsi.shipment_id, gsi.product_id, gs.shipment_item_id, tg.slug, tg.name, gs.grade_tag_id
          ) ilike '%' || v_search || '%'
        )
      )
  ),
  keyed as (
    select
      case p_group_by
        when 'shipment' then f.shipment_id::text
        when 'product' then coalesce(nullif(trim(f.product_code), ''), 'si:' || f.shipment_item_id::text)
        when 'location' then coalesce(f.location_id::text, '')
        when 'grade' then coalesce(f.grade_tag_id::text, '')
        when 'availability' then f.availability::text
      end as key,
      case p_group_by
        when 'shipment' then coalesce(f.shipment_name, 'Shipment')
        when 'product' then coalesce(nullif(trim(f.product_code), ''), f.item_name, 'Product')
        when 'location' then coalesce(f.location_name, 'No location')
        when 'grade' then coalesce(f.grade_name, 'Standard')
        when 'availability' then initcap(f.availability::text)
      end as label,
      f.quantity
    from filtered f
  ),
  agg as (
    select
      k.key,
      max(k.label) as label,
      sum(k.quantity)::bigint as quantity,
      count(*)::bigint as lot_count
    from keyed k
    group by k.key
  ),
  counted as (
    select count(*)::bigint as total from agg
  ),
  paged as (
    select *
    from agg
    order by quantity desc, label asc
    limit v_limit + 1
    offset v_offset
  ),
  sliced as (
    select
      key,
      label,
      quantity,
      lot_count,
      row_number() over () as rn
    from paged
  )
  select
    coalesce(
      (select jsonb_agg(jsonb_build_object(
        'key', s.key,
        'label', s.label,
        'quantity', s.quantity,
        'lot_count', s.lot_count
      )) from sliced s where s.rn <= v_limit),
      '[]'::jsonb
    ),
    (select total from counted),
    exists (select 1 from sliced where rn > v_limit)
  into v_groups, v_total, v_has_more;

  return jsonb_build_object(
    'groups', v_groups,
    'meta', jsonb_build_object(
      'total', coalesce(v_total, 0),
      'has_more', coalesce(v_has_more, false)
    )
  );
end;
$$;


CREATE OR REPLACE FUNCTION "public"."list_global_stocks_paginated"(
  "p_tenant_id" bigint,
  "p_page" integer DEFAULT 1,
  "p_page_size" integer DEFAULT 20,
  "p_search" "text" DEFAULT NULL::"text",
  "p_stock_type_id" bigint DEFAULT NULL::bigint,
  "p_is_sellable" boolean DEFAULT NULL::boolean,
  "p_shipment_status" "text" DEFAULT NULL::"text",
  "p_hide_zero_stock" boolean DEFAULT true,
  "p_location_id" bigint DEFAULT NULL::bigint,
  "p_availability" "public"."stock_availability" DEFAULT NULL::"public"."stock_availability",
  "p_shipment_id" bigint DEFAULT NULL::bigint,
  "p_grade_tag_id" bigint DEFAULT NULL::bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql" STABLE SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
  v_total_count bigint;
  v_data jsonb;
  v_total_pages integer;
  v_search text := nullif(trim(coalesce(p_search, '')), '');
  v_search_stock_id bigint := public.parse_global_stock_sku_id(p_search);
begin
  if not public._can_view_parent_warehouse_stock(p_tenant_id) then
    raise exception 'not allowed';
  end if;

  select count(*)
  into v_total_count
  from public.global_stocks gs
  inner join public.global_shipment_items gsi on gsi.id = gs.shipment_item_id
  inner join public.global_shipments gship on gship.id = gsi.shipment_id
  left join public.global_stock_types gst on gst.id = gs.stock_type_id
  left join public.stock_locations sl on sl.id = gs.location_id
  left join public.tags tg on tg.id = gs.grade_tag_id
  where gs.tenant_id = p_tenant_id
    and gs.is_archived = false
    and (p_stock_type_id is null or gs.stock_type_id = p_stock_type_id)
    and (
      p_is_sellable is null
      or (p_is_sellable = true and gs.availability = 'sellable'::public.stock_availability)
      or (p_is_sellable = false and gs.availability <> 'sellable'::public.stock_availability)
    )
    and (p_shipment_status is null or p_shipment_status = '' or p_shipment_status = '__all__' or gship.status = p_shipment_status)
    and (not coalesce(p_hide_zero_stock, true) or gs.quantity > 0)
    and public.stock_location_matches_filter(gs.location_id, p_location_id)
    and (p_availability is null or gs.availability = p_availability)
    and (p_shipment_id is null or gsi.shipment_id = p_shipment_id)
    and (p_grade_tag_id is null or gs.grade_tag_id = p_grade_tag_id)
    and (
      v_search is null or (
        (v_search_stock_id is not null and gs.id = v_search_stock_id)
        or gsi.name ilike '%' || v_search || '%'
        or gsi.product_code ilike '%' || v_search || '%'
        or gsi.barcode ilike '%' || v_search || '%'
        or gship.name ilike '%' || v_search || '%'
        or sl.code ilike '%' || v_search || '%'
        or public.format_global_stock_sku(
          gs.id, gsi.shipment_id, gsi.product_id, gs.shipment_item_id, tg.slug, tg.name, gs.grade_tag_id
        ) ilike '%' || v_search || '%'
      )
    );

  select coalesce(jsonb_agg(row_to_json(r)), '[]'::jsonb)
  into v_data
  from (
    select
      gs.id,
      gs.tenant_id,
      gs.shipment_item_id,
      gsi.product_id,
      gs.stock_type_id,
      gs.quantity,
      gs.is_usable,
      gs.availability,
      gs.location_id,
      gs.grade_tag_id,
      gs.outcome_id,
      sl.name as location_name,
      sl.code as location_code,
      tg.name as grade_name,
      tg.slug as grade_slug,
      public.format_global_stock_sku(
        gs.id, gsi.shipment_id, gsi.product_id, gs.shipment_item_id, tg.slug, tg.name, gs.grade_tag_id
      ) as stock_sku,
      o.kind as outcome_kind,
      o.reason as outcome_reason,
      gsi.shipment_id,
      gsi.ordered_quantity,
      gsi.name as item_name,
      gsi.product_code,
      gsi.barcode,
      gsi.image_url,
      gsi.purchase_price,
      gsi.product_weight,
      gsi.package_weight,
      gsi.landed_cost_bdt,
      coalesce(gsi.landed_cost_bdt, public.calculate_landed_unit_cost(gsi.id)) as resolved_landed_cost_bdt,
      gship.name as shipment_name,
      gship.type as shipment_type,
      gship.status as shipment_status,
      gship.received_weight,
      coalesce(gst.description, gs.availability::text) as stock_type_description,
      (gs.availability = 'sellable'::public.stock_availability) as is_sellable,
      public.global_stock_atp_qty(gs.id) as available_atp
    from public.global_stocks gs
    inner join public.global_shipment_items gsi on gsi.id = gs.shipment_item_id
    inner join public.global_shipments gship on gship.id = gsi.shipment_id
    left join public.global_stock_types gst on gst.id = gs.stock_type_id
    left join public.stock_locations sl on sl.id = gs.location_id
    left join public.tags tg on tg.id = gs.grade_tag_id
    left join public.global_shipment_item_outcomes o on o.id = gs.outcome_id
    where gs.tenant_id = p_tenant_id
      and gs.is_archived = false
      and (p_stock_type_id is null or gs.stock_type_id = p_stock_type_id)
      and (
        p_is_sellable is null
        or (p_is_sellable = true and gs.availability = 'sellable'::public.stock_availability)
        or (p_is_sellable = false and gs.availability <> 'sellable'::public.stock_availability)
      )
      and (p_shipment_status is null or p_shipment_status = '' or p_shipment_status = '__all__' or gship.status = p_shipment_status)
      and (not coalesce(p_hide_zero_stock, true) or gs.quantity > 0)
      and public.stock_location_matches_filter(gs.location_id, p_location_id)
      and (p_availability is null or gs.availability = p_availability)
      and (p_shipment_id is null or gsi.shipment_id = p_shipment_id)
      and (p_grade_tag_id is null or gs.grade_tag_id = p_grade_tag_id)
      and (
        v_search is null or (
          (v_search_stock_id is not null and gs.id = v_search_stock_id)
          or gsi.name ilike '%' || v_search || '%'
          or gsi.product_code ilike '%' || v_search || '%'
          or gsi.barcode ilike '%' || v_search || '%'
          or gship.name ilike '%' || v_search || '%'
          or sl.code ilike '%' || v_search || '%'
          or public.format_global_stock_sku(
            gs.id, gsi.shipment_id, gsi.product_id, gs.shipment_item_id, tg.slug, tg.name, gs.grade_tag_id
          ) ilike '%' || v_search || '%'
        )
      )
    order by gs.id desc
    limit p_page_size
    offset (greatest(coalesce(p_page, 1), 1) - 1) * p_page_size
  ) r;

  if v_total_count = 0 then
    v_total_pages := 0;
  else
    v_total_pages := ceil(v_total_count::float / p_page_size)::integer;
  end if;

  return jsonb_build_object(
    'data', v_data,
    'meta', jsonb_build_object(
      'total', v_total_count,
      'page', greatest(coalesce(p_page, 1), 1),
      'page_size', p_page_size,
      'total_pages', v_total_pages
    )
  );
end;
$$;
