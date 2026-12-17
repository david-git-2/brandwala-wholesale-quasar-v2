-- Plan: tracking names are unique per order (supplier + origin_order_number), not per order line.
-- One line may have multiple batches / order numbers, each with its own default Parcel 1.

-- Prod may still have duplicate default Parcel 1 rows (e.g. with tracking_url set) after 103000.
UPDATE public.pp_origin_parcels p
SET
  origin_order_number = COALESCE(NULLIF(btrim(p.origin_order_number), ''), x.origin_order_number),
  pp_supplier_group_id = COALESCE(p.pp_supplier_group_id, x.pp_supplier_group_id),
  updated_at = now()
FROM (
  SELECT
    a.parcel_id,
    min(b.origin_order_number) AS origin_order_number,
    min(b.pp_supplier_group_id) AS pp_supplier_group_id
  FROM public.pp_batch_parcel_alloc a
  INNER JOIN public.pp_purchase_batches b
    ON b.id = a.purchase_batch_id
    AND b.tenant_id = a.tenant_id
    AND b.deleted_at IS NULL
  GROUP BY a.parcel_id
) x
WHERE p.id = x.parcel_id;

UPDATE public.pp_origin_parcels p
SET
  origin_order_number = COALESCE(NULLIF(btrim(p.origin_order_number), ''), b.origin_order_number),
  pp_supplier_group_id = COALESCE(p.pp_supplier_group_id, b.pp_supplier_group_id),
  updated_at = now()
FROM public.pp_purchase_batches b
WHERE b.id = p.purchase_batch_id
  AND b.tenant_id = p.tenant_id
  AND b.deleted_at IS NULL
  AND (NULLIF(btrim(p.origin_order_number), '') IS NULL OR p.pp_supplier_group_id IS NULL);

DO $$
DECLARE
  grp RECORD;
  v_keeper_id bigint;
  v_dup_id bigint;
  v_any_received boolean;
BEGIN
  FOR grp IN
    SELECT
      p.tenant_id,
      p.pp_supplier_group_id,
      lower(btrim(p.origin_order_number)) AS ord_key,
      min(p.id) AS keeper_id,
      array_agg(p.id ORDER BY p.id) AS parcel_ids
    FROM public.pp_origin_parcels p
    WHERE p.origin_order_number IS NOT NULL
      AND p.pp_supplier_group_id IS NOT NULL
      AND lower(btrim(p.tracking_number)) = 'parcel 1'
    GROUP BY p.tenant_id, p.pp_supplier_group_id, lower(btrim(p.origin_order_number))
    HAVING count(*) > 1
  LOOP
    v_keeper_id := grp.keeper_id;
    SELECT bool_or(p2.status = 'received')
    INTO v_any_received
    FROM public.pp_origin_parcels p2
    WHERE p2.id = ANY (grp.parcel_ids);

    IF v_any_received THEN
      UPDATE public.pp_origin_parcels k
      SET status = 'received',
          received_at = COALESCE(
            k.received_at,
            (SELECT max(p3.received_at) FROM public.pp_origin_parcels p3 WHERE p3.id = ANY (grp.parcel_ids))
          ),
          updated_at = now()
      WHERE k.id = v_keeper_id;
    END IF;

    FOREACH v_dup_id IN ARRAY grp.parcel_ids
    LOOP
      IF v_dup_id = v_keeper_id THEN
        CONTINUE;
      END IF;

      INSERT INTO public.pp_origin_parcel_items (
        tenant_id, parcel_id, purchase_batch_id, received_qty, item_condition
      )
      SELECT opi.tenant_id, v_keeper_id, opi.purchase_batch_id, opi.received_qty, opi.item_condition
      FROM public.pp_origin_parcel_items opi
      WHERE opi.parcel_id = v_dup_id
      ON CONFLICT (parcel_id, purchase_batch_id, item_condition)
      DO UPDATE SET
        received_qty = public.pp_origin_parcel_items.received_qty + EXCLUDED.received_qty,
        updated_at = now();

      DELETE FROM public.pp_origin_parcel_items opi WHERE opi.parcel_id = v_dup_id;

      UPDATE public.pp_batch_parcel_alloc a
      SET parcel_id = v_keeper_id, updated_at = now()
      WHERE a.parcel_id = v_dup_id;

      INSERT INTO public.pp_batch_parcel_alloc (tenant_id, purchase_batch_id, parcel_id, allocated_qty)
      SELECT d.tenant_id, d.purchase_batch_id, v_keeper_id, COALESCE(d.allocated_qty, 0)
      FROM public.pp_origin_parcels d
      WHERE d.id = v_dup_id AND d.purchase_batch_id IS NOT NULL
      ON CONFLICT (purchase_batch_id) DO UPDATE
      SET parcel_id = EXCLUDED.parcel_id,
          allocated_qty = GREATEST(public.pp_batch_parcel_alloc.allocated_qty, EXCLUDED.allocated_qty),
          updated_at = now();

      DELETE FROM public.pp_origin_parcels WHERE id = v_dup_id;
    END LOOP;

    UPDATE public.pp_origin_parcels k
    SET allocated_qty = COALESCE((
          SELECT SUM(a.allocated_qty) FROM public.pp_batch_parcel_alloc a WHERE a.parcel_id = v_keeper_id
        ), k.allocated_qty),
        purchase_batch_id = COALESCE(
          k.purchase_batch_id,
          (SELECT min(a.purchase_batch_id) FROM public.pp_batch_parcel_alloc a WHERE a.parcel_id = v_keeper_id)
        ),
        updated_at = now()
    WHERE k.id = v_keeper_id;
  END LOOP;
