-- Proxy purchase: UK qty buckets + shipment receive qtys + box statuses

ALTER TABLE public.pp_order_lines
  ADD COLUMN IF NOT EXISTS uk_refund_qty numeric DEFAULT 0 NOT NULL,
  ADD COLUMN IF NOT EXISTS uk_lost_qty numeric DEFAULT 0 NOT NULL;

ALTER TABLE public.pp_order_lines DROP CONSTRAINT IF EXISTS pp_order_lines_uk_refund_qty_nonneg;
ALTER TABLE public.pp_order_lines
  ADD CONSTRAINT pp_order_lines_uk_refund_qty_nonneg CHECK (uk_refund_qty >= 0::numeric);

ALTER TABLE public.pp_order_lines DROP CONSTRAINT IF EXISTS pp_order_lines_uk_lost_qty_nonneg;
ALTER TABLE public.pp_order_lines
  ADD CONSTRAINT pp_order_lines_uk_lost_qty_nonneg CHECK (uk_lost_qty >= 0::numeric);

ALTER TABLE public.pp_order_lines DROP CONSTRAINT IF EXISTS pp_order_lines_uk_qty_cap;
ALTER TABLE public.pp_order_lines
  ADD CONSTRAINT pp_order_lines_uk_qty_cap CHECK (uk_refund_qty + uk_lost_qty <= needed_qty);

ALTER TABLE public.pp_shipment_line
  ADD COLUMN IF NOT EXISTS cargo_received_qty numeric DEFAULT 0 NOT NULL,
  ADD COLUMN IF NOT EXISTS local_received_qty numeric DEFAULT 0 NOT NULL,
  ADD COLUMN IF NOT EXISTS local_damaged_qty numeric DEFAULT 0 NOT NULL;

ALTER TABLE public.pp_shipment_line DROP CONSTRAINT IF EXISTS pp_shipment_line_cargo_received_qty_nonneg;
ALTER TABLE public.pp_shipment_line
  ADD CONSTRAINT pp_shipment_line_cargo_received_qty_nonneg CHECK (cargo_received_qty >= 0::numeric);

ALTER TABLE public.pp_shipment_line DROP CONSTRAINT IF EXISTS pp_shipment_line_local_received_qty_nonneg;
ALTER TABLE public.pp_shipment_line
  ADD CONSTRAINT pp_shipment_line_local_received_qty_nonneg CHECK (local_received_qty >= 0::numeric);

ALTER TABLE public.pp_shipment_line DROP CONSTRAINT IF EXISTS pp_shipment_line_local_damaged_qty_nonneg;
ALTER TABLE public.pp_shipment_line
  ADD CONSTRAINT pp_shipment_line_local_damaged_qty_nonneg CHECK (local_damaged_qty >= 0::numeric);

ALTER TABLE public.pp_shipment_line DROP CONSTRAINT IF EXISTS pp_shipment_line_receive_ladder;
ALTER TABLE public.pp_shipment_line
  ADD CONSTRAINT pp_shipment_line_receive_ladder CHECK (
    local_received_qty + local_damaged_qty <= cargo_received_qty
    AND cargo_received_qty <= qty
  );

UPDATE public.pp_shipment
SET status = CASE status
  WHEN 'in_transit' THEN 'in_flight'
  WHEN 'received' THEN 'local_warehouse'
  ELSE status
END
WHERE deleted_at IS NULL
  AND status IN ('in_transit', 'received');

ALTER TABLE public.pp_shipment DROP CONSTRAINT IF EXISTS pp_shipment_status_check;
ALTER TABLE public.pp_shipment
  ADD CONSTRAINT pp_shipment_status_check CHECK (
    status = ANY (ARRAY[
      'draft'::text, 'cargo_warehouse'::text, 'in_flight'::text,
      'local_warehouse'::text, 'delivered'::text, 'cancelled'::text
    ])
  );