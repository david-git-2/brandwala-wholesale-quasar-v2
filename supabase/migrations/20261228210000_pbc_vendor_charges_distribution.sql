-- Add vendor shipping, tax, other charges (buy currency, prefilled 0) and distribution toggle
-- to product_based_costing_files, and include distributed per-unit cost in pricing/summary RPCs.

ALTER TABLE public.product_based_costing_files
  ADD COLUMN IF NOT EXISTS vendor_shipping_charge numeric(12,2) NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS vendor_tax_charge numeric(12,2) NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS vendor_other_charge numeric(12,2) NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS distribute_vendor_charges boolean NOT NULL DEFAULT false;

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

DROP FUNCTION IF EXISTS public.pbc_calculated_offer_price_bdt(numeric, numeric, numeric, numeric, numeric, numeric, numeric, text);

CREATE OR REPLACE FUNCTION public.pbc_calculated_offer_price_bdt(
  p_price_gbp numeric,
  p_product_weight numeric,
  p_package_weight numeric,
  p_cargo_rate numeric,
  p_conversion_rate numeric,
  p_profit_rate numeric,
  p_vat_rate numeric,
  p_offer_pricing_mode text,
  p_extra_unit_charge numeric DEFAULT 0
) RETURNS numeric
LANGUAGE plpgsql
IMMUTABLE
AS $$
declare
  v_mode text := coalesce(p_offer_pricing_mode, 'landed_cost_plus');
  v_fx numeric := coalesce(p_conversion_rate, 140);
  v_profit numeric := coalesce(p_profit_rate, 0);
  v_vat numeric := coalesce(p_vat_rate, 0);
  v_extra numeric := greatest(coalesce(p_extra_unit_charge, 0), 0);
  v_unit_cost_bdt numeric;
  v_marked_gbp numeric;
begin
  if v_mode = 'gbp_vat_then_profit' then
    v_marked_gbp := round(
      (coalesce(p_price_gbp, 0) * (1 + v_vat / 100.0) + v_extra) * (1 + v_profit / 100.0),
      2
    );
    return public.round_bdt_up_to_zero_or_five(ceil(v_marked_gbp * v_fx - 1e-9));
  end if;

  v_unit_cost_bdt := ceil(
    round(
      (
        coalesce(p_price_gbp, 0)
        + v_extra
        + ((coalesce(p_product_weight, 0) + coalesce(p_package_weight, 0)) / 1000.0) * coalesce(p_cargo_rate, 0)
      ),
      2
    ) * v_fx - 1e-9
  );
  return public.round_bdt_up_to_zero_or_five(v_unit_cost_bdt + (v_unit_cost_bdt * v_profit / 100.0));
end;
$$;

ALTER FUNCTION public.pbc_calculated_offer_price_bdt(numeric, numeric, numeric, numeric, numeric, numeric, numeric, text, numeric) OWNER TO postgres;
GRANT ALL ON FUNCTION public.pbc_calculated_offer_price_bdt(numeric, numeric, numeric, numeric, numeric, numeric, numeric, text, numeric) TO anon;
GRANT ALL ON FUNCTION public.pbc_calculated_offer_price_bdt(numeric, numeric, numeric, numeric, numeric, numeric, numeric, text, numeric) TO authenticated;
GRANT ALL ON FUNCTION public.pbc_calculated_offer_price_bdt(numeric, numeric, numeric, numeric, numeric, numeric, numeric, text, numeric) TO service_role;

CREATE OR REPLACE FUNCTION public.recalculate_product_based_costing_file_offer_prices(p_file_id bigint) RETURNS void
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
  v_shipping numeric;
  v_tax numeric;
  v_other numeric;
  v_distribute boolean;
  v_total_qty numeric;
  v_extra_unit_gbp numeric := 0;
begin
  if not public.can_manage_costing_item(p_file_id) then
    raise exception 'not authorized';
  end if;

  select
    conversion_rate,
    cargo_rate_kg_gbp,
    profit_rate,
    vat_rate,
    offer_pricing_mode::text,
    coalesce(vendor_shipping_charge, 0),
    coalesce(vendor_tax_charge, 0),
    coalesce(vendor_other_charge, 0),
    coalesce(distribute_vendor_charges, false)
  into
    v_conversion_rate,
    v_cargo_rate,
    v_profit_rate,
    v_vat_rate,
    v_offer_pricing_mode,
    v_shipping,
    v_tax,
    v_other,
    v_distribute
  from public.product_based_costing_files
  where id = p_file_id;

  if v_distribute then
    select coalesce(sum(greatest(coalesce(quantity, 0), 0)), 0)
      into v_total_qty
      from public.product_based_costing_items
     where product_based_costing_file_id = p_file_id;

    if v_total_qty > 0 then
      v_extra_unit_gbp := (v_shipping + v_tax + v_other) / v_total_qty;
    end if;
  end if;

  update public.product_based_costing_items
     set offer_price = public.pbc_calculated_offer_price_bdt(
           coalesce(price_gbp, 0),
           coalesce(product_weight, 0),
           coalesce(package_weight, 0),
           coalesce(v_cargo_rate, 0),
           coalesce(v_conversion_rate, 140),
           coalesce(v_profit_rate, 25),
           coalesce(v_vat_rate, 0),
           coalesce(v_offer_pricing_mode, 'landed_cost_plus'),
           v_extra_unit_gbp
         ),
         is_offer_price_manual = false
   where product_based_costing_file_id = p_file_id
     and (is_offer_price_manual is not true);
end;
$$;

DROP FUNCTION IF EXISTS public.get_product_based_costing_file_summary(bigint, numeric, numeric, numeric, numeric, text);

