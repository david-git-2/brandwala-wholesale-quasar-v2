BEGIN;

SELECT plan(10);

-- 1. rpc_problem_json returns RFC 9457 + uniform contract for VALIDATION_FAILED
SELECT is(
  public.rpc_problem_json(
    'VALIDATION_FAILED',
    'Amount must be positive',
    jsonb_build_object('field', 'amount', 'min', 0)
  ),
  jsonb_build_object(
    'success', false,
    'type', 'urn:tradeflow:problem:validation-failed',
    'title', 'Validation failed',
    'status', 400,
    'detail', 'Amount must be positive',
    'code', 'VALIDATION_FAILED',
    'message', 'Amount must be positive',
    'details', jsonb_build_object('field', 'amount', 'min', 0),
    'error', 'Amount must be positive'
  ),
  'rpc_problem_json builds RFC 9457 + uniform envelope for VALIDATION_FAILED'
);

-- 2. rpc_problem_json maps IDEMPOTENCY_CONFLICT to 409
SELECT is(
  (public.rpc_problem_json('IDEMPOTENCY_CONFLICT', 'Duplicate payment key', jsonb_build_object('idempotency_key', 'pay-123'))->>'status')::int,
  409,
  'IDEMPOTENCY_CONFLICT maps to HTTP 409'
);

-- 3. rpc_problem_json maps PERMISSION_DENIED to 403
SELECT is(
  (public.rpc_problem_json('PERMISSION_DENIED', 'Access denied for tenant 7')->>'status')::int,
  403,
  'PERMISSION_DENIED maps to HTTP 403'
);

-- 4. rpc_problem_json falls back to INTERNAL_ERROR for unknown codes
SELECT is(
  public.rpc_problem_json('UNKNOWN_CODE', 'Boom')->>'code',
  'INTERNAL_ERROR',
  'Unknown codes normalize to INTERNAL_ERROR'
);

-- 5. raise_rpc_problem raises 22023 for VALIDATION_FAILED
SELECT throws_ok(
  $$SELECT public.raise_rpc_problem('VALIDATION_FAILED', 'Invalid currency code', '{"field":"currency_code"}'::jsonb)$$,
  '22023',
  'Invalid currency code',
  'raise_rpc_problem(VALIDATION_FAILED) raises SQLSTATE 22023'
);

-- 6. raise_rpc_problem raises 42501 for PERMISSION_DENIED
SELECT throws_ok(
  $$SELECT public.raise_rpc_problem('PERMISSION_DENIED', 'Not allowed for tenant 42', '{"tenant_id":42}'::jsonb)$$,
  '42501',
  'Not allowed for tenant 42',
  'raise_rpc_problem(PERMISSION_DENIED) raises SQLSTATE 42501'
);

-- 7. raise_rpc_problem raises 23505 for IDEMPOTENCY_CONFLICT
SELECT throws_ok(
  $$SELECT public.raise_rpc_problem('IDEMPOTENCY_CONFLICT', 'Request already processed', '{"idempotency_key":"k1"}'::jsonb)$$,
  '23505',
  'Request already processed',
  'raise_rpc_problem(IDEMPOTENCY_CONFLICT) raises SQLSTATE 23505'
);

-- 8. raise_rpc_problem raises P0002 for NOT_FOUND
SELECT throws_ok(
  $$SELECT public.raise_rpc_problem('NOT_FOUND', 'Bill not found', '{"bill_id":99}'::jsonb)$$,
  'P0002',
  'Bill not found',
  'raise_rpc_problem(NOT_FOUND) raises SQLSTATE P0002'
);

-- 9 & 10. raise_rpc_problem populates PG_EXCEPTION_DETAIL (RFC 9457 JSON) and PG_EXCEPTION_HINT (canonical code)
CREATE TEMP TABLE _captured_rpc_problem (
  err_sqlstate text,
  err_detail jsonb,
  err_hint text
);

DO $$
DECLARE
  v_state text;
  v_detail text;
  v_hint text;
BEGIN
  PERFORM public.raise_rpc_problem(
    'IDEMPOTENCY_CONFLICT',
    'Duplicate key pay-99',
    jsonb_build_object('idempotency_key', 'pay-99', 'entity', 'pays')
  );
EXCEPTION WHEN OTHERS THEN
  GET STACKED DIAGNOSTICS
    v_state = RETURNED_SQLSTATE,
    v_detail = PG_EXCEPTION_DETAIL,
    v_hint = PG_EXCEPTION_HINT;
  INSERT INTO _captured_rpc_problem VALUES (v_state, v_detail::jsonb, v_hint);
END;
$$;

SELECT is(
  (SELECT err_hint FROM _captured_rpc_problem),
  'IDEMPOTENCY_CONFLICT',
  'raise_rpc_problem sets PG_EXCEPTION_HINT to canonical error code'
);

SELECT is(
  (SELECT err_detail FROM _captured_rpc_problem),
  jsonb_build_object(
    'type', 'urn:tradeflow:problem:idempotency-conflict',
    'title', 'Idempotency conflict',
    'status', 409,
    'detail', 'Duplicate key pay-99',
    'code', 'IDEMPOTENCY_CONFLICT',
    'message', 'Duplicate key pay-99',
    'details', jsonb_build_object('idempotency_key', 'pay-99', 'entity', 'pays')
  ),
  'raise_rpc_problem sets PG_EXCEPTION_DETAIL to RFC 9457 + uniform contract JSON'
);

SELECT * FROM finish();
ROLLBACK;
