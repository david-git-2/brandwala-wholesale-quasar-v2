-- Multi-line deposit batch RPC.

-- Multi-line deposit in one transaction; per-line idempotency keys under a batch key.

CREATE OR REPLACE FUNCTION public.rpc_deposit_batch(
  p_tenant_id           bigint,
  p_profile_id          bigint,
  p_lines               jsonb,
  p_batch_idempotency_key text,
  p_currency_code       text    DEFAULT 'BDT',
  p_pot_id              bigint  DEFAULT NULL,
  p_books_rate          numeric DEFAULT NULL,
  p_location_code       text    DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_ccy text;
  v_loc text;
  v_line_count int;
  v_i int;
  v_line jsonb;
  v_amount numeric(18, 4);
  v_meta jsonb;
  v_line_key text;
  v_res jsonb;
  v_results jsonb := '[]'::jsonb;
  v_last jsonb;
  v_req_hash text;
  v_found int;
  v_pay money_kernel.pays;
  v_balance numeric(18, 4);
BEGIN
  IF p_tenant_id IS NULL OR p_profile_id IS NULL THEN
    RAISE EXCEPTION 'invalid_arguments: tenant_id and profile_id required';
  END IF;
  IF p_batch_idempotency_key IS NULL OR btrim(p_batch_idempotency_key) = '' THEN
    RAISE EXCEPTION 'invalid_arguments: batch idempotency key required';
  END IF;
  IF p_lines IS NULL OR jsonb_typeof(p_lines) <> 'array' OR jsonb_array_length(p_lines) = 0 THEN
    RAISE EXCEPTION 'invalid_arguments: at least one deposit line required';
  END IF;

  v_ccy := upper(btrim(coalesce(p_currency_code, 'BDT')));
  v_loc := coalesce(nullif(btrim(p_location_code), ''), 'main');
  v_line_count := jsonb_array_length(p_lines);

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'deposit');
  PERFORM public.money_kernel_assert_profile_in_tenant(p_tenant_id, p_profile_id);

  v_req_hash := md5(jsonb_build_object(
    'kind', 'deposit_batch',
    'profile_id', p_profile_id,
    'currency_code', v_ccy,
    'pot_id', p_pot_id,
    'books_rate', p_books_rate,
    'location_code', v_loc,
    'lines', p_lines
  )::text);

  SELECT count(*)::int INTO v_found
  FROM money_kernel.pays py
  WHERE py.tenant_id = p_tenant_id
    AND py.status = 'posted'
    AND py.kind = 'deposit'
    AND py.idempotency_key LIKE p_batch_idempotency_key || ':%';

  IF v_found = v_line_count THEN
    FOR v_i IN 0 .. (v_line_count - 1)
    LOOP
      v_line := p_lines -> v_i;
      v_line_key := p_batch_idempotency_key || ':' || v_i::text;
      SELECT * INTO v_pay
      FROM money_kernel.pays
      WHERE tenant_id = p_tenant_id
        AND idempotency_key = v_line_key
        AND status = 'posted';
      IF NOT FOUND THEN
        RAISE EXCEPTION 'deposit_batch_inconsistent: missing line %', v_i;
      END IF;
      v_amount := (v_line ->> 'amount')::numeric(18, 4);
      IF v_pay.amount IS DISTINCT FROM v_amount THEN
        RAISE EXCEPTION 'idempotency_conflict: batch line % amount mismatch', v_i;
      END IF;
      SELECT amount INTO v_balance FROM money_kernel.cash_bundles WHERE id = v_pay.to_cash_bundle_id;
      v_res := jsonb_build_object(
        'pays_id', v_pay.id,
        'kind', 'deposit',
        'pot_id', v_pay.to_cash_bundle_id,
        'cash_bundle_id', v_pay.to_cash_bundle_id,
        'amount', v_pay.amount,
        'currency_code', v_pay.currency_code,
        'books_amount', v_pay.books_amount,
        'balance_after', v_balance,
        'payment_date', v_pay.payment_date,
        'status', v_pay.status,
        'idempotent', true
      );
      v_results := v_results || jsonb_build_array(v_res);
      v_last := v_res;
    END LOOP;
    RETURN jsonb_build_object(
      'deposits', v_results,
      'posted_count', v_line_count,
      'batch_idempotency_key', p_batch_idempotency_key,
      'request_hash', v_req_hash,
      'last_deposit', v_last,
      'idempotent', true
    );
  ELSIF v_found > 0 THEN
    RAISE EXCEPTION
      'deposit_batch_partial: % of % lines posted; cannot continue batch %',
      v_found, v_line_count, p_batch_idempotency_key;
  END IF;

  FOR v_i IN 0 .. (v_line_count - 1)
  LOOP
    v_line := p_lines -> v_i;
    v_amount := (v_line ->> 'amount')::numeric(18, 4);
    IF v_amount IS NULL OR v_amount <= 0 THEN
      RAISE EXCEPTION 'invalid_amount: line % must be > 0', v_i;
    END IF;
    v_meta := coalesce(v_line -> 'meta', '{}'::jsonb);
    v_line_key := p_batch_idempotency_key || ':' || v_i::text;

    v_res := public.rpc_deposit(
      p_tenant_id,
      p_profile_id,
      v_amount,
      v_ccy,
      p_pot_id,
      v_meta,
      v_line_key,
      p_books_rate,
      v_loc
    );
    v_results := v_results || jsonb_build_array(v_res);
    v_last := v_res;
  END LOOP;

  RETURN jsonb_build_object(
    'deposits', v_results,
    'posted_count', v_line_count,
    'batch_idempotency_key', p_batch_idempotency_key,
    'request_hash', v_req_hash,
    'last_deposit', v_last,
    'idempotent', false
  );
END;
$$;

ALTER FUNCTION public.rpc_deposit_batch(
  bigint, bigint, jsonb, text, text, bigint, numeric, text
) OWNER TO postgres;

GRANT EXECUTE ON FUNCTION public.rpc_deposit_batch(
  bigint, bigint, jsonb, text, text, bigint, numeric, text
) TO authenticated, service_role;