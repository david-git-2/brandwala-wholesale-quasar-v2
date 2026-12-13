-- Payments desk lists money_kernel.pays (voided_at on kernel list rows).

CREATE OR REPLACE FUNCTION public._kernel_profile_pay_row_json(
  py money_kernel.pays,
  p_viewed_profile_id bigint
) RETURNS jsonb
LANGUAGE sql
STABLE
SET search_path = money_kernel, public, pg_temp
AS $$
  WITH prof AS (
    SELECT
      coalesce(
        py.from_profile_id,
        public._kernel_bundle_owner_profile_id(py.from_cash_bundle_id)
      ) AS from_pid,
      coalesce(
        py.to_profile_id,
        public._kernel_bundle_owner_profile_id(py.to_cash_bundle_id),
        CASE
          WHEN py.kind = 'payment' THEN (
            SELECT b.to_profile_id
              FROM money_kernel.bill_settlements bs
              JOIN money_kernel.bills b
                ON b.id = bs.bill_id AND b.tenant_id = py.tenant_id
             WHERE bs.pays_id = py.id
               AND bs.settlement_kind = 'pay'
             ORDER BY bs.id
             LIMIT 1
          )
          ELSE NULL
        END
      ) AS to_pid
  )
  SELECT jsonb_build_object(
    'id', py.id,
    'spine', 'kernel',
    'kernel_kind', py.kind,
    'payment_date', py.payment_date,
    'amount', coalesce(
      py.books_amount,
      round(
        py.amount * coalesce(nullif(py.books_rate, 0), py.exchange_rate, 1),
        4
      )
    ),
    'unallocated_amount', 0,
    'source', 'kernel_' || py.kind,
    'direction', CASE
      WHEN py.kind = 'deposit' THEN 'in'
      WHEN py.kind = 'withdrawal' THEN 'out'
      WHEN p_viewed_profile_id IS NOT NULL AND prof.from_pid = p_viewed_profile_id THEN 'out'
      ELSE 'in'
    END,
    'method', null,
    'reference', null,
    'note', coalesce(py.meta->>'note', py.meta->>'revert_reason'),
    'voided_at', CASE WHEN py.status = 'voided' THEN py.voided_at ELSE NULL END,
    'from_profile_id', prof.from_pid,
    'to_profile_id', prof.to_pid,
    'from_profile_name', (SELECT pr.name FROM public.profiles pr WHERE pr.id = prof.from_pid),
    'to_profile_name', (SELECT pr.name FROM public.profiles pr WHERE pr.id = prof.to_pid),
    'description', CASE py.kind
      WHEN 'deposit' THEN 'Deposit'
      WHEN 'withdrawal' THEN 'Withdrawal'
      WHEN 'transfer' THEN 'Transfer'
      ELSE py.kind
    END,
    'profile_id', p_viewed_profile_id,
    'profile_name', (SELECT pr.name FROM public.profiles pr WHERE pr.id = p_viewed_profile_id),
    'settlement_currency_code', coalesce(py.currency_code, 'BDT'),
    'foreign_amount', CASE
      WHEN upper(coalesce(py.currency_code, 'BDT')) <> 'BDT' THEN py.amount
      ELSE NULL
    END,
    'exchange_rate', coalesce(nullif(py.books_rate, 0), py.exchange_rate, 1),
    'reverted_at', py.meta->>'reverted_at',
    'revert_reason', py.meta->>'revert_reason',
    'is_reversal', (py.refs ? 'reverses_pays_id'),
    'reverses_pays_id', nullif(py.refs->>'reverses_pays_id', '')::bigint,
    'perspective', 'party'
  )
  FROM prof;
$$;

CREATE OR REPLACE FUNCTION public.list_kernel_pays_desk(
  p_tenant_id bigint,
  p_side text DEFAULT NULL,
  p_search text DEFAULT NULL,
  p_limit integer DEFAULT 50,
  p_offset integer DEFAULT 0
) RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO public
AS $$
DECLARE
  v_books_id bigint;
  v_lim integer;
  v_off integer;
  v_q text;
  v_total integer := 0;
  v_rows jsonb := '[]'::jsonb;
