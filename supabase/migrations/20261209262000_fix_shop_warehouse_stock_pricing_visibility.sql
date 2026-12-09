-- Fix Shop Warehouse Stock, Pricing, and Customer Group Listing Visibility bugs:
-- 1. shop_product_listings: add non-negative price CHECK constraints (NOT VALID for safe migration, enforced on all new/updated rows).
-- 2. upsert_shop_product_listing (16-arg):
--    - Use typed %ROWTYPE for v_existing so p_id IS NULL does not crash with unassigned record error.
--    - Enforce tenant ownership on p_shop_id and on v_existing when p_id IS NOT NULL (prevents cross-tenant IDOR).
--    - Reject negative sell_price_amount / minimum_sell_price_amount.
--    - Persist global_stock_id when p_global_stock_id is provided so list_allocated_stock_for_shop / list_listable_stock_for_shop stay in sync.
-- 3. bulk_apply_shop_markup (5-arg):
--    - Reject markups that would produce negative sell_price_amount or minimum_sell_price_amount.
-- 4. delete_shop_product_listing:
--    - Return true only if a row was actually deleted (FOUND).
-- 5. set_shop_listing_group_visibility:
--    - Validate that p_customer_group_id belongs to resolve_books_tenant_id(v_tenant_id) and is not deleted.
-- 6. search_shop_catalog_for_customer:
--    - Exclude listings hidden from the customer's group via shop_listing_group_hides.
-- 7. add_to_shop_cart (9-arg):
--    - Reject adding dropship listings hidden from the customer's group via shop_listing_group_hides.

-- 1. Non-negative price constraints on shop_product_listings
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'shop_product_listings_sell_price_non_negative'
  ) THEN
    ALTER TABLE public.shop_product_listings
      ADD CONSTRAINT shop_product_listings_sell_price_non_negative
      CHECK (sell_price_amount >= 0) NOT VALID;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'shop_product_listings_min_sell_price_non_negative'
  ) THEN
    ALTER TABLE public.shop_product_listings
      ADD CONSTRAINT shop_product_listings_min_sell_price_non_negative
      CHECK (minimum_sell_price_amount IS NULL OR minimum_sell_price_amount >= 0) NOT VALID;
  END IF;
END $$;

-- 2. Fix upsert_shop_product_listing (16-arg)
CREATE OR REPLACE FUNCTION public.upsert_shop_product_listing(
  p_tenant_id bigint,
  p_shop_id bigint,
  p_global_stock_allocation_id bigint DEFAULT NULL::bigint,
  p_sell_price_amount numeric DEFAULT NULL::numeric,
  p_sell_price_currency_id bigint DEFAULT NULL::bigint,
  p_minimum_sell_price_amount numeric DEFAULT NULL::numeric,
  p_minimum_sell_price_currency_id bigint DEFAULT NULL::bigint,
  p_show_quantity boolean DEFAULT NULL::boolean,
  p_display_quantity_override integer DEFAULT NULL::integer,
  p_is_active boolean DEFAULT NULL::boolean,
  p_id bigint DEFAULT NULL::bigint,
  p_is_price_locked boolean DEFAULT NULL::boolean,
  p_is_quantity_locked boolean DEFAULT NULL::boolean,
  p_quantity_override_type text DEFAULT NULL::text,
  p_global_stock_id bigint DEFAULT NULL::bigint,
  p_product_id bigint DEFAULT NULL::bigint
) RETURNS SETOF public.shop_product_listings
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_shop_tenant_id bigint;
  v_product_id bigint;
  v_target_stock_id bigint;
  v_grade_tag_id bigint;
  v_standard_grade_tag_id bigint;
  v_existing public.shop_product_listings%ROWTYPE;
  v_price_locked boolean;
  v_qty_locked boolean;
  v_override_type text;
  v_default_sell_amount numeric;
