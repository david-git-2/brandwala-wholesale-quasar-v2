-- Migration: Unsold Stock Dashboard Summary RPC + Partial Covering Index on global_stocks

CREATE INDEX IF NOT EXISTS idx_global_stocks_tenant_unsold_summary
  ON public.global_stocks (tenant_id, availability, shipment_item_id)
  INCLUDE (quantity)
  WHERE is_archived = false AND quantity > 0;

CREATE OR REPLACE FUNCTION public.rpc_unsold_stock_dashboard_summary(
  p_tenant_id bigint
) RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_books_id       bigint;
  v_available_qty  bigint := 0;
  v_held_qty       bigint := 0;
  v_unsellable_qty bigint := 0;
  v_total_qty      bigint := 0;
  v_total_value    numeric := 0;
BEGIN
  IF p_tenant_id IS NULL THEN
    RAISE EXCEPTION 'access denied';
  END IF;

  v_books_id := public.resolve_books_tenant_id(p_tenant_id);

  IF NOT (
    public.is_superadmin()
    OR public.membership_has_module_action(p_tenant_id, 'global_stock', 'view')
    OR public.membership_has_module_action(v_books_id, 'global_stock', 'view')
  ) THEN
    RAISE EXCEPTION 'access denied';
  END IF;

  SELECT
    COALESCE(sum(gs.quantity) FILTER (WHERE gs.availability = 'sellable'::public.stock_availability), 0)::bigint,
    COALESCE(sum(gs.quantity) FILTER (WHERE gs.availability = 'held'::public.stock_availability), 0)::bigint,
    COALESCE(sum(gs.quantity) FILTER (WHERE gs.availability = 'unsellable'::public.stock_availability), 0)::bigint,
    COALESCE(sum(gs.quantity), 0)::bigint,
    COALESCE(sum(gs.quantity * COALESCE(gsi.landed_cost_bdt, 0)), 0)
  INTO
    v_available_qty,
    v_held_qty,
    v_unsellable_qty,
    v_total_qty,
    v_total_value
  FROM public.global_stocks gs
  LEFT JOIN public.global_shipment_items gsi
    ON gsi.id = gs.shipment_item_id
  WHERE gs.tenant_id = v_books_id
    AND gs.is_archived = false
    AND gs.quantity > 0;

  RETURN jsonb_build_object(
    'available_qty',   COALESCE(v_available_qty, 0),
    'held_qty',        COALESCE(v_held_qty, 0),
    'unsellable_qty',  COALESCE(v_unsellable_qty, 0),
    'total_qty',       COALESCE(v_total_qty, 0),
    'total_value_bdt', round(COALESCE(v_total_value, 0), 2)
  );
END;
$$;

ALTER FUNCTION public.rpc_unsold_stock_dashboard_summary(bigint) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.rpc_unsold_stock_dashboard_summary(bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_unsold_stock_dashboard_summary(bigint) TO authenticated, service_role;
