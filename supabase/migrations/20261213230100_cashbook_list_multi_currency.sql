-- Cashbook party list: per-currency kernel lot balances (not BDT-only).

CREATE OR REPLACE FUNCTION public._kernel_open_lot_rows_for_list(
  p_books_id bigint,
  p_profile_id bigint,
  p_currency_code text DEFAULT NULL
)
RETURNS TABLE(currency_code text, amount numeric(18, 4))
LANGUAGE plpgsql
STABLE
SET search_path TO public, money_kernel
AS $$
DECLARE
  v_filter text;
BEGIN
  IF p_profile_id IS NULL THEN
    RETURN;
  END IF;

  v_filter := nullif(upper(btrim(coalesce(p_currency_code, ''))), '');

  IF v_filter IS NULL THEN
    RETURN QUERY
    SELECT
      upper(btrim(cb.currency_code)) AS currency_code,
      coalesce(sum(cb.amount), 0)::numeric(18, 4) AS amount
    FROM money_kernel.cash_bundles cb
    JOIN money_kernel.cash_locations cl ON cl.id = cb.cash_location_id
    JOIN money_kernel.cashbooks a ON a.id = cl.cashbook_id
    WHERE a.tenant_id = p_books_id
      AND a.profile_id = p_profile_id
      AND cb.closed_at IS NULL
    GROUP BY upper(btrim(cb.currency_code))
    HAVING coalesce(sum(cb.amount), 0) <> 0;
    RETURN;
  END IF;

  RETURN QUERY
  SELECT
    v_filter,
    public._kernel_open_lot_sum(p_books_id, p_profile_id, v_filter);
END;
$$;

GRANT EXECUTE ON FUNCTION public._kernel_open_lot_rows_for_list(bigint, bigint, text)
  TO authenticated, service_role;

DROP FUNCTION IF EXISTS public.list_cashbook_entities_for_staff(
  bigint, text, text, integer, integer, text
);

