-- Include full enriched fields (purchase_batches, uk_ready_qty, bills, group names, etc.)
-- in _pp_order_lines_by_ids_json so cache updates preserve order and parcel details.

CREATE OR REPLACE FUNCTION public._pp_order_lines_by_ids_json(
  p_tenant_id bigint,
  p_line_ids bigint[]
) RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO public
AS $$
  SELECT COALESCE(
    jsonb_agg(
      public._pp_order_line_to_json(l, ship.shipment_id, ship.shipment_status)
      || jsonb_build_object(
        'customer_group_name', cg.name,
        'supplier_group_name', sg.name,
        'request_number', req.request_number,
        'request_bucket_instructions', req.bucket_instructions,
        'invoice_no', b.invoice_no,
        'ar_invoice_no', arb.invoice_no,
        'ap_bills', public._pp_order_line_linked_bills_json(p_tenant_id, l.id, 'proxy_purchase_ap'),
        'ar_bills', public._pp_order_line_linked_bills_json(p_tenant_id, l.id, 'proxy_purchase_ar'),
        'shipment_allocations', public._pp_order_line_shipments_json(p_tenant_id, l.id),
        'shipped_qty', public._pp_order_line_shipped_qty(p_tenant_id, l.id),
        'uk_ready_qty', public._pp_order_line_uk_ready_qty(p_tenant_id, l.id),
        'ap_billed_qty', public._pp_order_line_billed_qty(p_tenant_id, l.id, 'proxy_purchase_ap'),
        'ar_billed_qty', public._pp_order_line_billed_qty(p_tenant_id, l.id, 'proxy_purchase_ar'),
        'purchase_batches', public._pp_order_line_purchase_batches_json(p_tenant_id, l.id)
      )
    ),
    '[]'::jsonb
  )
  FROM public.pp_order_lines l
  LEFT JOIN LATERAL (
    SELECT s.id AS shipment_id, s.status::text AS shipment_status
    FROM public.pp_shipment_line sl
    INNER JOIN public.pp_shipment s
      ON s.id = sl.shipment_id
      AND s.tenant_id = l.tenant_id
      AND s.deleted_at IS NULL
    WHERE sl.tenant_id = l.tenant_id
      AND sl.order_line_id = l.id
      AND sl.deleted_at IS NULL
    ORDER BY s.created_at DESC, s.id DESC
    LIMIT 1
  ) ship ON true
  LEFT JOIN public.pp_people_group cg ON cg.id = l.pp_customer_group_id AND cg.deleted_at IS NULL
  LEFT JOIN public.pp_people_group sg ON sg.id = l.pp_supplier_group_id AND sg.deleted_at IS NULL
  LEFT JOIN public.pp_purchase_requests req
    ON req.id = l.purchase_request_id
    AND req.tenant_id = p_tenant_id
    AND req.deleted_at IS NULL
  LEFT JOIN money_kernel.bills b
    ON b.id = l.bill_id
    AND b.tenant_id = p_tenant_id
  LEFT JOIN money_kernel.bills arb
    ON arb.id = l.ar_bill_id
    AND arb.tenant_id = p_tenant_id
  WHERE l.tenant_id = p_tenant_id
    AND l.id = ANY(COALESCE(p_line_ids, ARRAY[]::bigint[]))
    AND l.deleted_at IS NULL;
$$;
