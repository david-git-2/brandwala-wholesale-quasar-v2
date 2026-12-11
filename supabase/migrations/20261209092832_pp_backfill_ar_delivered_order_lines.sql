-- Backfill pp_order_lines when AR bill meta is delivered but lines stayed at order_placed
-- (older mark_pp_ar_bill_delivered only handled source_entity = public.pp_order_lines).

WITH bill_line_qty AS (
  SELECT
    bl.tenant_id,
    COALESCE(
      NULLIF(bl.meta->>'pp_order_line_id', '')::bigint,
      sl.order_line_id,
      CASE
        WHEN bl.source_entity = 'public.pp_order_lines'
          THEN NULLIF(bl.source_id, '')::bigint
        ELSE NULL
      END
    ) AS order_line_id,
    SUM(GREATEST(0, COALESCE(bl.quantity, 0))) AS add_qty
  FROM money_kernel.bill_lines bl
  INNER JOIN money_kernel.bills b
    ON b.id = bl.bill_id
    AND b.tenant_id = bl.tenant_id
    AND b.kind = 'proxy_purchase_ar'
    AND b.status NOT IN ('draft', 'voided')
    AND lower(btrim(COALESCE(b.meta->>'fulfillment_status', ''))) = 'delivered'
  LEFT JOIN public.pp_shipment_line sl
    ON bl.source_entity = 'public.pp_shipment_line'
    AND sl.id::text = bl.source_id
    AND sl.tenant_id = bl.tenant_id
    AND sl.deleted_at IS NULL
  WHERE bl.source_entity IN ('public.pp_shipment_line', 'public.pp_order_lines')
  GROUP BY bl.tenant_id, 2
),
agg AS (
  SELECT tenant_id, order_line_id, SUM(add_qty) AS add_qty
  FROM bill_line_qty
  WHERE order_line_id IS NOT NULL AND add_qty > 0
  GROUP BY tenant_id, order_line_id
),
targets AS (
  SELECT
    l.id AS line_id,
    l.tenant_id,
    GREATEST(0, COALESCE(l.needed_qty, 0) - COALESCE(l.cancelled_qty, 0)) AS needed,
    LEAST(
      GREATEST(0, COALESCE(l.needed_qty, 0) - COALESCE(l.cancelled_qty, 0)),
      COALESCE(l.delivered_qty, 0) + a.add_qty
    ) AS new_delivered
  FROM public.pp_order_lines l
  INNER JOIN agg a
    ON a.order_line_id = l.id
    AND a.tenant_id = l.tenant_id
  WHERE l.deleted_at IS NULL
    AND COALESCE(l.delivered_qty, 0) < LEAST(
      GREATEST(0, COALESCE(l.needed_qty, 0) - COALESCE(l.cancelled_qty, 0)),
      a.add_qty
    )
)
UPDATE public.pp_order_lines l
SET
  delivered_qty = t.new_delivered,
  placement_status = CASE
    WHEN t.new_delivered >= t.needed AND t.needed > 0 THEN 'delivered'
    ELSE l.placement_status
  END,
  status = CASE
    WHEN t.new_delivered >= t.needed AND t.needed > 0
      THEN public.pp_derive_order_line_status_from_placement('delivered')
    ELSE l.status
  END,
  updated_at = now()
FROM targets t
WHERE l.id = t.line_id
  AND l.tenant_id = t.tenant_id;