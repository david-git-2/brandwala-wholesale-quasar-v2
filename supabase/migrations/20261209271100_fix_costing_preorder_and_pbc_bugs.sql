-- Fix Group B5 Preorder & Product-Based Costing bugs:
-- 1. Preserve explicit costing_price_gbp/bdt overrides in update_costing_file_item_offer
--    against BEFORE UPDATE trigger apply_costing_item_calculations.
-- 2. Enforce quantity > 0 and price_gbp >= 0 on product_based_costing_items (NOT VALID for existing rows).
-- 3. Fix ambiguous RETURNING id in 4-arg create_costing_file.
-- 4. Enforce created_by_email = current_user_email() on customer drafts in 4-arg create_costing_file_item_request.
-- 5. Add SET search_path and can_manage_costing_item authorization checks to
--    recalculate_product_based_costing_file_offer_prices and update_product_based_costing_items_order.

CREATE OR REPLACE FUNCTION "public"."apply_costing_item_calculations"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
  v_cargo_rate_1kg numeric(12,2);
  v_cargo_rate_2kg numeric(12,2);
  v_conversion_rate numeric(12,2);
  v_admin_profit_rate numeric(12,2);
  v_total_weight integer;
  v_auxiliary_price_gbp numeric(12,2);
  v_item_price_gbp numeric(12,2);
  v_cargo_rate numeric(12,2);
  v_costing_price_gbp numeric(12,2);
  v_costing_price_bdt integer;
  v_calculated_offer_price_bdt integer;
begin
  select
    cf.cargo_rate_1kg,
    cf.cargo_rate_2kg,
    cf.conversion_rate,
    cf.admin_profit_rate
  into
    v_cargo_rate_1kg,
    v_cargo_rate_2kg,
    v_conversion_rate,
    v_admin_profit_rate
  from public.costing_files cf
  where cf.id = new.costing_file_id;

  v_total_weight := coalesce(new.product_weight, 0) + coalesce(new.package_weight, 0);
  v_auxiliary_price_gbp := public.calculate_costing_auxiliary_price_gbp(
    new.price_in_web_gbp,
    new.delivery_price_gbp
  )::numeric(12,2);

  v_item_price_gbp := round(
    (
      coalesce(new.price_in_web_gbp, 0)
      + coalesce(new.delivery_price_gbp, 0)
      + coalesce(v_auxiliary_price_gbp, 0)
    )::numeric,
    2
  );

  if coalesce(new.cargo_rate_is_manual, false) and new.cargo_rate is not null then
    v_cargo_rate := round(new.cargo_rate::numeric, 2);
  elsif v_item_price_gbp > 10 then
    v_cargo_rate := coalesce(v_cargo_rate_2kg, 0);
  else
    v_cargo_rate := coalesce(v_cargo_rate_1kg, 0);
  end if;

  v_cargo_rate := round(v_cargo_rate::numeric, 2);

  v_costing_price_gbp := round(
    (
      coalesce(v_item_price_gbp, 0)
      + (coalesce(v_total_weight, 0) / 1000.0) * coalesce(v_cargo_rate, 0)
    )::numeric,
    2
  );

  v_costing_price_bdt := public.round_bdt_up_to_zero_or_five(
    coalesce(v_costing_price_gbp, 0) * coalesce(v_conversion_rate, 0)
  );

  v_calculated_offer_price_bdt := public.round_bdt_up_to_zero_or_five(
    v_costing_price_bdt + (v_costing_price_bdt * coalesce(v_admin_profit_rate, 0) / 100.0)
  );

  if tg_op = 'UPDATE' and current_setting('app.costing_item_offer_override', true) = 'on' then
    v_auxiliary_price_gbp := coalesce(new.auxiliary_price_gbp, v_auxiliary_price_gbp);
    v_item_price_gbp := coalesce(new.item_price_gbp, v_item_price_gbp);
    v_cargo_rate := round(coalesce(new.cargo_rate, v_cargo_rate)::numeric, 2);
    v_costing_price_gbp := round(coalesce(new.costing_price_gbp, v_costing_price_gbp)::numeric, 2);
    v_costing_price_bdt := coalesce(new.costing_price_bdt, v_costing_price_bdt);
    v_calculated_offer_price_bdt := public.round_bdt_up_to_zero_or_five(
      v_costing_price_bdt + (v_costing_price_bdt * coalesce(v_admin_profit_rate, 0) / 100.0)
    );
  end if;

  new.auxiliary_price_gbp := v_auxiliary_price_gbp;
  new.item_price_gbp := v_item_price_gbp;
  new.cargo_rate := v_cargo_rate;
  new.costing_price_gbp := v_costing_price_gbp;
  new.costing_price_bdt := v_costing_price_bdt;
  new.offer_price_bdt := coalesce(new.offer_price_override_bdt, v_calculated_offer_price_bdt);

  return new;
