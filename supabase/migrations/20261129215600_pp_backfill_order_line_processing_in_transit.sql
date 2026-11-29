-- Restore order lines to processing when they were prematurely marked
-- order_placed/delivered while still on non-delivered shipments.

UPDATE public.pp_order_lines l
SET placement_status = 'processing',
    status = 'processing',
    updated_at = now()
WHERE l.deleted_at IS NULL
  AND l.placement_status IN ('order_placed', 'delivered')
  AND EXISTS (
    SELECT 1
    FROM public.pp_shipment_line sl
    INNER JOIN public.pp_shipment s
      ON s.id = sl.shipment_id
      AND s.tenant_id = l.tenant_id
      AND s.deleted_at IS NULL
      AND s.status <> 'cancelled'
      AND s.status <> 'delivered'
    WHERE sl.tenant_id = l.tenant_id
      AND sl.order_line_id = l.id
      AND sl.deleted_at IS NULL
  );
