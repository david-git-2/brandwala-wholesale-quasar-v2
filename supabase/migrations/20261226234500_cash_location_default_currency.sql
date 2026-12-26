-- Add default_currency_code to money_kernel.cash_locations.
-- Defaults: 'main' and 'courier_bdt' -> 'BDT'.
-- Updates provisioning, location CRUD RPCs, and _desk_profile_cashbook_leg_json.

ALTER TABLE money_kernel.cash_locations
  ADD COLUMN IF NOT EXISTS default_currency_code text REFERENCES public.global_currencies (code);

UPDATE money_kernel.cash_locations
   SET default_currency_code = 'BDT'
 WHERE location_code IN ('main', 'courier_bdt')
   AND default_currency_code IS NULL;

-- Update provisioning to stamp default_currency_code = 'BDT' on 'main' and 'courier_bdt'
CREATE OR REPLACE FUNCTION public.fn_provision_kernel_cashbook_for_profile_row(
  p_books_tenant_id bigint,
  p_profile_id bigint
)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, money_kernel, pg_temp
AS $$
DECLARE
  v_account_id       bigint;
  v_point_id         bigint;
  v_courier_point_id bigint;
  v_lot_id           bigint;
  v_has_entity_cols  boolean;
BEGIN
  IF p_books_tenant_id IS NULL OR p_profile_id IS NULL THEN
    RETURN NULL;
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'money_kernel' AND table_name = 'cashbooks' AND column_name = 'entity_type'
  ) INTO v_has_entity_cols;

  SELECT ca.id INTO v_account_id
  FROM money_kernel.cashbooks ca
  WHERE ca.tenant_id = p_books_tenant_id
    AND ca.profile_id = p_profile_id
  LIMIT 1;

  IF v_account_id IS NULL THEN
    IF v_has_entity_cols THEN
      INSERT INTO money_kernel.cashbooks (tenant_id, profile_id, entity_type, entity_id)
      VALUES (p_books_tenant_id, p_profile_id, 'profile', p_profile_id)
      RETURNING id INTO v_account_id;
    ELSE
      INSERT INTO money_kernel.cashbooks (tenant_id, profile_id)
      VALUES (p_books_tenant_id, p_profile_id)
      RETURNING id INTO v_account_id;
    END IF;
  END IF;

  SELECT cp.id INTO v_point_id
  FROM money_kernel.cash_locations cp
  WHERE cp.cashbook_id = v_account_id
    AND cp.location_code = 'main'
  LIMIT 1;

  IF v_point_id IS NULL THEN
    INSERT INTO money_kernel.cash_locations
      (tenant_id, cashbook_id, location_code, name, default_currency_code)
    VALUES
      (p_books_tenant_id, v_account_id, 'main', 'Main', 'BDT')
    RETURNING id INTO v_point_id;
  END IF;

  SELECT pp.id INTO v_lot_id
  FROM money_kernel.cash_bundles pp
  WHERE pp.cash_location_id = v_point_id
    AND pp.currency_code = 'BDT'
    AND pp.books_rate = 1
    AND pp.closed_at IS NULL
  ORDER BY pp.id
  LIMIT 1;

  IF v_lot_id IS NULL THEN
    v_lot_id := money_kernel.fn_open_cash_bundle(
      p_books_tenant_id, v_point_id, 'BDT', 1::numeric(15, 6), NULL
    );
  END IF;

  UPDATE money_kernel.cashbooks
     SET default_cash_bundle_id = coalesce(default_cash_bundle_id, v_lot_id)
   WHERE id = v_account_id;

  IF EXISTS (
    SELECT 1
    FROM public.profiles pr
    WHERE pr.id = p_profile_id
      AND pr.profile_type IN (
        'tenant'::public.profile_party_type,
        'customer'::public.profile_party_type
      )
  ) THEN
    SELECT cp.id INTO v_courier_point_id
    FROM money_kernel.cash_locations cp
    WHERE cp.cashbook_id = v_account_id
      AND cp.location_code = 'courier_bdt'
    LIMIT 1;

    IF v_courier_point_id IS NULL THEN
      INSERT INTO money_kernel.cash_locations
        (tenant_id, cashbook_id, location_code, name, default_currency_code)
      VALUES
        (p_books_tenant_id, v_account_id, 'courier_bdt', 'Courier BDT', 'BDT')
      RETURNING id INTO v_courier_point_id;
    END IF;

    IF NOT EXISTS (
      SELECT 1
      FROM money_kernel.cash_bundles pp
      WHERE pp.cash_location_id = v_courier_point_id
        AND pp.currency_code = 'BDT'
        AND pp.books_rate = 1
        AND pp.closed_at IS NULL
    ) THEN
      PERFORM money_kernel.fn_open_cash_bundle(
        p_books_tenant_id, v_courier_point_id, 'BDT', 1::numeric(15, 6), NULL
      );
    END IF;
  END IF;

  RETURN v_account_id;
