-- Drop free-text PBC customer label; use customer_groups.name via customer_group_id.

CREATE OR REPLACE FUNCTION public.create_product_based_costing_file_for_tenant(p_payload jsonb)
RETURNS public.product_based_costing_files
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
declare
  v_tenant_id bigint;
  v_row public.product_based_costing_files;
begin
  v_tenant_id := nullif(p_payload->>'tenant_id', '')::bigint;
  if v_tenant_id is null or not public.can_manage_costing(v_tenant_id) then
    raise exception 'not allowed';
  end if;

  insert into public.product_based_costing_files (
    tenant_id, name, note, cargo_rate_kg_gbp, profit_rate, conversion_rate,
    status, vendor_code, market_code, default_shipment_id, vendor_id, profile_id,
    customer_group_id, vat_rate, offer_pricing_mode,
    buy_currency_id, buy_currency_code, sell_currency_id, sell_currency_code
  ) values (
    v_tenant_id,
    nullif(p_payload->>'name', ''),
    nullif(p_payload->>'note', ''),
    nullif(p_payload->>'cargo_rate_kg_gbp', '')::numeric,
    nullif(p_payload->>'profit_rate', '')::numeric,
    nullif(p_payload->>'conversion_rate', '')::numeric,
    coalesce(nullif(p_payload->>'status', ''), 'pending'),
    nullif(p_payload->>'vendor_code', ''),
    nullif(p_payload->>'market_code', ''),
    nullif(p_payload->>'default_shipment_id', '')::bigint,
    nullif(p_payload->>'vendor_id', '')::bigint,
    nullif(p_payload->>'profile_id', '')::bigint,
    nullif(p_payload->>'customer_group_id', '')::bigint,
    nullif(p_payload->>'vat_rate', '')::numeric,
    coalesce(nullif(p_payload->>'offer_pricing_mode', ''), 'landed_cost_plus')::public.pbc_offer_pricing_mode,
    nullif(p_payload->>'buy_currency_id', '')::bigint,
    coalesce(nullif(p_payload->>'buy_currency_code', ''), 'GBP'),
    nullif(p_payload->>'sell_currency_id', '')::bigint,
    coalesce(nullif(p_payload->>'sell_currency_code', ''), 'BDT')
  )
  returning * into v_row;

  return v_row;
end;
$$;

CREATE OR REPLACE FUNCTION public.list_product_based_costing_files(
  p_search text DEFAULT NULL::text,
  p_status text DEFAULT NULL::text,
  p_tenant_id bigint DEFAULT NULL::bigint,
  p_limit integer DEFAULT 20,
  p_cursor_created_at timestamptz DEFAULT NULL::timestamptz,
  p_cursor_id bigint DEFAULT NULL::bigint
) RETURNS jsonb
    LANGUAGE plpgsql STABLE
    SET search_path TO 'public'
    AS $$
DECLARE
  v_limit integer;
  v_rows jsonb;
  v_n integer;
  v_has_more boolean := false;
  v_next_cursor jsonb := NULL;
  v_last_created_at timestamptz;
  v_last_id bigint;
BEGIN
  v_limit := greatest(1, least(coalesce(p_limit, 20), 100));

  SELECT coalesce(jsonb_agg(q.row_json ORDER BY q.created_at DESC, q.id DESC), '[]'::jsonb)
  INTO v_rows
  FROM (
    SELECT
      f.created_at,
      f.id,
      jsonb_build_object(
        'id', f.id,
        'name', f.name,
        'status', f.status,
        'created_at', f.created_at,
        'customer_group_id', f.customer_group_id,
        'customer_group_name', cg.name,
        'note', f.note,
        'vendor_code', f.vendor_code,
        'market_code', f.market_code,
        'buy_currency_id', f.buy_currency_id,
        'sell_currency_id', f.sell_currency_id
      ) AS row_json
    FROM public.product_based_costing_files f
    LEFT JOIN public.customer_groups cg ON cg.id = f.customer_group_id
    WHERE
      (p_tenant_id IS NULL OR f.tenant_id = p_tenant_id)
      AND (
        coalesce(trim(p_search), '') = ''
        OR coalesce(f.name, '') ILIKE ('%' || trim(p_search) || '%')
        OR coalesce(cg.name, '') ILIKE ('%' || trim(p_search) || '%')
        OR coalesce(f.note, '') ILIKE ('%' || trim(p_search) || '%')
      )
      AND (
        coalesce(trim(p_status), '') = ''
        OR f.status = trim(p_status)
        OR (trim(p_status) = 'procuring' AND f.status = 'placing_order')
        OR (trim(p_status) = 'delivered' AND f.status = 'invoicing')
      )
      AND (
        p_cursor_created_at IS NULL
        OR p_cursor_id IS NULL
        OR (f.created_at, f.id) < (p_cursor_created_at, p_cursor_id)
      )
    ORDER BY f.created_at DESC, f.id DESC
    LIMIT v_limit + 1
  ) q;

  v_n := jsonb_array_length(v_rows);
  IF v_n > v_limit THEN
    v_has_more := true;
    SELECT elem->>'created_at', (elem->>'id')::bigint
    INTO v_last_created_at, v_last_id
    FROM jsonb_array_elements(v_rows) WITH ORDINALITY AS t(elem, ord)
    WHERE ord = v_limit;

    v_next_cursor := jsonb_build_object(
      'created_at', v_last_created_at,
      'id', v_last_id
    );

    SELECT coalesce(jsonb_agg(elem ORDER BY ord), '[]'::jsonb)
    INTO v_rows
    FROM (
      SELECT elem, ord
      FROM jsonb_array_elements(v_rows) WITH ORDINALITY AS t(elem, ord)
      WHERE ord <= v_limit
    ) trimmed;
  END IF;

  RETURN jsonb_build_object(
    'data', v_rows,
    'meta', jsonb_build_object(
      'has_more', v_has_more,
      'next_cursor', v_next_cursor,
      'limit', v_limit
    )
  );
END;
$$;

ALTER TABLE public.product_based_costing_files
  DROP COLUMN IF EXISTS order_for;