BEGIN
  v_standard_grade_tag_id := public.default_stock_grade_tag_id();

  IF NOT public.user_can_manage_shop_tenant(p_tenant_id)
     AND NOT public.user_can_manage_shop_tenant(public.resolve_books_tenant_id(p_tenant_id))
     AND NOT public.is_superadmin() THEN
    RAISE EXCEPTION 'not allowed';
  END IF;

  SELECT s.tenant_id INTO v_shop_tenant_id
  FROM public.shops s
  WHERE s.id = p_shop_id
    AND s.deleted_at IS NULL;

  IF v_shop_tenant_id IS NULL THEN
    RAISE EXCEPTION 'shop not found';
  END IF;

  IF NOT public.is_superadmin()
     AND v_shop_tenant_id <> p_tenant_id
     AND public.resolve_books_tenant_id(v_shop_tenant_id) <> public.resolve_books_tenant_id(p_tenant_id) THEN
    RAISE EXCEPTION 'not allowed';
  END IF;

  IF p_sell_price_amount IS NOT NULL AND p_sell_price_amount < 0 THEN
    RAISE EXCEPTION 'sell_price_amount cannot be negative';
  END IF;

  IF p_minimum_sell_price_amount IS NOT NULL AND p_minimum_sell_price_amount < 0 THEN
    RAISE EXCEPTION 'minimum_sell_price_amount cannot be negative';
  END IF;

  IF p_id IS NOT NULL THEN
    SELECT * INTO v_existing FROM public.shop_product_listings WHERE id = p_id;

    IF v_existing.id IS NULL THEN
      RAISE EXCEPTION 'listing not found';
    END IF;

    IF v_existing.shop_id <> p_shop_id
       OR (
         NOT public.is_superadmin()
         AND v_existing.tenant_id <> p_tenant_id
         AND public.resolve_books_tenant_id(v_existing.tenant_id) <> public.resolve_books_tenant_id(p_tenant_id)
       ) THEN
      RAISE EXCEPTION 'not allowed';
    END IF;

    IF v_existing.global_stock_id IS NULL
       AND coalesce(v_existing.grade_tag_id, v_standard_grade_tag_id) = v_standard_grade_tag_id THEN
      v_price_locked := coalesce(p_is_price_locked, v_existing.is_price_locked, false);
      v_qty_locked := coalesce(p_is_quantity_locked, v_existing.is_quantity_locked, false);
      v_override_type := coalesce(p_quantity_override_type, v_existing.quantity_override_type, 'absolute');

      RETURN QUERY
      UPDATE public.shop_product_listings
      SET
        grade_tag_id = coalesce(grade_tag_id, v_standard_grade_tag_id),
        sell_price_amount = coalesce(p_sell_price_amount, sell_price_amount),
        sell_price_currency_id = coalesce(p_sell_price_currency_id, sell_price_currency_id),
        minimum_sell_price_amount = p_minimum_sell_price_amount,
        minimum_sell_price_currency_id = p_minimum_sell_price_currency_id,
        show_quantity = coalesce(p_show_quantity, show_quantity),
        display_quantity_override = p_display_quantity_override,
        is_active = coalesce(p_is_active, is_active),
        is_price_locked = v_price_locked,
        is_quantity_locked = v_qty_locked,
        quantity_override_type = v_override_type,
        updated_at = now()
      WHERE id = v_existing.id
      RETURNING *;
      RETURN;
    END IF;
  END IF;

  v_target_stock_id := coalesce(p_global_stock_id, p_global_stock_allocation_id, v_existing.global_stock_id);

  IF v_target_stock_id IS NOT NULL THEN
    SELECT gsi.product_id, coalesce(gs.grade_tag_id, v_standard_grade_tag_id)
    INTO v_product_id, v_grade_tag_id
    FROM public.global_stocks gs
    JOIN public.global_shipment_items gsi ON gsi.id = gs.shipment_item_id
    WHERE gs.id = v_target_stock_id;

    IF v_product_id IS NULL THEN
      RAISE EXCEPTION 'global stock not found';
    END IF;

    IF p_id IS NOT NULL THEN
      SELECT * INTO v_existing FROM public.shop_product_listings WHERE id = p_id;
    ELSE
      SELECT * INTO v_existing
      FROM public.shop_product_listings
      WHERE shop_id = p_shop_id
        AND product_id = v_product_id
        AND grade_tag_id = v_grade_tag_id;
    END IF;

    v_price_locked := coalesce(p_is_price_locked, v_existing.is_price_locked, false);
    v_qty_locked := coalesce(p_is_quantity_locked, v_existing.is_quantity_locked, false);
    v_override_type := coalesce(p_quantity_override_type, v_existing.quantity_override_type, 'absolute');

    IF v_existing.id IS NOT NULL THEN
      RETURN QUERY
      UPDATE public.shop_product_listings
      SET
        sell_price_amount = coalesce(p_sell_price_amount, sell_price_amount),
        sell_price_currency_id = coalesce(p_sell_price_currency_id, sell_price_currency_id),
        minimum_sell_price_amount = p_minimum_sell_price_amount,
        minimum_sell_price_currency_id = p_minimum_sell_price_currency_id,
        show_quantity = coalesce(p_show_quantity, show_quantity),
        display_quantity_override = p_display_quantity_override,
        is_active = coalesce(p_is_active, is_active),
        is_price_locked = v_price_locked,
        is_quantity_locked = v_qty_locked,
        quantity_override_type = v_override_type,
        grade_tag_id = coalesce(grade_tag_id, v_grade_tag_id),
        global_stock_id = coalesce(global_stock_id, v_target_stock_id),
        global_stock_allocation_id = NULL,
        updated_at = now()
      WHERE id = v_existing.id
      RETURNING *;
      RETURN;
    END IF;

    RETURN QUERY
    INSERT INTO public.shop_product_listings (
      tenant_id, shop_id, global_stock_allocation_id, global_stock_id, product_id,
      grade_tag_id, sell_price_amount, sell_price_currency_id,
      minimum_sell_price_amount, minimum_sell_price_currency_id,
      show_quantity, display_quantity_override, is_active,
      is_price_locked, is_quantity_locked, quantity_override_type
    ) VALUES (
      p_tenant_id, p_shop_id, NULL, v_target_stock_id, v_product_id,
      v_grade_tag_id, p_sell_price_amount, p_sell_price_currency_id,
      p_minimum_sell_price_amount, p_minimum_sell_price_currency_id,
      p_show_quantity, p_display_quantity_override, coalesce(p_is_active, true),
      v_price_locked, v_qty_locked, v_override_type
    )
    RETURNING *;
    RETURN;
  END IF;

  v_product_id := coalesce(p_product_id, v_existing.product_id);
  IF v_product_id IS NULL THEN
    RAISE EXCEPTION 'product or stock required';
  END IF;

  v_grade_tag_id := v_standard_grade_tag_id;

  SELECT p.id, coalesce(p.list_price_amount, p.reference_cost_amount, 0)::numeric
  INTO v_product_id, v_default_sell_amount
  FROM public.products p
  WHERE p.id = v_product_id;

  IF v_product_id IS NULL THEN
    RAISE EXCEPTION 'product not found';
  END IF;

  IF p_id IS NOT NULL THEN
    SELECT * INTO v_existing FROM public.shop_product_listings WHERE id = p_id;
  ELSE
    SELECT * INTO v_existing
    FROM public.shop_product_listings
    WHERE shop_id = p_shop_id
      AND product_id = v_product_id
      AND coalesce(grade_tag_id, v_standard_grade_tag_id) = v_standard_grade_tag_id
      AND global_stock_id IS NULL;
  END IF;

  v_price_locked := coalesce(p_is_price_locked, v_existing.is_price_locked, false);
  v_qty_locked := coalesce(p_is_quantity_locked, v_existing.is_quantity_locked, false);
  v_override_type := coalesce(p_quantity_override_type, v_existing.quantity_override_type, 'absolute');

  IF v_existing.id IS NOT NULL THEN
    RETURN QUERY
    UPDATE public.shop_product_listings
    SET
      grade_tag_id = coalesce(grade_tag_id, v_standard_grade_tag_id),
      sell_price_amount = coalesce(p_sell_price_amount, sell_price_amount),
      sell_price_currency_id = coalesce(p_sell_price_currency_id, sell_price_currency_id),
      minimum_sell_price_amount = p_minimum_sell_price_amount,
      minimum_sell_price_currency_id = p_minimum_sell_price_currency_id,
      show_quantity = coalesce(p_show_quantity, show_quantity),
      display_quantity_override = p_display_quantity_override,
      is_active = coalesce(p_is_active, is_active),
      is_price_locked = v_price_locked,
      is_quantity_locked = v_qty_locked,
      quantity_override_type = v_override_type,
      updated_at = now()
    WHERE id = v_existing.id
    RETURNING *;
    RETURN;
  END IF;

  RETURN QUERY
  INSERT INTO public.shop_product_listings (
    tenant_id, shop_id, global_stock_allocation_id, global_stock_id, product_id,
    grade_tag_id, sell_price_amount, sell_price_currency_id,
    minimum_sell_price_amount, minimum_sell_price_currency_id,
    show_quantity, display_quantity_override, is_active,
    is_price_locked, is_quantity_locked, quantity_override_type
  ) VALUES (
    p_tenant_id, p_shop_id, NULL, NULL, v_product_id,
    v_standard_grade_tag_id, coalesce(p_sell_price_amount, v_default_sell_amount, 0), p_sell_price_currency_id,
    p_minimum_sell_price_amount, p_minimum_sell_price_currency_id,
    coalesce(p_show_quantity, true), p_display_quantity_override, coalesce(p_is_active, false),
    v_price_locked, v_qty_locked, v_override_type
  )
  RETURNING *;
