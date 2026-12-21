-- Migration: Orders Dashboard Summary RPC + Partial Covering Index on shop_orders

CREATE INDEX IF NOT EXISTS idx_shop_orders_tenant_dashboard_status
  ON public.shop_orders (tenant_id, status, shop_type_snapshot)
  WHERE status IN ('submitted', 'countered', 'confirmed', 'priced', 'final_offered');

CREATE OR REPLACE FUNCTION public.rpc_shop_orders_dashboard_summary(
  p_tenant_id bigint
) RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_is_parent    boolean;
  v_tenant_ids   bigint[];
  v_submitted    integer := 0;
  v_countered    integer := 0;
  v_confirmed    integer := 0;
  v_dropship_new integer := 0;
  v_priced       integer := 0;
  v_final_off    integer := 0;
BEGIN
  IF p_tenant_id IS NULL OR NOT public.is_tenant_staff(p_tenant_id) THEN
    RAISE EXCEPTION 'access denied';
  END IF;

  SELECT (t.parent_id IS NULL) INTO v_is_parent
  FROM public.tenants t
  WHERE t.id = p_tenant_id;

  IF coalesce(v_is_parent, false) THEN
    SELECT array_agg(x.id) INTO v_tenant_ids
    FROM (
      SELECT p_tenant_id AS id
      UNION
      SELECT public.list_child_tenant_ids(p_tenant_id)
    ) x;
  ELSE
    v_tenant_ids := ARRAY[p_tenant_id];
  END IF;

  SELECT
    count(*) FILTER (WHERE o.status = 'submitted' AND o.shop_type_snapshot <> 'dropship')::integer,
    count(*) FILTER (WHERE o.status = 'countered')::integer,
    count(*) FILTER (WHERE o.status = 'confirmed' AND o.shop_type_snapshot <> 'dropship')::integer,
    count(*) FILTER (WHERE o.shop_type_snapshot = 'dropship' AND o.status IN ('submitted', 'confirmed'))::integer,
    count(*) FILTER (WHERE o.status = 'priced')::integer,
    count(*) FILTER (WHERE o.status = 'final_offered')::integer
  INTO v_submitted, v_countered, v_confirmed, v_dropship_new, v_priced, v_final_off
  FROM public.shop_orders o
  WHERE o.tenant_id = ANY(v_tenant_ids)
    AND o.status IN ('submitted', 'countered', 'confirmed', 'priced', 'final_offered');

  RETURN jsonb_build_object(
    'submitted',           coalesce(v_submitted, 0),
    'countered',           coalesce(v_countered, 0),
    'confirmed',           coalesce(v_confirmed, 0),
    'dropship_new',        coalesce(v_dropship_new, 0),
    'attention_total',     coalesce(v_submitted, 0) + coalesce(v_countered, 0) + coalesce(v_confirmed, 0) + coalesce(v_dropship_new, 0),
    'priced',              coalesce(v_priced, 0),
    'final_offered',       coalesce(v_final_off, 0),
    'with_customer_total', coalesce(v_priced, 0) + coalesce(v_final_off, 0)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.rpc_shop_orders_dashboard_summary(bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_shop_orders_dashboard_summary(bigint) TO authenticated, service_role;
