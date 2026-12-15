-- PostgREST sets `request.jwt.claims` (JSONB), not `request.jwt.claim.tenant_id`.
-- Keep `request.jwt.claim.tenant_id` first so local `set_config` overrides and pgTAP tests
-- continue to work, then fall back to `request.jwt.claims` (`tenant_id` or `app_metadata.tenant_id`).

CREATE OR REPLACE FUNCTION public.auth_tenant_id()
RETURNS bigint
LANGUAGE sql
STABLE
SET search_path = public, pg_temp
AS $$
  SELECT COALESCE(
    NULLIF(btrim(current_setting('request.jwt.claim.tenant_id', true)), '')::bigint,
    NULLIF(btrim(NULLIF(current_setting('request.jwt.claims', true), '')::jsonb ->> 'tenant_id'), '')::bigint,
    NULLIF(btrim(NULLIF(current_setting('request.jwt.claims', true), '')::jsonb -> 'app_metadata' ->> 'tenant_id'), '')::bigint
  );
$$;
