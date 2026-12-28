-- Phase 1: Vendor shipping, tax, other charges + net_price_gbp + distribution snapshot.

ALTER TABLE public.product_based_costing_files
  DROP COLUMN IF EXISTS distribute_vendor_charges,
  ADD COLUMN IF NOT EXISTS vendor_shipping_charge numeric(12,2) NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS vendor_tax_charge numeric(12,2) NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS vendor_other_charge numeric(12,2) NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS vendor_charges_distributed_total numeric(12,2),
  ADD COLUMN IF NOT EXISTS vendor_charges_distributed_qty numeric(12,3),
  ADD COLUMN IF NOT EXISTS vendor_charges_distributed_at timestamptz;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'product_based_costing_files_vendor_charges_nonnegative'
  ) THEN
    ALTER TABLE public.product_based_costing_files
      ADD CONSTRAINT product_based_costing_files_vendor_charges_nonnegative
      CHECK (
        vendor_shipping_charge >= 0
        AND vendor_tax_charge >= 0
        AND vendor_other_charge >= 0
      );
  END IF;
END
$$;

ALTER TABLE public.product_based_costing_items
  ADD COLUMN IF NOT EXISTS net_price_gbp numeric(12,4);

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'product_based_costing_items_net_price_gbp_nonnegative'
  ) THEN
    ALTER TABLE public.product_based_costing_items
      ADD CONSTRAINT product_based_costing_items_net_price_gbp_nonnegative
      CHECK (net_price_gbp IS NULL OR net_price_gbp >= 0);
  END IF;
END
$$;

-- Restore clean 8-arg pbc_calculated_offer_price_bdt (preserving strict rate checks)
DROP FUNCTION IF EXISTS public.pbc_calculated_offer_price_bdt(numeric, numeric, numeric, numeric, numeric, numeric, numeric, text, numeric);

CREATE OR REPLACE FUNCTION public.pbc_calculated_offer_price_bdt(
  p_price_gbp numeric,
  p_product_weight numeric,
  p_package_weight numeric,
  p_cargo_rate numeric,
  p_conversion_rate numeric,
  p_profit_rate numeric,
  p_vat_rate numeric,
  p_offer_pricing_mode text
) RETURNS numeric
LANGUAGE plpgsql
IMMUTABLE
AS $$
declare
  v_mode text := coalesce(p_offer_pricing_mode, 'landed_cost_plus');
  v_fx numeric := p_conversion_rate;
  v_profit numeric := p_profit_rate;
  v_vat numeric := p_vat_rate;
  v_unit_cost_bdt numeric;
  v_base_gbp numeric;
begin
  if v_fx is null then
    raise exception 'conversion rate is required';
  end if;
  if v_profit is null then
    raise exception 'profit rate is required';
  end if;
  if p_cargo_rate is null then
    raise exception 'cargo rate is required';
  end if;
  if v_mode = 'gbp_vat_then_profit' and v_vat is null then
    raise exception 'VAT rate is required';
  end if;

  v_base_gbp := coalesce(p_price_gbp, 0);
  if v_mode = 'gbp_vat_then_profit' then
    v_base_gbp := round(v_base_gbp * (1 + v_vat / 100.0), 2);
  end if;

  v_unit_cost_bdt := ceil(
    round(
      v_base_gbp + ((coalesce(p_product_weight, 0) + coalesce(p_package_weight, 0)) / 1000.0) * p_cargo_rate,
      2
    ) * v_fx - 1e-9
  );
  return public.round_bdt_up_to_zero_or_five(v_unit_cost_bdt + (v_unit_cost_bdt * v_profit / 100.0));
end;
$$;

ALTER FUNCTION public.pbc_calculated_offer_price_bdt(numeric, numeric, numeric, numeric, numeric, numeric, numeric, text) OWNER TO postgres;
GRANT ALL ON FUNCTION public.pbc_calculated_offer_price_bdt(numeric, numeric, numeric, numeric, numeric, numeric, numeric, text) TO anon;
GRANT ALL ON FUNCTION public.pbc_calculated_offer_price_bdt(numeric, numeric, numeric, numeric, numeric, numeric, numeric, text) TO authenticated;
GRANT ALL ON FUNCTION public.pbc_calculated_offer_price_bdt(numeric, numeric, numeric, numeric, numeric, numeric, numeric, text) TO service_role;