CREATE OR REPLACE FUNCTION public.list_cashbook_entities_for_staff(
  p_tenant_id bigint,
  p_entity_type text,
  p_search text DEFAULT NULL,
  p_limit integer DEFAULT 100,
  p_offset integer DEFAULT 0,
  p_currency_code text DEFAULT NULL
)
RETURNS TABLE(
  entity_id bigint,
  entity_type text,
  name text,
  code text,
  caption text,
  available_balance numeric,
  pending_balance numeric,
  locked_balance numeric,
  total_balance numeric,
  source_uuid uuid,
  operating_tenant_id bigint,
  has_wallet_activity boolean,
  currency_code text
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO public, money_kernel
AS $$
DECLARE
  v_books_id bigint;
  v_search text;
  v_limit integer;
  v_offset integer;
BEGIN
  IF p_entity_type NOT IN ('customer', 'vendor', 'courier', 'cargo_company', 'investor') THEN
    RAISE EXCEPTION 'Invalid entity_type %. Allowed: customer, vendor, courier, cargo_company, investor', p_entity_type;
  END IF;

  v_books_id := public.resolve_books_tenant_id(p_tenant_id);
  IF NOT public.cashbook_staff_can_view(p_tenant_id) THEN
    RETURN;
  END IF;

  v_search := nullif(trim(p_search), '');
  v_limit := greatest(least(coalesce(p_limit, 100), 500), 1);
  v_offset := greatest(coalesce(p_offset, 0), 0);

  IF p_entity_type = 'customer' THEN
    RETURN QUERY
    SELECT
      pr.id,
      'customer'::text,
      CASE WHEN cg.name IS NOT NULL THEN cg.name || ' · ' || pr.name ELSE pr.name END,
      NULL::text,
      nullif(trim(concat_ws(' • ', pr.phone, pr.email)), ''),
      lots.amount,
      0.0000::numeric,
      0.0000::numeric,
      lots.amount,
      NULL::uuid,
      pr.operating_tenant_id,
      lots.amount > 0,
      lots.currency_code
    FROM public.profiles pr
    LEFT JOIN public.customer_groups cg ON cg.id = pr.customer_group_id
    CROSS JOIN LATERAL public._kernel_open_lot_rows_for_list(v_books_id, pr.id, p_currency_code) lots
    WHERE pr.profile_type = 'customer'::public.profile_party_type
      AND (
        pr.tenant_id = v_books_id
        OR pr.operating_tenant_id = v_books_id
        OR pr.operating_tenant_id IN (SELECT t.id FROM public.tenants t WHERE t.parent_id = v_books_id)
      )
      AND (
        v_search IS NULL
        OR pr.name ILIKE '%' || v_search || '%'
        OR coalesce(cg.name, '') ILIKE '%' || v_search || '%'
        OR coalesce(pr.phone, '') ILIKE '%' || v_search || '%'
        OR coalesce(pr.email, '') ILIKE '%' || v_search || '%'
      )
    ORDER BY 3 ASC, lots.currency_code ASC, pr.id ASC
    LIMIT v_limit OFFSET v_offset;

  ELSIF p_entity_type = 'vendor' THEN
    RETURN QUERY
    SELECT
      v.id, 'vendor'::text, v.name, v.code,
      nullif(trim(concat_ws(' • ', v.phone, v.email)), ''),
      lots.amount, 0.0000::numeric, 0.0000::numeric, lots.amount,
      NULL::uuid, v.tenant_id, lots.amount > 0, lots.currency_code
    FROM public.vendors v
    CROSS JOIN LATERAL public._kernel_open_lot_rows_for_list(
      v_books_id,
      public._kernel_cashbook_money_profile_id(v_books_id, 'vendor', v.id),
      p_currency_code
    ) lots
    WHERE v.tenant_id = v_books_id
      AND (v_search IS NULL OR v.name ILIKE '%' || v_search || '%' OR coalesce(v.code, '') ILIKE '%' || v_search || '%')
    ORDER BY v.name ASC, lots.currency_code ASC, v.id ASC
    LIMIT v_limit OFFSET v_offset;

  ELSIF p_entity_type = 'cargo_company' THEN
    RETURN QUERY
    SELECT
      c.id, 'cargo_company'::text, c.name, c.code,
      nullif(trim(concat_ws(' • ', c.phone, c.email)), ''),
      lots.amount, 0.0000::numeric, 0.0000::numeric, lots.amount,
      NULL::uuid, c.tenant_id, lots.amount > 0, lots.currency_code
    FROM public.cargo_companies c
    CROSS JOIN LATERAL public._kernel_open_lot_rows_for_list(
      v_books_id,
      public._kernel_cashbook_money_profile_id(v_books_id, 'cargo_company', c.id),
      p_currency_code
    ) lots
    WHERE c.tenant_id = v_books_id
      AND (v_search IS NULL OR c.name ILIKE '%' || v_search || '%' OR coalesce(c.code, '') ILIKE '%' || v_search || '%')
    ORDER BY c.name ASC, lots.currency_code ASC, c.id ASC
    LIMIT v_limit OFFSET v_offset;

  ELSIF p_entity_type = 'courier' THEN
    RETURN QUERY
    SELECT
      cs.wallet_entity_id,
      'courier'::text,
      cs.name,
      upper(cs.code),
      coalesce(nullif(trim(cs.notes), ''), 'Courier service'),
      lots.amount, 0.0000::numeric, 0.0000::numeric, lots.amount,
      cs.id,
      coalesce(cs.tenant_id, v_books_id),
      lots.amount > 0,
      lots.currency_code
    FROM public.courier_services cs
    CROSS JOIN LATERAL public._kernel_open_lot_rows_for_list(
      v_books_id,
      public._kernel_cashbook_money_profile_id(v_books_id, 'courier', cs.wallet_entity_id),
      p_currency_code
    ) lots
    WHERE cs.is_active = true
      AND cs.wallet_entity_id IS NOT NULL
      AND (cs.tenant_id IS NULL OR cs.tenant_id = v_books_id
           OR cs.tenant_id IN (SELECT t.id FROM public.tenants t WHERE t.parent_id = v_books_id))
      AND (v_search IS NULL OR cs.name ILIKE '%' || v_search || '%' OR coalesce(cs.code, '') ILIKE '%' || v_search || '%')
    ORDER BY cs.name ASC, lots.currency_code ASC, cs.wallet_entity_id ASC
    LIMIT v_limit OFFSET v_offset;

  ELSIF p_entity_type = 'investor' THEN
    RETURN QUERY
    SELECT
      i.id, 'investor'::text, i.name, NULL::text,
      nullif(trim(concat_ws(' • ', i.phone, i.email)), ''),
      lots.amount, 0.0000::numeric, 0.0000::numeric, lots.amount,
      NULL::uuid, i.tenant_id, lots.amount > 0, lots.currency_code
    FROM public.investors i
    CROSS JOIN LATERAL public._kernel_open_lot_rows_for_list(
      v_books_id,
      public._kernel_cashbook_money_profile_id(v_books_id, 'investor', i.id),
      p_currency_code
    ) lots
    WHERE i.tenant_id = v_books_id
      AND (v_search IS NULL OR i.name ILIKE '%' || v_search || '%')
    ORDER BY i.name ASC, lots.currency_code ASC, i.id ASC
    LIMIT v_limit OFFSET v_offset;
  END IF;
END;
$$;

GRANT EXECUTE ON FUNCTION public.list_cashbook_entities_for_staff(
  bigint, text, text, integer, integer, text
) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.list_tenant_cashbook_currency_rows_for_staff(
  p_tenant_id bigint,
  p_books_tenant_id bigint,
  p_currency_code text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO public, money_kernel
AS $$
DECLARE
  v_books_id bigint;
  v_profile_id bigint;
  v_name text;
  v_rows jsonb;
BEGIN
  v_books_id := public.resolve_books_tenant_id(coalesce(p_books_tenant_id, p_tenant_id));
  IF NOT public.cashbook_staff_can_view(p_tenant_id) THEN
    RETURN jsonb_build_object('rows', '[]'::jsonb);
  END IF;

  v_profile_id := public._kernel_cashbook_money_profile_id(v_books_id, 'tenant', v_books_id);
  SELECT coalesce(t.name, 'Tenant') INTO v_name FROM public.tenants t WHERE t.id = v_books_id;

  SELECT coalesce(jsonb_agg(
    jsonb_build_object(
      'entity_id', v_books_id,
      'entity_type', 'tenant',
      'name', v_name,
      'code', NULL,
      'caption', 'Company cash pool',
      'available_balance', lots.amount,
      'pending_balance', 0,
      'locked_balance', 0,
      'total_balance', lots.amount,
      'currency_code', lots.currency_code,
      'has_wallet_activity', lots.amount > 0
    )
    ORDER BY lots.currency_code
  ), '[]'::jsonb)
  INTO v_rows
  FROM public._kernel_open_lot_rows_for_list(v_books_id, v_profile_id, p_currency_code) lots;

  RETURN jsonb_build_object('rows', v_rows);
END;
$$;

GRANT EXECUTE ON FUNCTION public.list_tenant_cashbook_currency_rows_for_staff(bigint, bigint, text)
  TO authenticated, service_role;