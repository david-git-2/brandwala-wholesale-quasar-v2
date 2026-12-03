-- Paged brand/category lookups for vendor-scoped catalog filters.

CREATE OR REPLACE FUNCTION public.list_product_brands_for_tenant_page(
  p_tenant_id bigint,
  p_vendor_code text DEFAULT NULL,
  p_vendor_id bigint DEFAULT NULL,
  p_search text DEFAULT NULL,
  p_limit integer DEFAULT 40,
  p_cursor_name text DEFAULT NULL,
  p_cursor_id bigint DEFAULT NULL
) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO public
    AS $$
declare
  v_vendor_code text;
  v_scope_tenant_id bigint;
  v_limit integer;
  v_search text;
  v_cursor_name text;
  v_rows jsonb;
  v_n integer;
  v_has_more boolean := false;
  v_last_name text;
  v_last_id bigint;
begin
  if p_tenant_id is null then
    raise exception 'tenant_id is required';
  end if;

  if not public.user_can_access_tenant_fetch(p_tenant_id) then
    raise exception 'not allowed';
  end if;

  v_vendor_code := nullif(upper(trim(coalesce(p_vendor_code, ''))), '');
  if v_vendor_code is null and p_vendor_id is null then
    return jsonb_build_object(
      'items', '[]'::jsonb,
      'has_more', false,
      'next_cursor_name', null,
      'next_cursor_id', null
    );
  end if;

  v_scope_tenant_id := public.resolve_books_tenant_id(p_tenant_id);
  v_limit := greatest(1, least(coalesce(p_limit, 40), 200));
  v_search := nullif(trim(coalesce(p_search, '')), '');
  v_cursor_name := coalesce(p_cursor_name, '');

  select coalesce(jsonb_agg(jsonb_build_object('id', q.id, 'name', q.name) order by q._sort_name asc, q.id asc), '[]'::jsonb)
  into v_rows
  from (
    select
      pb.id,
      pb.name,
      coalesce(pb.name, '') as _sort_name
    from public.product_brands pb
    where pb.tenant_id = v_scope_tenant_id
      and (v_vendor_code is null or pb.vendor_code = v_vendor_code)
      and (p_vendor_id is null or pb.vendor_id = p_vendor_id)
      and (
        v_search is null
        or pb.name ilike ('%' || v_search || '%')
      )
      and (
        p_cursor_id is null
        or coalesce(pb.name, '') > v_cursor_name
        or (coalesce(pb.name, '') = v_cursor_name and pb.id > p_cursor_id)
      )
    order by coalesce(pb.name, '') asc, pb.id asc
    limit v_limit + 1
  ) q;

  v_n := jsonb_array_length(v_rows);
  if v_n > v_limit then
    v_has_more := true;
    select elem->>'name', (elem->>'id')::bigint
    into v_last_name, v_last_id
    from jsonb_array_elements(v_rows) with ordinality as t(elem, ord)
    where ord = v_limit;

    select coalesce(jsonb_agg(elem order by ord), '[]'::jsonb)
    into v_rows
    from (
      select elem, ord
      from jsonb_array_elements(v_rows) with ordinality as t(elem, ord)
      where ord <= v_limit
    ) trimmed;
  end if;

  return jsonb_build_object(
    'items', coalesce(v_rows, '[]'::jsonb),
    'has_more', v_has_more,
    'next_cursor_name', case when v_has_more then coalesce(v_last_name, '') else null end,
    'next_cursor_id', case when v_has_more then v_last_id else null end
  );
end;
$$;

CREATE OR REPLACE FUNCTION public.list_product_categories_for_tenant_page(
  p_tenant_id bigint,
  p_vendor_code text DEFAULT NULL,
  p_vendor_id bigint DEFAULT NULL,
  p_search text DEFAULT NULL,
  p_limit integer DEFAULT 40,
  p_cursor_name text DEFAULT NULL,
  p_cursor_id bigint DEFAULT NULL
) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO public
    AS $$
declare
  v_vendor_code text;
  v_scope_tenant_id bigint;
  v_limit integer;
  v_search text;
  v_cursor_name text;
  v_rows jsonb;
  v_n integer;
  v_has_more boolean := false;
  v_last_name text;
  v_last_id bigint;
begin
  if p_tenant_id is null then
    raise exception 'tenant_id is required';
  end if;

  if not public.user_can_access_tenant_fetch(p_tenant_id) then
    raise exception 'not allowed';
  end if;

  v_vendor_code := nullif(upper(trim(coalesce(p_vendor_code, ''))), '');
  if v_vendor_code is null and p_vendor_id is null then
    return jsonb_build_object(
      'items', '[]'::jsonb,
      'has_more', false,
      'next_cursor_name', null,
      'next_cursor_id', null
    );
  end if;

  v_scope_tenant_id := public.resolve_books_tenant_id(p_tenant_id);
  v_limit := greatest(1, least(coalesce(p_limit, 40), 200));
  v_search := nullif(trim(coalesce(p_search, '')), '');
  v_cursor_name := coalesce(p_cursor_name, '');

  select coalesce(jsonb_agg(jsonb_build_object('id', q.id, 'name', q.name) order by q._sort_name asc, q.id asc), '[]'::jsonb)
  into v_rows
  from (
    select
      pc.id,
      pc.name,
      coalesce(pc.name, '') as _sort_name
    from public.product_categories pc
    where pc.tenant_id = v_scope_tenant_id
      and (v_vendor_code is null or pc.vendor_code = v_vendor_code)
      and (p_vendor_id is null or pc.vendor_id = p_vendor_id)
      and (
        v_search is null
        or pc.name ilike ('%' || v_search || '%')
      )
      and (
        p_cursor_id is null
        or coalesce(pc.name, '') > v_cursor_name
        or (coalesce(pc.name, '') = v_cursor_name and pc.id > p_cursor_id)
      )
    order by coalesce(pc.name, '') asc, pc.id asc
    limit v_limit + 1
  ) q;

  v_n := jsonb_array_length(v_rows);
  if v_n > v_limit then
    v_has_more := true;
    select elem->>'name', (elem->>'id')::bigint
    into v_last_name, v_last_id
    from jsonb_array_elements(v_rows) with ordinality as t(elem, ord)
    where ord = v_limit;

    select coalesce(jsonb_agg(elem order by ord), '[]'::jsonb)
    into v_rows
    from (
      select elem, ord
      from jsonb_array_elements(v_rows) with ordinality as t(elem, ord)
      where ord <= v_limit
    ) trimmed;
  end if;

  return jsonb_build_object(
    'items', coalesce(v_rows, '[]'::jsonb),
    'has_more', v_has_more,
    'next_cursor_name', case when v_has_more then coalesce(v_last_name, '') else null end,
    'next_cursor_id', case when v_has_more then v_last_id else null end
  );
end;
$$;

GRANT EXECUTE ON FUNCTION public.list_product_brands_for_tenant_page(
  bigint, text, bigint, text, integer, text, bigint
) TO authenticated;

GRANT EXECUTE ON FUNCTION public.list_product_categories_for_tenant_page(
  bigint, text, bigint, text, integer, text, bigint
) TO authenticated;