CREATE OR REPLACE FUNCTION public.recalculate_product_based_costing_file_offer_prices(p_file_id bigint)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
declare
  v_conversion_rate numeric;
  v_cargo_rate numeric;
  v_profit_rate numeric;
  v_vat_rate numeric;
  v_offer_pricing_mode text;
begin
  if not public.can_manage_costing_item(p_file_id) then
    raise exception 'not authorized';
  end if;

  select conversion_rate, cargo_rate_kg_gbp, profit_rate, vat_rate, offer_pricing_mode::text
    into v_conversion_rate, v_cargo_rate, v_profit_rate, v_vat_rate, v_offer_pricing_mode
    from public.product_based_costing_files
   where id = p_file_id;

  if v_conversion_rate is null then
    raise exception 'conversion rate is required before recalculating offers';
  end if;
  if v_profit_rate is null then
    raise exception 'profit rate is required before recalculating offers';
  end if;
  if v_cargo_rate is null then
    raise exception 'cargo rate is required before recalculating offers';
  end if;
  if coalesce(v_offer_pricing_mode, 'landed_cost_plus') = 'gbp_vat_then_profit' and v_vat_rate is null then
    raise exception 'VAT rate is required before recalculating offers';
  end if;

  update public.product_based_costing_items
     set offer_price = public.pbc_calculated_offer_price_bdt(
           case
             when coalesce(v_offer_pricing_mode, 'landed_cost_plus') = 'landed_cost_plus' then
               coalesce(net_price_gbp, price_gbp, 0)
             else
               coalesce(price_gbp, 0)
           end,
           coalesce(product_weight, 0),
           coalesce(package_weight, 0),
           v_cargo_rate,
           v_conversion_rate,
           v_profit_rate,
           v_vat_rate,
           coalesce(v_offer_pricing_mode, 'landed_cost_plus')
         ),
         is_offer_price_manual = false
   where product_based_costing_file_id = p_file_id
     and (is_offer_price_manual is not true);
end;
$$;

