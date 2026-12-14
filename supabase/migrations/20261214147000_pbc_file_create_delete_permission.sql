-- Create and delete product costing files with the same staff check as line items.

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
    tenant_id, name, order_for, note, cargo_rate_kg_gbp, profit_rate, conversion_rate,
    status, vendor_code, market_code, default_shipment_id, vendor_id, profile_id,
    customer_group_id, vat_rate, offer_pricing_mode,
    buy_currency_id, buy_currency_code, sell_currency_id, sell_currency_code
  ) values (
    v_tenant_id,
    nullif(p_payload->>'name', ''),
    nullif(p_payload->>'order_for', ''),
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

CREATE OR REPLACE FUNCTION public.delete_product_based_costing_file_for_tenant(p_file_id bigint)
RETURNS public.product_based_costing_files
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
declare
  v_row public.product_based_costing_files;
begin
  select * into v_row
  from public.product_based_costing_files
  where id = p_file_id;

  if not found then
    raise exception 'costing file not found';
  end if;

  if not public.can_manage_costing(v_row.tenant_id) then
    raise exception 'not allowed';
  end if;

  delete from public.product_based_costing_files
  where id = p_file_id
  returning * into v_row;

  return v_row;
end;
$$;

GRANT ALL ON FUNCTION public.create_product_based_costing_file_for_tenant(jsonb) TO anon, authenticated, service_role;
GRANT ALL ON FUNCTION public.delete_product_based_costing_file_for_tenant(bigint) TO anon, authenticated, service_role;
