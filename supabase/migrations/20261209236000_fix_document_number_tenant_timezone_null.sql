-- Ensure _document_number_tenant_timezone never returns NULL when the tenant
-- row is not found or not yet visible in the caller's STABLE snapshot.

CREATE OR REPLACE FUNCTION public._document_number_tenant_timezone(
  p_tenant_id bigint,
  p_fallback text DEFAULT 'UTC'::text
) RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public'
AS $$
  SELECT COALESCE(
    (
      SELECT NULLIF(btrim(t.preference->>'timezone'), '')
      FROM public.tenants t
      WHERE t.id = p_tenant_id
    ),
    NULLIF(btrim(p_fallback), ''),
    'UTC'::text
  );
$$;