CREATE OR REPLACE FUNCTION public.distribute_pbc_vendor_charges(p_file_id bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
declare
  v_mode text;
  v_shipping numeric;
  v_tax numeric;
  v_other numeric;
  v_total_charges numeric;
  v_total_qty numeric;
  v_charge_per_unit numeric := 0;
  v_distributed_at timestamptz := null;
  v_conversion_rate numeric;
  v_cargo_rate numeric;
  v_profit_rate numeric;
begin
  if not public.can_manage_costing_item(p_file_id) then
    raise exception 'not authorized';
  end if;

  select
    coalesce(offer_pricing_mode::text, 'landed_cost_plus'),
    greatest(coalesce(vendor_shipping_charge, 0), 0),
    greatest(coalesce(vendor_tax_charge, 0), 0),
    greatest(coalesce(vendor_other_charge, 0), 0),
    conversion_rate,
    cargo_rate_kg_gbp,
    profit_rate
  into
    v_mode,
    v_shipping,
    v_tax,
    v_other,
    v_conversion_rate,
    v_cargo_rate,
    v_profit_rate
  from public.product_based_costing_files
  where id = p_file_id;

  if v_mode is null then
    raise exception 'costing file % not found', p_file_id;
  end if;

  if v_mode <> 'landed_cost_plus' then
    raise exception 'vendor charges distribution is only available in Cost + Profit mode';
  end if;

  v_total_charges := v_shipping + v_tax + v_other;

  select coalesce(sum(greatest(coalesce(quantity, 0), 0)), 0)
    into v_total_qty
    from public.product_based_costing_items
   where product_based_costing_file_id = p_file_id;

  if v_total_charges = 0 then
    update public.product_based_costing_items
       set net_price_gbp = coalesce(price_gbp, 0)
     where product_based_costing_file_id = p_file_id;

    update public.product_based_costing_files
       set vendor_charges_distributed_total = null,
           vendor_charges_distributed_qty = null,
           vendor_charges_distributed_at = null
     where id = p_file_id;
  else
    if v_total_qty <= 0 then
      raise exception 'cannot distribute charges when total quantity is zero';
    end if;

    v_charge_per_unit := v_total_charges / v_total_qty;
    v_distributed_at := now();

    update public.product_based_costing_items
       set net_price_gbp = coalesce(price_gbp, 0) + v_charge_per_unit
     where product_based_costing_file_id = p_file_id;

    update public.product_based_costing_files
       set vendor_charges_distributed_total = v_total_charges,
           vendor_charges_distributed_qty = v_total_qty,
           vendor_charges_distributed_at = v_distributed_at
     where id = p_file_id;
  end if;

  if v_conversion_rate is not null and v_profit_rate is not null and v_cargo_rate is not null then
    perform public.recalculate_product_based_costing_file_offer_prices(p_file_id);
  end if;

  return jsonb_build_object(
    'total_charges', v_total_charges,
    'total_quantity', v_total_qty,
    'charge_per_unit', v_charge_per_unit,
    'distributed_at', v_distributed_at
  );
end;
$$;

ALTER FUNCTION public.distribute_pbc_vendor_charges(bigint) OWNER TO postgres;
GRANT ALL ON FUNCTION public.distribute_pbc_vendor_charges(bigint) TO anon;
GRANT ALL ON FUNCTION public.distribute_pbc_vendor_charges(bigint) TO authenticated;
GRANT ALL ON FUNCTION public.distribute_pbc_vendor_charges(bigint) TO service_role;

-- Restore 6-arg get_product_based_costing_file_summary using net_price_gbp in landed_cost_plus mode
DROP FUNCTION IF EXISTS public.get_product_based_costing_file_summary(bigint, numeric, numeric, numeric, numeric, text, numeric, numeric, numeric, boolean);

CREATE OR REPLACE FUNCTION public.get_product_based_costing_file_summary(
  p_file_id bigint,
  p_conversion_rate numeric DEFAULT NULL::numeric,
  p_cargo_rate_kg_gbp numeric DEFAULT NULL::numeric,
  p_profit_rate numeric DEFAULT NULL::numeric,
  p_vat_rate numeric DEFAULT NULL::numeric,
  p_offer_pricing_mode text DEFAULT NULL::text
) RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public'
AS $$
  with file_ctx as (
    select
      f.id,
      coalesce(p_conversion_rate, f.conversion_rate, 140)::numeric as conversion_rate,
      coalesce(p_cargo_rate_kg_gbp, f.cargo_rate_kg_gbp, 0)::numeric as cargo_rate,
      coalesce(p_profit_rate, f.profit_rate, 25)::numeric as profit_rate,
      coalesce(p_vat_rate, f.vat_rate, 0)::numeric as vat_rate,
      coalesce(p_offer_pricing_mode, f.offer_pricing_mode::text, 'landed_cost_plus') as offer_pricing_mode,
      greatest(coalesce(f.vendor_shipping_charge, 0), 0)::numeric as vendor_shipping_charge,
      greatest(coalesce(f.vendor_tax_charge, 0), 0)::numeric as vendor_tax_charge,
      greatest(coalesce(f.vendor_other_charge, 0), 0)::numeric as vendor_other_charge,
      f.vendor_charges_distributed_total,
      f.vendor_charges_distributed_qty,
      f.vendor_charges_distributed_at
    from public.product_based_costing_files f
    where f.id = p_file_id
      and public.can_view_costing_item(p_file_id)
  ),
  lines as (
    select
      i.id,
      greatest(coalesce(i.quantity, 0), 0)::numeric as qty,
      case
        when fc.offer_pricing_mode = 'landed_cost_plus' then
          coalesce(i.net_price_gbp, i.price_gbp, 0)::numeric
        else
          coalesce(i.price_gbp, 0)::numeric
      end as price_gbp_n,
      coalesce(i.product_weight, 0)::numeric as product_weight_n,
      coalesce(i.package_weight, 0)::numeric as package_weight_n,
      coalesce(i.product_weight, 0) + coalesce(i.package_weight, 0) as weight_g,
      coalesce(i.is_offer_price_manual, false) as is_offer_price_manual,
      i.offer_price,
      fc.conversion_rate,
      fc.cargo_rate,
      fc.profit_rate,
      fc.vat_rate,
      fc.offer_pricing_mode
    from public.product_based_costing_items i
    inner join file_ctx fc on true
    where i.product_based_costing_file_id = p_file_id
  ),
  line_metrics as (
    select
      l.*,
      round((l.price_gbp_n + (l.weight_g / 1000.0) * l.cargo_rate)::numeric, 2) as unit_cost_gbp,
      ceil(
        round((l.price_gbp_n + (l.weight_g / 1000.0) * l.cargo_rate)::numeric, 2) * l.conversion_rate - 1e-9
      )::numeric as unit_cost_bdt,
      public.pbc_calculated_offer_price_bdt(
        l.price_gbp_n,
        l.product_weight_n,
        l.package_weight_n,
        l.cargo_rate,
        l.conversion_rate,
        l.profit_rate,
        l.vat_rate,
        l.offer_pricing_mode
      )::numeric as calculated_offer_bdt
    from lines l
  ),
  line_final as (
    select
      lm.*,
      case
        when lm.is_offer_price_manual and coalesce(lm.offer_price, 0) > 0 then
          public.round_bdt_up_to_zero_or_five(lm.offer_price)::numeric
        else lm.calculated_offer_bdt
      end as effective_offer_bdt,
      (
        lm.qty > 0
        and (
          lm.price_gbp_n <= 0
          or (lm.product_weight_n <= 0 and lm.package_weight_n <= 0)
        )
      ) as is_incomplete
    from line_metrics lm
  ),
  agg as (
    select
      (select count(*)::int from lines) as line_count,
      coalesce(sum(lf.qty) filter (where lf.qty > 0), 0)::numeric as total_quantity,
      coalesce(sum(lf.price_gbp_n * lf.qty) filter (where lf.qty > 0), 0)::numeric as goods_cost_gbp,
      coalesce(sum((lf.weight_g / 1000.0) * lf.cargo_rate * lf.qty) filter (where lf.qty > 0), 0)::numeric as cargo_cost_gbp,
      coalesce(sum(lf.weight_g * lf.qty) filter (where lf.qty > 0), 0)::numeric as cargo_weight_grams,
      coalesce(sum(lf.unit_cost_bdt * lf.qty) filter (where lf.qty > 0), 0)::numeric as total_cost_bdt,
      coalesce(sum(lf.effective_offer_bdt * lf.qty) filter (where lf.qty > 0), 0)::numeric as total_offer_price_bdt,
      count(*) filter (where lf.is_incomplete)::int as incomplete_line_count,
      (select conversion_rate from file_ctx limit 1) as conversion_rate,
      (select vendor_shipping_charge from file_ctx limit 1) as vendor_shipping_charge,
      (select vendor_tax_charge from file_ctx limit 1) as vendor_tax_charge,
      (select vendor_other_charge from file_ctx limit 1) as vendor_other_charge,
      (select vendor_charges_distributed_total from file_ctx limit 1) as vendor_charges_distributed_total,
      (select vendor_charges_distributed_qty from file_ctx limit 1) as vendor_charges_distributed_qty,
      (select vendor_charges_distributed_at from file_ctx limit 1) as vendor_charges_distributed_at
    from line_final lf
  )
  select coalesce(
    jsonb_build_object(
      'line_count', a.line_count,
      'total_quantity', a.total_quantity,
      'goods_cost_gbp', a.goods_cost_gbp,
      'goods_cost_bdt', a.goods_cost_gbp * a.conversion_rate,
      'cargo_weight_kg', a.cargo_weight_grams / 1000.0,
      'cargo_cost_gbp', a.cargo_cost_gbp,
      'cargo_cost_bdt', a.cargo_cost_gbp * a.conversion_rate,
      'vendor_shipping_charge', coalesce(a.vendor_shipping_charge, 0),
      'vendor_tax_charge', coalesce(a.vendor_tax_charge, 0),
      'vendor_other_charge', coalesce(a.vendor_other_charge, 0),
      'total_vendor_charges_gbp', coalesce(a.vendor_shipping_charge, 0) + coalesce(a.vendor_tax_charge, 0) + coalesce(a.vendor_other_charge, 0),
      'vendor_charges_distributed_total', a.vendor_charges_distributed_total,
      'vendor_charges_distributed_qty', a.vendor_charges_distributed_qty,
      'vendor_charges_distributed_at', a.vendor_charges_distributed_at,
      'total_cost_gbp', a.goods_cost_gbp + a.cargo_cost_gbp,
      'total_cost_bdt', a.total_cost_bdt,
      'total_offer_price_bdt', a.total_offer_price_bdt,
      'total_profit_bdt', a.total_offer_price_bdt - a.total_cost_bdt,
      'profit_margin_percent',
        case
          when a.total_offer_price_bdt > 0 then
            ((a.total_offer_price_bdt - a.total_cost_bdt) / a.total_offer_price_bdt) * 100.0
          else 0
        end,
      'avg_offer_per_unit_bdt',
        case
          when a.total_quantity > 0 then a.total_offer_price_bdt / a.total_quantity
          else 0
        end,
      'avg_cost_per_unit_bdt',
        case
          when a.total_quantity > 0 then a.total_cost_bdt / a.total_quantity
          else 0
        end,
      'incomplete_line_count', a.incomplete_line_count
    ),
    jsonb_build_object(
      'line_count', 0,
      'total_quantity', 0,
      'goods_cost_gbp', 0,
      'goods_cost_bdt', 0,
      'cargo_weight_kg', 0,
      'cargo_cost_gbp', 0,
      'cargo_cost_bdt', 0,
      'vendor_shipping_charge', 0,
      'vendor_tax_charge', 0,
      'vendor_other_charge', 0,
      'total_vendor_charges_gbp', 0,
      'vendor_charges_distributed_total', null,
      'vendor_charges_distributed_qty', null,
      'vendor_charges_distributed_at', null,
      'total_cost_gbp', 0,
      'total_cost_bdt', 0,
      'total_offer_price_bdt', 0,
      'total_profit_bdt', 0,
      'profit_margin_percent', 0,
      'avg_offer_per_unit_bdt', 0,
      'avg_cost_per_unit_bdt', 0,
      'incomplete_line_count', 0
    )
  )
  from agg a;
$$;

ALTER FUNCTION public.get_product_based_costing_file_summary(bigint, numeric, numeric, numeric, numeric, text) OWNER TO postgres;
GRANT ALL ON FUNCTION public.get_product_based_costing_file_summary(bigint, numeric, numeric, numeric, numeric, text) TO anon;
GRANT ALL ON FUNCTION public.get_product_based_costing_file_summary(bigint, numeric, numeric, numeric, numeric, text) TO authenticated;
GRANT ALL ON FUNCTION public.get_product_based_costing_file_summary(bigint, numeric, numeric, numeric, numeric, text) TO service_role;

CREATE OR REPLACE FUNCTION public.update_product_based_costing_items(p_items jsonb)
RETURNS SETOF public.product_based_costing_items
LANGUAGE plpgsql
SET search_path TO 'public'
AS $$
declare
  v_elem jsonb;
  v_id bigint;
  v_row public.product_based_costing_items;
begin
  if p_items is null or jsonb_typeof(p_items) is distinct from 'array' then
    raise exception 'p_items must be a json array';
  end if;

  for v_elem in select value from jsonb_array_elements(p_items)
  loop
    v_id := (v_elem->>'id')::bigint;
    if v_id is null then
      raise exception 'each item must include id';
    end if;

    update public.product_based_costing_items pci
    set
      product_based_costing_file_id = case
        when v_elem ? 'product_based_costing_file_id' then (v_elem->>'product_based_costing_file_id')::bigint
        else pci.product_based_costing_file_id
      end,
      name = case when v_elem ? 'name' then nullif(v_elem->>'name', '') else pci.name end,
      image_url = case when v_elem ? 'image_url' then nullif(v_elem->>'image_url', '') else pci.image_url end,
      note = case when v_elem ? 'note' then nullif(v_elem->>'note', '') else pci.note end,
      quantity = case when v_elem ? 'quantity' then (v_elem->>'quantity')::numeric else pci.quantity end,
      barcode = case when v_elem ? 'barcode' then nullif(v_elem->>'barcode', '') else pci.barcode end,
      product_code = case when v_elem ? 'product_code' then nullif(v_elem->>'product_code', '') else pci.product_code end,
      brand = case when v_elem ? 'brand' then nullif(v_elem->>'brand', '') else pci.brand end,
      vendor_code = case when v_elem ? 'vendor_code' then nullif(v_elem->>'vendor_code', '') else pci.vendor_code end,
      market_code = case when v_elem ? 'market_code' then nullif(v_elem->>'market_code', '') else pci.market_code end,
      web_link = case when v_elem ? 'web_link' then nullif(v_elem->>'web_link', '') else pci.web_link end,
      price_gbp = case when v_elem ? 'price_gbp' then (v_elem->>'price_gbp')::numeric else pci.price_gbp end,
      net_price_gbp = case when v_elem ? 'net_price_gbp' then (v_elem->>'net_price_gbp')::numeric else pci.net_price_gbp end,
      product_weight = case when v_elem ? 'product_weight' then (v_elem->>'product_weight')::numeric else pci.product_weight end,
      package_weight = case when v_elem ? 'package_weight' then (v_elem->>'package_weight')::numeric else pci.package_weight end,
      confirmed_quantity = case when v_elem ? 'confirmed_quantity' then (v_elem->>'confirmed_quantity')::integer else pci.confirmed_quantity end,
      offer_price = case when v_elem ? 'offer_price' then (v_elem->>'offer_price')::numeric else pci.offer_price end,
      is_offer_price_manual = case when v_elem ? 'is_offer_price_manual' then (v_elem->>'is_offer_price_manual')::boolean else pci.is_offer_price_manual end,
      input_type = case when v_elem ? 'input_type' then nullif(v_elem->>'input_type', '') else pci.input_type end,
      assigned_shipment_id = case when v_elem ? 'assigned_shipment_id' then (v_elem->>'assigned_shipment_id')::bigint else pci.assigned_shipment_id end,
      product_id = case when v_elem ? 'product_id' then (v_elem->>'product_id')::bigint else pci.product_id end
    where pci.id = v_id
    returning * into v_row;

    if not found then
      raise exception 'costing item % was not updated', v_id;
    end if;

    return next v_row;
  end loop;

  return;
end;
$$;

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
    buy_currency_id, buy_currency_code, sell_currency_id, sell_currency_code,
    vendor_shipping_charge, vendor_tax_charge, vendor_other_charge,
    vendor_charges_distributed_total, vendor_charges_distributed_qty, vendor_charges_distributed_at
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
    coalesce(nullif(p_payload->>'sell_currency_code', ''), 'BDT'),
    greatest(coalesce(nullif(p_payload->>'vendor_shipping_charge', '')::numeric, 0), 0),
    greatest(coalesce(nullif(p_payload->>'vendor_tax_charge', '')::numeric, 0), 0),
    greatest(coalesce(nullif(p_payload->>'vendor_other_charge', '')::numeric, 0), 0),
    nullif(p_payload->>'vendor_charges_distributed_total', '')::numeric,
    nullif(p_payload->>'vendor_charges_distributed_qty', '')::numeric,
    nullif(p_payload->>'vendor_charges_distributed_at', '')::timestamptz
  )
  returning * into v_row;

  return v_row;
end;
$$;
