-- 1. Migrate any active legacy cashbook_points into money_kernel.cash_locations
INSERT INTO money_kernel.cash_locations (tenant_id, cashbook_id, location_code, name, is_active)
SELECT
  ca.tenant_id,
  cb.id,
  cp.code,
  cp.name,
  cp.is_active
FROM public.cashbook_points cp
JOIN public.cashbook_accounts ca ON ca.id = cp.cashbook_account_id
JOIN money_kernel.cashbooks cb ON cb.tenant_id = ca.tenant_id AND cb.profile_id = ca.profile_id
LEFT JOIN money_kernel.cash_locations cl ON cl.cashbook_id = cb.id AND cl.location_code = cp.code
WHERE cp.is_active = true
  AND cl.id IS NULL
ON CONFLICT (cashbook_id, location_code) DO NOTHING;

-- 2. CRUD RPCs for money_kernel.cash_locations
CREATE OR REPLACE FUNCTION public.rpc_create_cash_location(
  p_tenant_id bigint,
  p_profile_id bigint,
  p_name text,
  p_code text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_name text;
  v_base_code text;
  v_code text;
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

  INSERT INTO money_kernel.cash_locations (tenant_id, cashbook_id, location_code, name, is_active)
  VALUES (p_tenant_id, v_cashbook_id, v_code, v_name, true)
  RETURNING * INTO v_row;

  RETURN jsonb_build_object(
    'id', v_row.id,
    'cashbook_id', v_row.cashbook_id,
    'code', v_row.location_code,
    'name', v_row.name,
    'is_active', v_row.is_active
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.rpc_update_cash_location(
  p_tenant_id bigint,
  p_location_id bigint,
  p_name text
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_name text;
  v_row money_kernel.cash_locations;
BEGIN
  IF p_tenant_id IS NULL OR p_location_id IS NULL THEN
    RAISE EXCEPTION 'invalid_arguments: tenant_id and location_id required';
  END IF;

  v_name := btrim(coalesce(p_name, ''));
  IF v_name = '' THEN
    RAISE EXCEPTION 'invalid_arguments: location name is required';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'deposit');

  UPDATE money_kernel.cash_locations
  SET name = v_name, updated_at = now()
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
    'is_active', v_row.is_active
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.rpc_delete_cash_location(
  p_tenant_id bigint,
  p_location_id bigint
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_row money_kernel.cash_locations;
  v_has_any_bundle boolean;
BEGIN
  IF p_tenant_id IS NULL OR p_location_id IS NULL THEN
    RAISE EXCEPTION 'invalid_arguments: tenant_id and location_id required';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'withdraw');

  SELECT * INTO v_row
  FROM money_kernel.cash_locations
  WHERE id = p_location_id
    AND tenant_id = p_tenant_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: location % in tenant %', p_location_id, p_tenant_id;
  END IF;

  IF lower(v_row.location_code) = 'main' THEN
    RAISE EXCEPTION 'Cannot delete the Main location.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM money_kernel.cash_bundles cb
    WHERE cb.cash_location_id = p_location_id
      AND cb.closed_at IS NULL
  ) THEN
    RAISE EXCEPTION 'Remove all bundles before deleting this location.';
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM money_kernel.cash_bundles cb
    WHERE cb.cash_location_id = p_location_id
  ) INTO v_has_any_bundle;

  IF v_has_any_bundle THEN
    UPDATE money_kernel.cash_locations
    SET is_active = false, updated_at = now()
    WHERE id = p_location_id;
  ELSE
    DELETE FROM money_kernel.cash_locations
    WHERE id = p_location_id;
  END IF;

  RETURN jsonb_build_object('deleted', true, 'id', p_location_id);
END;
$$;