BEGIN
  v_books_id := public.resolve_books_tenant_id(p_tenant_id);

  IF NOT (
    public.cashbook_staff_can_view(p_tenant_id)
    OR public.membership_has_module_action(v_books_id, 'payments', 'view')
    OR public.membership_has_module_action(p_tenant_id, 'payments', 'view')
  ) THEN
    RETURN jsonb_build_object('success', false, 'error', 'access denied');
  END IF;

  v_lim := greatest(least(coalesce(p_limit, 50), 200), 1);
  v_off := greatest(coalesce(p_offset, 0), 0);
  v_q := nullif(btrim(coalesce(p_search, '')), '');

  SELECT count(*)::int
    INTO v_total
    FROM money_kernel.pays py
   WHERE py.tenant_id = v_books_id
     AND py.kind IN ('deposit', 'withdrawal', 'transfer', 'payment')
     AND (
       p_side IS NULL
       OR (p_side = 'in' AND py.kind = 'deposit')
       OR (p_side = 'out' AND py.kind IN ('withdrawal', 'payment', 'transfer'))
     )
     AND (
       v_q IS NULL
       OR py.id::text = v_q
       OR coalesce(py.meta->>'note', '') ILIKE '%' || v_q || '%'
       OR coalesce(py.meta->>'reference', '') ILIKE '%' || v_q || '%'
       OR EXISTS (
         SELECT 1
           FROM money_kernel.bill_settlements bs
           JOIN money_kernel.bills b
             ON b.id = bs.bill_id AND b.tenant_id = py.tenant_id
          WHERE bs.pays_id = py.id
            AND bs.settlement_kind = 'pay'
            AND coalesce(b.invoice_no, '') ILIKE '%' || v_q || '%'
       )
     );

  SELECT coalesce(jsonb_agg(row_data ORDER BY sort_id DESC), '[]'::jsonb)
    INTO v_rows
    FROM (
      SELECT
        public._kernel_profile_pay_row_json(
          py,
          coalesce(py.from_profile_id, py.to_profile_id)
        ) || jsonb_build_object(
          'related_invoice_no', (
            SELECT b.invoice_no
              FROM money_kernel.bill_settlements bs
              JOIN money_kernel.bills b
                ON b.id = bs.bill_id AND b.tenant_id = py.tenant_id
             WHERE bs.pays_id = py.id
               AND bs.settlement_kind = 'pay'
             ORDER BY bs.id
             LIMIT 1
          ),
          'perspective', 'tenant'
        ) AS row_data,
        py.id AS sort_id
      FROM money_kernel.pays py
     WHERE py.tenant_id = v_books_id
       AND py.kind IN ('deposit', 'withdrawal', 'transfer', 'payment')
       AND (
         p_side IS NULL
         OR (p_side = 'in' AND py.kind = 'deposit')
         OR (p_side = 'out' AND py.kind IN ('withdrawal', 'payment', 'transfer'))
       )
       AND (
         v_q IS NULL
         OR py.id::text = v_q
         OR coalesce(py.meta->>'note', '') ILIKE '%' || v_q || '%'
         OR coalesce(py.meta->>'reference', '') ILIKE '%' || v_q || '%'
         OR EXISTS (
           SELECT 1
             FROM money_kernel.bill_settlements bs
             JOIN money_kernel.bills b
               ON b.id = bs.bill_id AND b.tenant_id = py.tenant_id
            WHERE bs.pays_id = py.id
              AND bs.settlement_kind = 'pay'
              AND coalesce(b.invoice_no, '') ILIKE '%' || v_q || '%'
         )
       )
     ORDER BY py.id DESC
     LIMIT v_lim
     OFFSET v_off
    ) page;

  RETURN jsonb_build_object(
    'success', true,
    'total', coalesce(v_total, 0),
    'rows', coalesce(v_rows, '[]'::jsonb)
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public.list_kernel_pays_desk(bigint, text, text, integer, integer)
  TO authenticated, service_role;
