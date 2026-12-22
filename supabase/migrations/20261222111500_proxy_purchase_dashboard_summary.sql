-- Migration: Proxy Purchase Dashboard Summary RPC + Partial Covering Index on pp_order_lines

CREATE INDEX IF NOT EXISTS idx_pp_order_lines_tenant_active_dashboard
  ON public.pp_order_lines (tenant_id, placement_status)
  WHERE deleted_at IS NULL
    AND placement_status IN (
      'none', 'draft', 'requested', 'processing', 'added_to_cart',
      'order_placed', 'cargo_warehouse', 'in_flight'
    );

CREATE OR REPLACE FUNCTION public.rpc_proxy_purchase_dashboard_summary(
  p_tenant_id bigint
) RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_requests  integer := 0;
  v_in_flight integer := 0;
BEGIN
  IF p_tenant_id IS NULL THEN
    RAISE EXCEPTION 'access denied';
  END IF;

  IF NOT (
    public.is_superadmin()
    OR public.membership_has_module_action(p_tenant_id, 'proxy_purchase', 'view')
  ) THEN
    RAISE EXCEPTION 'access denied';
  END IF;

  SELECT
    count(*) FILTER (
      WHERE l.placement_status IN ('none', 'draft', 'requested', 'processing', 'added_to_cart')
    )::integer,
    count(*) FILTER (
      WHERE l.placement_status IN ('order_placed', 'cargo_warehouse', 'in_flight')
    )::integer
  INTO v_requests, v_in_flight
  FROM public.pp_order_lines l
  WHERE l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
    AND l.placement_status IN (
      'none', 'draft', 'requested', 'processing', 'added_to_cart',
      'order_placed', 'cargo_warehouse', 'in_flight'
    );

  RETURN jsonb_build_object(
    'requests',  COALESCE(v_requests, 0),
    'in_flight', COALESCE(v_in_flight, 0),
    'total',     COALESCE(v_requests, 0) + COALESCE(v_in_flight, 0)
  );
END;
$$;

ALTER FUNCTION public.rpc_proxy_purchase_dashboard_summary(bigint) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.rpc_proxy_purchase_dashboard_summary(bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_proxy_purchase_dashboard_summary(bigint) TO authenticated, service_role;
