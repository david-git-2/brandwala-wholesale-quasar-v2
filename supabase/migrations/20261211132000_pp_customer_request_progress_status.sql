-- Add derived progress_status, line_summary, and qty_summary to list_pp_purchase_requests_for_customer
-- so customers can see item fulfillment progress at the request-file level while preserving req.status ('draft' | 'requested').

CREATE OR REPLACE FUNCTION "public"."list_pp_purchase_requests_for_customer"("p_tenant_id" bigint)
RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_group_id bigint;
BEGIN
  SELECT r.people_group_id INTO v_group_id
  FROM public._pp_resolve_proxy_customer_member(p_tenant_id) r
  LIMIT 1;

  IF v_group_id IS NULL THEN
    RAISE EXCEPTION 'Proxy customer membership required' USING ERRCODE = '42501';
  END IF;

  RETURN (
    SELECT COALESCE(
      jsonb_agg(
        jsonb_build_object(
          'id', req.id,
          'request_number', req.request_number,
          'status', req.status,
          'progress_status', CASE
            WHEN req.status = 'draft' THEN 'draft'
            WHEN COALESCE(agg.line_count, 0) = 0 THEN 'requested'
            WHEN agg.cancelled_count = agg.line_count THEN 'cancelled'
            WHEN (agg.done_count + agg.cancelled_count) = agg.line_count AND agg.done_count > 0 THEN 'done'
            WHEN agg.processing_count > 0 OR agg.done_count > 0 OR agg.cancelled_count > 0 THEN 'processing'
            ELSE 'requested'
          END,
          'created_at', req.created_at,
          'updated_at', req.updated_at,
          'line_count', COALESCE(agg.line_count, 0),
          'line_summary', jsonb_build_object(
            'requested', COALESCE(agg.requested_count, 0),
            'processing', COALESCE(agg.processing_count, 0),
            'done', COALESCE(agg.done_count, 0),
            'cancelled', COALESCE(agg.cancelled_count, 0)
          ),
          'qty_summary', jsonb_build_object(
            'needed', COALESCE(agg.needed_qty, 0),
            'placed', COALESCE(agg.placed_qty, 0),
            'local_warehouse', COALESCE(agg.local_warehouse_qty, 0),
            'delivered', COALESCE(agg.delivered_qty, 0),
            'cancelled', COALESCE(agg.cancelled_qty, 0)
          )
        )
        ORDER BY req.created_at DESC, req.id DESC
      ),
      '[]'::jsonb
    )
    FROM public.pp_purchase_requests req
    LEFT JOIN LATERAL (
      SELECT
        count(*)::bigint AS line_count,
        count(*) FILTER (WHERE l.status IN ('draft', 'requested'))::bigint AS requested_count,
        count(*) FILTER (WHERE l.status = 'processing')::bigint AS processing_count,
        count(*) FILTER (WHERE l.status = 'done')::bigint AS done_count,
        count(*) FILTER (WHERE l.status = 'cancelled')::bigint AS cancelled_count,
        COALESCE(SUM(l.needed_qty), 0) AS needed_qty,
        COALESCE(SUM(COALESCE(l.placed_qty, 0)), 0) AS placed_qty,
        COALESCE(SUM(l.local_warehouse_qty), 0) AS local_warehouse_qty,
        COALESCE(SUM(l.delivered_qty), 0) AS delivered_qty,
        COALESCE(SUM(l.cancelled_qty), 0) AS cancelled_qty
      FROM public.pp_order_lines l
      WHERE l.tenant_id = p_tenant_id
        AND l.purchase_request_id = req.id
        AND l.deleted_at IS NULL
    ) agg ON true
    WHERE req.tenant_id = p_tenant_id
      AND req.people_group_id = v_group_id
      AND req.deleted_at IS NULL
  );
END;
$$;