end;
$$;

CREATE OR REPLACE FUNCTION "public"."update_costing_file_item_offer"("p_id" bigint, "p_auxiliary_price_gbp" numeric DEFAULT NULL::numeric, "p_item_price_gbp" numeric DEFAULT NULL::numeric, "p_cargo_rate" numeric DEFAULT NULL::numeric, "p_costing_price_gbp" numeric DEFAULT NULL::numeric, "p_costing_price_bdt" integer DEFAULT NULL::integer, "p_offer_price_override_bdt" integer DEFAULT NULL::integer) RETURNS TABLE("id" bigint, "auxiliary_price_gbp" numeric, "item_price_gbp" numeric, "cargo_rate" numeric, "costing_price_gbp" numeric, "costing_price_bdt" integer, "offer_price_override_bdt" integer, "offer_price_bdt" integer, "updated_at" timestamp with time zone)
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
begin
  perform set_config('app.costing_item_offer_override', 'on', true);

  return query
    with updated as (
      update public.costing_file_items cfi
      set
        auxiliary_price_gbp = coalesce(p_auxiliary_price_gbp, cfi.auxiliary_price_gbp),
        item_price_gbp = coalesce(p_item_price_gbp, cfi.item_price_gbp),
        cargo_rate = coalesce(p_cargo_rate, cfi.cargo_rate),
        costing_price_gbp = coalesce(p_costing_price_gbp, cfi.costing_price_gbp),
        costing_price_bdt = coalesce(p_costing_price_bdt, cfi.costing_price_bdt),
        offer_price_override_bdt = p_offer_price_override_bdt
      from public.costing_files cf
      where cf.id = cfi.costing_file_id
        and cfi.id = p_id
        and public.can_admin_manage_costing_file(cf.tenant_id)
      returning
        cfi.id,
        cfi.auxiliary_price_gbp,
        cfi.item_price_gbp,
        cfi.cargo_rate,
        cfi.costing_price_gbp,
        cfi.costing_price_bdt,
        cfi.offer_price_override_bdt,
        cfi.offer_price_bdt,
        cfi.updated_at
    )
    select *
    from updated;

  perform set_config('app.costing_item_offer_override', 'off', true);
end;
$$;

CREATE OR REPLACE FUNCTION "public"."create_costing_file"("p_tenant_id" bigint, "p_customer_group_id" bigint, "p_name" "text", "p_market" "text") RETURNS TABLE("id" bigint, "name" "text", "market" "text", "status" "public"."costing_file_status", "customer_group_id" bigint, "tenant_id" bigint, "created_by_email" "text", "created_at" timestamp with time zone, "updated_at" timestamp with time zone)
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
begin
  if trim(coalesce(p_name, '')) = '' then
    raise exception 'Costing file name is required.';
  end if;

  if not exists (
    select 1
    from public.customer_groups cg
    where cg.id = p_customer_group_id
      and cg.tenant_id = p_tenant_id
  ) then
    raise exception 'Customer group does not belong to this tenant.';
  end if;

  if not (
    public.can_admin_manage_costing_file(p_tenant_id)
    or public.can_staff_access_costing_file(p_tenant_id)
    or public.can_customer_access_costing_file(p_customer_group_id)
  ) then
    raise exception 'You do not have permission to create this costing file.';
  end if;

  return query
    insert into public.costing_files as cf (
      tenant_id,
      customer_group_id,
      name,
      market
    )
    values (
      p_tenant_id,
      p_customer_group_id,
      trim(p_name),
      nullif(trim(coalesce(p_market, '')), '')
    )
    returning
      cf.id,
      cf.name,
      cf.market,
      cf.status,
      cf.customer_group_id,
      cf.tenant_id,
      cf.created_by_email,
      cf.created_at,
      cf.updated_at;
