-- Migration: Cash & Accounts Dashboard Summary RPC
-- Reads tenant cash_locations + open cash_bundles + posted pays activity from money_kernel.

CREATE OR REPLACE FUNCTION public.rpc_cash_accounts_dashboard_summary(
  p_tenant_id bigint
) RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_books_id    bigint;
  v_profile_id  bigint;
  v_cashbook_id bigint;
  v_by_currency jsonb := '[]'::jsonb;
  v_accounts    jsonb := '[]'::jsonb;
  v_account_cnt integer := 0;
BEGIN
  IF p_tenant_id IS NULL THEN
    RAISE EXCEPTION 'access_denied: invalid_arguments';
  END IF;

  v_books_id := public.resolve_books_tenant_id(p_tenant_id);
  PERFORM money_kernel.assert_kernel_money_read(v_books_id);

  SELECT p.id, cb.id
  INTO v_profile_id, v_cashbook_id
  FROM public.profiles p
  JOIN money_kernel.cashbooks cb
    ON cb.tenant_id = v_books_id
   AND cb.profile_id = p.id
  WHERE p.profile_type = 'tenant'
    AND p.subject_id = v_books_id
    AND p.deleted_at IS NULL
  ORDER BY cb.id ASC
  LIMIT 1;

  IF v_cashbook_id IS NULL THEN
    RETURN jsonb_build_object(
      'books_tenant_id', v_books_id,
      'profile_id',      v_profile_id,
      'cashbook_id',     NULL,
      'account_count',   0,
      'by_currency',     '[]'::jsonb,
      'accounts',        '[]'::jsonb
    );
  END IF;

  WITH active_locations AS (
    SELECT
      cl.id AS location_id,
      cl.location_code,
      cl.name,
      cl.is_active
    FROM money_kernel.cash_locations cl
    WHERE cl.tenant_id = v_books_id
      AND cl.cashbook_id = v_cashbook_id
      AND cl.is_active = true
  ),
  bundle_currency_agg AS (
    SELECT
      al.location_id,
      upper(btrim(b.currency_code)) AS currency_code,
      coalesce(sum(b.amount), 0)::numeric(18, 4) AS amount,
      coalesce(sum(b.amount * b.books_rate), 0)::numeric(18, 4) AS books_value,
      count(b.id)::integer AS open_bundle_count
    FROM active_locations al
    JOIN money_kernel.cash_bundles b
      ON b.cash_location_id = al.location_id
     AND b.tenant_id = v_books_id
     AND b.closed_at IS NULL
    GROUP BY al.location_id, upper(btrim(b.currency_code))
  ),
  location_activity AS (
    SELECT
      al.location_id,
      count(DISTINCT py.id)::integer AS tx_count,
      max(py.payment_date) AS last_payment_date,
      max(py.created_at) AS last_tx_at
    FROM active_locations al
    JOIN money_kernel.cash_bundles b
      ON b.cash_location_id = al.location_id
     AND b.tenant_id = v_books_id
    JOIN money_kernel.pays py
      ON py.tenant_id = v_books_id
     AND py.status = 'posted'
     AND py.voided_at IS NULL
     AND (py.from_cash_bundle_id = b.id OR py.to_cash_bundle_id = b.id)
    GROUP BY al.location_id
  ),
  location_currencies AS (
    SELECT
      bca.location_id,
      jsonb_agg(
        jsonb_build_object(
          'currency_code',     bca.currency_code,
          'amount',            bca.amount,
          'books_value',       bca.books_value,
          'open_bundle_count', bca.open_bundle_count
        )
        ORDER BY bca.books_value DESC, bca.currency_code ASC
      ) AS currencies,
      coalesce(sum(bca.books_value), 0)::numeric(18, 4) AS total_books_value,
      (array_agg(bca.currency_code ORDER BY bca.books_value DESC, bca.amount DESC, bca.currency_code ASC))[1] AS primary_currency,
      (array_agg(bca.amount ORDER BY bca.books_value DESC, bca.amount DESC, bca.currency_code ASC))[1] AS primary_amount
    FROM bundle_currency_agg bca
    GROUP BY bca.location_id
  )
  SELECT
    count(al.location_id)::integer,
    coalesce(
      jsonb_agg(
        jsonb_build_object(
          'location_id',       al.location_id,
          'location_code',     al.location_code,
          'name',              al.name,
          'is_active',         al.is_active,
          'primary_currency',  lc.primary_currency,
          'primary_amount',    coalesce(lc.primary_amount, 0),
          'total_books_value', coalesce(lc.total_books_value, 0),
          'currencies',        coalesce(lc.currencies, '[]'::jsonb),
          'tx_count',          coalesce(la.tx_count, 0),
          'last_payment_date', la.last_payment_date,
          'last_tx_at',        la.last_tx_at
        )
        ORDER BY coalesce(lc.total_books_value, 0) DESC, al.location_id ASC
      ),
      '[]'::jsonb
    )
  INTO v_account_cnt, v_accounts
  FROM active_locations al
  LEFT JOIN location_currencies lc ON lc.location_id = al.location_id
  LEFT JOIN location_activity la ON la.location_id = al.location_id;

  SELECT coalesce(
    jsonb_agg(
      jsonb_build_object(
        'currency_code',     s.currency_code,
        'total_amount',      s.total_amount,
        'total_books_value', s.total_books_value,
        'location_count',    s.location_count
      )
      ORDER BY s.total_books_value DESC, s.currency_code ASC
    ),
    '[]'::jsonb
  )
  INTO v_by_currency
  FROM (
    SELECT
      upper(btrim(b.currency_code)) AS currency_code,
      coalesce(sum(b.amount), 0)::numeric(18, 4) AS total_amount,
      coalesce(sum(b.amount * b.books_rate), 0)::numeric(18, 4) AS total_books_value,
      count(DISTINCT cl.id)::integer AS location_count
    FROM money_kernel.cash_locations cl
    JOIN money_kernel.cash_bundles b
      ON b.cash_location_id = cl.id
     AND b.tenant_id = v_books_id
     AND b.closed_at IS NULL
    WHERE cl.tenant_id = v_books_id
      AND cl.cashbook_id = v_cashbook_id
      AND cl.is_active = true
    GROUP BY upper(btrim(b.currency_code))
  ) s;

  RETURN jsonb_build_object(
    'books_tenant_id', v_books_id,
    'profile_id',      v_profile_id,
    'cashbook_id',     v_cashbook_id,
    'account_count',   coalesce(v_account_cnt, 0),
    'by_currency',     v_by_currency,
    'accounts',        v_accounts
  );
END;
$$;

REVOKE ALL ON FUNCTION public.rpc_cash_accounts_dashboard_summary(bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_cash_accounts_dashboard_summary(bigint) TO authenticated, service_role;
