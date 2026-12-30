-- 2.1 RFC 9457 (Problem Details) / Uniform RPC Error Contract
-- Standardizes Postgres RPC error shapes (code, message, details) alongside
-- RFC 9457 fields (type, title, status, detail) for idempotency conflicts,
-- validation failures, RLS/permission errors, and not-found/conflict states.

CREATE OR REPLACE FUNCTION public._rpc_problem_meta(
  p_code text,
  OUT code text,
  OUT sqlstate text,
  OUT status integer,
  OUT slug text,
  OUT title text
)
RETURNS record
LANGUAGE plpgsql
IMMUTABLE
SET search_path = ''
AS $$
DECLARE
  v_norm text := upper(btrim(coalesce(p_code, '')));
BEGIN
  CASE v_norm
    WHEN 'VALIDATION_FAILED' THEN
      code := 'VALIDATION_FAILED';
      sqlstate := '22023';
      status := 400;
      slug := 'validation-failed';
      title := 'Validation failed';
    WHEN 'PERMISSION_DENIED' THEN
      code := 'PERMISSION_DENIED';
      sqlstate := '42501';
      status := 403;
      slug := 'permission-denied';
      title := 'Permission denied';
    WHEN 'UNAUTHORIZED' THEN
      code := 'UNAUTHORIZED';
      sqlstate := '28000';
      status := 401;
      slug := 'unauthorized';
      title := 'Authentication required';
    WHEN 'IDEMPOTENCY_CONFLICT' THEN
      code := 'IDEMPOTENCY_CONFLICT';
      sqlstate := '23505';
      status := 409;
      slug := 'idempotency-conflict';
      title := 'Idempotency conflict';
    WHEN 'CONFLICT' THEN
      code := 'CONFLICT';
      sqlstate := '23505';
      status := 409;
      slug := 'conflict';
      title := 'Resource conflict';
    WHEN 'FOREIGN_KEY_VIOLATION' THEN
      code := 'FOREIGN_KEY_VIOLATION';
      sqlstate := '23503';
      status := 409;
      slug := 'foreign-key-violation';
      title := 'Reference conflict';
    WHEN 'NOT_FOUND' THEN
      code := 'NOT_FOUND';
      sqlstate := 'P0002';
      status := 404;
      slug := 'not-found';
      title := 'Resource not found';
    WHEN 'SERVICE_UNAVAILABLE' THEN
      code := 'SERVICE_UNAVAILABLE';
      sqlstate := '53300';
      status := 503;
      slug := 'service-unavailable';
      title := 'Service unavailable';
    ELSE
      code := 'INTERNAL_ERROR';
      sqlstate := 'XX000';
      status := 500;
      slug := 'internal-error';
      title := 'Internal server error';
  END CASE;
END;
$$;

CREATE OR REPLACE FUNCTION public.rpc_problem_json(
  p_code text,
  p_message text,
  p_details jsonb DEFAULT '{}'::jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
IMMUTABLE
SET search_path = ''
AS $$
DECLARE
  v_meta record;
  v_message text;
  v_details jsonb;
BEGIN
  SELECT * INTO v_meta FROM public._rpc_problem_meta(p_code);
  v_message := coalesce(nullif(btrim(p_message), ''), v_meta.title);
  v_details := CASE
    WHEN p_details IS NULL OR jsonb_typeof(p_details) <> 'object' THEN '{}'::jsonb
    ELSE p_details
  END;

  RETURN jsonb_build_object(
    'success', false,
    'type', 'urn:tradeflow:problem:' || v_meta.slug,
    'title', v_meta.title,
    'status', v_meta.status,
    'detail', v_message,
    'code', v_meta.code,
    'message', v_message,
    'details', v_details,
    'error', v_message
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.raise_rpc_problem(
  p_code text,
  p_message text,
  p_details jsonb DEFAULT '{}'::jsonb
)
RETURNS void
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_meta record;
  v_message text;
  v_details jsonb;
  v_problem jsonb;
BEGIN
  SELECT * INTO v_meta FROM public._rpc_problem_meta(p_code);
  v_message := coalesce(nullif(btrim(p_message), ''), v_meta.title);
  v_details := CASE
    WHEN p_details IS NULL OR jsonb_typeof(p_details) <> 'object' THEN '{}'::jsonb
    ELSE p_details
  END;

  v_problem := jsonb_build_object(
    'type', 'urn:tradeflow:problem:' || v_meta.slug,
    'title', v_meta.title,
    'status', v_meta.status,
    'detail', v_message,
    'code', v_meta.code,
    'message', v_message,
    'details', v_details
  );

  RAISE EXCEPTION '%', v_message
    USING ERRCODE = v_meta.sqlstate,
          DETAIL = v_problem::text,
          HINT = v_meta.code;
END;
$$;

REVOKE ALL ON FUNCTION public._rpc_problem_meta(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public._rpc_problem_meta(text) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.rpc_problem_json(text, text, jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.rpc_problem_json(text, text, jsonb) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.raise_rpc_problem(text, text, jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.raise_rpc_problem(text, text, jsonb) TO authenticated, service_role;
