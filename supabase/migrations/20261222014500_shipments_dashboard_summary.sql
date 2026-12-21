-- Migration: Shipments Dashboard Summary RPC + Partial Covering Index on global_shipments

CREATE INDEX IF NOT EXISTS idx_global_shipments_tenant_active_status
  ON public.global_shipments (tenant_id, status)
  WHERE is_archived = false AND status IN ('draft', 'in_transit');

CREATE OR REPLACE FUNCTION public.rpc_shipments_dashboard_summary(
  p_tenant_id bigint
) RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_books_id   bigint;
  v_draft      integer := 0;
  v_in_transit integer := 0;
BEGIN
  IF p_tenant_id IS NULL THEN
    RAISE EXCEPTION 'access denied';
  END IF;

  v_books_id := public.resolve_books_tenant_id(p_tenant_id);

  IF NOT (
    public.is_superadmin()
    OR public.membership_has_module_action(p_tenant_id, 'global_shipment', 'view')
    OR public.membership_has_module_action(v_books_id, 'global_shipment', 'view')
  ) THEN
    RAISE EXCEPTION 'access denied';
  END IF;

  SELECT
    count(*) FILTER (WHERE s.status = 'draft')::integer,
    count(*) FILTER (WHERE s.status = 'in_transit')::integer
  INTO v_draft, v_in_transit
  FROM public.global_shipments s
  WHERE s.tenant_id = v_books_id
    AND s.is_archived = false
    AND s.status IN ('draft', 'in_transit');

  RETURN jsonb_build_object(
    'draft',      coalesce(v_draft, 0),
    'in_transit', coalesce(v_in_transit, 0),
    'total',      coalesce(v_draft, 0) + coalesce(v_in_transit, 0)
  );
END;
$$;

ALTER FUNCTION public.rpc_shipments_dashboard_summary(bigint) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.rpc_shipments_dashboard_summary(bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_shipments_dashboard_summary(bigint) TO authenticated, service_role;