GRANT EXECUTE ON FUNCTION public.rpc_create_cash_location(bigint, bigint, text, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.rpc_update_cash_location(bigint, bigint, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.rpc_delete_cash_location(bigint, bigint) TO authenticated, service_role;

-- 3. Update active RPCs to use money_kernel.cash_locations instead of public.cashbook_points
CREATE OR REPLACE FUNCTION public._desk_profile_cashbook_leg_json(
  p_books_tenant_id bigint,
  p_bill_profile_id bigint,
  p_currency_code text
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'money_kernel', 'pg_temp'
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
    AND pt.is_active = true
    AND upper(trim(pp.currency_code)) = v_ccy
    AND pp.closed_at IS NULL
  ORDER BY pt.location_code, pp.id
  LIMIT 1;

  v_default_pot := coalesce(v_ccy_pot, v_default_pot);

  SELECT coalesce(jsonb_agg(
    jsonb_build_object(
      'id', cp.id,
      'code', cp.location_code,
      'name', cp.name,
      'is_active', cp.is_active
    )
    ORDER BY cp.name, cp.id
  ), '[]'::jsonb)
  INTO v_points
  FROM money_kernel.cash_locations cp
  WHERE cp.cashbook_id = v_account_id
    AND cp.is_active = true;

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
    AND pt.is_active = true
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

CREATE OR REPLACE FUNCTION public.rpc_list_profile_cashbook_bundles(
  p_tenant_id bigint,
  p_profile_id bigint
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'money_kernel', 'public', 'pg_temp'
AS $$
DECLARE
  v_bundles jsonb;
BEGIN
  IF p_tenant_id IS NULL OR p_profile_id IS NULL THEN
    RAISE EXCEPTION 'invalid_arguments: tenant_id and profile_id required';
  END IF;

  PERFORM public.money_kernel_assert_profile_in_tenant(p_tenant_id, p_profile_id);
  PERFORM money_kernel.assert_kernel_money_read(p_tenant_id);

  SELECT coalesce(jsonb_agg(
    jsonb_build_object(
      'bundle_id', pp.id,
      'cash_location_id', pp.cash_location_id,
      'location_code', pt.location_code,
      'location_name', pt.name,
      'desk_point_id', pp.cash_location_id,
      'currency_code', upper(btrim(pp.currency_code)),
      'amount', pp.amount,
      'books_rate', pp.books_rate
    )
    ORDER BY pt.name, pp.currency_code, pp.books_rate, pp.id
  ), '[]'::jsonb)
  INTO v_bundles
  FROM money_kernel.cash_bundles pp
  JOIN money_kernel.cash_locations pt ON pt.id = pp.cash_location_id
  JOIN money_kernel.cashbooks ca ON ca.id = pt.cashbook_id
  WHERE ca.tenant_id = p_tenant_id
    AND ca.profile_id = p_profile_id
    AND pt.is_active = true
    AND pp.closed_at IS NULL;

  RETURN jsonb_build_object(
    'profile_id', p_profile_id,
    'bundles', v_bundles
  );
END;
$$;

CREATE OR REPLACE FUNCTION public._kernel_resolve_cash_location_id(
  p_books_tenant_id bigint,
  p_profile_id bigint,
  p_ref bigint
) RETURNS bigint
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'money_kernel', 'public', 'pg_temp'
AS $$
DECLARE
  v_location_id bigint;
BEGIN
  IF p_ref IS NULL THEN
    RAISE EXCEPTION 'Choose a receive location';
  END IF;
  IF p_books_tenant_id IS NULL OR p_profile_id IS NULL THEN
    RAISE EXCEPTION 'Invalid receive location for this profile';
  END IF;

  SELECT cl.id INTO v_location_id
  FROM money_kernel.cash_locations cl
  JOIN money_kernel.cashbooks ca ON ca.id = cl.cashbook_id
  WHERE cl.id = p_ref
    AND cl.is_active = true
    AND ca.tenant_id = p_books_tenant_id
    AND ca.profile_id = p_profile_id
  LIMIT 1;

  IF v_location_id IS NULL THEN
    RAISE EXCEPTION 'Invalid receive location for this profile';
  END IF;

  RETURN v_location_id;
END;
$$;

CREATE OR REPLACE FUNCTION public._kernel_bundle_for_ap_payout(
  p_books_id bigint,
  p_profile_id bigint,
  p_cashbook_point_id bigint,
  p_cashbook_point_pot_id bigint,
  p_currency_code text
) RETURNS bigint
LANGUAGE plpgsql
STABLE
SET search_path TO 'public', 'money_kernel'
AS $$
DECLARE
  v_ccy text := upper(coalesce(nullif(btrim(p_currency_code), ''), 'BDT'));
  v_id bigint;
BEGIN
  IF p_cashbook_point_pot_id IS NOT NULL THEN
    SELECT cb.id INTO v_id
    FROM money_kernel.cash_bundles cb
    JOIN money_kernel.cash_locations cl ON cl.id = cb.cash_location_id
    JOIN money_kernel.cashbooks a ON a.id = cl.cashbook_id
    WHERE cb.id = p_cashbook_point_pot_id
      AND cb.tenant_id = p_books_id
      AND a.profile_id = p_profile_id
      AND cb.closed_at IS NULL;
    IF v_id IS NOT NULL THEN
      RETURN v_id;
    END IF;
  END IF;

  IF p_cashbook_point_id IS NOT NULL THEN
    SELECT cb.id INTO v_id
    FROM money_kernel.cash_bundles cb
    JOIN money_kernel.cash_locations cl ON cl.id = cb.cash_location_id
    JOIN money_kernel.cashbooks a ON a.id = cl.cashbook_id
    WHERE a.tenant_id = p_books_id
      AND a.profile_id = p_profile_id
      AND cl.id = p_cashbook_point_id
      AND cl.is_active = true
      AND cb.closed_at IS NULL
      AND cb.currency_code = v_ccy
    ORDER BY cb.id
    LIMIT 1;
    IF v_id IS NOT NULL THEN
      RETURN v_id;
    END IF;
  END IF;

  RETURN public.fn_provision_kernel_cashbook_currency(
    p_books_id,
    p_profile_id,
    v_ccy,
    'main',
    1
  );
END;
$$;

CREATE OR REPLACE FUNCTION public._kernel_pay_row_json(
  py pays,
  p_direction text,
  p_counterparty_name text DEFAULT NULL::text,
  p_perspective text DEFAULT 'party'::text
) RETURNS jsonb
LANGUAGE sql
STABLE
AS $$
  SELECT jsonb_build_object(
    'id', py.id,
    'payment_date', py.payment_date,
    'amount', py.amount,
    'unallocated_amount', coalesce(py.unallocated_amount, 0),
    'source', py.source,
    'direction', p_direction,
    'method', py.method,
    'reference', py.reference,
    'note', py.note,
    'voided_at', py.voided_at,
    'from_profile_id', py.from_profile_id,
    'to_profile_id', py.to_profile_id,
    'from_profile_name', (
      SELECT pr.name FROM public.profiles pr WHERE pr.id = py.from_profile_id
    ),
    'to_profile_name', (
      SELECT pr.name FROM public.profiles pr WHERE pr.id = py.to_profile_id
    ),
    'description', py.description,
    'profile_id', py.profile_id,
    'profile_name', (SELECT pr.name FROM public.profiles pr WHERE pr.id = py.profile_id),
    'counterparty_name', coalesce(
      nullif(btrim(p_counterparty_name), ''),
      (SELECT pr.name FROM public.profiles pr WHERE pr.id = py.profile_id)
    ),
    'shop_order_id', py.shop_order_id,
    'settlement_currency_code', coalesce(py.settlement_currency_code, 'BDT'),
    'foreign_amount', py.foreign_amount,
    'exchange_rate', coalesce(py.exchange_rate, 1),
    'cashbook_point_id', py.cashbook_point_id,
    'cashbook_point_name', (
      SELECT cp.name FROM money_kernel.cash_locations cp WHERE cp.id = py.cashbook_point_id
    ),
    'related_invoice_no', (
      SELECT b.invoice_no
      FROM public.pay_allocations pa
      INNER JOIN public.bills b ON b.id = pa.bill_id
      WHERE pa.payment_id = py.id
      ORDER BY pa.id ASC
      LIMIT 1
    ),
    'perspective', p_perspective
  );
$$;

CREATE OR REPLACE FUNCTION public.get_payment_profile_for_staff(p_tenant_id bigint, p_entity_type text, p_entity_id bigint, p_currency_code text DEFAULT 'BDT'::text, p_ledger_limit integer DEFAULT 50, p_pays_limit integer DEFAULT 50)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_books_id bigint;
  v_detail jsonb;
  v_ledger_entity_id bigint;
  v_ledger jsonb := '[]'::jsonb;
  v_pays jsonb := '[]'::jsonb;
  v_due_total numeric(18, 4) := 0;
  v_ledger_lim integer;
  v_pays_lim integer;
  v_money_profile_id bigint;
BEGIN
  IF p_entity_type NOT IN ('tenant', 'customer', 'vendor', 'courier', 'cargo_company', 'investor') THEN
    RETURN jsonb_build_object('success', false, 'error', 'invalid entity_type');
  END IF;

  v_books_id := public.resolve_books_tenant_id(p_tenant_id);
  v_money_profile_id := public._kernel_cashbook_money_profile_id(v_books_id, p_entity_type, p_entity_id);

  IF NOT (
    public.cashbook_staff_can_view(p_tenant_id)
    OR public.membership_has_module_action(v_books_id, 'payments', 'view')
    OR public.membership_has_module_action(p_tenant_id, 'payments', 'view')
  ) THEN
    RETURN jsonb_build_object('success', false, 'error', 'access denied');
  END IF;

  v_detail := public.get_cashbook_detail_for_staff(
    p_tenant_id, p_entity_type, p_entity_id, p_currency_code
  );
  IF coalesce((v_detail->>'success')::boolean, false) IS NOT TRUE THEN
    RETURN v_detail;
  END IF;

  v_ledger_entity_id := p_entity_id;
  IF p_entity_type = 'tenant' THEN
    v_ledger_entity_id := v_books_id;
  END IF;

  v_ledger_lim := greatest(least(coalesce(p_ledger_limit, 50), 200), 1);
  v_pays_lim := greatest(least(coalesce(p_pays_limit, 50), 200), 1);

  SELECT coalesce(jsonb_agg(row_data ORDER BY sort_created DESC, sort_id DESC), '[]'::jsonb)
  INTO v_ledger
  FROM (
    SELECT
      jsonb_build_object(
        'id', l.id::text,
        'type', l.type,
        'amount', l.amount,
        'balance_after', l.balance_after,
        'source_type', l.source_type,
        'source_id', l.source_id,
        'created_at', l.created_at,
        'is_reversal', (l.metadata ? 'reversal_of'),
        'metadata', coalesce(l.metadata, '{}'::jsonb),
        'cashbook_point_id', l.cashbook_point_id,
        'cashbook_point_name', cp.name
      ) AS row_data,
      l.created_at AS sort_created,
      l.id AS sort_id
    FROM public.cashbook_entries l
    LEFT JOIN money_kernel.cash_locations cp ON cp.id = l.cashbook_point_id
    WHERE l.tenant_id = v_books_id
      AND l.entity_type = p_entity_type
      AND l.entity_id = v_ledger_entity_id
    ORDER BY l.created_at DESC, l.id DESC
    LIMIT v_ledger_lim
  ) ledger_rows;

  IF p_entity_type <> 'tenant' THEN
    SELECT coalesce(sum(b.due_amount), 0::numeric)
    INTO v_due_total
    FROM public.bills b
    WHERE b.tenant_id = v_books_id
      AND b.profile_id = coalesce(v_money_profile_id, p_entity_id)
      AND b.invoice_status = 'issued'
      AND coalesce(b.payment_status, '') <> 'paid';
  END IF;

  IF p_entity_type = 'tenant' THEN
    SELECT coalesce(jsonb_agg(row_data ORDER BY sort_payment_date DESC, sort_id DESC), '[]'::jsonb)
    INTO v_pays
    FROM (
      SELECT
        public._kernel_pay_row_json(
          py,
          public._kernel_pay_direction_tenant(py.source),
          coalesce((SELECT pr.name FROM public.profiles pr WHERE pr.id = py.profile_id), ''),
          'tenant'
        ) AS row_data,
        py.payment_date AS sort_payment_date,
        py.id AS sort_id
      FROM public.pays py
      WHERE py.tenant_id = v_books_id
        AND py.voided_at IS NULL
      ORDER BY py.payment_date DESC, py.id DESC
      LIMIT v_pays_lim
    ) pay_rows;

  ELSIF p_entity_type IN ('customer', 'vendor', 'courier', 'cargo_company', 'investor') THEN
    SELECT coalesce(jsonb_agg(row_data ORDER BY sort_payment_date DESC, sort_id DESC), '[]'::jsonb)
    INTO v_pays
    FROM (
      SELECT
        public._kernel_pay_row_json(
          py,
          public._kernel_pay_direction_party(py.source, p_entity_type),
          NULL,
          'party'
        ) AS row_data,
        py.payment_date AS sort_payment_date,
        py.id AS sort_id
      FROM public.pays py
      WHERE py.tenant_id = v_books_id
        AND (
          py.from_profile_id = coalesce(v_money_profile_id, p_entity_id)
          OR py.to_profile_id = coalesce(v_money_profile_id, p_entity_id)
          OR (
            py.from_profile_id IS NULL
            AND py.to_profile_id IS NULL
            AND py.profile_id = coalesce(v_money_profile_id, p_entity_id)
          )
        )
        AND py.voided_at IS NULL
      ORDER BY py.payment_date DESC, py.id DESC
      LIMIT v_pays_lim
    ) pay_rows;
  END IF;

  RETURN v_detail
    || jsonb_build_object(
      'due_total', v_due_total,
      'ledger', v_ledger,
      'pays', v_pays
    );
END;
$function$;

CREATE OR REPLACE FUNCTION public.list_cashbook_ledger_for_staff(p_tenant_id bigint, p_entity_type text, p_entity_id bigint, p_search text DEFAULT NULL::text, p_operating_tenant_id bigint DEFAULT NULL::bigint, p_limit integer DEFAULT 50, p_offset integer DEFAULT 0)
 RETURNS TABLE(id uuid, parent_tenant_id bigint, operating_tenant_id bigint, entity_type text, entity_id bigint, type text, amount numeric, currency_code text, exchange_rate numeric, base_amount numeric, balance_after numeric, source_type text, source_id text, metadata jsonb, created_at timestamp with time zone, is_reversal boolean, reversed_entry_id uuid, cashbook_point_id bigint, cashbook_point_name text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_books_id bigint;
  v_entity_id bigint;
  v_search text;
BEGIN
  v_books_id := public.resolve_parent_tenant_id(p_tenant_id);
  v_entity_id := p_entity_id;
  IF p_entity_type = 'tenant' THEN v_entity_id := v_books_id; END IF;

  IF NOT public.cashbook_staff_can_view(p_tenant_id) THEN RETURN; END IF;

  v_search := nullif(trim(p_search), '');

  RETURN QUERY
  SELECT
    l.id,
    l.tenant_id,
    l.operating_tenant_id,
    l.entity_type,
    l.entity_id,
    l.type,
    l.amount,
    l.currency_code,
    l.exchange_rate,
    l.base_amount,
    l.balance_after,
    l.source_type,
    l.source_id,
    l.metadata,
    l.created_at,
    (l.metadata ? 'reversal_of'),
    CASE WHEN l.metadata ? 'reversal_of' THEN (l.metadata->>'reversal_of')::uuid ELSE NULL END,
    l.cashbook_point_id,
    cp.name
  FROM public.cashbook_entries l
  LEFT JOIN money_kernel.cash_locations cp ON cp.id = l.cashbook_point_id
  WHERE l.tenant_id = v_books_id
    AND l.entity_type = p_entity_type
    AND l.entity_id = v_entity_id
    AND (p_operating_tenant_id IS NULL OR l.operating_tenant_id = p_operating_tenant_id)
    AND (
      v_search IS NULL
      OR coalesce(l.source_id, '') ILIKE '%' || v_search || '%'
      OR coalesce(l.metadata->>'note', '') ILIKE '%' || v_search || '%'
      OR coalesce(l.metadata->>'trx_id', '') ILIKE '%' || v_search || '%'
      OR coalesce(l.metadata->>'section', '') ILIKE '%' || v_search || '%'
      OR coalesce(l.source_type, '') ILIKE '%' || v_search || '%'
      OR coalesce(cp.name, '') ILIKE '%' || v_search || '%'
    )
  ORDER BY l.created_at DESC, l.id DESC
  LIMIT greatest(least(coalesce(p_limit, 50), 200), 1)
  OFFSET greatest(coalesce(p_offset, 0), 0);
END;
$function$;

CREATE OR REPLACE FUNCTION public.list_profile_activity_for_staff(p_tenant_id bigint, p_entity_type text, p_entity_id bigint, p_kind text DEFAULT 'payments'::text, p_limit integer DEFAULT 50, p_cursor text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_books_id bigint;
  v_ledger_entity_id bigint;
  v_lim integer;
  v_items jsonb := '[]'::jsonb;
  v_next_cursor text;
  v_cursor_pay_id bigint;
  v_cursor_bill_id bigint;
  v_cursor_created timestamptz;
  v_cursor_entry_id uuid;
  v_money_profile_id bigint;
BEGIN
  IF p_kind NOT IN ('payments', 'custody', 'bills') THEN
    RETURN jsonb_build_object('success', false, 'error', 'invalid kind');
  END IF;

  IF p_entity_type NOT IN ('tenant', 'customer', 'vendor', 'courier', 'cargo_company', 'investor') THEN
    RETURN jsonb_build_object('success', false, 'error', 'invalid entity_type');
  END IF;

  v_books_id := public.resolve_books_tenant_id(p_tenant_id);
  v_money_profile_id := public._kernel_cashbook_money_profile_id(v_books_id, p_entity_type, p_entity_id);

  IF NOT (
    public.cashbook_staff_can_view(p_tenant_id)
    OR public.membership_has_module_action(v_books_id, 'payments', 'view')
    OR public.membership_has_module_action(p_tenant_id, 'payments', 'view')
  ) THEN
    RETURN jsonb_build_object('success', false, 'error', 'access denied');
  END IF;

  v_lim := greatest(least(coalesce(p_limit, 50), 200), 1);
  v_ledger_entity_id := p_entity_id;
  IF p_entity_type = 'tenant' THEN
    v_ledger_entity_id := v_books_id;
  END IF;

  IF p_kind = 'payments' THEN
    v_cursor_pay_id := NULLIF(btrim(coalesce(p_cursor, '')), '')::bigint;

    IF v_money_profile_id IS NOT NULL AND EXISTS (
      SELECT 1 FROM money_kernel.cashbooks a
      WHERE a.tenant_id = v_books_id AND a.profile_id = v_money_profile_id
    ) THEN
      SELECT coalesce(jsonb_agg(row_data ORDER BY sort_payment_date DESC, sort_id DESC), '[]'::jsonb)
      INTO v_items
      FROM (
        SELECT merged.row_data, merged.sort_payment_date, merged.sort_id
        FROM (
          SELECT
            public._kernel_profile_pay_row_json(py, v_money_profile_id) AS row_data,
            py.payment_date AS sort_payment_date,
            py.id AS sort_id
          FROM money_kernel.pays py
          WHERE py.tenant_id = v_books_id
            AND py.kind IN ('deposit', 'withdrawal', 'transfer', 'payment')
            AND py.status = 'posted'
            AND (
              py.from_profile_id = v_money_profile_id
              OR py.to_profile_id = v_money_profile_id
              OR EXISTS (
                SELECT 1
                  FROM money_kernel.bill_settlements bs
                  JOIN money_kernel.bills b
                    ON b.id = bs.bill_id AND b.tenant_id = py.tenant_id
                 WHERE bs.pays_id = py.id
                   AND bs.settlement_kind = 'pay'
                   AND (
                     b.from_profile_id = v_money_profile_id
                     OR b.to_profile_id = v_money_profile_id
                   )
              )
              OR py.from_cash_bundle_id IN (
                SELECT cb.id
                  FROM money_kernel.cash_bundles cb
                  JOIN money_kernel.cash_locations cl ON cl.id = cb.cash_location_id
                  JOIN money_kernel.cashbooks a ON a.id = cl.cashbook_id
                 WHERE a.tenant_id = v_books_id
                   AND a.profile_id = v_money_profile_id
              )
              OR py.to_cash_bundle_id IN (
                SELECT cb.id
                  FROM money_kernel.cash_bundles cb
                  JOIN money_kernel.cash_locations cl ON cl.id = cb.cash_location_id
                  JOIN money_kernel.cashbooks a ON a.id = cl.cashbook_id
                 WHERE a.tenant_id = v_books_id
                   AND a.profile_id = v_money_profile_id
              )
            )

          UNION ALL

          SELECT
            public._kernel_pay_row_json(
              py,
              CASE
                WHEN p_entity_type = 'tenant' THEN public._kernel_pay_direction_tenant(py.source)
                ELSE public._kernel_pay_direction_party(py.source, p_entity_type)
              END,
              CASE
                WHEN p_entity_type = 'tenant' THEN
                  coalesce((SELECT pr.name FROM public.profiles pr WHERE pr.id = py.profile_id), '')
                ELSE NULL
              END,
              CASE WHEN p_entity_type = 'tenant' THEN 'tenant' ELSE 'party' END
            ) AS row_data,
            py.payment_date AS sort_payment_date,
            py.id AS sort_id
          FROM public.pays py
          WHERE py.tenant_id = v_books_id
            AND py.voided_at IS NULL
            AND (
              p_entity_type = 'tenant'
              OR py.from_profile_id = v_money_profile_id
              OR py.to_profile_id = v_money_profile_id
              OR (
                py.from_profile_id IS NULL
                AND py.to_profile_id IS NULL
                AND py.profile_id = v_money_profile_id
              )
            )
        ) merged
        WHERE v_cursor_pay_id IS NULL OR merged.sort_id < v_cursor_pay_id
        ORDER BY merged.sort_payment_date DESC, merged.sort_id DESC
        LIMIT v_lim + 1
      ) pay_rows;

    ELSIF p_entity_type = 'tenant' THEN
      SELECT coalesce(jsonb_agg(row_data ORDER BY sort_payment_date DESC, sort_id DESC), '[]'::jsonb)
      INTO v_items
      FROM (
        SELECT
          public._kernel_pay_row_json(
            py,
            public._kernel_pay_direction_tenant(py.source),
            coalesce((SELECT pr.name FROM public.profiles pr WHERE pr.id = py.profile_id), ''),
            'tenant'
          ) AS row_data,
          py.payment_date AS sort_payment_date,
          py.id AS sort_id
        FROM public.pays py
        WHERE py.tenant_id = v_books_id
          AND py.voided_at IS NULL
          AND (v_cursor_pay_id IS NULL OR py.id < v_cursor_pay_id)
        ORDER BY py.payment_date DESC, py.id DESC
        LIMIT v_lim + 1
      ) pay_rows;

    ELSE
      SELECT coalesce(jsonb_agg(row_data ORDER BY sort_payment_date DESC, sort_id DESC), '[]'::jsonb)
      INTO v_items
      FROM (
        SELECT merged.row_data, merged.sort_payment_date, merged.sort_id
        FROM (
          SELECT
            public._kernel_profile_pay_row_json(
              py,
              coalesce(v_money_profile_id, p_entity_id)
            ) AS row_data,
            py.payment_date AS sort_payment_date,
            py.id AS sort_id
          FROM money_kernel.pays py
          WHERE py.tenant_id = v_books_id
            AND py.kind = 'payment'
            AND py.status = 'posted'
            AND (
              py.from_profile_id = coalesce(v_money_profile_id, p_entity_id)
              OR py.to_profile_id = coalesce(v_money_profile_id, p_entity_id)
              OR EXISTS (
                SELECT 1
                  FROM money_kernel.bill_settlements bs
                  JOIN money_kernel.bills b
                    ON b.id = bs.bill_id AND b.tenant_id = py.tenant_id
                 WHERE bs.pays_id = py.id
                   AND bs.settlement_kind = 'pay'
                   AND (
                     b.from_profile_id = coalesce(v_money_profile_id, p_entity_id)
                     OR b.to_profile_id = coalesce(v_money_profile_id, p_entity_id)
                   )
              )
            )

          UNION ALL

          SELECT
            public._kernel_pay_row_json(
              py,
              public._kernel_pay_direction_party(py.source, p_entity_type),
              NULL,
              'party'
            ) AS row_data,
            py.payment_date AS sort_payment_date,
            py.id AS sort_id
          FROM public.pays py
          WHERE py.tenant_id = v_books_id
            AND (
              py.from_profile_id = coalesce(v_money_profile_id, p_entity_id)
              OR py.to_profile_id = coalesce(v_money_profile_id, p_entity_id)
              OR (
                py.from_profile_id IS NULL
                AND py.to_profile_id IS NULL
                AND py.profile_id = coalesce(v_money_profile_id, p_entity_id)
              )
            )
            AND py.voided_at IS NULL
        ) merged
        WHERE v_cursor_pay_id IS NULL OR merged.sort_id < v_cursor_pay_id
        ORDER BY merged.sort_payment_date DESC, merged.sort_id DESC
        LIMIT v_lim + 1
      ) pay_rows;
    END IF;

    IF jsonb_array_length(v_items) > v_lim THEN
      v_next_cursor := (v_items->(v_lim - 1)->>'id');
      v_items := (
        SELECT coalesce(jsonb_agg(elem), '[]'::jsonb)
        FROM jsonb_array_elements(v_items) WITH ORDINALITY AS t(elem, ord)
        WHERE ord <= v_lim
      );
    END IF;

  ELSIF p_kind = 'custody' THEN
    IF coalesce(btrim(p_cursor), '') <> '' THEN
      v_cursor_entry_id := p_cursor::uuid;
    END IF;

    SELECT coalesce(jsonb_agg(row_data ORDER BY sort_created DESC, sort_id DESC), '[]'::jsonb)
    INTO v_items
    FROM (
      SELECT
        jsonb_build_object(
          'id', l.id::text,
          'type', l.type,
          'amount', l.amount,
          'balance_after', l.balance_after,
          'source_type', l.source_type,
          'source_id', l.source_id,
          'created_at', l.created_at,
          'is_reversal', (l.metadata ? 'reversal_of'),
          'metadata', coalesce(l.metadata, '{}'::jsonb),
          'cashbook_point_id', l.cashbook_point_id,
          'cashbook_point_name', cp.name
        ) AS row_data,
        l.created_at AS sort_created,
        l.id AS sort_id
      FROM public.cashbook_entries l
      LEFT JOIN money_kernel.cash_locations cp ON cp.id = l.cashbook_point_id
      WHERE l.tenant_id = v_books_id
        AND l.entity_type = p_entity_type
        AND l.entity_id = v_ledger_entity_id
        AND (v_cursor_entry_id IS NULL OR l.created_at < (
          SELECT l2.created_at FROM public.cashbook_entries l2 WHERE l2.id = v_cursor_entry_id
        ))
      ORDER BY l.created_at DESC, l.id DESC
      LIMIT v_lim + 1
    ) ledger_rows;

    IF jsonb_array_length(v_items) > v_lim THEN
      v_next_cursor := (v_items->(v_lim - 1)->>'id');
      v_items := (
        SELECT coalesce(jsonb_agg(elem), '[]'::jsonb)
        FROM jsonb_array_elements(v_items) WITH ORDINALITY AS t(elem, ord)
        WHERE ord <= v_lim
      );
    END IF;

  ELSIF p_kind = 'bills' THEN
    v_cursor_bill_id := NULLIF(btrim(coalesce(p_cursor, '')), '')::bigint;

    SELECT coalesce(jsonb_agg(row_data ORDER BY sort_id DESC), '[]'::jsonb)
    INTO v_items
    FROM (
      SELECT
        jsonb_build_object(
          'bill_id', s.bill_id,
          'invoice_no', s.invoice_no,
          'total_amount', s.total_amount,
          'open_books', s.open_books,
          'due_date', s.due_date,
          'invoice_type', s.invoice_type,
          'document_kind', s.document_kind,
          'lifecycle_status', s.lifecycle_status,
          'payment_status', s.payment_status,
          'profile_id', s.profile_id,
          'from_profile_id', s.from_profile_id,
          'to_profile_id', s.to_profile_id
        ) AS row_data,
        s.bill_id AS sort_id
      FROM public.v_kernel_bill_summaries s
      WHERE s.tenant_id = v_books_id
        AND s.lifecycle_status = 'issued'::public.bill_lifecycle_status
        AND (
          (p_entity_type = 'tenant' AND s.tenant_id = v_books_id)
          OR (
            p_entity_type <> 'tenant'
            AND (
              s.profile_id = coalesce(v_money_profile_id, p_entity_id)
              OR s.from_profile_id = coalesce(v_money_profile_id, p_entity_id)
              OR s.to_profile_id = coalesce(v_money_profile_id, p_entity_id)
            )
          )
        )
        AND (v_cursor_bill_id IS NULL OR s.bill_id < v_cursor_bill_id)
      ORDER BY s.bill_id DESC
      LIMIT v_lim + 1
    ) bill_rows;

    IF jsonb_array_length(v_items) > v_lim THEN
      v_next_cursor := (v_items->(v_lim - 1)->>'bill_id');
      v_items := (
        SELECT coalesce(jsonb_agg(elem), '[]'::jsonb)
        FROM jsonb_array_elements(v_items) WITH ORDINALITY AS t(elem, ord)
        WHERE ord <= v_lim
      );
    END IF;
  END IF;

  RETURN jsonb_build_object(
    'success', true,
    'kind', p_kind,
    'items', v_items,
    'next_cursor', v_next_cursor
  );
END;
$function$;


CREATE OR REPLACE FUNCTION public.post_customer_receipt_with_allocations(p_tenant_id bigint, p_profile_id bigint, p_received_on date, p_note text DEFAULT NULL::text, p_reference text DEFAULT NULL::text, p_source text DEFAULT 'customer_cash'::text, p_instruments jsonb DEFAULT '[]'::jsonb, p_allocations jsonb DEFAULT '[]'::jsonb, p_shop_order_id bigint DEFAULT NULL::bigint, p_settlement_currency_code text DEFAULT 'BDT'::text, p_foreign_amount numeric DEFAULT NULL::numeric, p_exchange_rate numeric DEFAULT NULL::numeric, p_credit_dropship_profit boolean DEFAULT true, p_idempotency_key text DEFAULT NULL::text, p_cashbook_point_id bigint DEFAULT NULL::bigint, p_cashbook_point_pot_id bigint DEFAULT NULL::bigint, p_source_currency_code text DEFAULT NULL::text, p_transaction_rate numeric DEFAULT NULL::numeric, p_from_profile_id bigint DEFAULT NULL::bigint, p_to_profile_id bigint DEFAULT NULL::bigint, p_description text DEFAULT NULL::text)
 RETURNS pays
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_parent_id bigint;
  v_source text := lower(trim(coalesce(p_source, 'customer_cash')));
  v_received_on date := coalesce(p_received_on, current_date);
  v_note text := nullif(trim(coalesce(p_note, '')), '');
  v_reference text := nullif(trim(coalesce(p_reference, '')), '');
  v_pay public.pays;
  v_line record;
  v_method_code text;
  v_line_amount numeric(12, 2);
  v_line_count int := 0;
  v_amount numeric(12, 2) := 0.00;
  v_header_method text;
  v_alloc jsonb;
  v_bill public.bills;
  v_bill_id bigint;
  v_alloc_amount numeric(12, 2);
  v_total_alloc numeric(12, 2) := 0.00;
  v_leftover numeric(12, 2);
  v_settle_currency text := 'BDT';
  v_foreign_amt numeric(12, 2);
  v_fx_rate numeric(15, 6) := 1.000000;
  v_cashbook_point_id bigint;
  v_pot_id bigint;
  v_source_currency text;
  v_transaction_rate numeric(15, 6) := 1.000000;
  v_base_currency text := 'BDT';
  v_source_amount numeric(12, 2);
  v_payment_face numeric(12, 2);
  v_ledger_amount numeric(12, 2);
  v_ledger_currency text;
  v_ledger_rate numeric(15, 6);
  v_bill_ids bigint[] := '{}';
  v_sid bigint;
  v_from_profile_id bigint;
  v_to_profile_id bigint;
  v_pay_description text;
  v_legacy_profile_id bigint;
begin
  if p_tenant_id is null then
    raise exception 'Tenant is required';
  end if;
  if p_profile_id is null then
    raise exception 'Profile is required';
  end if;
  if v_source not in ('customer_cash', 'bank', 'store_credit', 'courier_remittance') then
    raise exception 'Invalid receipt source: %', p_source;
  end if;
  if v_source = 'courier_remittance' and p_shop_order_id is null then
    raise exception 'Courier remittance requires a shop order';
  end if;

  v_parent_id := public.resolve_books_tenant_id(p_tenant_id);

  v_pay := public._kernel_claim_pay_idempotency(v_parent_id, p_idempotency_key);
  if v_pay.id is not null then
    return v_pay;
  end if;

  if not (
    coalesce(auth.role(), '') = 'service_role'
    or public.user_can_manage_books_tenant(v_parent_id)
    or public.membership_has_module_action(p_tenant_id, 'payments', 'collect_payment')
    or exists (
      select 1 from public.memberships m
      where m.tenant_id = p_tenant_id
        and lower(trim(m.email)) = public.current_user_email()
        and m.is_active = true
        and m.role in ('admin', 'staff')
    )
  ) then
    raise exception 'Permission denied: cannot record receipts for this tenant';
  end if;

  if not exists (
    select 1 from public.profiles pr
    where pr.id = p_profile_id and pr.tenant_id = v_parent_id
  ) then
    raise exception 'Profile % does not belong to these books', p_profile_id;
  end if;

  -- Instruments: validate and total (header amount = instrument sum).
  if coalesce(jsonb_typeof(p_instruments), 'null') = 'array' then
    for v_line in select value from jsonb_array_elements(p_instruments)
    loop
      v_line_amount := round(coalesce((v_line.value ->> 'amount')::numeric, 0.00), 2);
      if v_line_amount <= 0 then
        continue;
      end if;
      v_method_code := upper(trim(coalesce(v_line.value ->> 'payment_method_code', '')));
      v_amount := v_amount + v_line_amount;
      v_line_count := v_line_count + 1;
      if v_line_count = 1 then
        v_header_method := lower(v_method_code);
      else
        v_header_method := 'split';
      end if;
    end loop;
  end if;

  if v_source = 'store_credit' then
    if v_line_count > 0 then
      raise exception 'Store credit receipts take no instrument lines';
    end if;
    v_header_method := 'store_credit';
  elsif v_line_count = 0 then
    raise exception 'Enter at least one payment line';
  end if;

  if v_header_method is not null and v_header_method not in (
    'cash', 'bank', 'bank_transfer', 'mobile_banking', 'bkash', 'nagad', 'other', 'cheque', 'rocket',
    'upay', 'tap', 'card_pos', 'wire_transfer', 'paypal', 'stripe', 'letter_of_credit', 'cod', 'split',
    'store_credit'
  ) then
    v_header_method := 'other';
  end if;

  if v_source <> 'store_credit' then
    select n.settlement_currency_code, n.foreign_amount, n.exchange_rate, n.amount_bdt
    into v_settle_currency, v_foreign_amt, v_fx_rate, v_amount
    from public.normalize_pay_settlement_fx(
      v_amount,
      p_settlement_currency_code,
      p_foreign_amount,
      p_exchange_rate,
      public.resolve_tenant_base_currency_code(p_tenant_id)
    ) n;
  end if;


  v_base_currency := public.resolve_tenant_base_currency_code(p_tenant_id);

  v_cashbook_point_id := p_cashbook_point_id;
  if v_cashbook_point_id is null and coalesce(jsonb_typeof(p_instruments), 'null') = 'array' then
    for v_line in select value from jsonb_array_elements(p_instruments)
    loop
      if nullif(v_line.value ->> 'cashbook_point_id', '') is not null then
        v_cashbook_point_id := (v_line.value ->> 'cashbook_point_id')::bigint;
        exit;
      end if;
    end loop;
  end if;

  if v_source in ('customer_cash', 'bank', 'courier_remittance') then
    if v_cashbook_point_id is null then
      raise exception 'Choose a cash point for this receipt';
    end if;
    if not exists (
      select 1
      from money_kernel.cash_locations cl
      join money_kernel.cashbooks cb on cb.id = cl.cashbook_id
      where cl.id = v_cashbook_point_id
        and cl.is_active = true
        and cb.tenant_id = v_parent_id
    ) then
      raise exception 'Invalid cash point for this tenant';
    end if;
  end if;

  v_pot_id := p_cashbook_point_pot_id;
  v_source_currency := upper(trim(coalesce(p_source_currency_code, '')));
  if v_source_currency = '' and v_cashbook_point_id is not null then
    select upper(cb.currency_code)
    into v_source_currency
    from money_kernel.cash_bundles cb
    where cb.cash_location_id = v_cashbook_point_id
      and cb.tenant_id = v_parent_id
      and cb.closed_at is null
    order by case when upper(cb.currency_code) = v_base_currency then 0 else 1 end, cb.id
    limit 1;
  end if;

  if upper(v_settle_currency) = coalesce(v_source_currency, v_base_currency) then
    v_transaction_rate := 1.000000;
  elsif v_source in ('customer_cash', 'bank', 'courier_remittance') then
    v_transaction_rate := coalesce(p_transaction_rate, 0);
    if v_transaction_rate <= 0 and coalesce(v_source_currency, v_base_currency) <> v_base_currency then
      raise exception 'transaction_rate required when pot currency differs from books currency';
    end if;
  end if;

  if upper(v_settle_currency) = v_base_currency then
    v_payment_face := v_amount;
  else
    v_payment_face := coalesce(v_foreign_amt, 0);
  end if;
  v_source_amount := round(v_payment_face * v_transaction_rate, 2);

  if coalesce(jsonb_typeof(p_allocations), 'null') = 'array' then
    select coalesce(array_agg(distinct x.bid order by x.bid), '{}'::bigint[])
    into v_bill_ids
    from (
      select coalesce(
        nullif(v_alloc_elem.value ->> 'bill_id', '')::bigint,
        nullif(v_alloc_elem.value ->> 'invoice_id', '')::bigint
      ) as bid
      from jsonb_array_elements(p_allocations) as v_alloc_elem(value)
    ) x
    where x.bid is not null;
  end if;

  perform public._kernel_lock_bills(v_bill_ids);

  for v_sid in
    select distinct b.ap_shipment_id
    from public.bills b
    where b.id = any(v_bill_ids)
      and b.ap_shipment_id is not null
    order by b.ap_shipment_id asc
  loop
    perform public._kernel_advisory_shipment_money_lock(v_sid);
  end loop;

  if v_cashbook_point_id is not null then
    perform 1 from money_kernel.cash_locations where id = v_cashbook_point_id for update;
  end if;

  select e.from_profile_id, e.to_profile_id, e.description, e.legacy_profile_id
  into v_from_profile_id, v_to_profile_id, v_pay_description, v_legacy_profile_id
  from public._kernel_resolve_pay_profile_endpoints(
    v_parent_id,
    v_source,
    p_profile_id,
    p_from_profile_id,
    p_to_profile_id,
    p_description,
    v_note
  ) e;

  insert into public.pays (
    tenant_id, profile_id, from_profile_id, to_profile_id, description,
    source, amount, unallocated_amount,
    payment_date, method, reference, note, shop_order_id,
    settlement_currency_code, foreign_amount, exchange_rate, quote_currency_code,
    cashbook_point_id, source_currency_code, transaction_rate, source_amount, cashbook_point_pot_id
  ) values (
    v_parent_id, coalesce(v_legacy_profile_id, p_profile_id), v_from_profile_id, v_to_profile_id, nullif(v_pay_description, ''),
    v_source, v_amount, v_amount,
    v_received_on, v_header_method, v_reference, v_note, p_shop_order_id,
    v_settle_currency, v_foreign_amt, v_fx_rate, v_base_currency,
    v_cashbook_point_id, v_source_currency, v_transaction_rate, v_source_amount, v_pot_id
  ) returning * into v_pay;

  if v_line_count > 0 then
    perform public.insert_global_payment_instruments(v_pay.id, p_instruments);
  end if;

  update public.pay_instruments pi
  set cashbook_point_id = coalesce(pi.cashbook_point_id, v_cashbook_point_id)
  where pi.payment_id = v_pay.id;

  -- Allocations: open issued bills of this profile only.
  if coalesce(jsonb_typeof(p_allocations), 'null') = 'array' then
    for v_alloc in select value from jsonb_array_elements(p_allocations)
    loop
      v_bill_id := coalesce(nullif(v_alloc ->> 'bill_id', '')::bigint, nullif(v_alloc ->> 'invoice_id', '')::bigint);
      v_alloc_amount := round(coalesce((v_alloc ->> 'amount')::numeric, 0.00), 2);
      if v_bill_id is null or v_alloc_amount <= 0 then
        continue;
      end if;

      select * into v_bill from public.bills where id = v_bill_id for update;
      if v_bill.id is null then
        raise exception 'Bill % not found', v_bill_id;
      end if;
      if v_bill.tenant_id <> v_parent_id then
        raise exception 'Bill % belongs to other books', v_bill_id;
      end if;
      if v_bill.invoice_status <> 'issued'::public.global_invoice_status then
        raise exception 'Bill % is not issued', v_bill.invoice_no;
      end if;
      if v_bill.profile_id is distinct from p_profile_id then
        raise exception 'Bill % is billed to a different profile', v_bill.invoice_no;
      end if;
      if v_alloc_amount > coalesce(
        (public.get_bill_net_balances(v_bill_id)->>'open_books')::numeric,
        v_bill.due_amount,
        0.00
      ) then
        raise exception 'Allocation % exceeds bill % open balance', v_alloc_amount, v_bill.invoice_no;
      end if;

      perform public._kernel_record_pay_bill_settlement(
        v_parent_id,
        v_pay.id,
        v_bill_id,
        v_alloc_amount,
        false
      );

      v_total_alloc := v_total_alloc + v_alloc_amount;
    end loop;
  end if;

  if v_source = 'store_credit' then
    if v_total_alloc <= 0 then
      raise exception 'Store credit receipt needs at least one allocation';
    end if;
    v_amount := v_total_alloc;
  elsif v_total_alloc > v_amount then
    raise exception 'Allocations (%) exceed receipt amount (%)', v_total_alloc, v_amount;
  end if;

  v_leftover := v_amount - v_total_alloc;

  update public.pays
  set amount = v_amount, unallocated_amount = v_leftover
  where id = v_pay.id
  returning * into v_pay;

  if v_source in ('customer_cash', 'bank', 'courier_remittance') then
    if coalesce(v_source_currency, v_base_currency) = v_base_currency then
      v_ledger_amount := v_amount;
      v_ledger_currency := v_base_currency;
      v_ledger_rate := 1.000000;
    else
      v_ledger_amount := v_payment_face;
      v_ledger_currency := v_source_currency;
      v_ledger_rate := v_transaction_rate;
    end if;

    perform public.record_ledger_transaction(
      p_tenant_id => v_parent_id,
      p_operating_tenant_id => p_tenant_id,
      p_entity_type => 'tenant',
      p_entity_id => v_parent_id,
      p_type => 'credit',
      p_amount => v_ledger_amount,
      p_currency_code => v_ledger_currency,
      p_exchange_rate => v_ledger_rate,
      p_source_type => case when v_source = 'courier_remittance' then 'shop_order' else 'sales_invoice' end,
      p_source_id => case when v_source = 'courier_remittance' then p_shop_order_id::text else v_pay.id::text end,
      p_metadata => jsonb_build_object(
        'section', case when v_source = 'courier_remittance' then 'payment_received' else 'payments' end,
        'purpose', case
          when v_source = 'courier_remittance' then 'courier_remittance_received'
          else 'tenant_payment_received'
        end,
        'transaction_type', case
          when v_source = 'courier_remittance' then 'courier_remittance_received'
          else 'payment_received'
        end,
        'label', case when v_source = 'courier_remittance' then 'Courier remittance received' else 'Payment received' end,
        'payment_id', v_pay.id,
        'method', v_header_method,
        'instrument_count', v_line_count,
        'reference', v_reference,
        'shop_order_id', case when v_source = 'courier_remittance' then p_shop_order_id else null end,
        'settlement_currency_code', v_settle_currency,
        'foreign_amount', v_foreign_amt,
        'exchange_rate', v_fx_rate,
        'source_currency_code', v_source_currency,
        'transaction_rate', v_transaction_rate,
        'source_amount', v_source_amount,
        'cashbook_point_pot_id', v_pot_id
      ),
      p_cashbook_point_id => v_cashbook_point_id
    );
  elsif v_source = 'store_credit' then
    perform public.record_ledger_transaction(
      p_tenant_id => v_parent_id,
      p_operating_tenant_id => p_tenant_id,
      p_entity_type => 'customer',
      p_entity_id => p_profile_id,
      p_type => 'debit',
      p_amount => v_amount,
      p_currency_code => 'BDT',
      p_exchange_rate => 1.000000,
      p_source_type => 'sales_invoice',
      p_source_id => v_pay.id::text,
      p_allow_overdraft => false,
      p_metadata => jsonb_build_object(
        'section', 'payments',
        'purpose', 'apply_store_credit',
        'transaction_type', 'wallet_credit',
        'label', 'Applied store credit',
        'payment_id', v_pay.id
      )
    );
  end if;

  if v_leftover > 0 then
    if v_source = 'courier_remittance' then
      if coalesce(p_credit_dropship_profit, true) then
        perform public.credit_dropship_profit_from_courier_remittance(
          p_tenant_id,
          p_profile_id,
          p_shop_order_id,
          v_pay.id,
          v_leftover,
          v_reference,
          v_amount,
          v_total_alloc
        );
      end if;
    else
      perform public.record_ledger_transaction(
        p_tenant_id => v_parent_id,
        p_operating_tenant_id => p_tenant_id,
        p_entity_type => 'customer',
        p_entity_id => p_profile_id,
        p_type => 'credit',
        p_amount => v_leftover,
        p_currency_code => 'BDT',
        p_exchange_rate => 1.000000,
        p_source_type => 'sales_invoice',
        p_source_id => v_pay.id::text,
        p_metadata => jsonb_build_object(
          'section', 'payments',
          'purpose', 'store_credit',
          'payment_id', v_pay.id,
          'reference', v_reference
        )
      );
    end if;
  end if;

  return public._kernel_finalize_pay_idempotency(v_pay.id, v_parent_id, p_idempotency_key);
end;
$function$;

CREATE OR REPLACE FUNCTION public._kernel_post_commission_payout(p_tenant_id bigint, p_profile_id bigint, p_paid_on date, p_amount numeric, p_note text DEFAULT NULL::text, p_reference text DEFAULT NULL::text, p_payout_method text DEFAULT 'bank_transfer'::text, p_cashbook_point_id bigint DEFAULT NULL::bigint, p_cashbook_point_pot_id bigint DEFAULT NULL::bigint, p_source_id text DEFAULT NULL::text, p_idempotency_key text DEFAULT NULL::text)
 RETURNS pays
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_profile public.profiles;
  v_books_tenant_id bigint;
  v_pot_id bigint := p_cashbook_point_pot_id;
  v_pay public.pays;
  v_existing public.pays;
  v_ledger_source_id text;
  v_method text := coalesce(nullif(btrim(p_payout_method), ''), 'bank_transfer');
  v_paid_on date := coalesce(p_paid_on, current_date);
  v_earned numeric;
  v_paid_out numeric;
  v_remaining_earned numeric;
begin
  if p_tenant_id is null then
    raise exception 'Tenant ID is required';
  end if;
  if p_profile_id is null then
    raise exception 'Billing profile ID is required';
  end if;
  if coalesce(p_amount, 0) <= 0 then
    raise exception 'Payout amount must be greater than 0';
  end if;

  if not (
    public.is_superadmin()
    or public.user_can_manage_books_tenant(public.resolve_books_tenant_id(p_tenant_id))
    or exists (
      select 1 from public.memberships m
      where m.tenant_id = p_tenant_id
        and lower(trim(m.email)) = public.current_user_email()
        and m.is_active = true
        and m.role in ('owner', 'manager', 'staff', 'admin')
    )
  ) then
    raise exception 'Permission denied for tenant %', p_tenant_id;
  end if;

  v_books_tenant_id := public.resolve_books_tenant_id(p_tenant_id);

  v_existing := public._kernel_claim_pay_idempotency(v_books_tenant_id, p_idempotency_key);
  if v_existing.id is not null then
    return v_existing;
  end if;

  select * into v_profile
  from public.profiles
  where id = p_profile_id
    and profile_type = 'customer'::public.profile_party_type;

  if v_profile.id is null or not public.profile_valid_for_issuer(p_profile_id, p_tenant_id) then
    raise exception 'Customer profile #% not found for tenant %', p_profile_id, p_tenant_id;
  end if;

  if p_cashbook_point_id is null then
    raise exception 'Choose a cash point for this pay out';
  end if;

  if not exists (
    select 1
    from money_kernel.cash_locations cl
    join money_kernel.cashbooks cb on cb.id = cl.cashbook_id
    where cl.id = p_cashbook_point_id
      and cl.is_active = true
      and cb.tenant_id = v_books_tenant_id
  ) then
    raise exception 'Invalid cash point for this tenant';
  end if;

  if v_pot_id is null then
    select cb.id
    into v_pot_id
    from money_kernel.cash_bundles cb
    where cb.cash_location_id = p_cashbook_point_id
      and cb.tenant_id = v_books_tenant_id
      and cb.closed_at is null
    order by case when upper(cb.currency_code) = 'BDT' then 0 else 1 end, cb.id
    limit 1;
  end if;

  perform 1 from money_kernel.cash_locations where id = p_cashbook_point_id for update;

  select coalesce(sum(u.amount), 0)
  into v_earned
  from public.cashbook_entries u
  where u.tenant_id = v_books_tenant_id
    and u.entity_type in ('middleman', 'customer')
    and u.entity_id = p_profile_id
    and u.type = 'credit'
    and coalesce(u.metadata->>'section', '') = 'payout_earned';

  select coalesce(sum(u.amount), 0)
  into v_paid_out
  from public.cashbook_entries u
  where u.tenant_id = v_books_tenant_id
    and u.entity_type in ('middleman', 'customer')
    and u.entity_id = p_profile_id
    and u.type = 'debit'
    and coalesce(u.metadata->>'transaction_type', '') = 'profit_paid_out';

  v_remaining_earned := greatest(round(v_earned - v_paid_out, 2), 0);

  if round(p_amount, 2) > v_remaining_earned then
    raise exception 'Payout amount % exceeds remaining earned balance %',
      round(p_amount, 2), v_remaining_earned;
  end if;

  insert into public.pays (
    tenant_id,
    profile_id,
    source,
    amount,
    unallocated_amount,
    payment_date,
    method,
    reference,
    note,
    settlement_currency_code,
    foreign_amount,
    exchange_rate,
    quote_currency_code,
    cashbook_point_id,
    cashbook_point_pot_id
  ) values (
    v_books_tenant_id,
    p_profile_id,
    'commission',
    round(p_amount, 2),
    0.00,
    v_paid_on,
    v_method,
    coalesce(nullif(btrim(p_reference), ''), nullif(btrim(p_source_id), '')),
    p_note,
    'BDT',
    null,
    1.000000,
    'BDT',
    p_cashbook_point_id,
    v_pot_id
  ) returning * into v_pay;

  v_ledger_source_id := coalesce(nullif(btrim(p_source_id), ''), v_pay.id::text);

  perform public.record_ledger_transaction(
    p_tenant_id => v_books_tenant_id,
    p_operating_tenant_id => p_tenant_id,
    p_entity_type => 'tenant',
    p_entity_id => v_books_tenant_id,
    p_type => 'debit',
    p_amount => round(p_amount, 2),
    p_currency_code => 'BDT',
    p_exchange_rate => 1.000000,
    p_source_type => 'payout',
    p_source_id => v_ledger_source_id,
    p_metadata => jsonb_build_object(
      'section', 'payout_earned',
      'purpose', 'middleman_payout_tenant_debit',
      'transaction_type', 'profit_paid_out',
      'label', 'Profit Paid Out',
      'profile_id', p_profile_id,
      'profile_name', v_profile.name,
      'payout_method', v_method,
      'notes', p_note,
      'cashbook_point_pot_id', v_pot_id,
      'pay_id', v_pay.id,
      'commission_source_id', nullif(btrim(p_source_id), '')
    ),
    p_cashbook_point_id => p_cashbook_point_id
  );

  perform public.record_ledger_transaction(
    p_tenant_id => v_books_tenant_id,
    p_operating_tenant_id => p_tenant_id,
    p_entity_type => 'customer',
    p_entity_id => p_profile_id,
    p_type => 'debit',
    p_amount => round(p_amount, 2),
    p_currency_code => 'BDT',
    p_exchange_rate => 1.000000,
    p_source_type => 'payout',
    p_source_id => v_ledger_source_id,
    p_metadata => jsonb_build_object(
      'section', 'payout_earned',
      'purpose', 'middleman_payout_debit',
      'transaction_type', 'profit_paid_out',
      'label', 'Profit Paid Out',
      'payout_method', v_method,
      'notes', p_note,
      'pay_id', v_pay.id
    )
  );

  perform public.apply_dropship_payout_settlement_fifo(
    p_tenant_id,
    p_profile_id,
    round(p_amount, 2)
  );

  return public._kernel_finalize_pay_idempotency(v_pay.id, v_books_tenant_id, p_idempotency_key);
end;
$function$
;
CREATE OR REPLACE FUNCTION public.record_ledger_transaction(p_tenant_id bigint, p_operating_tenant_id bigint, p_entity_type text, p_entity_id bigint, p_type text, p_amount numeric, p_currency_code text DEFAULT 'BDT'::text, p_exchange_rate numeric DEFAULT 1.000000, p_source_type text DEFAULT 'adjustment'::text, p_source_id text DEFAULT NULL::text, p_metadata jsonb DEFAULT '{}'::jsonb, p_target_bucket text DEFAULT 'available'::text, p_allow_overdraft boolean DEFAULT false, p_cashbook_point_id bigint DEFAULT NULL::bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_account_id bigint;
  v_avail numeric(18,4);
  v_pend numeric(18,4);
  v_lock numeric(18,4);
  v_base_amount numeric(18,4);
  v_new_balance numeric(18,4);
  v_ledger_entry jsonb;
  v_ledger_id uuid;
  v_entity_id bigint;
  v_point_ok boolean;
  v_pot_id bigint;
  v_pot_amt numeric(12, 2);
  v_profile_id bigint;
  v_account_class public.cashbook_account_class;
BEGIN
  IF p_amount <= 0 THEN
    RAISE EXCEPTION 'Transaction amount must be greater than zero.';
  END IF;

  IF p_type NOT IN ('credit', 'debit') THEN
    RAISE EXCEPTION 'Transaction type must be credit or debit.';
  END IF;

  IF p_target_bucket NOT IN ('available', 'pending', 'locked') THEN
    RAISE EXCEPTION 'Target bucket must be available, pending, or locked.';
  END IF;

  v_entity_id := p_entity_id;
  IF p_entity_type = 'tenant' AND v_entity_id IS DISTINCT FROM p_tenant_id THEN
    v_entity_id := p_tenant_id;
  END IF;

  v_profile_id := public._kernel_cashbook_money_profile_id(p_tenant_id, p_entity_type, p_entity_id);
  v_account_class := CASE
    WHEN p_entity_type = 'tenant' THEN 'tenant_asset'::public.cashbook_account_class
    ELSE 'profile_custody'::public.cashbook_account_class
  END;

  IF v_profile_id IS NOT NULL THEN
    PERFORM public.ensure_cashbook_account_for_profile(v_profile_id, coalesce(p_currency_code, 'BDT'));
  END IF;

  INSERT INTO public.cashbook_accounts (
    tenant_id, entity_type, entity_id, currency_code,
    available_balance, pending_balance, locked_balance, account_class, profile_id
  )
  VALUES (
    p_tenant_id, p_entity_type, v_entity_id,
    coalesce(p_currency_code, 'BDT'), 0.0000, 0.0000, 0.0000,
    v_account_class,
    v_profile_id
  )
  ON CONFLICT (tenant_id, entity_type, entity_id, currency_code)
  DO UPDATE SET
    profile_id = coalesce(public.cashbook_accounts.profile_id, excluded.profile_id),
    updated_at = now()
  RETURNING id, available_balance, pending_balance, locked_balance
  INTO v_account_id, v_avail, v_pend, v_lock;

  IF v_profile_id IS NOT NULL AND v_account_id IS NOT NULL THEN
    UPDATE public.cashbook_accounts ca
    SET profile_id = coalesce(ca.profile_id, v_profile_id)
    WHERE ca.id = v_account_id
      AND ca.profile_id IS NULL;
  END IF;

  IF p_cashbook_point_id IS NOT NULL THEN
    SELECT EXISTS (
      SELECT 1
      FROM money_kernel.cash_locations cl
      WHERE cl.id = p_cashbook_point_id
        AND cl.tenant_id = p_tenant_id
        AND cl.is_active = true
    ) INTO v_point_ok;
    IF NOT coalesce(v_point_ok, false) THEN
      RAISE EXCEPTION 'Invalid cashbook point for this account.';
    END IF;
  END IF;

  SELECT available_balance, pending_balance, locked_balance
  INTO v_avail, v_pend, v_lock
  FROM public.cashbook_accounts
  WHERE id = v_account_id
  FOR UPDATE;

  IF p_target_bucket = 'available' THEN
    IF p_type = 'credit' THEN
      v_avail := v_avail + p_amount;
    ELSE
      IF v_avail < p_amount AND NOT coalesce(p_allow_overdraft, false) THEN
        RAISE EXCEPTION 'Insufficient available balance (available: %, requested debit: %).',
          v_avail, p_amount;
      END IF;
      v_avail := v_avail - p_amount;
    END IF;
    v_new_balance := v_avail;
  ELSIF p_target_bucket = 'pending' THEN
    IF p_type = 'credit' THEN
      v_pend := v_pend + p_amount;
    ELSE
      v_pend := v_pend - p_amount;
    END IF;
    v_new_balance := v_pend;
  ELSIF p_target_bucket = 'locked' THEN
    IF p_type = 'credit' THEN
      v_lock := v_lock + p_amount;
    ELSE
      v_lock := v_lock - p_amount;
    END IF;
    v_new_balance := v_lock;
  END IF;

  UPDATE public.cashbook_accounts
  SET
    available_balance = v_avail,
    pending_balance = v_pend,
    locked_balance = v_lock,
    tenant_id = p_tenant_id,
    updated_at = now()
  WHERE id = v_account_id;

  v_base_amount := p_amount * coalesce(p_exchange_rate, 1.000000);

  INSERT INTO public.cashbook_entries (
    tenant_id,
    operating_tenant_id,
    entity_type,
    entity_id,
    type,
    amount,
    currency_code,
    exchange_rate,
    base_amount,
    balance_after,
    source_type,
    source_id,
    metadata,
    cashbook_point_id,
    cashbook_point_pot_id
  )
  VALUES (
    p_tenant_id,
    p_operating_tenant_id,
    p_entity_type,
    v_entity_id,
    p_type,
    p_amount,
    coalesce(p_currency_code, 'BDT'),
    coalesce(p_exchange_rate, 1.000000),
    v_base_amount,
    v_new_balance,
    coalesce(p_source_type, 'adjustment'),
    p_source_id,
    coalesce(p_metadata, '{}'::jsonb) || jsonb_build_object('target_bucket', p_target_bucket),
    p_cashbook_point_id,
    v_pot_id
  )
  RETURNING id INTO v_ledger_id;

  SELECT jsonb_build_object(
    'id', id,
    'tenant_id', tenant_id,
    'operating_tenant_id', operating_tenant_id,
    'entity_type', entity_type,
    'entity_id', entity_id,
    'type', type,
    'amount', amount,
    'currency_code', currency_code,
    'exchange_rate', exchange_rate,
    'base_amount', base_amount,
    'balance_after', balance_after,
    'source_type', source_type,
    'source_id', source_id,
    'metadata', metadata,
    'cashbook_point_id', cashbook_point_id,
    'created_at', created_at
  ) INTO v_ledger_entry
  FROM public.cashbook_entries
  WHERE id = v_ledger_id;

  RETURN v_ledger_entry;
END;
$function$
;
CREATE OR REPLACE FUNCTION public.rpc_close_cash_bundle(p_tenant_id bigint, p_profile_id bigint, p_bundle_id bigint, p_meta jsonb DEFAULT '{}'::jsonb, p_idempotency_key text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'money_kernel', 'public', 'pg_temp'
AS $function$
DECLARE
  v_bundle money_kernel.cash_bundles;
  v_location money_kernel.cash_locations;
  v_cashbook money_kernel.cashbooks;
  v_balance numeric(18, 4);
  v_new_default bigint;
  v_withdraw jsonb;
BEGIN
  IF p_tenant_id IS NULL OR p_profile_id IS NULL OR p_bundle_id IS NULL THEN
    RAISE EXCEPTION 'invalid_arguments: tenant_id, profile_id, and bundle_id required';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'withdraw');
  PERFORM public.money_kernel_assert_profile_in_tenant(p_tenant_id, p_profile_id);

  SELECT * INTO v_bundle
  FROM money_kernel.cash_bundles
  WHERE id = p_bundle_id
    AND tenant_id = p_tenant_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: bundle % in tenant %', p_bundle_id, p_tenant_id;
  END IF;

  IF v_bundle.closed_at IS NOT NULL THEN
    RETURN jsonb_build_object(
      'bundle_id', p_bundle_id,
      'closed_at', v_bundle.closed_at,
      'idempotent', true
    );
  END IF;

  SELECT * INTO v_location
  FROM money_kernel.cash_locations
  WHERE id = v_bundle.cash_location_id;

  SELECT * INTO v_cashbook
  FROM money_kernel.cashbooks
  WHERE id = v_location.cashbook_id;

  IF v_cashbook.profile_id IS DISTINCT FROM p_profile_id THEN
    RAISE EXCEPTION 'not_found: bundle % for profile %', p_bundle_id, p_profile_id;
  END IF;

  v_balance := coalesce(v_bundle.amount, 0);
  IF v_balance > 0 THEN
    v_withdraw := public.rpc_withdraw(
      p_tenant_id,
      p_profile_id,
      v_balance,
      v_bundle.currency_code,
      p_bundle_id,
      coalesce(p_meta, '{}'::jsonb) || jsonb_build_object('close_cash_bundle', true),
      p_idempotency_key
    );
    SELECT amount INTO v_balance
    FROM money_kernel.cash_bundles
    WHERE id = p_bundle_id;
  END IF;

  IF coalesce(v_balance, 0) > 0 THEN
    RAISE EXCEPTION 'insufficient_balance: bundle % still holds % after withdraw attempt',
      p_bundle_id, v_balance;
  END IF;

  UPDATE money_kernel.cash_bundles
  SET closed_at = now(), updated_at = now()
  WHERE id = p_bundle_id;

  IF v_cashbook.default_cash_bundle_id = p_bundle_id THEN
    SELECT pp.id INTO v_new_default
    FROM money_kernel.cash_bundles pp
    JOIN money_kernel.cash_locations pt ON pt.id = pp.cash_location_id
    WHERE pt.cashbook_id = v_cashbook.id
      AND pp.closed_at IS NULL
    ORDER BY (upper(btrim(pp.currency_code)) = upper(btrim(v_bundle.currency_code))) DESC,
             pp.id ASC
    LIMIT 1;

    UPDATE money_kernel.cashbooks
    SET default_cash_bundle_id = v_new_default, updated_at = now()
    WHERE id = v_cashbook.id;
  END IF;

  -- legacy cashbook_point_pots removed

  RETURN jsonb_build_object(
    'bundle_id', p_bundle_id,
    'closed_at', (SELECT closed_at FROM money_kernel.cash_bundles WHERE id = p_bundle_id),
    'withdraw', v_withdraw,
    'idempotent', false
  );
END;
$function$
;


-- 4. Drop legacy cashbook_points / cashbook_point_pots functions, FKs, and tables
DROP FUNCTION IF EXISTS public._desk_profile_cashbook_leg_json(bigint, text);
DROP FUNCTION IF EXISTS public._desk_sync_point_currencies_from_kernel(bigint, text);
DROP FUNCTION IF EXISTS public._kernel_ensure_cashbook_point_pot(bigint, bigint, text);
DROP FUNCTION IF EXISTS public._kernel_lock_cashbook_point_pots(bigint);
DROP FUNCTION IF EXISTS public._kernel_lock_cashbook_points_for_transfer(bigint, bigint);
DROP FUNCTION IF EXISTS public.delete_cashbook_point_for_staff(bigint, bigint);
DROP FUNCTION IF EXISTS public.list_cashbook_point_pots_for_staff(bigint, bigint[]);
DROP FUNCTION IF EXISTS public.sync_cashbook_point_pots_for_staff(bigint, bigint, text[]);
DROP FUNCTION IF EXISTS public.transfer_cashbook_point(bigint, bigint, bigint, text, numeric, text);
DROP FUNCTION IF EXISTS public.fn_validate_default_pot();
DROP FUNCTION IF EXISTS public.fn_provision_profile_cashbook();
DROP FUNCTION IF EXISTS public.ensure_cashbook_account_for_profile(bigint, text);

ALTER TABLE public.pays DROP CONSTRAINT IF EXISTS pays_cashbook_point_id_fkey;
ALTER TABLE public.pays DROP CONSTRAINT IF EXISTS pays_cashbook_point_pot_id_fkey;
ALTER TABLE public.pay_instruments DROP CONSTRAINT IF EXISTS pay_instruments_cashbook_point_id_fkey;
ALTER TABLE public.cashbook_entries DROP CONSTRAINT IF EXISTS cashbook_entries_cashbook_point_id_fkey;
ALTER TABLE public.cashbook_entries DROP CONSTRAINT IF EXISTS cashbook_entries_cashbook_point_pot_id_fkey;
ALTER TABLE public.cashbook_accounts DROP CONSTRAINT IF EXISTS cashbook_accounts_default_cashbook_point_pot_id_fkey;

DROP TABLE IF EXISTS public.cashbook_point_pots;
DROP TABLE IF EXISTS public.cashbook_points;
