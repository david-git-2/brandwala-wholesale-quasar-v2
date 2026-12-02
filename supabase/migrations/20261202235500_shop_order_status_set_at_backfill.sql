-- Backfill status_set_at for existing orders (approximate from status + milestone timestamps)

UPDATE public.shop_orders o
SET status_set_at = jsonb_strip_nulls(
  jsonb_build_object(
    o.status::text, o.created_at::text,
    'placed', o.placed_at::text,
    'fulfilled', o.fulfilled_at::text,
    'delivered', o.delivered_at::text,
    'returned', o.returned_at::text
  )
)
WHERE coalesce(o.status_set_at, '{}'::jsonb) = '{}'::jsonb;