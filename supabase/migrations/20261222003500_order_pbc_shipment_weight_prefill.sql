-- Order & PBC package_weight prefill from last 8 shipment lines + buffer,
-- line-level weights on shop_order_items, and recent shipment weights RPC.

-- 1. Schema: Add line-level weight columns to shop_order_items + backfill existing rows
ALTER TABLE public.shop_order_items
  ADD COLUMN IF NOT EXISTS product_weight_gm numeric(12,3),
  ADD COLUMN IF NOT EXISTS package_weight_gm numeric(12,3);

UPDATE public.shop_order_items soi
SET
  product_weight_gm = COALESCE(soi.product_weight_gm, p.product_weight),
  package_weight_gm = COALESCE(soi.package_weight_gm, p.package_weight)
FROM public.products p
WHERE soi.product_id = p.id
  AND COALESCE(soi.is_gift, false) = false
  AND (soi.product_weight_gm IS NULL OR soi.package_weight_gm IS NULL);

-- 2. Shared helper: compute prefill package_weight from last N non-cancelled shipment lines
CREATE OR REPLACE FUNCTION public.compute_product_shipment_package_weight_prefill(
  p_tenant_id bigint,
  p_product_id bigint,
  p_buffer_pct numeric DEFAULT 10,
  p_limit integer DEFAULT 8
) RETURNS numeric
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_books_tenant_id bigint;
  v_avg_weight numeric;
  v_limit integer;
BEGIN
  IF p_tenant_id IS NULL OR p_product_id IS NULL THEN
    RETURN NULL;
  END IF;

  v_books_tenant_id := public.resolve_books_tenant_id(p_tenant_id);
  IF v_books_tenant_id IS NULL THEN
    RETURN NULL;
  END IF;

  v_limit := GREATEST(COALESCE(p_limit, 8), 1);

  SELECT AVG(sub.package_weight)
  INTO v_avg_weight
  FROM (
    SELECT gsi.package_weight
    FROM public.global_shipment_items gsi
    INNER JOIN public.global_shipments gs ON gs.id = gsi.shipment_id
    WHERE gs.tenant_id = v_books_tenant_id
      AND gsi.product_id = p_product_id
      AND gs.status <> 'cancelled'
      AND COALESCE(gsi.package_weight, 0) > 0
    ORDER BY gsi.created_at DESC, gsi.id DESC
    LIMIT v_limit
  ) sub;

  IF v_avg_weight IS NULL THEN
    RETURN NULL;
  END IF;

  RETURN ROUND(v_avg_weight * (1 + COALESCE(p_buffer_pct, 0) / 100.0), 0);
END;
$$;

ALTER FUNCTION public.compute_product_shipment_package_weight_prefill(bigint, bigint, numeric, integer) OWNER TO postgres;
GRANT ALL ON FUNCTION public.compute_product_shipment_package_weight_prefill(bigint, bigint, numeric, integer) TO authenticated;
GRANT ALL ON FUNCTION public.compute_product_shipment_package_weight_prefill(bigint, bigint, numeric, integer) TO service_role;

-- 3. History RPC: list_product_recent_shipment_weights
CREATE OR REPLACE FUNCTION public.list_product_recent_shipment_weights(
  p_tenant_id bigint,
  p_product_id bigint,
  p_limit integer DEFAULT 8
) RETURNS TABLE (
  shipment_item_id bigint,
  shipment_id bigint,
  shipment_name text,
  shipment_status text,
  received_date date,
  created_at timestamptz,
  ordered_quantity integer,
  product_weight numeric,
  package_weight numeric,
  total_weight numeric
)
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_books_tenant_id bigint;
  v_limit integer;
BEGIN
  IF p_tenant_id IS NULL OR p_product_id IS NULL THEN
    RAISE EXCEPTION 'tenant_id and product_id are required';
  END IF;

  v_books_tenant_id := public.resolve_books_tenant_id(p_tenant_id);

  IF NOT (
    public.user_can_manage_books_tenant(v_books_tenant_id)
    OR public.is_tenant_staff(p_tenant_id)
    OR public.can_staff_access_costing_file(p_tenant_id)
    OR public.can_admin_manage_costing_file(p_tenant_id)
  ) THEN
    RAISE EXCEPTION 'access denied';
  END IF;

  v_limit := GREATEST(COALESCE(p_limit, 8), 1);

  RETURN QUERY
  SELECT
    gsi.id AS shipment_item_id,
    gs.id AS shipment_id,
    gs.name AS shipment_name,
    gs.status AS shipment_status,
    gs.received_date,
    gsi.created_at,
    gsi.ordered_quantity,
    gsi.product_weight,
    gsi.package_weight,
    (COALESCE(gsi.product_weight, 0) + COALESCE(gsi.package_weight, 0)) AS total_weight
  FROM public.global_shipment_items gsi
  INNER JOIN public.global_shipments gs ON gs.id = gsi.shipment_id
  WHERE gs.tenant_id = v_books_tenant_id
    AND gsi.product_id = p_product_id
    AND gs.status <> 'cancelled'
    AND COALESCE(gsi.package_weight, 0) > 0
  ORDER BY gsi.created_at DESC, gsi.id DESC
  LIMIT v_limit;
END;
$$;

ALTER FUNCTION public.list_product_recent_shipment_weights(bigint, bigint, integer) OWNER TO postgres;
GRANT ALL ON FUNCTION public.list_product_recent_shipment_weights(bigint, bigint, integer) TO authenticated;
GRANT ALL ON FUNCTION public.list_product_recent_shipment_weights(bigint, bigint, integer) TO service_role;

-- 4. BEFORE INSERT trigger on shop_order_items to prefill product_weight_gm, package_weight_gm, and weight_kg
CREATE OR REPLACE FUNCTION public.trg_prefill_shop_order_item_weights() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_order_tenant_id bigint;
  v_prod_weight numeric;