end;
$$;

CREATE OR REPLACE FUNCTION "public"."create_costing_file_item_request"("p_costing_file_id" bigint, "p_website_url" "text", "p_quantity" integer, "p_item_type" "text" DEFAULT NULL::"text") RETURNS TABLE("id" bigint, "costing_file_id" bigint, "item_type" "text", "website_url" "text", "quantity" integer, "status" "public"."costing_file_item_status", "created_by_email" "text", "created_at" timestamp with time zone, "updated_at" timestamp with time zone)
    LANGUAGE "sql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
  with inserted as (
    insert into public.costing_file_items (
      costing_file_id,
      item_type,
      website_url,
      quantity
    )
    select
      cf.id,
      nullif(trim(p_item_type), ''),
      trim(p_website_url),
      p_quantity
    from public.costing_files cf
    where cf.id = p_costing_file_id
      and (
        public.can_admin_manage_costing_file(cf.tenant_id)
        or public.can_staff_access_costing_file(cf.tenant_id)
        or (
          cf.status = 'draft'
          and public.can_customer_access_costing_file(cf.customer_group_id)
          and lower(trim(cf.created_by_email)) = public.current_user_email()
        )
      )
    returning
      id,
      costing_file_id,
      item_type,
      website_url,
      quantity,
      status,
      created_by_email,
      created_at,
      updated_at
  )
  select *
  from inserted;
$$;

ALTER TABLE "public"."product_based_costing_items"
  DROP CONSTRAINT IF EXISTS "product_based_costing_items_price_gbp_nonnegative",
  DROP CONSTRAINT IF EXISTS "product_based_costing_items_quantity_positive";

ALTER TABLE "public"."product_based_costing_items"
  ADD CONSTRAINT "product_based_costing_items_price_gbp_nonnegative"
    CHECK ((("price_gbp" IS NULL) OR ("price_gbp" >= (0)::numeric))) NOT VALID,
  ADD CONSTRAINT "product_based_costing_items_quantity_positive"
    CHECK ((("quantity" IS NULL) OR ("quantity" > (0)::numeric))) NOT VALID;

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

  update public.product_based_costing_items
     set offer_price = public.pbc_calculated_offer_price_bdt(
           coalesce(price_gbp, 0),
           coalesce(product_weight, 0),
           coalesce(package_weight, 0),
           coalesce(v_cargo_rate, 0),
           coalesce(v_conversion_rate, 140),
           coalesce(v_profit_rate, 25),
           coalesce(v_vat_rate, 0),
           coalesce(v_offer_pricing_mode, 'landed_cost_plus')
         ),
         is_offer_price_manual = false
   where product_based_costing_file_id = p_file_id
     and (is_offer_price_manual is not true);
end;
$$;

CREATE OR REPLACE FUNCTION "public"."update_product_based_costing_items_order"("p_items" "jsonb") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
  item_row record;
begin
  for item_row in select * from jsonb_to_recordset(p_items) as x(id bigint, sort_order int) loop
    if not exists (
      select 1
      from public.product_based_costing_items pci
      where pci.id = item_row.id
        and public.can_manage_costing_item(pci.product_based_costing_file_id)
    ) then
      raise exception 'not authorized';
    end if;

    update public.product_based_costing_items
    set sort_order = item_row.sort_order
    where id = item_row.id;
  end loop;
end;
$$;
