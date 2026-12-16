-- Option 1 Warehouse Stock Lot SKU generator functions.
-- Format: <SHIPMENT>-<PRODUCT_OR_ITEM>-<CONDITION>-<STOCK_ID>
-- Examples:
--   S104-P552-BDM-891  (linked product + Box Damage)
--   S104-I312-STD-892  (manual shipment item without product_id)
--   S0-X0-STD-893      (fallback when shipment/product are absent)

CREATE OR REPLACE FUNCTION public.format_global_stock_condition_code(
  p_grade_slug text DEFAULT NULL,
  p_grade_name text DEFAULT NULL,
  p_grade_tag_id bigint DEFAULT NULL
) RETURNS text
LANGUAGE plpgsql
IMMUTABLE
SET search_path TO 'public'
AS $$
DECLARE
  v_slug text := lower(btrim(coalesce(p_grade_slug, '')));
  v_name text := lower(btrim(coalesce(p_grade_name, '')));
  v_key text;
  v_alnum text;
BEGIN
  FOR v_key IN SELECT unnest(ARRAY[v_slug, v_name]) LOOP
    IF v_key = '' THEN
      CONTINUE;
    END IF;

    CASE v_key
      WHEN 'standard', 'std' THEN RETURN 'STD';
      WHEN 'box_damage', 'box-damage', 'box damage', 'box_damaged', 'box-damaged', 'box damaged' THEN RETURN 'BDM';
      WHEN 'box_less', 'box-less', 'box less', 'boxless' THEN RETURN 'BLS';
      WHEN 'damaged', 'damage' THEN RETURN 'DMG';
      WHEN 'expired', 'expire' THEN RETURN 'EXP';
      WHEN 'stolen' THEN RETURN 'STL';
      ELSE NULL;
    END CASE;
  END LOOP;

  v_key := coalesce(nullif(v_slug, ''), nullif(v_name, ''));
  IF v_key IS NOT NULL THEN
    v_alnum := upper(regexp_replace(v_key, '[^a-zA-Z0-9]', '', 'g'));
    IF length(v_alnum) > 0 THEN
      RETURN left(v_alnum, 3);
    END IF;
  END IF;

  IF p_grade_tag_id IS NOT NULL AND p_grade_tag_id > 0 THEN
    RETURN 'G' || p_grade_tag_id::text;
  END IF;

  RETURN 'STD';
END;
$$;

ALTER FUNCTION public.format_global_stock_condition_code(text, text, bigint) OWNER TO postgres;

CREATE OR REPLACE FUNCTION public.format_global_stock_sku(
  p_stock_id bigint,
  p_shipment_id bigint DEFAULT NULL,
  p_product_id bigint DEFAULT NULL,
  p_shipment_item_id bigint DEFAULT NULL,
  p_grade_slug text DEFAULT NULL,
  p_grade_name text DEFAULT NULL,
  p_grade_tag_id bigint DEFAULT NULL
) RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path TO 'public'
AS $$
  SELECT
    CASE
      WHEN p_shipment_id IS NOT NULL AND p_shipment_id > 0 THEN 'S' || p_shipment_id::text
      ELSE 'S0'
    END
    || '-' ||
    CASE
      WHEN p_product_id IS NOT NULL AND p_product_id > 0 THEN 'P' || p_product_id::text
      WHEN p_shipment_item_id IS NOT NULL AND p_shipment_item_id > 0 THEN 'I' || p_shipment_item_id::text
      ELSE 'X0'
    END
    || '-' ||
    public.format_global_stock_condition_code(p_grade_slug, p_grade_name, p_grade_tag_id)
    || '-' ||
    CASE
      WHEN p_stock_id IS NOT NULL AND p_stock_id > 0 THEN p_stock_id::text
      ELSE '0'
    END;
$$;

ALTER FUNCTION public.format_global_stock_sku(bigint, bigint, bigint, bigint, text, text, bigint) OWNER TO postgres;

CREATE OR REPLACE FUNCTION public.get_global_stock_sku(
  p_stock_id bigint
) RETURNS text
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_tenant_id bigint;
  v_sku text;
BEGIN
  SELECT
    gs.tenant_id,
    public.format_global_stock_sku(
      gs.id,
      gsi.shipment_id,
      gsi.product_id,
      gs.shipment_item_id,
      t.slug,
      t.name,
      gs.grade_tag_id
    )
  INTO v_tenant_id, v_sku
  FROM public.global_stocks gs
  LEFT JOIN public.global_shipment_items gsi ON gsi.id = gs.shipment_item_id
  LEFT JOIN public.tags t ON t.id = gs.grade_tag_id
  WHERE gs.id = p_stock_id;

  IF v_tenant_id IS NULL THEN
    RETURN NULL;
  END IF;

  IF NOT public._can_view_parent_warehouse_stock(v_tenant_id) THEN
    RAISE EXCEPTION 'not allowed';
  END IF;

  RETURN v_sku;
END;
$$;

ALTER FUNCTION public.get_global_stock_sku(bigint) OWNER TO postgres;

REVOKE ALL ON FUNCTION public.format_global_stock_condition_code(text, text, bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION public.format_global_stock_condition_code(text, text, bigint) TO authenticated;
GRANT ALL ON FUNCTION public.format_global_stock_condition_code(text, text, bigint) TO service_role;

REVOKE ALL ON FUNCTION public.format_global_stock_sku(bigint, bigint, bigint, bigint, text, text, bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION public.format_global_stock_sku(bigint, bigint, bigint, bigint, text, text, bigint) TO authenticated;
GRANT ALL ON FUNCTION public.format_global_stock_sku(bigint, bigint, bigint, bigint, text, text, bigint) TO service_role;

REVOKE ALL ON FUNCTION public.get_global_stock_sku(bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION public.get_global_stock_sku(bigint) TO authenticated;
GRANT ALL ON FUNCTION public.get_global_stock_sku(bigint) TO service_role;
