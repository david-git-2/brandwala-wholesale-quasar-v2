-- Migration: Restrict rpc_shop_orders_dashboard_summary by_vendor to confirmed status only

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
  v_books_id     bigint;
  v_submitted    integer := 0;
  v_countered    integer := 0;
  v_confirmed    integer := 0;
  v_priced       integer := 0;
  v_final_off    integer := 0;
  v_by_vendor    jsonb := '[]'::jsonb;
BEGIN
  IF p_tenant_id IS NULL OR NOT public.is_tenant_staff(p_tenant_id) THEN
    RAISE EXCEPTION 'access denied';
  END IF;

  SELECT (t.parent_id IS NULL) INTO v_is_parent
  FROM public.tenants t
  WHERE t.id = p_tenant_id;

  IF coalesce(v_is_parent, false) THEN
    v_books_id := p_tenant_id;
    SELECT array_agg(x.id) INTO v_tenant_ids
    FROM (
      SELECT p_tenant_id AS id
      UNION
      SELECT public.list_child_tenant_ids(p_tenant_id)
    ) x;
  ELSE
    v_books_id := public.resolve_books_tenant_id(p_tenant_id);
    v_tenant_ids := ARRAY[p_tenant_id];
  END IF;

  WITH filtered AS (
    SELECT
      o.status,
      s.vendor_code AS shop_vendor_code,
      coalesce(v.name, s.vendor_code, 'Multi-vendor / Other') AS vendor_name
    FROM public.shop_orders o
    JOIN public.shops s ON s.id = o.shop_id
    LEFT JOIN public.vendors v
      ON v.code = s.vendor_code
     AND v.tenant_id = v_books_id
    WHERE o.tenant_id = ANY(v_tenant_ids)
      AND o.shop_type_snapshot <> 'dropship'
      AND o.status IN ('submitted', 'countered', 'confirmed', 'priced', 'final_offered')
  ),
  totals AS (
    SELECT
      count(*) FILTER (WHERE status = 'submitted')::integer     AS submitted,
      count(*) FILTER (WHERE status = 'countered')::integer     AS countered,
      count(*) FILTER (WHERE status = 'confirmed')::integer     AS confirmed,
      count(*) FILTER (WHERE status = 'priced')::integer        AS priced,
      count(*) FILTER (WHERE status = 'final_offered')::integer AS final_offered
    FROM filtered
  ),
  vendor_rows AS (
    SELECT
      shop_vendor_code AS vendor_code,
      vendor_name,
      count(*)::integer AS confirmed
    FROM filtered
    WHERE status = 'confirmed'
    GROUP BY shop_vendor_code, vendor_name
  )
  SELECT
    t.submitted,
    t.countered,
    t.confirmed,
    t.priced,
    t.final_offered,
    coalesce(
      (
        SELECT jsonb_agg(
          jsonb_build_object(
            'vendor_code', vr.vendor_code,
            'vendor_name', vr.vendor_name,
            'confirmed', vr.confirmed
          )
          ORDER BY vr.confirmed DESC, vr.vendor_name ASC
        )
        FROM vendor_rows vr
      ),
      '[]'::jsonb
    )
  INTO v_submitted, v_countered, v_confirmed, v_priced, v_final_off, v_by_vendor
  FROM totals t;

  RETURN jsonb_build_object(
    'submitted',           coalesce(v_submitted, 0),
    'countered',           coalesce(v_countered, 0),
    'confirmed',           coalesce(v_confirmed, 0),
    'attention_total',     coalesce(v_submitted, 0) + coalesce(v_countered, 0) + coalesce(v_confirmed, 0),
    'priced',              coalesce(v_priced, 0),
    'final_offered',       coalesce(v_final_off, 0),
    'with_customer_total', coalesce(v_priced, 0) + coalesce(v_final_off, 0),
    'by_vendor',           v_by_vendor
  );
END;
$$;
