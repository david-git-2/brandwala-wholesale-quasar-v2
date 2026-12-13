-- Staff cash point pot provision + list.

-- Staff cash locations: provision kernel lots; list/sync pots (no direct client table writes).

CREATE OR REPLACE FUNCTION public._kernel_point_location_balance(
  p_books_tenant_id bigint,
  p_profile_id bigint,
  p_location_code text,
  p_currency_code text
) RETURNS numeric(18, 4)
LANGUAGE sql
STABLE
SET search_path TO public, money_kernel
AS $$
  SELECT coalesce(sum(cb.amount), 0)::numeric(18, 4)
  FROM money_kernel.cash_bundles cb
  JOIN money_kernel.cash_locations cl ON cl.id = cb.cash_location_id
  JOIN money_kernel.cashbooks a ON a.id = cl.cashbook_id
  WHERE a.tenant_id = p_books_tenant_id
    AND a.profile_id = p_profile_id
    AND cl.location_code = p_location_code
    AND upper(btrim(cb.currency_code)) = upper(btrim(p_currency_code))
    AND cb.closed_at IS NULL;
$$;

CREATE OR REPLACE FUNCTION public.list_cashbook_point_pots_for_staff(
  p_tenant_id bigint,
  p_point_ids bigint[]
) RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO public, money_kernel
AS $$
DECLARE
  v_books_id bigint;
  v_pots jsonb;
BEGIN
  IF p_tenant_id IS NULL THEN
    RAISE EXCEPTION 'tenant_id is required';
  END IF;

  v_books_id := public.resolve_books_tenant_id(p_tenant_id);

  IF NOT public.cashbook_staff_can_view(p_tenant_id) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;

  IF p_point_ids IS NULL OR cardinality(p_point_ids) = 0 THEN
    RETURN jsonb_build_object('pots', '[]'::jsonb);
  END IF;

  SELECT coalesce(jsonb_agg(
    jsonb_build_object(
      'id', row.pot_id,
      'cashbook_point_id', row.cashbook_point_id,
      'tenant_id', row.tenant_id,
      'currency_code', row.currency_code,
      'amount', row.amount
    )
    ORDER BY row.cashbook_point_id, row.currency_code
  ), '[]'::jsonb)
  INTO v_pots
  FROM (
    SELECT
      cpp.id AS pot_id,
      cp.id AS cashbook_point_id,
      cp.tenant_id,
      upper(btrim(cpp.currency_code)) AS currency_code,
      public._kernel_point_location_balance(
        v_books_id,
        ca.profile_id,
        cp.code,
        cpp.currency_code
      ) AS amount
    FROM public.cashbook_points cp
    JOIN public.cashbook_accounts ca ON ca.id = cp.cashbook_account_id
    JOIN public.cashbook_point_pots cpp ON cpp.cashbook_point_id = cp.id
    WHERE cp.id = ANY (p_point_ids)
      AND cp.tenant_id = v_books_id
      AND ca.profile_id IS NOT NULL
  ) row;

  RETURN jsonb_build_object('pots', v_pots);
END;
$$;

CREATE OR REPLACE FUNCTION public.sync_cashbook_point_pots_for_staff(
  p_tenant_id bigint,
  p_point_id bigint,
  p_currency_codes text[]
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public, money_kernel
AS $$
DECLARE
  v_books_id bigint;
  v_point public.cashbook_points%rowtype;
  v_profile_id bigint;
  v_desired text[];
  v_ccy text;
  v_existing record;
  v_balance numeric(18, 4);
  v_bundle record;
BEGIN
  IF p_tenant_id IS NULL OR p_point_id IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'tenant_id and point_id are required');
  END IF;

  v_books_id := public.resolve_books_tenant_id(p_tenant_id);

  IF NOT public.cashbook_staff_can_edit(p_tenant_id) THEN
    RETURN jsonb_build_object('success', false, 'error', 'access denied');
  END IF;

  SELECT * INTO v_point
  FROM public.cashbook_points cp
  WHERE cp.id = p_point_id
    AND cp.tenant_id = v_books_id;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'error', 'cash point not found');
  END IF;

  SELECT ca.profile_id INTO v_profile_id
  FROM public.cashbook_accounts ca
  WHERE ca.id = v_point.cashbook_account_id;

  IF v_profile_id IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'cash point has no money profile');
  END IF;

  SELECT coalesce(array_agg(DISTINCT upper(btrim(c)) ORDER BY upper(btrim(c))), ARRAY[]::text[])
  INTO v_desired
  FROM unnest(coalesce(p_currency_codes, ARRAY[]::text[])) AS c
  WHERE nullif(btrim(c), '') IS NOT NULL;

  IF cardinality(v_desired) = 0 THEN
    RETURN jsonb_build_object('success', false, 'error', 'Add at least one currency pot.');
  END IF;

  FOREACH v_ccy IN ARRAY v_desired
  LOOP
    PERFORM public.fn_provision_kernel_cashbook_currency(
      v_books_id, v_profile_id, v_ccy, v_point.code, NULL
    );
    PERFORM public._kernel_ensure_cashbook_point_pot(v_books_id, p_point_id, v_ccy);
  END LOOP;

  FOR v_existing IN
    SELECT cpp.id, upper(btrim(cpp.currency_code)) AS currency_code
    FROM public.cashbook_point_pots cpp
    WHERE cpp.cashbook_point_id = p_point_id
      AND cpp.tenant_id = v_books_id
  LOOP
    IF v_existing.currency_code = ANY (v_desired) THEN
      UPDATE public.cashbook_point_pots cpp
      SET amount = public._kernel_point_location_balance(
            v_books_id, v_profile_id, v_point.code, v_existing.currency_code
          ),
          updated_at = now()
      WHERE cpp.id = v_existing.id;
      CONTINUE;
    END IF;

    v_balance := public._kernel_point_location_balance(
      v_books_id, v_profile_id, v_point.code, v_existing.currency_code
    );
    IF coalesce(v_balance, 0) > 0 THEN
      RETURN jsonb_build_object(
        'success', false,
        'error', format('Cannot remove %s pot while it still holds cash.', v_existing.currency_code)
      );
    END IF;

    FOR v_bundle IN
      SELECT cb.id AS bundle_id
      FROM money_kernel.cash_bundles cb
      JOIN money_kernel.cash_locations cl ON cl.id = cb.cash_location_id
      JOIN money_kernel.cashbooks a ON a.id = cl.cashbook_id
      WHERE a.tenant_id = v_books_id
        AND a.profile_id = v_profile_id
        AND cl.location_code = v_point.code
        AND upper(btrim(cb.currency_code)) = v_existing.currency_code
        AND cb.closed_at IS NULL
    LOOP
      PERFORM public.rpc_close_cash_bundle(
        p_tenant_id,
        v_profile_id,
        v_bundle.bundle_id,
        '{}'::jsonb,
        'staff-close-pot-' || v_bundle.bundle_id::text
      );
    END LOOP;

    DELETE FROM public.cashbook_point_pots cpp
    WHERE cpp.id = v_existing.id
      AND cpp.tenant_id = v_books_id
      AND cpp.cashbook_point_id = p_point_id;
  END LOOP;

  RETURN jsonb_build_object('success', true, 'point_id', p_point_id);
END;
$$;

GRANT EXECUTE ON FUNCTION public.list_cashbook_point_pots_for_staff(bigint, bigint[]) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.sync_cashbook_point_pots_for_staff(bigint, bigint, text[]) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public._kernel_point_location_balance(bigint, bigint, text, text) TO authenticated, service_role;