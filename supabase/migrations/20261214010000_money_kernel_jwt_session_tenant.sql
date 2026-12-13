-- Task #125: kernel writes/reads require RPC tenant books id to match JWT session tenant.

CREATE OR REPLACE FUNCTION money_kernel.assert_jwt_session_books_tenant(
  p_tenant_id bigint
) RETURNS void
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_session_tenant bigint;
BEGIN
  v_session_tenant := public.auth_tenant_id();
  IF v_session_tenant IS NULL THEN
    RAISE EXCEPTION 'access_denied: session tenant required';
  END IF;

  IF public.resolve_books_tenant_id(p_tenant_id)
     IS DISTINCT FROM public.resolve_books_tenant_id(v_session_tenant) THEN
    RAISE EXCEPTION 'access_denied: session tenant mismatch';
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.assert_kernel_money_access(
  p_tenant_id   bigint,
  p_action      text DEFAULT 'pay',
  p_profile_id  bigint DEFAULT NULL
) RETURNS void
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF p_tenant_id IS NULL OR p_action IS NULL THEN
    RAISE EXCEPTION 'access_denied: invalid_arguments';
  END IF;

  IF v_uid IS NULL THEN
    IF current_setting('request.jwt.claim.role', true) = 'service_role' THEN
      RETURN;
    END IF;
    RAISE EXCEPTION 'access_denied: not_authenticated';
  END IF;

  PERFORM money_kernel.assert_jwt_session_books_tenant(p_tenant_id);

  IF NOT money_kernel.membership_has_money_action(v_uid, p_tenant_id, p_action) THEN
    RAISE EXCEPTION 'access_denied: tenant % action %', p_tenant_id, p_action;
  END IF;

  IF p_profile_id IS NOT NULL
     AND p_action IN ('withdraw', 'transfer', 'pay')
     AND NOT money_kernel.profile_spend_allowed(v_uid, p_tenant_id, p_profile_id) THEN
    RAISE EXCEPTION 'access_denied: profile %', p_profile_id;
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION money_kernel.assert_kernel_money_read(
  p_tenant_id bigint
) RETURNS void
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF p_tenant_id IS NULL THEN
    RAISE EXCEPTION 'access_denied: invalid_arguments';
  END IF;
  IF v_uid IS NULL THEN
    IF current_setting('request.jwt.claim.role', true) = 'service_role' THEN
      RETURN;
    END IF;
    RAISE EXCEPTION 'access_denied: not_authenticated';
  END IF;
  PERFORM money_kernel.assert_jwt_session_books_tenant(p_tenant_id);
  IF money_kernel.can_read_money_kernel(p_tenant_id) THEN
    RETURN;
  END IF;
  RAISE EXCEPTION 'access_denied: tenant %', p_tenant_id;
END;
$$;