END;
$$;

DROP INDEX IF EXISTS public.uq_pp_origin_parcels_line_tracking;

CREATE UNIQUE INDEX IF NOT EXISTS uq_pp_origin_parcels_order_tracking
  ON public.pp_origin_parcels (
    tenant_id,
    pp_supplier_group_id,
    lower(btrim(origin_order_number)),
    lower(btrim(tracking_number))
  )
  WHERE origin_order_number IS NOT NULL
    AND pp_supplier_group_id IS NOT NULL
    AND length(btrim(coalesce(tracking_number, ''))) > 0;

CREATE UNIQUE INDEX IF NOT EXISTS uq_pp_origin_parcels_line_tracking_legacy
  ON public.pp_origin_parcels (tenant_id, order_line_id, lower(btrim(tracking_number)))
  WHERE origin_order_number IS NULL
    AND length(btrim(coalesce(tracking_number, ''))) > 0;

CREATE OR REPLACE FUNCTION public._pp_order_line_matches_stage(
  p_tenant_id bigint,
  l public.pp_order_lines,
  p_stage text
) RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO public
AS $$
DECLARE
  v_placed_sum numeric := 0;
  v_uk_good numeric := 0;
  v_uk_refund numeric := 0;
  v_uk_lost numeric := 0;
  v_open_complaint numeric := 0;
  v_uk_pending numeric := 0;
  v_unplaced_open numeric := 0;
BEGIN
  CASE p_stage
    WHEN 'unassigned_supplier' THEN
      RETURN l.pp_supplier_group_id IS NULL;
    WHEN 'in_cart' THEN
      RETURN COALESCE(l.cart_qty, 0) > 0
        AND COALESCE(l.placed_qty, 0) < l.needed_qty;
    WHEN 'in_flight' THEN
      RETURN EXISTS (
        SELECT 1
        FROM public.pp_shipment_line sl
        INNER JOIN public.pp_shipment s
          ON s.id = sl.shipment_id
          AND s.tenant_id = p_tenant_id
          AND s.deleted_at IS NULL
          AND s.status = 'in_flight'
        WHERE sl.tenant_id = p_tenant_id
          AND sl.order_line_id = l.id
          AND sl.deleted_at IS NULL
          AND GREATEST(0, sl.qty - sl.local_received_qty - sl.local_lost_qty - sl.local_damaged_qty) > 0
      );
    WHEN 'local_warehouse' THEN
      RETURN public._pp_order_line_local_warehouse_qty(p_tenant_id, l.id) > 0;
    WHEN 'delivered' THEN
      RETURN COALESCE(l.delivered_qty, 0) > 0;
    WHEN 'cancelled' THEN
      RETURN COALESCE(l.cancelled_qty, 0) > 0 OR l.status = 'cancelled';
    WHEN 'uk_ready' THEN
      RETURN public._pp_order_line_uk_ready_qty(p_tenant_id, l.id) > 0;
    ELSE
      NULL;
  END CASE;

  SELECT
    COALESCE(sum(b.placed_qty), 0),
    COALESCE(sum(b.uk_refund_qty), 0),
    COALESCE(sum(b.uk_lost_qty), 0)
  INTO v_placed_sum, v_uk_refund, v_uk_lost
  FROM public.pp_purchase_batches b
  WHERE b.tenant_id = p_tenant_id
    AND b.order_line_id = l.id
    AND b.deleted_at IS NULL;

  IF v_placed_sum = 0 THEN
    v_placed_sum := COALESCE(l.placed_qty, 0);
  END IF;

  v_uk_good := public._pp_order_line_uk_good_qty(p_tenant_id, l.id);

  SELECT COALESCE(sum(c.qty), 0) INTO v_open_complaint
  FROM public.pp_uk_complaints c
  INNER JOIN public.pp_purchase_batches b
    ON b.id = c.purchase_batch_id
    AND b.tenant_id = p_tenant_id
    AND b.order_line_id = l.id
    AND b.deleted_at IS NULL
  WHERE c.tenant_id = p_tenant_id
    AND c.status = 'open';

  v_uk_pending := GREATEST(0, v_placed_sum - v_uk_good - v_open_complaint - v_uk_refund - v_uk_lost);
  v_unplaced_open := GREATEST(0, l.needed_qty - v_placed_sum - COALESCE(l.cancelled_qty, 0));

  CASE p_stage
    WHEN 'unplaced' THEN RETURN v_unplaced_open > 0;
    WHEN 'uk_pending' THEN RETURN v_uk_pending > 0;
    WHEN 'open_complaint' THEN RETURN v_open_complaint > 0;
    WHEN 'no_parcel' THEN
      RETURN EXISTS (
        SELECT 1
        FROM public.pp_purchase_batches b
        WHERE b.tenant_id = p_tenant_id
          AND b.order_line_id = l.id
          AND b.deleted_at IS NULL
      )
      AND EXISTS (
        SELECT 1
        FROM public.pp_purchase_batches b
        WHERE b.tenant_id = p_tenant_id
          AND b.order_line_id = l.id
          AND b.deleted_at IS NULL
          AND NOT EXISTS (
            SELECT 1
            FROM public.pp_batch_parcel_alloc a
            WHERE a.tenant_id = p_tenant_id
              AND a.purchase_batch_id = b.id
          )
      );
    WHEN 'refunded_lost' THEN
      RETURN v_uk_refund > 0
        OR v_uk_lost > 0
        OR COALESCE(l.local_lost_qty, 0) > 0
        OR COALESCE(l.local_damaged_qty, 0) > 0;
    ELSE
      RETURN false;
  END CASE;
END;
$$;