END;
$$;

-- Update rpc_create_cash_location with p_default_currency_code
DROP FUNCTION IF EXISTS public.rpc_create_cash_location(bigint, bigint, text, text);

CREATE OR REPLACE FUNCTION public.rpc_create_cash_location(
  p_tenant_id bigint,
  p_profile_id bigint,
  p_name text,
  p_code text DEFAULT NULL,
  p_default_currency_code text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_name text;
  v_base_code text;
  v_code text;
  v_default_ccy text;
  v_suffix int := 1;
  v_cashbook_id bigint;
  v_row money_kernel.cash_locations;
BEGIN
  IF p_tenant_id IS NULL OR p_profile_id IS NULL THEN
    RAISE EXCEPTION 'invalid_arguments: tenant_id and profile_id required';
  END IF;

  v_name := btrim(coalesce(p_name, ''));
  IF v_name = '' THEN
    RAISE EXCEPTION 'invalid_arguments: location name is required';
  END IF;

  v_default_ccy := nullif(upper(btrim(coalesce(p_default_currency_code, ''))), '');

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'deposit');
  PERFORM public.money_kernel_assert_profile_in_tenant(p_tenant_id, p_profile_id);

  v_cashbook_id := public.fn_provision_kernel_cashbook_for_profile_row(p_tenant_id, p_profile_id);
  IF v_cashbook_id IS NULL THEN
    RAISE EXCEPTION 'not_found: cashbook for profile %', p_profile_id;
  END IF;

  v_base_code := lower(btrim(coalesce(nullif(btrim(p_code), ''), v_name)));
  v_base_code := regexp_replace(v_base_code, '[^a-z0-9]+', '_', 'g');
  v_base_code := regexp_replace(v_base_code, '^_+|_+$', '', 'g');
  IF v_base_code = '' THEN
    v_base_code := 'loc_' || substr(md5(random()::text), 1, 6);
  END IF;

  v_code := v_base_code;
  WHILE EXISTS (
    SELECT 1 FROM money_kernel.cash_locations cl
    WHERE cl.cashbook_id = v_cashbook_id AND cl.location_code = v_code
  ) LOOP
    v_suffix := v_suffix + 1;
    v_code := v_base_code || '_' || v_suffix::text;
  END LOOP;

  IF v_default_ccy IS NULL AND v_code IN ('main', 'courier_bdt') THEN
    v_default_ccy := 'BDT';
  END IF;

  INSERT INTO money_kernel.cash_locations (
    tenant_id, cashbook_id, location_code, name, is_active, default_currency_code
  )
  VALUES (p_tenant_id, v_cashbook_id, v_code, v_name, true, v_default_ccy)
  RETURNING * INTO v_row;

  RETURN jsonb_build_object(
    'id', v_row.id,
    'cashbook_id', v_row.cashbook_id,
    'code', v_row.location_code,
    'name', v_row.name,
    'is_active', v_row.is_active,
    'default_currency_code', v_row.default_currency_code
  );
END;
$$;

