-- Safe cleanup script for WTS vendor products:
--   1. Removes `_OLD` barcode rows that have a matching active/non-`_OLD` barcode row.
--   2. Removes duplicate `product_code` rows, keeping the best canonical row
--      (is_available = true, source = 'website', real barcode, latest updated_at/id).
--   3. Re-points all FK references in child tables to the kept product_id before deleting
--      so no order items, costing items, or shipment items are lost or orphaned.
--
-- Note: Rows that only share `name` with different `product_code`/`barcode` are NOT deleted.

BEGIN;

-- Allow data-cleanup updates without auth.uid()-gated triggers failing in psql
SET LOCAL session_replication_role = 'replica';

CREATE TEMP TABLE _wts_product_remap (
  delete_id bigint PRIMARY KEY,
  keep_id   bigint NOT NULL,
  reason    text   NOT NULL
) ON COMMIT DROP;

-- 1. Map `_OLD` barcode rows to their matching non-`_OLD` counterpart
INSERT INTO _wts_product_remap (delete_id, keep_id, reason)
SELECT
  p_old.id,
  p_keep.id,
  'old_barcode'
FROM public.products p_old
CROSS JOIN LATERAL (
  SELECT p2.id
  FROM public.products p2
  WHERE (p2.vendor_code = 'WTS' OR p2.vendor_id IN (SELECT id FROM public.vendors WHERE code = 'WTS'))
    AND p2.id <> p_old.id
    AND p2.barcode = REGEXP_REPLACE(p_old.barcode, '_old$', '', 'i')
  ORDER BY
    COALESCE(p2.is_available, false) DESC,
    (p2.source = 'website') DESC,
    p2.updated_at DESC,
    p2.id DESC
  LIMIT 1
) p_keep
WHERE (p_old.vendor_code = 'WTS' OR p_old.vendor_id IN (SELECT id FROM public.vendors WHERE code = 'WTS'))
  AND p_old.barcode ~* '_old$';

-- 2. Map duplicate `product_code` rows (excluding rows already marked for deletion)
WITH ranked AS (
  SELECT
    p.id,
    p.product_code,
    ROW_NUMBER() OVER (
      PARTITION BY p.product_code
      ORDER BY
        COALESCE(p.is_available, false) DESC,
        (p.source = 'website') DESC,
        (p.barcode IS NOT NULL AND p.barcode NOT LIKE 'WTS_NO_BARCODE_%') DESC,
        p.updated_at DESC,
        p.id DESC
    ) AS rn,
    FIRST_VALUE(p.id) OVER (
      PARTITION BY p.product_code
      ORDER BY
        COALESCE(p.is_available, false) DESC,
        (p.source = 'website') DESC,
        (p.barcode IS NOT NULL AND p.barcode NOT LIKE 'WTS_NO_BARCODE_%') DESC,
        p.updated_at DESC,
        p.id DESC
    ) AS canonical_id
  FROM public.products p
  WHERE (p.vendor_code = 'WTS' OR p.vendor_id IN (SELECT id FROM public.vendors WHERE code = 'WTS'))
    AND p.product_code IS NOT NULL
    AND TRIM(p.product_code) <> ''
    AND NOT EXISTS (SELECT 1 FROM _wts_product_remap r WHERE r.delete_id = p.id)
)
INSERT INTO _wts_product_remap (delete_id, keep_id, reason)
SELECT id, canonical_id, 'duplicate_product_code'
FROM ranked
WHERE rn > 1
ON CONFLICT (delete_id) DO NOTHING;

-- 3. Re-point FK references before deleting

-- product_based_costing_backlog_items has UNIQUE (tenant_id, profile_id, product_id)
DELETE FROM public.product_based_costing_backlog_items b
USING _wts_product_remap r
WHERE b.product_id = r.delete_id
  AND EXISTS (
    SELECT 1
    FROM public.product_based_costing_backlog_items b2
    WHERE b2.tenant_id = b.tenant_id
      AND b2.profile_id = b.profile_id
      AND b2.product_id = r.keep_id
  );

UPDATE public.product_based_costing_backlog_items b
SET product_id = r.keep_id
FROM _wts_product_remap r
WHERE b.product_id = r.delete_id;

UPDATE public.product_based_costing_items t
SET
  product_id = r.keep_id,
  quantity = CASE WHEN t.quantity <= 0 THEN NULL ELSE t.quantity END
FROM _wts_product_remap r
WHERE t.product_id = r.delete_id;

UPDATE public.shipment_items t
SET product_id = r.keep_id
FROM _wts_product_remap r
WHERE t.product_id = r.delete_id;

UPDATE public.global_shipment_items t
SET product_id = r.keep_id
FROM _wts_product_remap r
WHERE t.product_id = r.delete_id;

UPDATE public.global_stocks t
SET product_id = r.keep_id
FROM _wts_product_remap r
WHERE t.product_id = r.delete_id;

UPDATE public.customer_demand_bucket_items t
SET product_id = r.keep_id
FROM _wts_product_remap r
WHERE t.product_id = r.delete_id;

UPDATE public.customer_order_backlog_items t
SET product_id = r.keep_id
FROM _wts_product_remap r
WHERE t.product_id = r.delete_id;

UPDATE public.shop_cart_items t
SET product_id = r.keep_id
FROM _wts_product_remap r
WHERE t.product_id = r.delete_id;

UPDATE public.shop_order_items t
SET product_id = r.keep_id
FROM _wts_product_remap r
WHERE t.product_id = r.delete_id;

UPDATE public.shop_product_listings t
SET product_id = r.keep_id
FROM _wts_product_remap r
WHERE t.product_id = r.delete_id;

UPDATE public.shop_product_offers t
SET product_id = r.keep_id
FROM _wts_product_remap r
WHERE t.product_id = r.delete_id;

UPDATE public.shop_auto_gift_items t
SET product_id = r.keep_id
FROM _wts_product_remap r
WHERE t.product_id = r.delete_id;

UPDATE public.shop_customer_stocks t
SET product_id = r.keep_id
FROM _wts_product_remap r
WHERE t.product_id = r.delete_id;

-- 4. Delete the mapped old and duplicate rows
DELETE FROM public.products p
USING _wts_product_remap r
WHERE p.id = r.delete_id;

-- 5. Summary of deleted rows
SELECT reason, COUNT(*) AS deleted_count
FROM _wts_product_remap
GROUP BY reason
ORDER BY reason;

COMMIT;