END;
$$;

-- 3. Fix bulk_apply_shop_markup (5-arg)
CREATE OR REPLACE FUNCTION public.bulk_apply_shop_markup(
  p_shop_id bigint,
  p_markup_amount numeric DEFAULT NULL::numeric,
  p_markup_type text DEFAULT 'percentage'::text,
  p_target_price text DEFAULT 'sell_price'::text,
  p_listing_ids bigint[] DEFAULT NULL::bigint[]
) RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_tenant_id bigint;
  v_amount numeric;
  v_count integer := 0;
BEGIN
  SELECT tenant_id INTO v_tenant_id
  FROM public.shops
  WHERE id = p_shop_id AND deleted_at IS NULL;

  IF v_tenant_id IS NULL THEN
    RAISE EXCEPTION 'shop not found';
  END IF;

  IF NOT public.user_can_manage_shop_tenant(v_tenant_id)
     AND NOT public.user_can_manage_shop_tenant(public.resolve_books_tenant_id(v_tenant_id))
     AND NOT public.is_superadmin() THEN
    RAISE EXCEPTION 'not allowed';
  END IF;

  v_amount := p_markup_amount;
  IF v_amount IS NULL THEN
    SELECT markup_percentage INTO v_amount
    FROM public.shop_pricing_rules
    WHERE shop_id = p_shop_id;
  END IF;

  v_amount := coalesce(v_amount, 0.00);

  IF p_markup_type = 'percentage' AND v_amount < -100 THEN
    RAISE EXCEPTION 'markup percentage cannot be less than -100';
  END IF;

  IF p_target_price = 'min_sell_price' THEN
    IF EXISTS (
      SELECT 1 FROM public.shop_product_listings spl
      WHERE spl.shop_id = p_shop_id
        AND (p_listing_ids IS NULL OR spl.id = ANY(p_listing_ids))
        AND spl.is_price_locked IS FALSE
        AND (
          CASE
            WHEN p_markup_type = 'percentage' THEN
              round(coalesce(spl.minimum_sell_price_amount, 0.00) * (1 + (v_amount / 100.0)), 2)
            ELSE
              round(coalesce(spl.minimum_sell_price_amount, 0.00) + v_amount, 2)
          END
        ) < 0
    ) THEN
      RAISE EXCEPTION 'markup cannot produce negative minimum_sell_price_amount';
    END IF;

    UPDATE public.shop_product_listings spl
    SET
      minimum_sell_price_amount = CASE
        WHEN p_markup_type = 'percentage' THEN
          round(coalesce(spl.minimum_sell_price_amount, 0.00) * (1 + (v_amount / 100.0)), 2)
        ELSE
          round(coalesce(spl.minimum_sell_price_amount, 0.00) + v_amount, 2)
      END,
      updated_at = now()
    WHERE spl.shop_id = p_shop_id
      AND (p_listing_ids IS NULL OR spl.id = ANY(p_listing_ids))
      AND spl.is_price_locked IS FALSE;
  ELSE
    IF EXISTS (
      SELECT 1 FROM public.shop_product_listings spl
      WHERE spl.shop_id = p_shop_id
        AND (p_listing_ids IS NULL OR spl.id = ANY(p_listing_ids))
        AND spl.is_price_locked IS FALSE
        AND (
          CASE
            WHEN p_markup_type = 'percentage' THEN
              round(coalesce(spl.minimum_sell_price_amount, spl.sell_price_amount) * (1 + (v_amount / 100.0)), 2)
            ELSE
              round(coalesce(spl.minimum_sell_price_amount, spl.sell_price_amount) + v_amount, 2)
          END
        ) < 0
    ) THEN
      RAISE EXCEPTION 'markup cannot produce negative sell_price_amount';
    END IF;

    UPDATE public.shop_product_listings spl
    SET
      sell_price_amount = CASE
        WHEN p_markup_type = 'percentage' THEN
          round(coalesce(spl.minimum_sell_price_amount, spl.sell_price_amount) * (1 + (v_amount / 100.0)), 2)
        ELSE
          round(coalesce(spl.minimum_sell_price_amount, spl.sell_price_amount) + v_amount, 2)
      END,
      updated_at = now()
    WHERE spl.shop_id = p_shop_id
      AND (p_listing_ids IS NULL OR spl.id = ANY(p_listing_ids))
      AND spl.is_price_locked IS FALSE;
  END IF;

  GET DIAGNOSTICS v_count = ROW_COUNT;
  RETURN v_count;
