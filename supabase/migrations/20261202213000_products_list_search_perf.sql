-- Product list search: sargable name/brand ILIKE (GIN) instead of per-row unnest.
-- Storefront admin listings: has_more + limit+1, no COUNT(*) of all filtered rows.

CREATE OR REPLACE FUNCTION "public"."list_products_paginated"("p_tenant_id" bigint DEFAULT NULL::bigint, "p_search" "text" DEFAULT NULL::"text", "p_search_field" "text" DEFAULT 'name'::"text", "p_category" "text" DEFAULT NULL::"text", "p_brand" "text" DEFAULT NULL::"text", "p_vendor_code" "text" DEFAULT NULL::"text", "p_market_code" "text" DEFAULT NULL::"text", "p_is_available" boolean DEFAULT NULL::boolean, "p_sort_dir" "text" DEFAULT 'asc'::"text", "p_limit" integer DEFAULT 20, "p_cursor_name" "text" DEFAULT NULL::"text", "p_cursor_id" bigint DEFAULT NULL::bigint) RETURNS "jsonb"
    LANGUAGE "plpgsql" STABLE SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $_$
declare
  v_limit integer;
  v_sort_dir text;
  v_search_field text;
  v_scope_tenant_id bigint;
  v_rows jsonb;
  v_n integer;
  v_has_more boolean := false;
  v_next_cursor jsonb := null;
  v_last_name text;
  v_last_id bigint;
  v_tokens text[] := '{}'::text[];
  v_cursor_name text;
