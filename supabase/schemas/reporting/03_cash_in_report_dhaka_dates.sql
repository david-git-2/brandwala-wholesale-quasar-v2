-- Cash-in report: Dhaka calendar date bounds; legacy public.pays + money_kernel.pays.

DROP FUNCTION IF EXISTS public.get_tenant_cash_in_report(bigint, timestamp with time zone, timestamp with time zone);

CREATE OR REPLACE FUNCTION public.get_tenant_cash_in_report(
  p_tenant_id bigint,
  p_start_date date DEFAULT NULL::date,
  p_end_date date DEFAULT NULL::date
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', money_kernel
AS $$
DECLARE
  v_books_id bigint;
  v_cash_in numeric(18,4) := 0.0000;
  v_count integer := 0;
  v_by_method jsonb;
  v_entries jsonb;
BEGIN
  IF p_tenant_id IS NULL THEN
    RAISE EXCEPTION 'Tenant ID is required';
  END IF;

  SELECT coalesce(t.parent_id, t.id)
  INTO v_books_id
  FROM public.tenants t
  WHERE t.id = p_tenant_id;

  IF v_books_id IS NULL THEN
    RAISE EXCEPTION 'Tenant not found';
  END IF;

  IF NOT (
    public.membership_has_module_action(p_tenant_id, 'reporting_treasury', 'view')
    OR public.membership_has_module_action(v_books_id, 'reporting_treasury', 'view')
    OR public.membership_has_module_action(p_tenant_id, 'cashbook', 'view')
    OR public.membership_has_module_action(v_books_id, 'cashbook', 'view')
  ) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;

  WITH receipt_invoice AS (
    SELECT
      ip.payment_id,
      min(ip.global_invoice_id) AS invoice_id
    FROM public.pay_allocations ip
    GROUP BY ip.payment_id
  ),
  receipt_lines AS (
    SELECT
      gp.id AS payment_id,
      gp.id::text || '-' || coalesce(gpi.id::text, 'h') AS line_id,
      coalesce(gpi.amount, gp.amount) AS amount,
      CASE
        WHEN gp.collection_source = 'recipient'::public.collection_source_type THEN 'courier_remittance'
        ELSE 'buyer_receipt'
      END AS source_type,
      gp.id::text AS source_id,
      nullif(trim(gp.note), '') AS label,
      ri.invoice_id,
      gp.created_at,
      coalesce(gpi.payment_method_code, nullif(trim(gp.method::text), ''), 'other') AS method,
      gpi.reference AS instrument_reference,
      gpi.cheque_number,
      bb.name AS bank_name
    FROM public.pays gp
    LEFT JOIN public.pay_instruments gpi ON gpi.payment_id = gp.id
    LEFT JOIN public.bd_banks bb ON bb.id = gpi.bd_bank_id
    LEFT JOIN receipt_invoice ri ON ri.payment_id = gp.id
    WHERE gp.tenant_id = v_books_id
      AND gp.voided_at IS NULL
      AND coalesce(gp.method::text, '') NOT IN ('wallet_credit', 'store_credit')
      AND coalesce(gp.source::text, '') NOT IN ('store_credit', 'ap_payout')
      AND (p_start_date IS NULL OR coalesce(
        gp.payment_date,
        (gp.created_at AT TIME ZONE 'Asia/Dhaka')::date
      ) >= p_start_date)
      AND (p_end_date IS NULL OR coalesce(
        gp.payment_date,
        (gp.created_at AT TIME ZONE 'Asia/Dhaka')::date
      ) <= p_end_date)

    UNION ALL

    SELECT
      py.id AS payment_id,
      'k-' || py.id::text AS line_id,
      py.books_amount AS amount,
      CASE
        WHEN py.kind = 'deposit' THEN 'tenant_deposit'
        ELSE 'buyer_receipt'
      END AS source_type,
      py.id::text AS source_id,
      nullif(trim(coalesce(py.meta->>'note', py.meta->>'label', py.idempotency_key)), '') AS label,
      (
        SELECT min(bs.bill_id)
        FROM money_kernel.bill_settlements bs
        WHERE bs.pays_id = py.id AND bs.tenant_id = py.tenant_id
      ) AS invoice_id,
      py.created_at,
      coalesce(
        nullif(trim(py.meta->>'method'), ''),
        nullif(trim(py.meta->>'method_code'), ''),
        'cash'
      ) AS method,
      NULL::text AS instrument_reference,
      NULL::text AS cheque_number,
      NULL::text AS bank_name
    FROM money_kernel.pays py
    WHERE py.tenant_id = v_books_id
      AND py.status = 'posted'
      AND py.kind IN ('deposit', 'payment')
      AND coalesce(py.meta->>'source', '') NOT IN ('store_credit', 'ap_payout')
      AND coalesce(py.meta->>'method', py.meta->>'method_code', '') NOT IN ('wallet_credit', 'store_credit')
      AND (p_start_date IS NULL OR coalesce(
        py.payment_date,
        (py.created_at AT TIME ZONE 'Asia/Dhaka')::date
      ) >= p_start_date)
      AND (p_end_date IS NULL OR coalesce(
        py.payment_date,
        (py.created_at AT TIME ZONE 'Asia/Dhaka')::date
      ) <= p_end_date)
  ),
  lined AS (
    SELECT DISTINCT ON (line_id)
      line_id AS id,
      amount,
      source_type,
      source_id,
      CASE
        WHEN bank_name IS NOT NULL AND cheque_number IS NOT NULL THEN
          coalesce(label, '') || ' Cheque ' || cheque_number || ' @ ' || bank_name
        WHEN instrument_reference IS NOT NULL THEN coalesce(label, instrument_reference)
        ELSE label
      END AS label,
      invoice_id,
      created_at,
      method
    FROM receipt_lines
    ORDER BY line_id, amount DESC
  )
  SELECT
    coalesce(sum(amount), 0.0000),
    count(*)::integer,
    coalesce(
      (
        SELECT jsonb_agg(jsonb_build_object(
          'method', m.method,
          'amount', m.amt,
          'count', m.cnt
        ) ORDER BY m.amt DESC)
        FROM (
          SELECT method, sum(amount) AS amt, count(*)::integer AS cnt
          FROM lined
          GROUP BY method
        ) m
      ),
      '[]'::jsonb
    ),
    coalesce(
      (
        SELECT jsonb_agg(jsonb_build_object(
          'id', e.id,
          'amount', e.amount,
          'method', e.method,
          'source_type', e.source_type,
          'source_id', e.source_id,
          'label', e.label,
          'invoice_id', e.invoice_id,
          'created_at', e.created_at
        ) ORDER BY e.created_at DESC, e.id DESC)
        FROM lined e
      ),
      '[]'::jsonb
    )
  INTO v_cash_in, v_count, v_by_method, v_entries
  FROM lined;

  RETURN jsonb_build_object(
    'tenant_id', v_books_id,
    'start_date', p_start_date,
    'end_date', p_end_date,
    'cash_in_total', v_cash_in,
    'entry_count', v_count,
    'by_method', v_by_method,
    'entries', v_entries
  );
END;
$$;

ALTER FUNCTION public.get_tenant_cash_in_report(bigint, date, date) OWNER TO postgres;

GRANT ALL ON FUNCTION public.get_tenant_cash_in_report(bigint, date, date) TO anon;
GRANT ALL ON FUNCTION public.get_tenant_cash_in_report(bigint, date, date) TO authenticated;
GRANT ALL ON FUNCTION public.get_tenant_cash_in_report(bigint, date, date) TO service_role;