END;
$$;

-- 4. Fix delete_shop_product_listing
CREATE OR REPLACE FUNCTION public.delete_shop_product_listing(p_listing_id bigint, p_tenant_id bigint) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_deleted integer := 0;
BEGIN
  IF NOT public.user_can_manage_shop_tenant(p_tenant_id)
     AND NOT public.user_can_manage_shop_tenant(public.resolve_books_tenant_id(p_tenant_id))
     AND NOT public.is_superadmin() THEN
    RAISE EXCEPTION 'not allowed';
  END IF;

  DELETE FROM public.shop_product_listings
  WHERE id = p_listing_id AND tenant_id = p_tenant_id;

  GET DIAGNOSTICS v_deleted = ROW_COUNT;
  RETURN v_deleted > 0;
END;
$$;

-- 5. Fix set_shop_listing_group_visibility
CREATE OR REPLACE FUNCTION public.set_shop_listing_group_visibility(
  p_shop_id bigint,
  p_customer_group_id bigint,
  p_listing_id bigint,
  p_visible boolean
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_tenant_id bigint;
  v_shop_type public.shop_type_enum;
BEGIN
  SELECT s.tenant_id, s.shop_type
  INTO v_tenant_id, v_shop_type
  FROM public.shops s
  WHERE s.id = p_shop_id
    AND s.deleted_at IS NULL;

  IF v_tenant_id IS NULL THEN
    RAISE EXCEPTION 'shop not found';
  END IF;

  IF NOT public.user_can_manage_shop_tenant(v_tenant_id)
     AND NOT public.user_can_manage_shop_tenant(public.resolve_books_tenant_id(v_tenant_id))
     AND NOT public.is_superadmin() THEN
    RAISE EXCEPTION 'not allowed';
  END IF;

  IF v_shop_type <> 'dropship' THEN
    RAISE EXCEPTION 'listing visibility is only for dropship shops';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM public.customer_groups cg
    WHERE cg.id = p_customer_group_id
      AND cg.tenant_id = public.resolve_books_tenant_id(v_tenant_id)
      AND cg.deleted_at IS NULL
  ) THEN
    RAISE EXCEPTION 'customer group not found for this tenant';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM public.shop_product_listings l
    WHERE l.id = p_listing_id
      AND l.shop_id = p_shop_id
  ) THEN
    RAISE EXCEPTION 'listing not found on this shop';
  END IF;

  IF coalesce(p_visible, true) THEN
    DELETE FROM public.shop_listing_group_hides
    WHERE listing_id = p_listing_id
      AND customer_group_id = p_customer_group_id;
  ELSE
    INSERT INTO public.shop_listing_group_hides (shop_id, listing_id, customer_group_id)
    VALUES (p_shop_id, p_listing_id, p_customer_group_id)
    ON CONFLICT (listing_id, customer_group_id) DO NOTHING;
  END IF;

  RETURN jsonb_build_object('success', true, 'listing_id', p_listing_id, 'is_visible', coalesce(p_visible, true));
END;
$$;

-- 6. Fix search_shop_catalog_for_customer to filter shop_listing_group_hides
CREATE OR REPLACE FUNCTION public.search_shop_catalog_for_customer(
  p_tenant_id bigint,
  p_search text DEFAULT NULL::text,
  p_limit integer DEFAULT 20,
  p_offset integer DEFAULT 0
) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_books_tenant_id bigint;
  v_customer_group_id bigint;
  v_search text;
  v_limit integer;
  v_offset integer;
  v_result jsonb;
