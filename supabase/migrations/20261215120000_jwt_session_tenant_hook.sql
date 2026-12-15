-- Mint top-level `tenant_id` claim into Supabase Auth JWTs via custom_access_token_hook
-- and allow authenticated users to switch their active session tenant via set_session_tenant.

CREATE OR REPLACE FUNCTION public.custom_access_token_hook(event jsonb)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
  v_user_id             uuid;
  v_claims              jsonb;
  v_email               text;
  v_is_superadmin       boolean := false;
  v_requested_raw       text;
  v_requested_tenant_id bigint;
  v_tenant_id           bigint;
BEGIN
  v_user_id := NULLIF(btrim(COALESCE(event->>'user_id', '')), '')::uuid;
  v_claims  := COALESCE(event->'claims', '{}'::jsonb);
  v_email   := lower(btrim(COALESCE(v_claims->>'email', '')));

  IF v_email = '' AND v_user_id IS NOT NULL THEN
    SELECT lower(btrim(COALESCE(u.email, '')))
      INTO v_email
      FROM auth.users u
     WHERE u.id = v_user_id;
  END IF;

  IF v_email IS NULL OR v_email = '' THEN
    RETURN jsonb_build_object('claims', v_claims);
  END IF;

  SELECT EXISTS (
    SELECT 1
      FROM public.memberships m
     WHERE lower(btrim(m.email)) = v_email
       AND m.role = 'superadmin'::public.app_role
       AND m.is_active = true
       AND m.tenant_id IS NULL
  ) INTO v_is_superadmin;

  v_requested_raw := btrim(COALESCE(v_claims->'app_metadata'->>'tenant_id', ''));
  IF v_requested_raw ~ '^[0-9]+$' THEN
    v_requested_tenant_id := v_requested_raw::bigint;
  END IF;

  IF v_requested_tenant_id IS NOT NULL THEN
    IF EXISTS (
      SELECT 1
        FROM public.tenants t
       WHERE t.id = v_requested_tenant_id
         AND t.is_active = true
         AND (
           v_is_superadmin
           OR EXISTS (
             SELECT 1
               FROM public.memberships m
              WHERE lower(btrim(m.email)) = v_email
                AND m.is_active = true
                AND (
                  m.tenant_id = t.id
                  OR (
                    m.role = 'owner'::public.app_role
                    AND m.tenant_id = public.resolve_books_tenant_id(t.id)
                  )
                )
           )
         )
    ) THEN
      v_tenant_id := v_requested_tenant_id;
    END IF;
  END IF;

  IF v_tenant_id IS NULL THEN
    SELECT m.tenant_id
      INTO v_tenant_id
      FROM public.memberships m
      JOIN public.tenants t ON t.id = m.tenant_id
     WHERE lower(btrim(m.email)) = v_email
       AND m.is_active = true
       AND m.tenant_id IS NOT NULL
       AND t.is_active = true
     ORDER BY (t.parent_id IS NOT NULL) ASC, m.id ASC
     LIMIT 1;
  END IF;

  IF v_tenant_id IS NULL AND v_is_superadmin THEN
    SELECT t.id
      INTO v_tenant_id
      FROM public.tenants t
     WHERE t.is_active = true
     ORDER BY (t.parent_id IS NOT NULL) ASC, t.id ASC
     LIMIT 1;
  END IF;

  IF v_tenant_id IS NOT NULL THEN
    v_claims := jsonb_set(v_claims, '{tenant_id}', to_jsonb(v_tenant_id), true);
  END IF;

  RETURN jsonb_build_object('claims', v_claims);
END;
$$;

GRANT USAGE ON SCHEMA public TO supabase_auth_admin;
REVOKE ALL ON FUNCTION public.custom_access_token_hook(jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.custom_access_token_hook(jsonb) TO supabase_auth_admin;

CREATE OR REPLACE FUNCTION public.set_session_tenant(
  p_tenant_id bigint
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'access_denied: not_authenticated';
  END IF;

  IF p_tenant_id IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.tenants t WHERE t.id = p_tenant_id AND t.is_active = true
  ) THEN
    RAISE EXCEPTION 'invalid_arguments: active tenant % not found', p_tenant_id;
  END IF;

  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  UPDATE auth.users
     SET raw_app_meta_data = COALESCE(raw_app_meta_data, '{}'::jsonb)
                           || jsonb_build_object('tenant_id', p_tenant_id),
         updated_at = now()
   WHERE id = v_uid;

  RETURN jsonb_build_object('tenant_id', p_tenant_id);
END;
$$;

REVOKE ALL ON FUNCTION public.set_session_tenant(bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_session_tenant(bigint) TO authenticated, service_role;
