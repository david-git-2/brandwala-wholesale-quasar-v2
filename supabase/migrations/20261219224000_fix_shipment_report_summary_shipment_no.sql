-- Fix shipment_no expression in get_shipment_report_summary (global_shipments has no shipment_no column)
CREATE OR REPLACE FUNCTION public.get_shipment_report_summary(
  p_tenant_id bigint,
  p_shipment_id bigint,
  p_force_refresh boolean DEFAULT false
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path TO 'public', 'money_kernel'
AS $$
DECLARE
  v_books_id bigint;
  v_header jsonb;
  v_snap public.global_shipment_report_snapshots;
BEGIN
  IF p_tenant_id IS NULL OR p_shipment_id IS NULL THEN
    RAISE EXCEPTION 'tenant_id and shipment_id are required';
  END IF;

  SELECT coalesce(t.parent_id, t.id)
  INTO v_books_id
  FROM public.tenants t
  WHERE t.id = p_tenant_id;

  IF v_books_id IS NULL THEN
    RAISE EXCEPTION 'Tenant not found';
  END IF;

  IF NOT (
    public.membership_has_module_action(p_tenant_id, 'reporting_treasury', 'view')
    OR public.membership_has_module_action(v_books_id, 'reporting_treasury', 'view')
    OR public.membership_has_module_action(p_tenant_id, 'global_shipment', 'view')
    OR public.membership_has_module_action(v_books_id, 'global_shipment', 'view')
  ) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;

  SELECT jsonb_build_object(
    'shipment_id', s.id,
    'shipment_no', 'SHP-' || lpad(s.id::text, 4, '0'),
    'shipment_name', s.name,
    'type', s.type,
    'status', s.status,
    'vendor_id', s.vendor_id,
    'vendor_name', v.name,
    'flight_boarded_date', s.flight_boarded_date,
    'received_date', s.received_date,
    'closed_at', s.closed_at,
    'is_closed', s.is_closed,
    'created_at', s.created_at,
    'updated_at', s.updated_at,
    'transit_days', CASE
      WHEN s.flight_boarded_date IS NOT NULL AND s.received_date IS NOT NULL
        THEN (s.received_date - s.flight_boarded_date)
      ELSE NULL
    END,
    'days_on_floor', CASE
      WHEN s.received_date IS NOT NULL
        THEN (coalesce(s.closed_at::date, CURRENT_DATE) - s.received_date)
      ELSE NULL
    END
  )
  INTO v_header
  FROM public.global_shipments s
  LEFT JOIN public.vendors v ON v.id = s.vendor_id
  WHERE s.id = p_shipment_id
    AND s.tenant_id = v_books_id;

  IF v_header IS NULL THEN
    RAISE EXCEPTION 'shipment not found';
  END IF;

  SELECT *
  INTO v_snap
  FROM public.global_shipment_report_snapshots
  WHERE shipment_id = p_shipment_id
    AND tenant_id = v_books_id;

  IF v_snap.shipment_id IS NULL OR p_force_refresh IS TRUE THEN
    v_snap := public.recalculate_shipment_report_snapshot(p_tenant_id, p_shipment_id);
  END IF;

  RETURN jsonb_build_object(
    'header', v_header,
    'snapshot', to_jsonb(v_snap)
  );
END;
$$;