BEGIN
  IF p_tenant_id IS NULL THEN
    RAISE EXCEPTION 'tenant required';
  END IF;

  v_customer_group_id := public.current_customer_group_id(p_tenant_id);
  IF v_customer_group_id IS NULL THEN
    RAISE EXCEPTION 'access denied';
  END IF;

  v_search := nullif(trim(coalesce(p_search, '')), '');
  v_limit := greatest(1, least(coalesce(p_limit, 20), 50));
  v_offset := greatest(0, coalesce(p_offset, 0));

  IF v_search IS NULL THEN
    RETURN jsonb_build_object(
      'data', '[]'::jsonb,
      'meta', jsonb_build_object(
        'total', 0,
        'page', 1,
        'page_size', v_limit,
        'total_pages', 1
      )
    );
  END IF;

  v_books_tenant_id := public.resolve_books_tenant_id(p_tenant_id);

  WITH accessible_shops AS (
    SELECT
      s.id,
      s.slug,
      s.name,
      s.shop_type,
      s.vendor_code,
      s.vendor_filters,
      s.min_available_units,
      s.tenant_id,
      s.pricing_method,
      s.markup_percentage,
      bool_or(
        CASE
          WHEN access.status = false OR coalesce(profile.is_active, true) = false THEN false
          ELSE public.resolve_shop_can_see_buy_price(
            s.shop_type,
            access.can_see_buy_price,
            access.can_see_sell_price,
            profile.default_can_see_buy_price,
            profile.default_can_see_sell_price
          )
        END
      ) AS can_see_buy_price,
      bool_or(
        CASE
          WHEN access.status = false OR coalesce(profile.is_active, true) = false THEN false
          WHEN s.shop_type = 'dropship' THEN true
          ELSE coalesce(access.can_see_sell_price, profile.default_can_see_sell_price, false)
        END
      ) AS can_see_sell_price
    FROM public.shops s
    JOIN public.shop_customer_group_access access ON access.shop_id = s.id
    JOIN public.customer_groups cg ON cg.id = access.customer_group_id
    LEFT JOIN public.customer_group_shop_profiles profile
      ON profile.customer_group_id = cg.id AND profile.tenant_id = s.tenant_id
    WHERE s.is_active = true
      AND s.deleted_at IS NULL
      AND s.tenant_id = p_tenant_id
      AND cg.id = v_customer_group_id
      AND cg.is_active = true
      AND access.status = true
      AND coalesce(profile.is_active, true) = true
      AND coalesce(access.can_browse, profile.default_can_browse, false) = true
    GROUP BY
      s.id, s.slug, s.name, s.shop_type, s.vendor_code, s.vendor_filters,
      s.min_available_units, s.tenant_id, s.pricing_method, s.markup_percentage
  ),
  vendor_catalog_rows AS (
    SELECT
      s.id AS shop_id,
      s.slug AS shop_slug,
      s.name AS shop_name,
      p.id AS product_id,
      p.name AS product_name,
      p.image_url AS product_image_url,
      p.barcode AS product_barcode,
      p.product_code AS product_code,
      p.brand AS product_brand,
      p.category AS product_category,
      CASE WHEN s.can_see_buy_price THEN p.list_price_amount ELSE NULL END AS unit_price_amount,
      CASE WHEN s.can_see_buy_price THEN p.list_price_currency_id ELSE NULL END AS unit_price_currency_id,
      CASE WHEN s.can_see_buy_price THEN gc.symbol ELSE NULL END AS unit_price_currency_symbol
    FROM accessible_shops s
    JOIN public.products p ON p.tenant_id = v_books_tenant_id
    LEFT JOIN public.global_currencies gc ON gc.id = p.list_price_currency_id
    WHERE s.shop_type = 'vendor_catalog'
      AND p.is_available = true
      AND coalesce(p.hazardous, false) = false
      AND (
        ((s.vendor_filters IS NULL OR jsonb_array_length(s.vendor_filters) = 0) AND p.vendor_code = s.vendor_code)
        OR (
          s.vendor_filters IS NOT NULL AND jsonb_array_length(s.vendor_filters) > 0 AND EXISTS (
            SELECT 1
            FROM jsonb_to_recordset(s.vendor_filters) AS vf(vendor_code text, brands text[])
            WHERE vf.vendor_code = p.vendor_code
              AND (vf.brands IS NULL OR array_length(vf.brands, 1) IS NULL OR p.brand = ANY(vf.brands))
          )
        )
      )
      AND public.shop_catalog_meets_min_available_units(s.min_available_units, p.available_units)
      AND (
        p.name ILIKE ('%' || v_search || '%')
        OR p.product_code ILIKE ('%' || v_search || '%')
        OR p.barcode ILIKE ('%' || v_search || '%')
      )
  ),
  listing_rows AS (
    SELECT
      s.id AS shop_id,
      s.slug AS shop_slug,
      s.name AS shop_name,
      p.id AS product_id,
      p.name AS product_name,
      p.image_url AS product_image_url,
      p.barcode AS product_barcode,
      p.product_code AS product_code,
      p.brand AS product_brand,
      p.category AS product_category,
      CASE
        WHEN s.shop_type = 'dropship' AND NOT s.can_see_buy_price THEN NULL
        WHEN s.shop_type = 'fixed_price' AND NOT s.can_see_sell_price THEN NULL
        WHEN s.shop_type = 'fixed_price' AND s.pricing_method = 'markup' THEN
          coalesce(gsi.landed_cost_bdt, public.calculate_landed_unit_cost(gsi.id)) * (1 + s.markup_percentage / 100.0)
        WHEN s.shop_type = 'fixed_price' AND s.pricing_method = 'direct_cost' THEN
          coalesce(gsi.landed_cost_bdt, public.calculate_landed_unit_cost(gsi.id))
        ELSE l.sell_price_amount
      END AS unit_price_amount,
      CASE
        WHEN s.shop_type = 'dropship' AND s.can_see_buy_price THEN l.sell_price_currency_id
        WHEN s.shop_type = 'fixed_price' AND s.can_see_sell_price THEN l.sell_price_currency_id
        ELSE NULL
      END AS unit_price_currency_id,
      CASE
        WHEN s.shop_type = 'dropship' AND s.can_see_buy_price THEN gc.symbol
        WHEN s.shop_type = 'fixed_price' AND s.can_see_sell_price THEN gc.symbol
        ELSE NULL
      END AS unit_price_currency_symbol
    FROM accessible_shops s
    JOIN public.shop_product_listings l ON l.shop_id = s.id
    JOIN public.products p ON p.id = l.product_id
    LEFT JOIN public.global_stocks gs ON gs.id = l.global_stock_id
    LEFT JOIN public.global_shipment_items gsi ON gsi.id = gs.shipment_item_id
    LEFT JOIN public.global_currencies gc ON gc.id = l.sell_price_currency_id
    WHERE s.shop_type <> 'vendor_catalog'
      AND l.is_active = true
      AND p.is_available = true
      AND coalesce(p.hazardous, false) = false
      AND NOT EXISTS (
        SELECT 1
        FROM public.shop_listing_group_hides h
        WHERE h.listing_id = l.id
          AND h.customer_group_id = v_customer_group_id
      )
      AND (
        p.name ILIKE ('%' || v_search || '%')
        OR p.product_code ILIKE ('%' || v_search || '%')
        OR p.barcode ILIKE ('%' || v_search || '%')
      )
  ),
  combined AS (
    SELECT * FROM vendor_catalog_rows
    UNION ALL
    SELECT * FROM listing_rows
  ),
  ranked AS (
    SELECT
      c.*,
      row_number() OVER (
        PARTITION BY c.product_id
        ORDER BY c.shop_name ASC, c.shop_id ASC
      ) AS row_num
    FROM combined c
  ),
  deduped AS (
    SELECT * FROM ranked WHERE row_num = 1
  )
  SELECT jsonb_build_object(
    'data',
    coalesce(
      (
        SELECT jsonb_agg(
          jsonb_build_object(
            'shop_id', d.shop_id,
            'shop_slug', d.shop_slug,
            'shop_name', d.shop_name,
            'product_id', d.product_id,
            'product_name', d.product_name,
            'product_image_url', d.product_image_url,
            'product_barcode', d.product_barcode,
            'product_code', d.product_code,
            'product_brand', d.product_brand,
            'product_category', d.product_category,
            'unit_price_amount', d.unit_price_amount,
            'unit_price_currency_id', d.unit_price_currency_id,
            'unit_price_currency_symbol', d.unit_price_currency_symbol
          )
          ORDER BY d.product_name ASC, d.product_id ASC
        )
        FROM (
          SELECT *
          FROM deduped
          ORDER BY product_name ASC, product_id ASC
          LIMIT v_limit
          OFFSET v_offset
        ) d
      ),
      '[]'::jsonb
    ),
    'meta',
    jsonb_build_object(
      'total', (SELECT count(*)::bigint FROM deduped),
      'page', (v_offset / v_limit) + 1,
      'page_size', v_limit,
      'total_pages', greatest(1, ceil((SELECT count(*)::numeric FROM deduped) / v_limit::numeric))
    )
  )
  INTO v_result;

  RETURN v_result;