BEGIN
  IF NEW.product_id IS NULL OR COALESCE(NEW.is_gift, false) = true THEN
    RETURN NEW;
  END IF;

  SELECT o.tenant_id
  INTO v_order_tenant_id
  FROM public.shop_orders o
  WHERE o.id = NEW.order_id;

  IF v_order_tenant_id IS NULL THEN
    RETURN NEW;
  END IF;

  IF NEW.product_weight_gm IS NULL THEN
    SELECT p.product_weight
    INTO v_prod_weight
    FROM public.products p
    WHERE p.id = NEW.product_id;

    NEW.product_weight_gm := v_prod_weight;
  END IF;

  IF NEW.package_weight_gm IS NULL THEN
    NEW.package_weight_gm := public.compute_product_shipment_package_weight_prefill(
      v_order_tenant_id,
      NEW.product_id,
      10,
      8
    );
  END IF;

  IF NEW.weight_kg IS NULL AND (NEW.product_weight_gm IS NOT NULL OR NEW.package_weight_gm IS NOT NULL) THEN
    NEW.weight_kg := (COALESCE(NEW.product_weight_gm, 0) + COALESCE(NEW.package_weight_gm, 0)) / 1000.0;
  END IF;

  RETURN NEW;
END;
$$;

ALTER FUNCTION public.trg_prefill_shop_order_item_weights() OWNER TO postgres;

DROP TRIGGER IF EXISTS trg_shop_order_items_prefill_weights ON public.shop_order_items;
CREATE TRIGGER trg_shop_order_items_prefill_weights
  BEFORE INSERT ON public.shop_order_items
  FOR EACH ROW
  EXECUTE FUNCTION public.trg_prefill_shop_order_item_weights();

-- 5. BEFORE INSERT trigger on product_based_costing_items to prefill package_weight when NULL
CREATE OR REPLACE FUNCTION public.trg_prefill_pbc_item_package_weight() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_file_tenant_id bigint;
BEGIN
  IF NEW.product_id IS NULL OR NEW.package_weight IS NOT NULL THEN
    RETURN NEW;
  END IF;

  SELECT pcf.tenant_id
  INTO v_file_tenant_id
  FROM public.product_based_costing_files pcf
  WHERE pcf.id = NEW.product_based_costing_file_id;

  IF v_file_tenant_id IS NOT NULL THEN
    NEW.package_weight := public.compute_product_shipment_package_weight_prefill(
      v_file_tenant_id,
      NEW.product_id,
      10,
      8
    );
  END IF;

  RETURN NEW;
END;
$$;

ALTER FUNCTION public.trg_prefill_pbc_item_package_weight() OWNER TO postgres;

DROP TRIGGER IF EXISTS trg_product_based_costing_items_prefill_package_weight ON public.product_based_costing_items;
CREATE TRIGGER trg_product_based_costing_items_prefill_package_weight
  BEFORE INSERT ON public.product_based_costing_items
  FOR EACH ROW
  EXECUTE FUNCTION public.trg_prefill_pbc_item_package_weight();

-- 6. Update backlog->PBC RPCs so package_weight is prefilled by trigger from shipment history
CREATE OR REPLACE FUNCTION public.add_pbc_backlog_to_costing_file(
  p_file_id bigint,
  p_backlog_ids bigint[]
) RETURNS SETOF bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_file public.product_based_costing_files%ROWTYPE;
  v_backlog public.product_based_costing_backlog_items%ROWTYPE;
  v_new_item_id bigint;
BEGIN
  SELECT * INTO v_file
  FROM public.product_based_costing_files
  WHERE id = p_file_id;

  IF v_file.id IS NULL THEN
    RAISE EXCEPTION 'costing file % not found', p_file_id;
  END IF;

  IF NOT (
    public.can_admin_manage_costing_file(v_file.tenant_id)
    OR public.can_staff_access_costing_file(v_file.tenant_id)
  ) THEN
    RAISE EXCEPTION 'access denied for tenant %', v_file.tenant_id;
  END IF;

  IF v_file.profile_id IS NULL THEN
    RAISE EXCEPTION 'costing file % must have a profile_id assigned before consuming backlog', p_file_id;
  END IF;

  IF p_backlog_ids IS NULL OR array_length(p_backlog_ids, 1) IS NULL THEN
    RETURN;
  END IF;

  FOR v_backlog IN
    SELECT *
    FROM public.product_based_costing_backlog_items
    WHERE id = ANY(p_backlog_ids)
      AND tenant_id = v_file.tenant_id
      AND profile_id = v_file.profile_id
  LOOP
    INSERT INTO public.product_based_costing_items (
      product_based_costing_file_id,
      product_id,
      name,
      image_url,
      quantity,
      confirmed_quantity,
      delivered_quantity,
      price_gbp,
      product_weight,
      package_weight,
      barcode,
      product_code
    )
    VALUES (
      v_file.id,
      v_backlog.product_id,
      v_backlog.name,
      v_backlog.image_url,
      v_backlog.open_quantity,
      v_backlog.open_quantity,
      NULL,
      v_backlog.price_gbp,
      v_backlog.product_weight::integer,
      NULL,
      v_backlog.barcode,
      v_backlog.product_code
    )
    RETURNING id INTO v_new_item_id;

    DELETE FROM public.product_based_costing_backlog_items
    WHERE id = v_backlog.id;

    RETURN NEXT v_new_item_id;
  END LOOP;

  RETURN;
END;
$$;

CREATE OR REPLACE FUNCTION public.add_pbc_backlog_to_file(
  p_file_id bigint,
  p_backlog_ids bigint[]
) RETURNS bigint[]
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_file public.product_based_costing_files%ROWTYPE;
  v_backlog public.product_based_costing_backlog_items%ROWTYPE;
  v_new_item_id bigint;
  v_added_ids bigint[] := ARRAY[]::bigint[];
BEGIN
  SELECT * INTO v_file
  FROM public.product_based_costing_files
  WHERE id = p_file_id;

  IF v_file.id IS NULL THEN
    RAISE EXCEPTION 'costing file % not found', p_file_id;
  END IF;

  IF NOT (
    public.can_admin_manage_costing_file(v_file.tenant_id)
    OR public.can_staff_access_costing_file(v_file.tenant_id)
  ) THEN
    RAISE EXCEPTION 'access denied for tenant %', v_file.tenant_id;
  END IF;

  IF v_file.profile_id IS NULL THEN
    RAISE EXCEPTION 'costing file % must have a profile_id assigned before consuming backlog', p_file_id;
  END IF;

  IF p_backlog_ids IS NULL OR array_length(p_backlog_ids, 1) IS NULL THEN
    RETURN v_added_ids;
  END IF;

  FOR v_backlog IN
    SELECT *
    FROM public.product_based_costing_backlog_items
    WHERE id = ANY(p_backlog_ids)
      AND tenant_id = v_file.tenant_id
      AND profile_id = v_file.profile_id
  LOOP
    INSERT INTO public.product_based_costing_items (
      product_based_costing_file_id,
      product_id,
      name,
      image_url,
      quantity,
      confirmed_quantity,
      delivered_quantity,
      price_gbp,
      product_weight,
      package_weight,
      barcode,
      product_code
    )
    VALUES (
      v_file.id,
      v_backlog.product_id,
      v_backlog.name,
      v_backlog.image_url,
      v_backlog.open_quantity,
      v_backlog.open_quantity,
      NULL,
      v_backlog.price_gbp,
      v_backlog.product_weight::integer,
      NULL,
      v_backlog.barcode,
      v_backlog.product_code
    )
    RETURNING id INTO v_new_item_id;

    DELETE FROM public.product_based_costing_backlog_items
    WHERE id = v_backlog.id;

    v_added_ids := array_append(v_added_ids, v_new_item_id);
  END LOOP;

  RETURN v_added_ids;
