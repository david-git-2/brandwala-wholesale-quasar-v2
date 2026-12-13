-- Ensure bulk_apply_shop_markup overloads exist (needed by shop pricing pgTAP on some local DBs).

CREATE OR REPLACE FUNCTION public.bulk_apply_shop_markup(
  p_shop_id bigint,
  p_markup_percentage numeric DEFAULT NULL::numeric,
  p_listing_ids bigint[] DEFAULT NULL::bigint[]
) RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $$
DECLARE
  v_tenant_id bigint;
  v_markup numeric;
  v_count integer := 0;
BEGIN
  SELECT tenant_id INTO v_tenant_id FROM public.shops WHERE id = p_shop_id;
  IF v_tenant_id IS NULL THEN
    RAISE EXCEPTION 'shop not found';
  END IF;

  IF NOT public.user_can_manage_shop_tenant(v_tenant_id) THEN
    RAISE EXCEPTION 'not allowed';
  END IF;

  v_markup := p_markup_percentage;
  IF v_markup IS NULL THEN
    SELECT markup_percentage INTO v_markup
    FROM public.shop_pricing_rules
    WHERE shop_id = p_shop_id;
  END IF;

  v_markup := coalesce(v_markup, 0.00);

  UPDATE public.shop_product_listings spl
  SET
    sell_price_amount = round(
      coalesce(spl.minimum_sell_price_amount, spl.sell_price_amount) * (1 + (v_markup / 100.0)),
      2
    ),
    updated_at = now()
  WHERE spl.shop_id = p_shop_id
    AND (p_listing_ids IS NULL OR spl.id = ANY(p_listing_ids));

  GET DIAGNOSTICS v_count = row_count;
  RETURN v_count;
END;
$$;

CREATE OR REPLACE FUNCTION public.bulk_apply_shop_markup(
  p_shop_id bigint,
  p_markup_amount numeric DEFAULT NULL::numeric,
  p_markup_type text DEFAULT 'percentage'::text,
  p_target_price text DEFAULT 'sell_price'::text,
  p_listing_ids bigint[] DEFAULT NULL::bigint[]
) RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $$
DECLARE
  v_tenant_id bigint;
  v_amount numeric;
  v_count integer := 0;
BEGIN
  SELECT tenant_id INTO v_tenant_id FROM public.shops WHERE id = p_shop_id;
  IF v_tenant_id IS NULL THEN
    RAISE EXCEPTION 'shop not found';
  END IF;

  IF NOT public.user_can_manage_shop_tenant(v_tenant_id) THEN
    RAISE EXCEPTION 'not allowed';
  END IF;

  v_amount := p_markup_amount;
  IF v_amount IS NULL THEN
    SELECT markup_percentage INTO v_amount
    FROM public.shop_pricing_rules
    WHERE shop_id = p_shop_id;
  END IF;

  v_amount := coalesce(v_amount, 0.00);

  IF p_target_price = 'min_sell_price' THEN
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

  GET DIAGNOSTICS v_count = row_count;
  RETURN v_count;
END;
$$;