begin
  if p_tenant_id is not null and not public.user_can_access_tenant_fetch(p_tenant_id) then
    raise exception 'not allowed';
  end if;

  v_scope_tenant_id := case
    when p_tenant_id is null then null
    else public.resolve_books_tenant_id(p_tenant_id)
  end;

  v_limit := greatest(1, least(coalesce(p_limit, 20), 200));

  v_sort_dir := lower(trim(coalesce(p_sort_dir, 'asc')));
  if v_sort_dir not in ('asc', 'desc') then
    v_sort_dir := 'asc';
  end if;

  v_search_field := lower(trim(coalesce(p_search_field, 'name')));
  if v_search_field not in ('name', 'barcode', 'product_code', 'id') then
    v_search_field := 'name';
  end if;

  if v_search_field = 'name' and p_search is not null and trim(p_search) <> '' then
    select coalesce(array_agg(tok), '{}'::text[])
    into v_tokens
    from unnest(regexp_split_to_array(trim(p_search), E'[^[:alnum:]]+')) as tok
    where tok <> ''
      and length(tok) >= 2
      and lower(tok) not in ('a', 'an', 'the', 'and', 'or', 'of', 'for', 'to', 'in', 'on');

    if cardinality(v_tokens) = 0 then
      v_tokens := array[trim(p_search)];
    end if;

    if cardinality(v_tokens) > 5 then
      v_tokens := v_tokens[1:5];
    end if;
  end if;

  v_cursor_name := coalesce(p_cursor_name, '');

  if v_sort_dir = 'asc' then
    select coalesce(jsonb_agg(to_jsonb(q) ORDER BY q._sort_name ASC, q.id ASC), '[]'::jsonb)
    into v_rows
    from (
      select
        p.*,
        coalesce(p.name, '') as _sort_name
      from public.products p
      where
        (v_scope_tenant_id is null or p.tenant_id = v_scope_tenant_id)
        and (p_search is null or trim(p_search) = '' or (
          (v_search_field = 'name' and (
            cardinality(v_tokens) = 0
            or (
              (p.name ilike ('%' || v_tokens[1] || '%') or p.brand ilike ('%' || v_tokens[1] || '%'))
              and (cardinality(v_tokens) < 2 or p.name ilike ('%' || v_tokens[2] || '%') or p.brand ilike ('%' || v_tokens[2] || '%'))
              and (cardinality(v_tokens) < 3 or p.name ilike ('%' || v_tokens[3] || '%') or p.brand ilike ('%' || v_tokens[3] || '%'))
              and (cardinality(v_tokens) < 4 or p.name ilike ('%' || v_tokens[4] || '%') or p.brand ilike ('%' || v_tokens[4] || '%'))
              and (cardinality(v_tokens) < 5 or p.name ilike ('%' || v_tokens[5] || '%') or p.brand ilike ('%' || v_tokens[5] || '%'))
            )
          ))
          or (v_search_field = 'barcode' and p.barcode ilike ('%' || trim(p_search) || '%'))
          or (v_search_field = 'product_code' and p.product_code ilike ('%' || trim(p_search) || '%'))
          or (v_search_field = 'id' and trim(p_search) ~ '^[0-9]+$' and p.id = trim(p_search)::bigint)
        ))
        and (p_category is null or trim(p_category) = '' or lower(coalesce(p.category, '')) = lower(trim(p_category)))
        and (p_brand is null or trim(p_brand) = '' or lower(coalesce(p.brand, '')) = lower(trim(p_brand)))
        and (p_vendor_code is null or trim(p_vendor_code) = '' or upper(coalesce(p.vendor_code, '')) = upper(trim(p_vendor_code)))
        and (p_market_code is null or trim(p_market_code) = '' or upper(coalesce(p.market_code, '')) = upper(trim(p_market_code)))
        and (p_is_available is null or p.is_available = p_is_available)
        and (
          p_cursor_id is null
          or (coalesce(p.name, ''), p.id) > (v_cursor_name, p_cursor_id)
        )
      order by coalesce(p.name, '') asc, p.id asc
      limit v_limit + 1
    ) q;
  else
    select coalesce(jsonb_agg(to_jsonb(q) ORDER BY q._sort_name DESC, q.id DESC), '[]'::jsonb)
    into v_rows
    from (
      select
        p.*,
        coalesce(p.name, '') as _sort_name
      from public.products p
      where
        (v_scope_tenant_id is null or p.tenant_id = v_scope_tenant_id)
        and (p_search is null or trim(p_search) = '' or (
          (v_search_field = 'name' and (
            cardinality(v_tokens) = 0
            or (
              (p.name ilike ('%' || v_tokens[1] || '%') or p.brand ilike ('%' || v_tokens[1] || '%'))
              and (cardinality(v_tokens) < 2 or p.name ilike ('%' || v_tokens[2] || '%') or p.brand ilike ('%' || v_tokens[2] || '%'))
              and (cardinality(v_tokens) < 3 or p.name ilike ('%' || v_tokens[3] || '%') or p.brand ilike ('%' || v_tokens[3] || '%'))
              and (cardinality(v_tokens) < 4 or p.name ilike ('%' || v_tokens[4] || '%') or p.brand ilike ('%' || v_tokens[4] || '%'))
              and (cardinality(v_tokens) < 5 or p.name ilike ('%' || v_tokens[5] || '%') or p.brand ilike ('%' || v_tokens[5] || '%'))
            )
          ))
          or (v_search_field = 'barcode' and p.barcode ilike ('%' || trim(p_search) || '%'))
          or (v_search_field = 'product_code' and p.product_code ilike ('%' || trim(p_search) || '%'))
          or (v_search_field = 'id' and trim(p_search) ~ '^[0-9]+$' and p.id = trim(p_search)::bigint)
        ))
        and (p_category is null or trim(p_category) = '' or lower(coalesce(p.category, '')) = lower(trim(p_category)))
        and (p_brand is null or trim(p_brand) = '' or lower(coalesce(p.brand, '')) = lower(trim(p_brand)))
        and (p_vendor_code is null or trim(p_vendor_code) = '' or upper(coalesce(p.vendor_code, '')) = upper(trim(p_vendor_code)))
        and (p_market_code is null or trim(p_market_code) = '' or upper(coalesce(p.market_code, '')) = upper(trim(p_market_code)))
        and (p_is_available is null or p.is_available = p_is_available)
        and (
          p_cursor_id is null
          or (coalesce(p.name, ''), p.id) < (v_cursor_name, p_cursor_id)
        )
      order by coalesce(p.name, '') desc, p.id desc
      limit v_limit + 1
    ) q;
  end if;

  v_n := jsonb_array_length(v_rows);
  if v_n > v_limit then
    v_has_more := true;
    select elem->>'name', (elem->>'id')::bigint
    into v_last_name, v_last_id
    from jsonb_array_elements(v_rows) with ordinality as t(elem, ord)
    where ord = v_limit;

    v_next_cursor := jsonb_build_object(
      'name', coalesce(v_last_name, ''),
      'id', v_last_id
    );

    select coalesce(jsonb_agg(elem - '_sort_name' order by ord), '[]'::jsonb)
    into v_rows
    from (
      select (elem - '_sort_name') as elem, ord
      from jsonb_array_elements(v_rows) with ordinality as t(elem, ord)
      where ord <= v_limit
    ) trimmed;
  else
    select coalesce(jsonb_agg(elem - '_sort_name' order by ord), '[]'::jsonb)
    into v_rows
    from (
      select (elem - '_sort_name') as elem, ord
      from jsonb_array_elements(v_rows) with ordinality as t(elem, ord)
    ) trimmed;
  end if;

  return jsonb_build_object(
    'data', coalesce(v_rows, '[]'::jsonb),
    'meta', jsonb_build_object(
      'has_more', v_has_more,
      'next_cursor', v_next_cursor,
      'limit', v_limit
    )
  );