END;
$$;

-- 7. Update add_child_line_to_parent_shipment: raw last-8 avg (0% buffer) for costing_item & shop_order_item
CREATE OR REPLACE FUNCTION public.add_child_line_to_parent_shipment(
  p_parent_shipment_id bigint,
  p_source_type text,
  p_source_id bigint
) RETURNS public.global_shipment_items
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  v_shipment public.global_shipments;
  v_row public.global_shipment_items;
  v_source_type text;
  v_child_tenant_id bigint;
  v_prod record;
  v_vendor_id bigint;
begin
  v_source_type := lower(trim(coalesce(p_source_type, '')));

  if v_source_type not in ('order_item', 'costing_item', 'shop_order_item') then
    raise exception 'invalid source_type: %', p_source_type;
  end if;

  select * into v_shipment
  from public.global_shipments
  where id = p_parent_shipment_id;

  if v_shipment.id is null then
    raise exception 'shipment not found';
  end if;

  if not public.user_can_manage_books_tenant(v_shipment.tenant_id) then
    raise exception 'not allowed';
  end if;

  if v_source_type = 'order_item' then
    -- Legacy Order Pull
    select o.tenant_id into v_child_tenant_id
    from public.order_items oi
    inner join public.orders o on o.id = oi.order_id
    where oi.id = p_source_id
      and o.tenant_id = v_shipment.tenant_id
      and oi.shipment_id is null;

    if v_child_tenant_id is null then
      raise exception 'order item not available for procurement';
    end if;

    select barcode, product_code, product_weight, package_weight into v_prod
    from public.products
    where id = (select product_id from public.order_items where id = p_source_id);

    insert into public.global_shipment_items (
      shipment_id,
      product_id,
      name,
      ordered_quantity,
      image_url,
      add_method,
      purchase_price,
      product_weight,
      package_weight,
      barcode,
      product_code,
      source_child_tenant_id,
      source_type,
      source_id
    )
    select
      p_parent_shipment_id,
      oi.product_id,
      oi.name,
      greatest(coalesce(oi.ordered_quantity, 0), 0),
      oi.image_url,
      'order'::public.global_shipment_item_add_method,
      coalesce(oi.price_gbp, 0.00),
      coalesce(v_prod.product_weight, 0.00),
      coalesce(v_prod.package_weight, 0.00),
      v_prod.barcode,
      v_prod.product_code,
      v_child_tenant_id,
      'order_item',
      oi.id
    from public.order_items oi
    where oi.id = p_source_id
    returning * into v_row;

    update public.order_items
    set shipment_id = p_parent_shipment_id
    where id = p_source_id;

  elsif v_source_type = 'costing_item' then
    -- Costing Pull
    select pcf.tenant_id into v_child_tenant_id
    from public.product_based_costing_items pci
    inner join public.product_based_costing_files pcf on pcf.id = pci.product_based_costing_file_id
    inner join public.tenants t on t.id = pcf.tenant_id
    where pci.id = p_source_id
      and (t.parent_id = v_shipment.tenant_id or pcf.tenant_id = v_shipment.tenant_id)
      and pci.assigned_shipment_id is null;

    if v_child_tenant_id is null then
      raise exception 'costing item not available for procurement';
    end if;

    select product_weight, package_weight into v_prod
    from public.products
    where id = (select product_id from public.product_based_costing_items where id = p_source_id);

    insert into public.global_shipment_items (
      shipment_id,
      product_id,
      name,
      ordered_quantity,
      image_url,
      add_method,
      purchase_price,
      product_weight,
      package_weight,
      barcode,
      product_code,
      source_child_tenant_id,
      source_type,
      source_id
    )
    select
      p_parent_shipment_id,
      pci.product_id,
      pci.name,
      greatest(coalesce(pci.quantity, 0), 0),
      pci.image_url,
      'costing'::public.global_shipment_item_add_method,
      coalesce(pci.price_gbp, 0.00),
      coalesce(v_prod.product_weight, 0.00),
      coalesce(public.compute_product_shipment_package_weight_prefill(v_shipment.tenant_id, pci.product_id, 0, 8), 0.00),
      pci.barcode,
      pci.product_code,
      v_child_tenant_id,
      'costing_item',
      pci.id
    from public.product_based_costing_items pci
    where pci.id = p_source_id
    returning * into v_row;

    update public.product_based_costing_items
    set assigned_shipment_id = p_parent_shipment_id
    where id = p_source_id;

  elsif v_source_type = 'shop_order_item' then
    -- Shop Order Pull
    select o.tenant_id into v_child_tenant_id
    from public.shop_order_items oi
    inner join public.shop_orders o on o.id = oi.order_id
    inner join public.tenants t on t.id = o.tenant_id
    where oi.id = p_source_id
      and t.parent_id = v_shipment.tenant_id
      and oi.procurement_pulled = false
      and o.status = 'placed';

    if v_child_tenant_id is null then
      raise exception 'shop order item not available for procurement';
    end if;

    select barcode, product_code, product_weight, package_weight into v_prod
    from public.products
    where id = (select product_id from public.shop_order_items where id = p_source_id);

    -- Try to match vendor by vendor_code of the shop
    select v.id into v_vendor_id
    from public.shop_order_items oi
    join public.shop_orders o on o.id = oi.order_id
    join public.shops s on s.id = o.shop_id
    join public.vendors v on v.code = s.vendor_code and v.tenant_id = public.resolve_books_tenant_id(o.tenant_id)
    where oi.id = p_source_id
    limit 1;

    insert into public.global_shipment_items (
      shipment_id,
      product_id,
      vendor_id,
      name,
      ordered_quantity,
      image_url,
      add_method,
      purchase_price,
      product_weight,
      package_weight,
      barcode,
      product_code,
      source_child_tenant_id,
      source_type,
      source_id
    )
    select
      p_parent_shipment_id,
      oi.product_id,
      v_vendor_id,
      oi.name,
      greatest(coalesce(oi.quantity, 0), 0),
      oi.image_url,
      'order'::public.global_shipment_item_add_method,
      coalesce(oi.final_price_amount, 0.00),
      coalesce(oi.product_weight_gm, v_prod.product_weight, 0.00),
      coalesce(public.compute_product_shipment_package_weight_prefill(v_shipment.tenant_id, oi.product_id, 0, 8), 0.00),
      v_prod.barcode,
      v_prod.product_code,
      v_child_tenant_id,
      'shop_order_item',
      oi.id
    from public.shop_order_items oi
    where oi.id = p_source_id
    returning * into v_row;

    update public.shop_order_items
    set procurement_pulled = true
    where id = p_source_id;

  end if;

  return v_row;
