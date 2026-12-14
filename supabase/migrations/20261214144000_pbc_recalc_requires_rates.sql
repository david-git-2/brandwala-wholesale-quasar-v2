-- Refuse offer recalculation when FX, profit, cargo, or VAT is missing.


CREATE OR REPLACE FUNCTION "public"."pbc_calculated_offer_price_bdt"("p_price_gbp" numeric, "p_product_weight" numeric, "p_package_weight" numeric, "p_cargo_rate" numeric, "p_conversion_rate" numeric, "p_profit_rate" numeric, "p_vat_rate" numeric, "p_offer_pricing_mode" "text") RETURNS numeric
    LANGUAGE "plpgsql" IMMUTABLE
    AS $$
declare
  v_mode text := coalesce(p_offer_pricing_mode, 'landed_cost_plus');
  v_fx numeric := p_conversion_rate;
  v_profit numeric := p_profit_rate;
  v_vat numeric := p_vat_rate;
  v_unit_cost_bdt numeric;
  v_marked_gbp numeric;
begin
  if v_fx is null then
    raise exception 'conversion rate is required';
  end if;
  if v_profit is null then
    raise exception 'profit rate is required';
  end if;
  if v_mode = 'gbp_vat_then_profit' and v_vat is null then
    raise exception 'VAT rate is required';
  end if;
  if v_mode <> 'gbp_vat_then_profit' and p_cargo_rate is null then
    raise exception 'cargo rate is required';
  end if;

  if v_mode = 'gbp_vat_then_profit' then
    v_marked_gbp := round(
      coalesce(p_price_gbp, 0) * (1 + v_vat / 100.0) * (1 + v_profit / 100.0),
      2
    );
    return public.round_bdt_up_to_zero_or_five(ceil(v_marked_gbp * v_fx - 1e-9));
  end if;

  v_unit_cost_bdt := ceil(
    round(
      (coalesce(p_price_gbp, 0) + ((coalesce(p_product_weight, 0) + coalesce(p_package_weight, 0)) / 1000.0) * coalesce(p_cargo_rate, 0)),
      2
    ) * v_fx - 1e-9
  );
  return public.round_bdt_up_to_zero_or_five(v_unit_cost_bdt + (v_unit_cost_bdt * v_profit / 100.0));
end;
$$;

CREATE OR REPLACE FUNCTION "public"."recalculate_product_based_costing_file_offer_prices"("p_file_id" bigint) RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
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
  if coalesce(v_offer_pricing_mode, 'landed_cost_plus') = 'gbp_vat_then_profit' then
    if v_vat_rate is null then
      raise exception 'VAT rate is required before recalculating offers';
    end if;
  elsif v_cargo_rate is null then
    raise exception 'cargo rate is required before recalculating offers';
  end if;

  update public.product_based_costing_items
     set offer_price = public.pbc_calculated_offer_price_bdt(
           coalesce(price_gbp, 0),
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