CREATE OR REPLACE FUNCTION public.get_product_based_costing_file_summary(
  p_file_id bigint,
  p_conversion_rate numeric DEFAULT NULL::numeric,
  p_cargo_rate_kg_gbp numeric DEFAULT NULL::numeric,
  p_profit_rate numeric DEFAULT NULL::numeric,
  p_vat_rate numeric DEFAULT NULL::numeric,
  p_offer_pricing_mode text DEFAULT NULL::text,
  p_vendor_shipping_charge numeric DEFAULT NULL::numeric,
  p_vendor_tax_charge numeric DEFAULT NULL::numeric,
  p_vendor_other_charge numeric DEFAULT NULL::numeric,
  p_distribute_vendor_charges boolean DEFAULT NULL::boolean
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
      greatest(coalesce(p_vendor_shipping_charge, f.vendor_shipping_charge, 0), 0)::numeric as vendor_shipping_charge,
      greatest(coalesce(p_vendor_tax_charge, f.vendor_tax_charge, 0), 0)::numeric as vendor_tax_charge,
      greatest(coalesce(p_vendor_other_charge, f.vendor_other_charge, 0), 0)::numeric as vendor_other_charge,
      coalesce(p_distribute_vendor_charges, f.distribute_vendor_charges, false) as distribute_vendor_charges
    from public.product_based_costing_files f
    where f.id = p_file_id
      and public.can_view_costing_item(p_file_id)
  ),
  qty_tot as (
    select
      coalesce(sum(greatest(coalesce(i.quantity, 0), 0)), 0)::numeric as total_qty
    from public.product_based_costing_items i
    where i.product_based_costing_file_id = p_file_id
  ),
  lines as (
    select
      i.id,
      greatest(coalesce(i.quantity, 0), 0)::numeric as qty,
      coalesce(i.price_gbp, 0)::numeric as price_gbp_n,
      coalesce(i.product_weight, 0)::numeric as product_weight_n,
      coalesce(i.package_weight, 0)::numeric as package_weight_n,
      coalesce(i.product_weight, 0) + coalesce(i.package_weight, 0) as weight_g,
      coalesce(i.is_offer_price_manual, false) as is_offer_price_manual,
      i.offer_price,
      fc.conversion_rate,
      fc.cargo_rate,
      fc.profit_rate,
      fc.vat_rate,
      fc.offer_pricing_mode,
      case
        when fc.distribute_vendor_charges and qt.total_qty > 0 then
          (fc.vendor_shipping_charge + fc.vendor_tax_charge + fc.vendor_other_charge) / qt.total_qty
        else 0::numeric
      end as extra_unit_charge_gbp
    from public.product_based_costing_items i
    inner join file_ctx fc on true
    inner join qty_tot qt on true
    where i.product_based_costing_file_id = p_file_id
  ),
  line_metrics as (
    select
      l.*,
      round((l.price_gbp_n + l.extra_unit_charge_gbp + (l.weight_g / 1000.0) * l.cargo_rate)::numeric, 2) as unit_cost_gbp,
      ceil(
        round((l.price_gbp_n + l.extra_unit_charge_gbp + (l.weight_g / 1000.0) * l.cargo_rate)::numeric, 2) * l.conversion_rate - 1e-9
      )::numeric as unit_cost_bdt,
      public.pbc_calculated_offer_price_bdt(
        l.price_gbp_n,
        l.product_weight_n,
        l.package_weight_n,
        l.cargo_rate,
        l.conversion_rate,
        l.profit_rate,
        l.vat_rate,
        l.offer_pricing_mode,
        l.extra_unit_charge_gbp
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
      (select distribute_vendor_charges from file_ctx limit 1) as distribute_vendor_charges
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
      'distribute_vendor_charges', coalesce(a.distribute_vendor_charges, false),
      'distributed_charge_per_unit_gbp',
        case
          when coalesce(a.distribute_vendor_charges, false) and a.total_quantity > 0 then
            (coalesce(a.vendor_shipping_charge, 0) + coalesce(a.vendor_tax_charge, 0) + coalesce(a.vendor_other_charge, 0)) / a.total_quantity
          else 0
        end,
      'total_cost_gbp',
        a.goods_cost_gbp
        + a.cargo_cost_gbp
        + case
            when coalesce(a.distribute_vendor_charges, false) then
              coalesce(a.vendor_shipping_charge, 0) + coalesce(a.vendor_tax_charge, 0) + coalesce(a.vendor_other_charge, 0)
            else 0
          end,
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
      'distribute_vendor_charges', false,
      'distributed_charge_per_unit_gbp', 0,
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

ALTER FUNCTION public.get_product_based_costing_file_summary(bigint, numeric, numeric, numeric, numeric, text, numeric, numeric, numeric, boolean) OWNER TO postgres;
GRANT ALL ON FUNCTION public.get_product_based_costing_file_summary(bigint, numeric, numeric, numeric, numeric, text, numeric, numeric, numeric, boolean) TO anon;
GRANT ALL ON FUNCTION public.get_product_based_costing_file_summary(bigint, numeric, numeric, numeric, numeric, text, numeric, numeric, numeric, boolean) TO authenticated;
GRANT ALL ON FUNCTION public.get_product_based_costing_file_summary(bigint, numeric, numeric, numeric, numeric, text, numeric, numeric, numeric, boolean) TO service_role;

CREATE OR REPLACE FUNCTION public.create_product_based_costing_file_for_tenant(p_payload jsonb) RETURNS public.product_based_costing_files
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
    vendor_shipping_charge, vendor_tax_charge, vendor_other_charge, distribute_vendor_charges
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
    coalesce(nullif(p_payload->>'distribute_vendor_charges', '')::boolean, false)
  )
  returning * into v_row;

  return v_row;
end;
$$;