end;
$$;

-- 8. Update get_shop_order_for_staff (5-arg signature) to return soi.product_weight_gm and soi.package_weight_gm
DROP FUNCTION IF EXISTS public.get_shop_order_for_staff(bigint, bigint);
CREATE OR REPLACE FUNCTION public.get_shop_order_for_staff(p_tenant_id bigint, p_order_id bigint, p_items_limit integer DEFAULT NULL::integer, p_items_cursor_created_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_items_cursor_id bigint DEFAULT NULL::bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_order public.shop_orders%rowtype;
  v_shop_name text;
  v_sell_currency_id bigint;
  v_buy_currency_id bigint;
  v_sell_code text;
  v_sell_symbol text;
  v_buy_code text;
  v_buy_symbol text;
  v_customer_group_name text;
  v_item_count bigint;
  v_total_amount numeric;
  v_collection_source public.collection_source_type;
  v_items jsonb;
  v_items_limit integer;
  v_items_fetch integer;
  v_items_has_more boolean := false;
  v_items_next_cursor jsonb := null;
  v_invoices jsonb;
  v_shipments jsonb;
  v_order_json jsonb;
begin
  if p_tenant_id is null or p_order_id is null then
    raise exception 'tenant required';
  end if;

  if not public.is_tenant_staff(p_tenant_id) then
    raise exception 'access denied';
  end if;

  select *
  into v_order
  from public.shop_orders o
  where o.id = p_order_id;

  if not found then
    raise exception 'order not found';
  end if;

  if v_order.tenant_id is distinct from p_tenant_id then
    raise exception 'tenant mismatch';
  end if;

  select
    s.name,
    s.sell_currency_id,
    s.buy_currency_id,
    sell_gc.code,
    sell_gc.symbol,
    buy_gc.code,
    buy_gc.symbol
  into
    v_shop_name,
    v_sell_currency_id,
    v_buy_currency_id,
    v_sell_code,
    v_sell_symbol,
    v_buy_code,
    v_buy_symbol
  from public.shops s
  left join public.global_currencies sell_gc on sell_gc.id = s.sell_currency_id
  left join public.global_currencies buy_gc on buy_gc.id = s.buy_currency_id
  where s.id = v_order.shop_id;

  select cg.name
  into v_customer_group_name
  from public.customer_groups cg
  where cg.id = v_order.customer_group_id;

  v_collection_source := v_order.collection_source;
  if v_collection_source is null and v_order.global_invoice_id is not null then
    select inv.collection_source
    into v_collection_source
    from public.bills inv
    where inv.id = v_order.global_invoice_id;
  end if;
  if v_collection_source is null and v_order.is_prepaid_snapshot then
    v_collection_source := 'profile'::public.collection_source_type;
  end if;

  select count(*)::bigint
  into v_item_count
  from public.shop_order_items soi
  where soi.order_id = v_order.id;

  select coalesce(
    sum(
      coalesce(
        soi.final_price_amount,
        soi.staff_offer_amount,
        soi.customer_offer_amount,
        soi.unit_sell_price_amount,
        soi.unit_list_price_amount
      ) * soi.quantity
    ),
    0
  )
  into v_total_amount
  from public.shop_order_items soi
  where soi.order_id = v_order.id;

  if v_order.global_invoice_id is not null then
    v_invoices := jsonb_build_array(jsonb_build_object('id', v_order.global_invoice_id));
  else
    v_invoices := '[]'::jsonb;
  end if;

  select coalesce(
    jsonb_agg(jsonb_build_object('id', x.shipment_id) order by x.shipment_id),
    '[]'::jsonb
  )
  into v_shipments
  from (
    select distinct gship.id as shipment_id
    from public.shop_order_items soi
    join public.global_stocks gs on gs.id = soi.global_stock_id
    join public.global_shipment_items gsi on gsi.id = gs.shipment_item_id
    join public.global_shipments gship on gship.id = gsi.shipment_id
    where soi.order_id = v_order.id
  ) x;

  if p_items_limit is not null then
    v_items_limit := greatest(1, least(p_items_limit, 100));
    v_items_fetch := v_items_limit + 1;
  end if;

  with item_source as (
    select
      soi.created_at as item_created_at,
      soi.id as item_id,
      jsonb_build_object(
        'id', soi.id,
        'order_id', soi.order_id,
        'name', soi.name,
        'image_url', soi.image_url,
        'quantity', soi.quantity,
        'created_at', soi.created_at,
        'updated_at', soi.updated_at,
        'product', jsonb_build_object(
          'id', soi.product_id,
          'sku', p.product_code,
          'brand', p.brand,
          'barcode', p.barcode,
          'weight_gm', soi.product_weight_gm,
          'package_weight_gm', soi.package_weight_gm,
          'minimum_order_quantity', coalesce(p.minimum_order_quantity, 1)
        ),
        'pricing', jsonb_build_object(
          'cost', jsonb_build_object(
            'amount', coalesce(soi.cost_price_amount, soi.unit_list_price_amount, p.reference_cost_amount),
            'currency', (
              select jsonb_build_object('id', gc.id, 'code', gc.code, 'symbol', gc.symbol)
              from public.global_currencies gc
              where gc.id = coalesce(
                soi.cost_price_currency_id,
                soi.unit_list_price_currency_id
              )
              limit 1
            )
          ),
          'list', jsonb_build_object(
            'amount', soi.unit_list_price_amount,
            'currency', (
              select jsonb_build_object('id', gc.id, 'code', gc.code, 'symbol', gc.symbol)
              from public.global_currencies gc
              where gc.id = soi.unit_list_price_currency_id
              limit 1
            )
          ),
          'sell', jsonb_build_object(
            'amount', soi.unit_sell_price_amount,
            'currency', (
              select jsonb_build_object('id', gc.id, 'code', gc.code, 'symbol', gc.symbol)
              from public.global_currencies gc
              where gc.id = soi.unit_sell_price_currency_id
              limit 1
            )
          ),
          'minimum_sell', jsonb_build_object(
            'amount', soi.unit_minimum_sell_price_amount,
            'currency', (
              select jsonb_build_object('id', gc.id, 'code', gc.code, 'symbol', gc.symbol)
              from public.global_currencies gc
              where gc.id = soi.unit_minimum_sell_price_currency_id
              limit 1
            )
          ),
          'customer_sell', jsonb_build_object(
            'amount', soi.customer_sell_price_amount,
            'currency', (
              select jsonb_build_object('id', gc.id, 'code', gc.code, 'symbol', gc.symbol)
              from public.global_currencies gc
              where gc.id = soi.customer_sell_price_currency_id
              limit 1
            )
          )
        ),
        'resell_discount', case
          when soi.requested_resell_discount_price_amount is not null then jsonb_build_object(
            'requested_amount', soi.requested_resell_discount_price_amount,
            'requested_currency', (
              select jsonb_build_object('id', gc.id, 'code', gc.code, 'symbol', gc.symbol)
              from public.global_currencies gc
              where gc.id = soi.requested_resell_discount_price_currency_id
              limit 1
            ),
            'reason', soi.resell_discount_request_reason,
            'requested_at', soi.resell_discount_requested_at
          )
          else null
        end,
        'negotiation', jsonb_build_object(
          'status', soi.negotiation_status,
          'customer_decision', soi.customer_decision_status,
          'staff_offer', case
            when soi.staff_offer_amount is not null then jsonb_build_object(
              'amount', soi.staff_offer_amount,
              'currency', (
                select jsonb_build_object('id', gc.id, 'code', gc.code, 'symbol', gc.symbol)
                from public.global_currencies gc
                where gc.id = soi.staff_offer_currency_id
                limit 1
              ),
              'at', soi.staff_offer_at,
              'is_manual', soi.is_first_offer_manual
            )
            else null
          end,
          'customer_offer', case
            when soi.customer_offer_amount is not null then jsonb_build_object(
              'amount', soi.customer_offer_amount,
              'currency', (
                select jsonb_build_object('id', gc.id, 'code', gc.code, 'symbol', gc.symbol)
                from public.global_currencies gc
                where gc.id = soi.customer_offer_currency_id
                limit 1
              ),
              'at', soi.customer_counter_at
            )
            else null
          end,
          'final_offer', case
            when soi.final_price_amount is not null then jsonb_build_object(
              'amount', soi.final_price_amount,
              'currency', (
                select jsonb_build_object('id', gc.id, 'code', gc.code, 'symbol', gc.symbol)
                from public.global_currencies gc
                where gc.id = soi.final_price_currency_id
                limit 1
              ),
              'at', soi.final_offer_at,
              'is_manual', soi.is_final_offer_manual
            )
            else null
          end,
          'weight_kg', soi.weight_kg,
          'confirmed_quantity', soi.confirmed_quantity
        ),
        'fulfillment', jsonb_build_object(
          'returned', soi.returned_quantity,
          'procurement_pulled', soi.procurement_pulled
        ),
        'stock', case
          when soi.global_stock_id is not null then jsonb_build_object(
            'global_stock_id', soi.global_stock_id,
            'global_stock_allocation_id', soi.global_stock_allocation_id,
            'shipment_item_id', gsi.id,
            'shipment_id', gship.id
          )
          else null
        end
      ) as item_json
    from public.shop_order_items soi
    left join public.products p on p.id = soi.product_id
    left join public.global_stocks gs on gs.id = soi.global_stock_id
    left join public.global_shipment_items gsi on gsi.id = gs.shipment_item_id
    left join public.global_shipments gship on gship.id = gsi.shipment_id
    where soi.order_id = v_order.id
      and (
        p_items_cursor_created_at is null
        or (soi.created_at, soi.id) > (p_items_cursor_created_at, p_items_cursor_id)
      )
    order by soi.created_at, soi.id
    limit case when v_items_fetch is not null then v_items_fetch end
  ),
  item_page as (
    select *
    from item_source
    order by item_created_at, item_id
    limit case when v_items_limit is not null then v_items_limit end
  ),
  item_tail as (
    select item_created_at, item_id
    from item_page
    order by item_created_at desc, item_id desc
    limit 1
  )
  select
    coalesce(
      (select jsonb_agg(ip.item_json order by ip.item_created_at, ip.item_id) from item_page ip),
      '[]'::jsonb
    ),
    case
      when v_items_limit is not null then (select count(*) > v_items_limit from item_source)
      else false
    end,
    case
      when v_items_limit is not null and (select count(*) from item_source) > v_items_limit then
        (select jsonb_build_object('created_at', item_created_at, 'id', item_id) from item_tail)
      else null
    end
  into v_items, v_items_has_more, v_items_next_cursor;

  v_order_json := jsonb_build_object(
    'id', v_order.id,
    'tenant_id', v_order.tenant_id,
    'order_no', v_order.order_no,
    'name', v_order.name,
    'cart_id', v_order.cart_id,
    'created_by_email', v_order.created_by_email,
    'placement_scope', v_order.placement_scope,
    'created_at', v_order.created_at,
    'updated_at', v_order.updated_at,
    'placed_at', v_order.placed_at,
    'fulfilled_at', v_order.fulfilled_at,
    'global_invoice_id', v_order.global_invoice_id,
    'collection_source', v_collection_source,
    'hidden_from_customer', v_order.hidden_from_customer,
    'catalog_manual_price_entry', v_order.catalog_manual_price_entry,
    'shop', jsonb_build_object(
      'id', v_order.shop_id,
      'name', v_shop_name,
      'type', v_order.shop_type_snapshot,
      'order_mode', v_order.order_mode_snapshot,
      'is_negotiable', v_order.is_negotiable_snapshot,
      'sell_currency', case
        when v_sell_currency_id is not null then jsonb_build_object(
          'id', v_sell_currency_id,
          'code', v_sell_code,
          'symbol', v_sell_symbol
        )
        else null
      end,
      'buy_currency', case
        when v_buy_currency_id is not null then jsonb_build_object(
          'id', v_buy_currency_id,
          'code', v_buy_code,
          'symbol', v_buy_symbol
        )
        else null
      end
    ),
    'customer', jsonb_build_object(
      'group_id', v_order.customer_group_id,
      'group_name', v_customer_group_name,
      'profile_id', v_order.profile_id
    ),
    'status', jsonb_build_object(
      'value', v_order.status,
      'negotiate_round', v_order.negotiate_round
    ),
    'rates', jsonb_build_object(
      'cargo', v_order.cargo_rate,
      'conversion', v_order.conversion_rate,
      'profit', v_order.profit_rate,
      'first_offer', v_order.first_offer_rate,
      'final_offer', v_order.final_offer_rate,
      'profit_basis', v_order.profit_basis,
      'package_weight_kg', v_order.package_weight_kg
    ),
    'recipient', jsonb_build_object(
      'name', v_order.recipient_name,
      'phone', v_order.recipient_phone,
      'phone_secondary', v_order.recipient_phone_secondary,
      'address', v_order.shipping_address,
      'district', v_order.shipping_district,
      'thana', v_order.shipping_thana,
      'profile_id', v_order.recipient_profile_id,
      'delivery_instructions', v_order.delivery_instructions,
      'is_prepaid', v_order.is_prepaid_snapshot
    ),
    'charges', jsonb_build_object(
      'cod', v_order.cod_charge_amount,
      'delivery', v_order.delivery_charge_amount,
      'print', v_order.print_charge_amount,
      'packing', v_order.packing_charge_amount,
      'discount', v_order.discount_amount,
      'deduct_from_margin', jsonb_build_object(
        'charges', v_order.deduct_charges_from_margin,
        'cod', v_order.deduct_cod_from_margin,
        'delivery', v_order.deduct_delivery_from_margin,
        'print', v_order.deduct_print_from_margin,
        'packing', v_order.deduct_packing_from_margin
      )
    ),
    'totals', jsonb_build_object(
      'item_count', v_item_count,
      'amount', v_total_amount,
      'currency', case
        when v_sell_currency_id is not null then jsonb_build_object(
          'id', v_sell_currency_id,
          'code', v_sell_code,
          'symbol', v_sell_symbol
        )
        else null
      end
    ),
    'courier', jsonb_build_object(
      'service_id', v_order.courier_service_id,
      'name', v_order.courier_name,
      'awb_number', v_order.courier_awb_number,
      'tracking_url', v_order.tracking_url,
      'order_ref', v_order.courier_order_ref,
      'tracking_number', v_order.courier_tracking_number,
      'consignment_id', v_order.courier_consignment_id,
      'cost_amount', v_order.courier_cost_amount,
      'delivered_at', v_order.delivered_at,
      'returned_at', v_order.returned_at
    ),
    'pickup', jsonb_build_object(
      'sender_name', v_order.sender_name,
      'phone', v_order.pickup_phone,
      'address', v_order.pickup_address,
      'default_sender_name', v_order.default_sender_name,
      'default_phone', v_order.default_pickup_phone,
      'default_address', v_order.default_pickup_address
    ),
    'payout', jsonb_build_object(
      'account_type', v_order.payout_account_type,
      'account_info', v_order.payout_account_info,
      'default_account_type', v_order.default_payout_account_type,
      'default_account_info', v_order.default_payout_account_info,
      'settlement_status', v_order.payout_settlement_status,
      'cod_collect_amount', v_order.cod_collect_amount,
      'courier_remittance_ref', v_order.courier_remittance_ref,
      'courier_bank_trx_id', v_order.courier_bank_trx_id
    ),
    'parcel', jsonb_build_object(
      'weight_band', v_order.package_weight_band,
      'item_category', v_order.item_category,
      'description', v_order.parcel_description,
      'delivery_zone', v_order.delivery_zone,
      'allow_open_box', v_order.allow_open_box,
      'driver_notes', v_order.driver_notes,
      'delivery_instruction_notes', v_order.delivery_instruction_notes
    ),
    'return_info', jsonb_build_object(
      'sub_state', v_order.return_sub_state,
      'override_reason', v_order.return_override_reason,
      'ref', v_order.return_ref,
      'charge_amount', v_order.return_charge_amount,
      'deduct_charge_from_middle_man', v_order.deduct_return_charge_from_middle_man,
      'replacement_of_order_id', v_order.replacement_of_order_id,
      'middle_man_reference', v_order.middle_man_reference
    ),
    'links', jsonb_build_object(
      'invoices', v_invoices,
      'shipments', v_shipments
    )
  );

  return jsonb_build_object(
    'order', v_order_json,
    'items', v_items,
    'items_meta', case
      when p_items_limit is not null then jsonb_build_object(
        'limit', v_items_limit,
        'has_more', v_items_has_more,
        'next_cursor', v_items_next_cursor
      )
      else null
    end
  );
end;
$function$;

-- 9. Update order item weight write RPCs to persist on shop_order_items (never mutate public.products)
CREATE OR REPLACE FUNCTION public.update_catalog_order_item_for_staff(
  p_tenant_id bigint,
  p_order_id bigint,
  p_item_id bigint,
  p_payload jsonb
) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  v_order record;
begin
  if p_tenant_id is null or p_order_id is null or p_item_id is null then
    raise exception 'tenant, order, and item required';
  end if;

  if not public.is_tenant_staff(p_tenant_id) then
    raise exception 'access denied';
  end if;

  select * into v_order from public.shop_orders where id = p_order_id;
  if not found
     or (v_order.tenant_id is distinct from p_tenant_id) then
    raise exception 'order not found';
  end if;

  if v_order.status in (
    'procuring'::public.shop_order_status,
    'dispatch'::public.shop_order_status,
    'delivered'::public.shop_order_status,
    'closed'::public.shop_order_status,
    'ordered'::public.shop_order_status,
    'packed'::public.shop_order_status
  ) and p_payload ?| array['staff_offer_amount', 'final_price_amount', 'is_first_offer_manual', 'is_final_offer_manual'] then
    raise exception 'offer prices cannot be changed after procurement has started';
  end if;

  if v_order.status in (
    'dispatch'::public.shop_order_status,
    'delivered'::public.shop_order_status,
    'closed'::public.shop_order_status,
    'ordered'::public.shop_order_status,
    'packed'::public.shop_order_status,
    'cancelled'::public.shop_order_status
  ) and p_payload ?| array['quantity', 'confirmed_quantity'] then
    raise exception 'quantity cannot be changed after dispatch';
  end if;

  update public.shop_order_items soi
  set
    product_weight_gm = case
      when p_payload ? 'product_weight_gm' then nullif(p_payload->>'product_weight_gm', '')::numeric
      else soi.product_weight_gm
    end,
    package_weight_gm = case
      when p_payload ? 'package_weight_gm' then nullif(p_payload->>'package_weight_gm', '')::numeric
      else soi.package_weight_gm
    end,
    weight_kg = case
      when p_payload ? 'weight_kg' then nullif(p_payload->>'weight_kg', '')::numeric
      when p_payload ?| array['product_weight_gm', 'package_weight_gm'] then (
        coalesce(
          case when p_payload ? 'product_weight_gm' then nullif(p_payload->>'product_weight_gm', '')::numeric else soi.product_weight_gm end,
          0
        ) + coalesce(
          case when p_payload ? 'package_weight_gm' then nullif(p_payload->>'package_weight_gm', '')::numeric else soi.package_weight_gm end,
          0
        )
      ) / 1000.0
      else soi.weight_kg
    end,
    cost_price_amount = case when p_payload ? 'cost_price_amount' then nullif(p_payload->>'cost_price_amount', '')::numeric else soi.cost_price_amount end,
    staff_offer_amount = case when p_payload ? 'staff_offer_amount' then nullif(p_payload->>'staff_offer_amount', '')::numeric else soi.staff_offer_amount end,
    is_first_offer_manual = case when p_payload ? 'is_first_offer_manual' then coalesce((p_payload->>'is_first_offer_manual')::boolean, false) else soi.is_first_offer_manual end,
    customer_offer_amount = case when p_payload ? 'customer_offer_amount' then nullif(p_payload->>'customer_offer_amount', '')::numeric else soi.customer_offer_amount end,
    customer_offer_currency_id = case when p_payload ? 'customer_offer_currency_id' then nullif(p_payload->>'customer_offer_currency_id', '')::bigint else soi.customer_offer_currency_id end,
    final_price_amount = case when p_payload ? 'final_price_amount' then nullif(p_payload->>'final_price_amount', '')::numeric else soi.final_price_amount end,
    is_final_offer_manual = case when p_payload ? 'is_final_offer_manual' then coalesce((p_payload->>'is_final_offer_manual')::boolean, false) else soi.is_final_offer_manual end,
    confirmed_quantity = case
      when p_payload ? 'confirmed_quantity' then greatest(coalesce((p_payload->>'confirmed_quantity')::integer, 0), 0)
      when p_payload ? 'quantity' and soi.confirmed_quantity is not null then greatest(coalesce((p_payload->>'quantity')::integer, 0), 0)
      else soi.confirmed_quantity
    end,
    quantity = case
      when p_payload ? 'quantity' then greatest(coalesce((p_payload->>'quantity')::integer, 0), 0)
      else soi.quantity
    end,
    updated_at = now()
  where soi.id = p_item_id and soi.order_id = p_order_id;

  if v_order.status = 'procuring'::public.shop_order_status
     and p_payload ?| array['quantity', 'confirmed_quantity'] then
    perform public.ensure_preorder_demand_for_procuring_document('shop_order', p_order_id);
  end if;

  return public.get_shop_order_for_staff(p_tenant_id, p_order_id);
end;
$$;

CREATE OR REPLACE FUNCTION public.bulk_update_catalog_order_items_for_staff (
  p_tenant_id bigint,
  p_order_id  bigint,
  p_updates   jsonb
)
  RETURNS jsonb
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public'
  AS $function$
declare
  v_order record;
  v_elem jsonb;
  v_item_id bigint;
  v_payload jsonb;
begin
  if p_tenant_id is null or p_order_id is null then
    raise exception 'tenant and order required';
  end if;

  if p_updates is null or jsonb_typeof(p_updates) <> 'array' then
    raise exception 'p_updates must be a json array';
  end if;

  if not public.is_tenant_staff(p_tenant_id) then
    raise exception 'access denied';
  end if;

  select * into v_order from public.shop_orders where id = p_order_id;
  if not found or v_order.tenant_id is distinct from p_tenant_id then
    raise exception 'order not found';
  end if;

  for v_elem in select * from jsonb_array_elements(p_updates)
  loop
    v_item_id := nullif(v_elem->>'item_id', '')::bigint;
    v_payload := coalesce(v_elem->'payload', '{}'::jsonb);

    if v_item_id is null then
      continue;
    end if;

    if v_order.status in (
      'procuring'::public.shop_order_status,
      'dispatch'::public.shop_order_status,
      'delivered'::public.shop_order_status,
      'closed'::public.shop_order_status,
      'ordered'::public.shop_order_status,
      'packed'::public.shop_order_status
    ) and v_payload ?| array['staff_offer_amount', 'final_price_amount', 'is_first_offer_manual', 'is_final_offer_manual'] then
      raise exception 'offer prices cannot be changed after procurement has started';
    end if;

    if not exists (
      select 1
      from public.shop_order_items soi
      where soi.id = v_item_id and soi.order_id = p_order_id
    ) then
      raise exception 'order item % not found on order %', v_item_id, p_order_id;
    end if;

    update public.shop_order_items soi
    set
      product_weight_gm = case
        when v_payload ? 'product_weight_gm' then nullif(v_payload->>'product_weight_gm', '')::numeric
        else soi.product_weight_gm
      end,
      package_weight_gm = case
        when v_payload ? 'package_weight_gm' then nullif(v_payload->>'package_weight_gm', '')::numeric
        else soi.package_weight_gm
      end,
      weight_kg = case
        when v_payload ? 'weight_kg' then nullif(v_payload->>'weight_kg', '')::numeric
        when v_payload ?| array['product_weight_gm', 'package_weight_gm'] then (
          coalesce(
            case when v_payload ? 'product_weight_gm' then nullif(v_payload->>'product_weight_gm', '')::numeric else soi.product_weight_gm end,
            0
          ) + coalesce(
            case when v_payload ? 'package_weight_gm' then nullif(v_payload->>'package_weight_gm', '')::numeric else soi.package_weight_gm end,
            0
          )
        ) / 1000.0
        else soi.weight_kg
      end,
      cost_price_amount = case when v_payload ? 'cost_price_amount' then nullif(v_payload->>'cost_price_amount', '')::numeric else soi.cost_price_amount end,
      staff_offer_amount = case when v_payload ? 'staff_offer_amount' then nullif(v_payload->>'staff_offer_amount', '')::numeric else soi.staff_offer_amount end,
      is_first_offer_manual = case when v_payload ? 'is_first_offer_manual' then coalesce((v_payload->>'is_first_offer_manual')::boolean, false) else soi.is_first_offer_manual end,
      customer_offer_amount = case when v_payload ? 'customer_offer_amount' then nullif(v_payload->>'customer_offer_amount', '')::numeric else soi.customer_offer_amount end,
      customer_offer_currency_id = case when v_payload ? 'customer_offer_currency_id' then nullif(v_payload->>'customer_offer_currency_id', '')::bigint else soi.customer_offer_currency_id end,
      final_price_amount = case when v_payload ? 'final_price_amount' then nullif(v_payload->>'final_price_amount', '')::numeric else soi.final_price_amount end,
      is_final_offer_manual = case when v_payload ? 'is_final_offer_manual' then coalesce((v_payload->>'is_final_offer_manual')::boolean, false) else soi.is_final_offer_manual end,
      confirmed_quantity = case when v_payload ? 'confirmed_quantity' then (v_payload->>'confirmed_quantity')::integer else soi.confirmed_quantity end,
      quantity = case when v_payload ? 'quantity' then (v_payload->>'quantity')::integer else soi.quantity end,
      updated_at = now()
    where soi.id = v_item_id and soi.order_id = p_order_id;
  end loop;

  return public.get_shop_order_for_staff(p_tenant_id, p_order_id);
end;
$function$;

CREATE OR REPLACE FUNCTION public.staff_price_shop_order(
  p_order_id bigint,
  p_items jsonb,
  p_profit_basis text DEFAULT NULL::text,
  p_fx_rate numeric DEFAULT NULL::numeric,
  p_cargo_rate numeric DEFAULT NULL::numeric,
  p_profit_pct numeric DEFAULT NULL::numeric
) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  v_order record;
  v_elem jsonb;
  v_item_id bigint;
  v_offer_amount numeric;
  v_offer_currency_id bigint;
  v_weight_kg numeric;
  v_is_manual boolean;
  v_product_weight_gm numeric;
  v_package_weight_gm numeric;
begin
  select * into v_order from public.shop_orders where id = p_order_id;
  if not found then
    raise exception 'Order not found: %', p_order_id;
  end if;

  if not public.is_tenant_staff(v_order.tenant_id) then
    raise exception 'access denied';
  end if;

  if v_order.shop_type_snapshot <> 'vendor_catalog' then
    raise exception 'staff_price_shop_order is only valid for vendor_catalog orders.';
  end if;

  if v_order.status not in ('submitted'::public.shop_order_status, 'costing_pending'::public.shop_order_status) then
    raise exception 'Order % cannot send first offer from status %', p_order_id, v_order.status;
  end if;

  update public.shop_orders
  set
    profit_basis = coalesce(p_profit_basis, profit_basis),
    conversion_rate = coalesce(p_fx_rate, conversion_rate),
    cargo_rate = coalesce(p_cargo_rate, cargo_rate),
    first_offer_rate = coalesce(p_profit_pct, first_offer_rate),
    profit_rate = coalesce(p_profit_pct, profit_rate),
    status = 'priced'::public.shop_order_status,
    updated_at = now()
  where id = p_order_id;

  for v_elem in select * from jsonb_array_elements(p_items) loop
    v_item_id := (v_elem->>'id')::bigint;
    v_offer_amount := (v_elem->>'staff_offer_amount')::numeric;
    v_offer_currency_id := (v_elem->>'staff_offer_currency_id')::bigint;
    v_weight_kg := coalesce(
      nullif(v_elem->>'weight_kg', '')::numeric,
      nullif(v_elem->>'gross_weight_kg', '')::numeric,
      null
    );
    v_is_manual := coalesce((v_elem->>'is_first_offer_manual')::boolean, false);
    v_product_weight_gm := nullif(v_elem->>'product_weight_gm', '')::numeric;
    v_package_weight_gm := nullif(v_elem->>'package_weight_gm', '')::numeric;

    update public.shop_order_items soi
    set
      staff_offer_amount = v_offer_amount,
      staff_offer_currency_id = v_offer_currency_id,
      product_weight_gm = case
        when v_elem ? 'product_weight_gm' then v_product_weight_gm
        else soi.product_weight_gm
      end,
      package_weight_gm = case
        when v_elem ? 'package_weight_gm' then v_package_weight_gm
        else soi.package_weight_gm
      end,
      weight_kg = coalesce(
        v_weight_kg,
        case
          when v_elem ?| array['product_weight_gm', 'package_weight_gm'] then (
            coalesce(case when v_elem ? 'product_weight_gm' then v_product_weight_gm else soi.product_weight_gm end, 0)
            + coalesce(case when v_elem ? 'package_weight_gm' then v_package_weight_gm else soi.package_weight_gm end, 0)
          ) / 1000.0
          else soi.weight_kg
        end
      ),
      is_first_offer_manual = v_is_manual,
      negotiation_status = 'priced',
      staff_offer_at = now(),
      updated_at = now()
    where soi.id = v_item_id and soi.order_id = p_order_id;
  end loop;

  perform public.notify_catalog_shop_order(
    p_order_id := p_order_id,
    p_notify_staff := false,
    p_notify_customer := true,
    p_event_type := 'catalog.offer.sent',
    p_title := format('Offer ready for %s', v_order.order_no),
    p_body := 'Open the order to review prices.'
  );

  return public.get_shop_order_for_staff(v_order.tenant_id, p_order_id);
end;
$$;