end;
$_$;

CREATE OR REPLACE FUNCTION "public"."list_shop_storefront_listings_for_admin"("p_shop_id" bigint, "p_search" "text" DEFAULT NULL::"text", "p_limit" integer DEFAULT 200, "p_offset" integer DEFAULT 0) RETURNS "jsonb"
    LANGUAGE "plpgsql" STABLE SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
  v_tenant_id bigint;
  v_shop_name text;
  v_shop_slug text;
  v_shop_type public.shop_type_enum;
  v_buy_currency_id bigint;
  v_sell_currency_id bigint;
  v_pricing_method text;
  v_markup_percentage numeric;
  v_quantity_display_mode text;
  v_limit integer;
  v_offset integer;
  v_result jsonb;
begin
  select
    s.tenant_id,
    s.name,
    s.slug,
    s.shop_type,
    s.buy_currency_id,
    s.sell_currency_id,
    s.pricing_method,
    s.markup_percentage,
    s.quantity_display_mode
  into
    v_tenant_id,
    v_shop_name,
    v_shop_slug,
    v_shop_type,
    v_buy_currency_id,
    v_sell_currency_id,
    v_pricing_method,
    v_markup_percentage,
    v_quantity_display_mode
  from public.shops s
  where s.id = p_shop_id
    and s.deleted_at is null;

  if v_tenant_id is null then
    raise exception 'shop not found';
  end if;

  if not public.has_active_tenant_membership(v_tenant_id)
     and not public.has_active_tenant_membership(public.resolve_books_tenant_id(v_tenant_id))
     and not public.is_superadmin() then
    raise exception 'not allowed';
  end if;

  if v_shop_type = 'vendor_catalog' then
    return jsonb_build_object(
      'data',
      '[]'::jsonb,
      'meta',
      jsonb_build_object(
        'has_more',
        false,
        'page_size',
        0,
        'shop',
        jsonb_build_object(
          'id',
          p_shop_id,
          'name',
          v_shop_name,
          'slug',
          v_shop_slug,
          'shop_type',
          v_shop_type
        )
      )
    );
  end if;

  v_limit := greatest(1, least(coalesce(p_limit, 200), 500));
  v_offset := greatest(0, coalesce(p_offset, 0));

  with filtered as (
    select
      l.id as listing_id,
      l.product_id,
      l.global_stock_id,
      l.global_stock_allocation_id,
      l.sell_price_amount as listing_sell_price_amount,
      l.sell_price_currency_id as listing_sell_price_currency_id,
      l.minimum_sell_price_amount,
      l.minimum_sell_price_currency_id,
      l.show_quantity,
      l.display_quantity_override,
      l.is_active,
      coalesce(
        gsi.landed_cost_bdt,
        public.calculate_landed_unit_cost(gsi.id),
        p.reference_cost_amount,
        0
      )::numeric as unit_cost_amount,
      case
        when l.global_stock_id is null then coalesce(l.sell_price_amount, p.list_price_amount, 0)
        when v_shop_type = 'fixed_price'::public.shop_type_enum
          and v_pricing_method = 'markup' then
          coalesce(gsi.landed_cost_bdt, public.calculate_landed_unit_cost(gsi.id), 0)
          * (1 + coalesce(v_markup_percentage, 0) / 100.0)
        when v_shop_type = 'fixed_price'::public.shop_type_enum
          and v_pricing_method = 'direct_cost' then
          coalesce(gsi.landed_cost_bdt, public.calculate_landed_unit_cost(gsi.id), 0)
        else
          l.sell_price_amount
      end as computed_sell_price,
      p.name as product_name,
      p.image_url as product_image_url,
      p.barcode as product_barcode,
      p.product_code as product_code,
      p.brand as product_brand,
      p.category as product_category,
      p.vendor_code as vendor_code,
      p.is_available as product_is_available,
      p.minimum_order_quantity as product_moq,
      public.shop_product_grade_available_units(v_tenant_id, l.product_id, gs.grade_tag_id) as real_available_units,
      tg.slug as grade_slug,
      tg.name as grade_label,
      tg.color as grade_color
    from public.shop_product_listings l
    join public.products p on p.id = l.product_id
    left join public.global_stocks gs on gs.id = l.global_stock_id
    left join public.global_shipment_items gsi on gsi.id = gs.shipment_item_id
    left join public.global_shipments gship on gship.id = gsi.shipment_id
    left join public.tags tg on tg.id = gs.grade_tag_id
    where l.shop_id = p_shop_id
      and (
        p_search is null
        or trim(p_search) = ''
        or p.name ilike ('%' || trim(p_search) || '%')
        or p.product_code ilike ('%' || trim(p_search) || '%')
        or p.barcode ilike ('%' || trim(p_search) || '%')
        or p.brand ilike ('%' || trim(p_search) || '%')
        or p.category ilike ('%' || trim(p_search) || '%')
        or tg.name ilike ('%' || trim(p_search) || '%')
        or tg.slug ilike ('%' || trim(p_search) || '%')
      )
  ),
  paged as (
    select
      f.*
    from filtered f
    order by f.product_name asc, f.grade_slug asc nulls last, f.listing_id asc
    limit v_limit + 1
    offset v_offset
  ),
  trimmed as (
    select
      paged.*
    from paged
    order by paged.product_name asc, paged.grade_slug asc nulls last, paged.listing_id asc
    limit v_limit
  )
  select
    jsonb_build_object(
      'data',
      coalesce(
        (
          select
            jsonb_agg(
              jsonb_build_object(
                'listing_id',
                p.listing_id,
                'product_id',
                p.product_id,
                'product_name',
                p.product_name,
                'product_image_url',
                p.product_image_url,
                'product_barcode',
                p.product_barcode,
                'product_code',
                p.product_code,
                'product_brand',
                p.product_brand,
                'product_category',
                p.product_category,
                'vendor_code',
                p.vendor_code,
                'is_available',
                p.product_is_available,
                'minimum_order_quantity',
                p.product_moq,
                'global_stock_id',
                p.global_stock_id,
                'global_stock_allocation_id',
                p.global_stock_allocation_id,
                'real_available_units',
                p.real_available_units,
                'display_quantity_override',
                p.display_quantity_override,
                'available_units',
                case
                  when p.display_quantity_override is not null then p.display_quantity_override
                  else p.real_available_units
                end,
                'listing_status',
                case
                  when p.is_active then 'active'
                  else 'inactive'
                end,
                'stock_grade',
                case
                  when p.grade_slug is not null then jsonb_build_object(
                    'slug',
                    p.grade_slug,
                    'label',
                    p.grade_label,
                    'color',
                    p.grade_color
                  )
                  else null
                end,
                'unit_price',
                case
                  when v_shop_type = 'dropship'::public.shop_type_enum then jsonb_build_object(
                    'amount',
                    round(p.unit_cost_amount, 4),
                    'currency_id',
                    v_buy_currency_id,
                    'code',
                    (
                      select gc.code
                      from public.global_currencies gc
                      where gc.id = v_buy_currency_id
                    ),
                    'symbol',
                    (
                      select gc.symbol
                      from public.global_currencies gc
                      where gc.id = v_buy_currency_id
                    )
                  )
                  else null
                end,
                'sell_price',
                jsonb_build_object(
                  'amount',
                  round(p.computed_sell_price, 4),
                  'currency_id',
                  p.listing_sell_price_currency_id,
                  'code',
                  (
                    select gc.code
                    from public.global_currencies gc
                    where gc.id = p.listing_sell_price_currency_id
                  ),
                  'symbol',
                  (
                    select gc.symbol
                    from public.global_currencies gc
                    where gc.id = p.listing_sell_price_currency_id
                  )
                ),
                'resell_minimum_price',
                case
                  when v_shop_type = 'dropship'::public.shop_type_enum
                    and p.minimum_sell_price_amount is not null then jsonb_build_object(
                    'amount',
                    round(p.minimum_sell_price_amount, 4),
                    'currency_id',
                    p.minimum_sell_price_currency_id,
                    'code',
                    (
                      select gc.code
                      from public.global_currencies gc
                      where gc.id = p.minimum_sell_price_currency_id
                    ),
                    'symbol',
                    (
                      select gc.symbol
                      from public.global_currencies gc
                      where gc.id = p.minimum_sell_price_currency_id
                    )
                  )
                  else null
                end,
                'avg_cost',
                jsonb_build_object(
                  'amount',
                  round(p.unit_cost_amount, 4),
                  'currency_id',
                  case
                    when v_shop_type = 'dropship'::public.shop_type_enum then v_buy_currency_id
                    else v_sell_currency_id
                  end,
                  'code',
                  (
                    select gc.code
                    from public.global_currencies gc
                    where gc.id = case
                      when v_shop_type = 'dropship'::public.shop_type_enum then v_buy_currency_id
                      else v_sell_currency_id
                    end
                  ),
                  'symbol',
                  (
                    select gc.symbol
                    from public.global_currencies gc
                    where gc.id = case
                      when v_shop_type = 'dropship'::public.shop_type_enum then v_buy_currency_id
                      else v_sell_currency_id
                    end
                  )
                ),
                'show_quantity',
                p.show_quantity,
                'sell_price_amount',
                p.listing_sell_price_amount,
                'sell_price_currency_id',
                p.listing_sell_price_currency_id,
                'minimum_sell_price_amount',
                p.minimum_sell_price_amount,
                'minimum_sell_price_currency_id',
                p.minimum_sell_price_currency_id
              )
              order by
                p.product_name asc,
                p.grade_slug asc nulls last,
                p.listing_id asc
            )
          from
            trimmed p
        ),
        '[]'::jsonb
      ),
      'meta',
      jsonb_build_object(
        'has_more',
        (select count(*) from paged) > v_limit,
        'page_size',
        v_limit,
        'shop',
        jsonb_build_object(
          'id',
          p_shop_id,
          'name',
          v_shop_name,
          'slug',
          v_shop_slug,
          'shop_type',
          v_shop_type,
          'sell_currency_id',
          v_sell_currency_id,
          'buy_currency_id',
          v_buy_currency_id,
          'pricing_method',
          v_pricing_method,
          'markup_percentage',
          v_markup_percentage,
          'quantity_display_mode',
          v_quantity_display_mode
        )
      )
    )
  into v_result;

  return v_result;
end;
$$;