REVOKE ALL ON FUNCTION public.rpc_create_cash_location(bigint, bigint, text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.rpc_create_cash_location(bigint, bigint, text, text, text) TO authenticated, service_role;

-- Update rpc_update_cash_location with p_default_currency_code
DROP FUNCTION IF EXISTS public.rpc_update_cash_location(bigint, bigint, text);

CREATE OR REPLACE FUNCTION public.rpc_update_cash_location(
  p_tenant_id bigint,
  p_location_id bigint,
  p_name text,
  p_default_currency_code text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_name text;
  v_default_ccy text;
  v_row money_kernel.cash_locations;
BEGIN
  IF p_tenant_id IS NULL OR p_location_id IS NULL THEN
    RAISE EXCEPTION 'invalid_arguments: tenant_id and location_id required';
  END IF;

  v_name := btrim(coalesce(p_name, ''));
  IF v_name = '' THEN
    RAISE EXCEPTION 'invalid_arguments: location name is required';
  END IF;

  v_default_ccy := nullif(upper(btrim(coalesce(p_default_currency_code, ''))), '');

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'deposit');

  UPDATE money_kernel.cash_locations
  SET name = v_name,
      default_currency_code = v_default_ccy,
      updated_at = now()
  WHERE id = p_location_id
    AND tenant_id = p_tenant_id
  RETURNING * INTO v_row;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: location % in tenant %', p_location_id, p_tenant_id;
  END IF;

  RETURN jsonb_build_object(
    'id', v_row.id,
    'cashbook_id', v_row.cashbook_id,
    'code', v_row.location_code,
    'name', v_row.name,
    'is_active', v_row.is_active,
    'default_currency_code', v_row.default_currency_code
  );
END;
$$;

REVOKE ALL ON FUNCTION public.rpc_update_cash_location(bigint, bigint, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.rpc_update_cash_location(bigint, bigint, text, text) TO authenticated, service_role;

-- Update _desk_profile_cashbook_leg_json to expose default_currency_code and resolve default_pot_id by currency
CREATE OR REPLACE FUNCTION public._desk_profile_cashbook_leg_json(
  p_books_tenant_id bigint,
  p_bill_profile_id bigint,
  p_currency_code text
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, money_kernel, pg_temp
AS $$
DECLARE
  v_account_id bigint;
  v_default_pot bigint;
  v_ccy_pot bigint;
  v_ccy text;
  v_points jsonb;
  v_pots jsonb;
BEGIN
  IF p_bill_profile_id IS NULL THEN
    RETURN NULL;
  END IF;

  v_ccy := upper(trim(coalesce(p_currency_code, 'BDT')));
  IF v_ccy = '' THEN
    v_ccy := 'BDT';
  END IF;

  BEGIN
    PERFORM public.money_kernel_assert_profile_in_tenant(p_books_tenant_id, p_bill_profile_id);
  EXCEPTION WHEN OTHERS THEN
    RETURN NULL;
  END;

  PERFORM public.fn_provision_kernel_cashbook_for_profile_row(p_books_tenant_id, p_bill_profile_id);

  SELECT ca.id, ca.default_cash_bundle_id
  INTO v_account_id, v_default_pot
  FROM money_kernel.cashbooks ca
  WHERE ca.tenant_id = p_books_tenant_id
    AND ca.profile_id = p_bill_profile_id
  LIMIT 1;

  IF v_account_id IS NULL THEN
    RETURN NULL;
  END IF;

  SELECT pp.id INTO v_ccy_pot
  FROM money_kernel.cash_bundles pp
  JOIN money_kernel.cash_locations pt ON pt.id = pp.cash_location_id
  WHERE pt.cashbook_id = v_account_id
    AND upper(trim(pp.currency_code)) = v_ccy
    AND pp.closed_at IS NULL
  ORDER BY
    (upper(coalesce(pt.default_currency_code, '')) = v_ccy AND pt.location_code <> 'courier_bdt') DESC,
    (pt.location_code = 'main') DESC,
    (upper(coalesce(pt.default_currency_code, '')) = v_ccy) DESC,
    pt.location_code,
    pp.id
  LIMIT 1;

  v_default_pot := coalesce(v_ccy_pot, v_default_pot);

  SELECT coalesce(jsonb_agg(
    jsonb_build_object(
      'id', cp.id,
      'code', cp.location_code,
      'name', cp.name,
      'is_active', true,
      'default_currency_code', cp.default_currency_code
    )
    ORDER BY cp.name, cp.id
  ), '[]'::jsonb)
  INTO v_points
  FROM money_kernel.cash_locations cp
  WHERE cp.cashbook_id = v_account_id;

  SELECT coalesce(jsonb_agg(
    jsonb_build_object(
      'id', pp.id,
      'cash_location_id', pp.cash_location_id,
      'cashbook_point_id', pp.cash_location_id,
      'currency_code', upper(trim(pp.currency_code)),
      'amount', pp.amount,
      'books_rate', pp.books_rate,
      'drawer_group', pp.drawer_group,
      'point_code', pt.location_code,
      'point_name', pt.name
    )
    ORDER BY pt.name, pp.currency_code, pp.id
  ), '[]'::jsonb)
  INTO v_pots
  FROM money_kernel.cash_bundles pp
  JOIN money_kernel.cash_locations pt ON pt.id = pp.cash_location_id
  WHERE pt.cashbook_id = v_account_id
    AND pp.closed_at IS NULL;

  RETURN jsonb_build_object(
    'profile_id', p_bill_profile_id,
    'cashbook_id', v_account_id,
    'default_pot_id', v_default_pot,
    'points', v_points,
    'pots', v_pots
  );
END;
$$;