END;
$$;

-- 7. Fix add_to_shop_cart (9-arg) to enforce shop_listing_group_hides
CREATE OR REPLACE FUNCTION public.add_to_shop_cart(
  p_shop_id bigint,
  p_product_id bigint,
  p_global_stock_allocation_id bigint DEFAULT NULL::bigint,
  p_quantity integer DEFAULT 1,
  p_customer_sell_price_amount numeric DEFAULT NULL::numeric,
  p_customer_sell_price_currency_id bigint DEFAULT NULL::bigint,
  p_global_stock_id bigint DEFAULT NULL::bigint,
  p_listing_id bigint DEFAULT NULL::bigint,
  p_grade_slug text DEFAULT NULL::text
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_cart_res jsonb;
  v_cart_id bigint;
  v_tenant_id bigint;
  v_shop_type public.shop_type_enum;
  v_pricing_method text;
  v_markup_percentage numeric;
  v_quantity_display_mode text;
  v_buy_currency_id bigint;
  v_prod_name text;
  v_prod_image text;
  v_prod_price_amount numeric;
  v_prod_price_currency_id bigint;
  v_listing_id bigint;
  v_global_stock_id bigint;
  v_grade_tag_id bigint;
  v_sell_price_amount numeric;
  v_sell_price_currency_id bigint;
  v_min_sell_price_amount numeric;
  v_min_sell_price_currency_id bigint;
  v_display_qty_override integer;
  v_landed_cost numeric;
  v_available_to_sell integer;
  v_existing_item_id bigint;
  v_existing_item_qty integer;
  v_target_qty integer;
  v_can_add_to_cart boolean;
  v_can_set_dropship_price boolean;
  v_customer_sell_price_amount numeric;
  v_customer_sell_price_currency_id bigint;
  v_min_available_units integer;
  v_product_available_units integer;
BEGIN
  v_cart_res := public.get_or_create_shop_cart(p_shop_id);
  v_cart_id := (v_cart_res->'cart'->>'id')::bigint;

  SELECT tenant_id, shop_type, pricing_method, markup_percentage, buy_currency_id, quantity_display_mode, min_available_units
  INTO v_tenant_id, v_shop_type, v_pricing_method, v_markup_percentage, v_buy_currency_id, v_quantity_display_mode, v_min_available_units
  FROM public.shops
  WHERE id = p_shop_id;

  SELECT can_add_to_cart, can_set_dropship_price
  INTO v_can_add_to_cart, v_can_set_dropship_price
  FROM public.get_shop_permissions_for_customer(p_shop_id);

  IF coalesce(v_can_add_to_cart, false) IS NOT TRUE THEN
    RAISE EXCEPTION 'cart additions not allowed';
  END IF;

  SELECT name, image_url, list_price_amount, list_price_currency_id, available_units
  INTO v_prod_name, v_prod_image, v_prod_price_amount, v_prod_price_currency_id, v_product_available_units
  FROM public.products
  WHERE id = p_product_id;

  IF v_prod_name IS NULL THEN
    RAISE EXCEPTION 'product not found';
  END IF;

  v_global_stock_id := coalesce(p_global_stock_id, p_global_stock_allocation_id);

  IF v_shop_type IN ('fixed_price', 'dropship') THEN
    IF p_listing_id IS NOT NULL THEN
      SELECT
        l.id, coalesce(l.grade_tag_id, gs.grade_tag_id), l.sell_price_amount, l.sell_price_currency_id,
        l.minimum_sell_price_amount, l.minimum_sell_price_currency_id, l.display_quantity_override
      INTO
        v_listing_id, v_grade_tag_id, v_sell_price_amount, v_sell_price_currency_id,
        v_min_sell_price_amount, v_min_sell_price_currency_id, v_display_qty_override
      FROM public.shop_product_listings l
      LEFT JOIN public.global_stocks gs ON gs.id = l.global_stock_id
      WHERE l.id = p_listing_id
        AND l.shop_id = p_shop_id
        AND l.product_id = p_product_id
        AND l.is_active = TRUE;
    ELSIF v_global_stock_id IS NOT NULL THEN
      SELECT coalesce(gs_ref.grade_tag_id, public.default_stock_grade_tag_id())
      INTO v_grade_tag_id
      FROM public.global_stocks gs_ref
      WHERE gs_ref.id = v_global_stock_id;

      SELECT
        l.id, coalesce(l.grade_tag_id, gs.grade_tag_id), l.sell_price_amount, l.sell_price_currency_id,
        l.minimum_sell_price_amount, l.minimum_sell_price_currency_id, l.display_quantity_override
      INTO
        v_listing_id, v_grade_tag_id, v_sell_price_amount, v_sell_price_currency_id,
        v_min_sell_price_amount, v_min_sell_price_currency_id, v_display_qty_override
      FROM public.shop_product_listings l
      LEFT JOIN public.global_stocks gs ON gs.id = l.global_stock_id
      WHERE l.shop_id = p_shop_id
        AND l.product_id = p_product_id
        AND l.is_active = TRUE
        AND coalesce(l.grade_tag_id, gs.grade_tag_id) = v_grade_tag_id
      ORDER BY l.id ASC
      LIMIT 1;
    ELSIF p_grade_slug IS NOT NULL AND trim(p_grade_slug) <> '' THEN
      SELECT
        l.id, coalesce(l.grade_tag_id, gs.grade_tag_id), l.sell_price_amount, l.sell_price_currency_id,
        l.minimum_sell_price_amount, l.minimum_sell_price_currency_id, l.display_quantity_override
      INTO
        v_listing_id, v_grade_tag_id, v_sell_price_amount, v_sell_price_currency_id,
        v_min_sell_price_amount, v_min_sell_price_currency_id, v_display_qty_override
      FROM public.shop_product_listings l
      LEFT JOIN public.global_stocks gs ON gs.id = l.global_stock_id
      LEFT JOIN public.tags tg ON tg.id = coalesce(l.grade_tag_id, gs.grade_tag_id)
      WHERE l.shop_id = p_shop_id
        AND l.product_id = p_product_id
        AND l.is_active = TRUE
        AND coalesce(tg.slug, 'standard') = coalesce(nullif(trim(p_grade_slug), ''), 'standard')
      ORDER BY l.id ASC
      LIMIT 1;
    ELSE
      RAISE EXCEPTION 'listing, grade, or global stock required for this shop type';
    END IF;

    IF v_listing_id IS NULL THEN
      RAISE EXCEPTION 'active product listing not found on this shop';
    END IF;

    IF v_shop_type = 'dropship' AND EXISTS (
      SELECT 1
      FROM public.shop_listing_group_hides h
      WHERE h.listing_id = v_listing_id
        AND h.customer_group_id = public.current_customer_group_id(v_tenant_id)
    ) THEN
      RAISE EXCEPTION 'product not available for this customer';
    END IF;

    v_grade_tag_id := coalesce(v_grade_tag_id, public.default_stock_grade_tag_id());

    IF v_grade_tag_id IS NULL THEN
      RAISE EXCEPTION 'listing grade required';
    END IF;

    v_global_stock_id := NULL;

    SELECT public.shop_product_grade_avg_landed_cost(v_tenant_id, p_product_id, v_grade_tag_id)
    INTO v_landed_cost;

    IF v_shop_type = 'fixed_price' THEN
      IF v_pricing_method = 'markup' THEN
        v_sell_price_amount := v_landed_cost * (1 + v_markup_percentage / 100.0);
      ELSIF v_pricing_method = 'direct_cost' THEN
        v_sell_price_amount := v_landed_cost;
      END IF;
    END IF;

    v_available_to_sell := public.shop_product_grade_available_units(v_tenant_id, p_product_id, v_grade_tag_id);
    IF v_display_qty_override IS NOT NULL THEN
      v_available_to_sell := v_display_qty_override;
    END IF;

    SELECT id, quantity INTO v_existing_item_id, v_existing_item_qty
    FROM public.shop_cart_items
    WHERE cart_id = v_cart_id
      AND listing_id = v_listing_id;

    v_existing_item_qty := coalesce(v_existing_item_qty, 0);
    v_target_qty := v_existing_item_qty + p_quantity;

    IF v_target_qty > v_available_to_sell THEN
      RAISE EXCEPTION 'insufficient stock: requested %, available %', v_target_qty, v_available_to_sell;
    END IF;

    IF v_shop_type = 'dropship' THEN
      IF coalesce(v_can_set_dropship_price, false) THEN
        IF p_customer_sell_price_amount IS NOT NULL THEN
          v_customer_sell_price_amount := p_customer_sell_price_amount;
          v_customer_sell_price_currency_id := p_customer_sell_price_currency_id;
        ELSE
          IF v_sell_price_currency_id = v_min_sell_price_currency_id THEN
            v_customer_sell_price_amount := greatest(v_sell_price_amount, coalesce(v_min_sell_price_amount, 0));
          ELSE
            v_customer_sell_price_amount := v_sell_price_amount;
          END IF;
          v_customer_sell_price_currency_id := v_sell_price_currency_id;
        END IF;

        IF v_customer_sell_price_currency_id = v_min_sell_price_currency_id
           AND v_customer_sell_price_amount < v_min_sell_price_amount THEN
          RAISE EXCEPTION 'price cannot be lower than the minimum sell price %', v_min_sell_price_amount;
        END IF;
      ELSE
        v_customer_sell_price_amount := v_sell_price_amount;
        v_customer_sell_price_currency_id := v_sell_price_currency_id;
      END IF;
    END IF;
  ELSE
    IF NOT public.shop_catalog_meets_min_available_units(v_min_available_units, v_product_available_units) THEN
      RAISE EXCEPTION 'product does not meet minimum available units requirement';
    END IF;

    SELECT id, quantity INTO v_existing_item_id, v_existing_item_qty
    FROM public.shop_cart_items
    WHERE cart_id = v_cart_id
      AND product_id = p_product_id;

    v_existing_item_qty := coalesce(v_existing_item_qty, 0);
    v_target_qty := v_existing_item_qty + p_quantity;
  END IF;

  IF v_existing_item_id IS NOT NULL THEN
    UPDATE public.shop_cart_items
    SET
      quantity = v_target_qty,
      unit_sell_price_amount = v_sell_price_amount,
      customer_sell_price_amount = coalesce(v_customer_sell_price_amount, customer_sell_price_amount),
      customer_sell_price_currency_id = coalesce(v_customer_sell_price_currency_id, customer_sell_price_currency_id),
      updated_at = now()
    WHERE id = v_existing_item_id;
  ELSE
    INSERT INTO public.shop_cart_items (
      cart_id, product_id, listing_id, grade_tag_id, global_stock_id, global_stock_allocation_id,
      quantity, minimum_quantity,
      unit_list_price_amount, unit_list_price_currency_id,
      unit_sell_price_amount, unit_sell_price_currency_id,
      unit_minimum_sell_price_amount, unit_minimum_sell_price_currency_id,
      customer_sell_price_amount, customer_sell_price_currency_id,
      name, image_url
    )
    VALUES (
      v_cart_id, p_product_id, v_listing_id, v_grade_tag_id, NULL, NULL,
      p_quantity, 1,
      CASE WHEN v_shop_type = 'dropship' THEN coalesce(v_landed_cost, v_prod_price_amount) ELSE v_prod_price_amount END,
      CASE WHEN v_shop_type = 'dropship' THEN v_buy_currency_id ELSE v_prod_price_currency_id END,
      v_sell_price_amount, v_sell_price_currency_id,
      v_min_sell_price_amount, v_min_sell_price_currency_id,
      v_customer_sell_price_amount, v_customer_sell_price_currency_id,
      v_prod_name, v_prod_image
    );
  END IF;

  RETURN public.get_or_create_shop_cart(p_shop_id);
END;
$$;
