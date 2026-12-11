-- Default parcel per purchase batch; UK qty only on parcels/batches; drop line-level received/refund/lost.

ALTER TABLE public.pp_origin_parcels
  ADD COLUMN IF NOT EXISTS allocated_qty numeric;

UPDATE public.pp_origin_parcels p
SET allocated_qty = COALESCE(
  p.allocated_qty,
  (
    SELECT b.placed_qty
    FROM public.pp_purchase_batches b
    WHERE b.id = p.purchase_batch_id
      AND b.deleted_at IS NULL
  ),
  0
)
WHERE p.allocated_qty IS NULL;

ALTER TABLE public.pp_origin_parcels
  ALTER COLUMN allocated_qty SET DEFAULT 0;

UPDATE public.pp_origin_parcels
SET allocated_qty = 0
WHERE allocated_qty IS NULL;

ALTER TABLE public.pp_origin_parcels
  ALTER COLUMN allocated_qty SET NOT NULL;

ALTER TABLE public.pp_origin_parcels
  DROP CONSTRAINT IF EXISTS pp_origin_parcels_status_check;

ALTER TABLE public.pp_origin_parcels
  ADD CONSTRAINT pp_origin_parcels_status_check
  CHECK (status IN ('pending', 'received', 'lost'));

ALTER TABLE public.pp_origin_parcels
  ADD CONSTRAINT pp_origin_parcels_allocated_qty_nonneg
  CHECK (allocated_qty >= 0);

CREATE OR REPLACE FUNCTION public._pp_batch_uk_good_sum(p_tenant_id bigint, p_batch_id bigint)
RETURNS numeric
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO public
AS $$
  SELECT COALESCE(SUM(opi.received_qty), 0)
  FROM public.pp_origin_parcel_items opi
  WHERE opi.tenant_id = p_tenant_id
    AND opi.purchase_batch_id = p_batch_id
    AND opi.item_condition = 'good';
$$;

CREATE OR REPLACE FUNCTION public._pp_order_line_uk_good_sum(p_tenant_id bigint, p_line_id bigint)
RETURNS numeric
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO public
AS $$
  SELECT COALESCE(SUM(opi.received_qty), 0)
  FROM public.pp_origin_parcel_items opi
  INNER JOIN public.pp_purchase_batches b
    ON b.id = opi.purchase_batch_id
    AND b.tenant_id = p_tenant_id
    AND b.deleted_at IS NULL
  WHERE b.order_line_id = p_line_id
    AND opi.tenant_id = p_tenant_id
    AND opi.item_condition = 'good';
$$;

CREATE OR REPLACE FUNCTION public._pp_order_line_batch_refund_sum(p_tenant_id bigint, p_line_id bigint)
RETURNS numeric
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO public
AS $$
  SELECT COALESCE(SUM(b.uk_refund_qty), 0)
  FROM public.pp_purchase_batches b
  WHERE b.tenant_id = p_tenant_id
    AND b.order_line_id = p_line_id
    AND b.deleted_at IS NULL;
$$;

CREATE OR REPLACE FUNCTION public._pp_order_line_batch_lost_sum(p_tenant_id bigint, p_line_id bigint)
RETURNS numeric
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO public
AS $$
  SELECT COALESCE(SUM(b.uk_lost_qty), 0)
  FROM public.pp_purchase_batches b
  WHERE b.tenant_id = p_tenant_id
    AND b.order_line_id = p_line_id
    AND b.deleted_at IS NULL;
$$;

CREATE OR REPLACE FUNCTION public._pp_ensure_default_parcel_for_batch(p_tenant_id bigint, p_batch_id bigint)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $$
DECLARE
  v_batch public.pp_purchase_batches%ROWTYPE;
  v_parcel_count int;
  v_pending_count int;
BEGIN
  IF p_batch_id IS NULL THEN
    RETURN;
  END IF;

  SELECT * INTO v_batch
  FROM public.pp_purchase_batches b
  WHERE b.id = p_batch_id
    AND b.tenant_id = p_tenant_id
    AND b.deleted_at IS NULL;

  IF NOT FOUND THEN
    RETURN;
  END IF;

  SELECT count(*)::int,
         count(*) FILTER (WHERE p.status = 'pending')::int
  INTO v_parcel_count, v_pending_count
  FROM public.pp_origin_parcels p
  WHERE p.tenant_id = p_tenant_id
    AND p.purchase_batch_id = p_batch_id;

  IF v_parcel_count = 0 THEN
  INSERT INTO public.pp_origin_parcels (
    tenant_id, order_line_id, purchase_batch_id, tracking_number, status, allocated_qty
  ) VALUES (
    p_tenant_id,
    v_batch.order_line_id,
    p_batch_id,
    'Parcel 1',
    'pending',
    v_batch.placed_qty
  )
  ON CONFLICT (tenant_id, order_line_id, tracking_number)
  DO UPDATE SET
    purchase_batch_id = EXCLUDED.purchase_batch_id,
    allocated_qty = CASE
      WHEN public.pp_origin_parcels.status = 'pending' THEN EXCLUDED.allocated_qty
      ELSE public.pp_origin_parcels.allocated_qty
    END,
    updated_at = now();
  ELSIF v_parcel_count = 1 AND v_pending_count = 1 THEN
    UPDATE public.pp_origin_parcels p
    SET allocated_qty = v_batch.placed_qty,
        updated_at = now()
    WHERE p.tenant_id = p_tenant_id
      AND p.purchase_batch_id = p_batch_id
      AND p.status = 'pending';
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public._pp_upsert_purchase_batch(
    p_tenant_id bigint,
    p_order_line_id bigint,
    p_supplier_group_id bigint,
    p_origin_order_number text,
    p_payment_ref text,
    p_currency_code text,
    p_placed_qty numeric,
    p_web_purchase_price numeric DEFAULT NULL::numeric
) RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $$
DECLARE
  v_origin text := nullif(trim(coalesce(p_origin_order_number, '')), '');
  v_payment text := nullif(trim(coalesce(p_payment_ref, '')), '');
  v_currency text := COALESCE(nullif(upper(btrim(coalesce(p_currency_code, ''))), ''), 'GBP');
  v_batch_id bigint;
BEGIN
  IF v_origin IS NULL OR p_supplier_group_id IS NULL OR p_placed_qty IS NULL OR p_placed_qty <= 0 THEN
    RETURN NULL;
  END IF;

  INSERT INTO public.pp_purchase_batches (
    tenant_id,
    order_line_id,
    pp_supplier_group_id,
    origin_order_number,
    payment_ref,
    currency_code,
    placed_qty,
    web_purchase_price
  ) VALUES (
    p_tenant_id,
    p_order_line_id,
    p_supplier_group_id,
    v_origin,
    v_payment,
    v_currency,
    p_placed_qty,
    p_web_purchase_price
  )
  ON CONFLICT (tenant_id, order_line_id, pp_supplier_group_id, origin_order_number)
  WHERE (deleted_at IS NULL)
  DO UPDATE SET
    payment_ref = COALESCE(EXCLUDED.payment_ref, public.pp_purchase_batches.payment_ref),
    currency_code = EXCLUDED.currency_code,
    placed_qty = EXCLUDED.placed_qty,
    web_purchase_price = COALESCE(EXCLUDED.web_purchase_price, public.pp_purchase_batches.web_purchase_price),
    updated_at = now()
  RETURNING id INTO v_batch_id;

  PERFORM public._pp_ensure_default_parcel_for_batch(p_tenant_id, v_batch_id);

  RETURN v_batch_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.receive_pp_origin_parcel(
  p_tenant_id bigint,
  p_parcel_id bigint,
  p_items jsonb
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public, pg_temp
AS $$
DECLARE
  v_item jsonb;
  v_batch_id bigint;
  v_qty numeric;
  v_cond text;
  v_comment text;
  v_parcel_tenant bigint;
  v_line_id bigint;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  SELECT tenant_id, order_line_id INTO v_parcel_tenant, v_line_id
  FROM public.pp_origin_parcels
  WHERE id = p_parcel_id;

  IF v_parcel_tenant IS NULL OR v_parcel_tenant <> p_tenant_id THEN
    RAISE EXCEPTION 'Parcel % not found for tenant %', p_parcel_id, p_tenant_id USING ERRCODE = 'P0002';
  END IF;

  IF p_items IS NOT NULL AND jsonb_typeof(p_items) = 'array' THEN
    FOR v_item IN SELECT * FROM jsonb_array_elements(p_items)
    LOOP
      v_batch_id := (v_item->>'purchase_batch_id')::bigint;
      v_qty := GREATEST(0, COALESCE((v_item->>'received_qty')::numeric, 0));
      v_cond := COALESCE(NULLIF(trim(v_item->>'item_condition'), ''), 'good');
      v_comment := NULLIF(trim(v_item->>'comment'), '');

      IF v_cond NOT IN ('good', 'damaged', 'wrong_item') THEN
        RAISE EXCEPTION 'Invalid item_condition: %', v_cond USING ERRCODE = '22023';
      END IF;

      INSERT INTO public.pp_origin_parcel_items (
        tenant_id, parcel_id, purchase_batch_id, received_qty, item_condition
      ) VALUES (
        p_tenant_id, p_parcel_id, v_batch_id, v_qty, v_cond
      )
      ON CONFLICT (parcel_id, purchase_batch_id, item_condition)
      DO UPDATE SET
        received_qty = EXCLUDED.received_qty,
        updated_at = now();

      IF v_cond IN ('damaged', 'wrong_item') AND v_qty > 0 THEN
        IF NOT EXISTS (
          SELECT 1 FROM public.pp_uk_complaints c
          WHERE c.tenant_id = p_tenant_id
            AND c.parcel_id = p_parcel_id
            AND c.purchase_batch_id = v_batch_id
            AND c.issue_type = v_cond
            AND c.status = 'open'
        ) THEN
          INSERT INTO public.pp_uk_complaints (
            tenant_id, purchase_batch_id, parcel_id, issue_type, qty, comment, status, created_by
          ) VALUES (
            p_tenant_id, v_batch_id, p_parcel_id, v_cond, v_qty, v_comment, 'open', auth.uid()
          );
        END IF;
      END IF;
    END LOOP;
  END IF;

  UPDATE public.pp_origin_parcels
  SET status = 'received',
      received_at = now(),
      received_by = auth.uid(),
      updated_at = now()
  WHERE id = p_parcel_id
    AND tenant_id = p_tenant_id;

  IF v_line_id IS NOT NULL THEN
    PERFORM public.pp_recompute_order_line_placement(p_tenant_id, v_line_id);
  END IF;

  RETURN jsonb_build_object('ok', true, 'parcel_id', p_parcel_id);
END;
$$;

CREATE OR REPLACE FUNCTION public.mark_pp_batch_parcel_lost(
  p_tenant_id bigint,
  p_parcel_id bigint,
  p_comment text DEFAULT NULL::text
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $$
DECLARE
  v_parcel public.pp_origin_parcels%ROWTYPE;
  v_batch public.pp_purchase_batches%ROWTYPE;
  v_accounted numeric;
  v_lost_add numeric;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_parcel
  FROM public.pp_origin_parcels p
  WHERE p.id = p_parcel_id
    AND p.tenant_id = p_tenant_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Parcel % not found', p_parcel_id USING ERRCODE = 'P0002';
  END IF;

  IF v_parcel.status = 'received' THEN
    RAISE EXCEPTION 'Cannot mark a received parcel as lost' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_batch
  FROM public.pp_purchase_batches b
  WHERE b.id = v_parcel.purchase_batch_id
    AND b.tenant_id = p_tenant_id
    AND b.deleted_at IS NULL
  FOR UPDATE;

  SELECT COALESCE(SUM(i.received_qty), 0) INTO v_accounted
  FROM public.pp_origin_parcel_items i
  WHERE i.parcel_id = p_parcel_id
    AND i.purchase_batch_id = v_parcel.purchase_batch_id
    AND i.item_condition = 'good';

  v_lost_add := GREATEST(0, COALESCE(v_parcel.allocated_qty, 0) - v_accounted);

  UPDATE public.pp_origin_parcels
  SET status = 'lost',
      updated_at = now()
  WHERE id = p_parcel_id;

  IF v_batch.id IS NOT NULL AND v_lost_add > 0 THEN
    UPDATE public.pp_purchase_batches b
    SET uk_lost_qty = COALESCE(b.uk_lost_qty, 0) + v_lost_add,
        updated_at = now()
    WHERE b.id = v_batch.id;
  END IF;

  IF v_lost_add > 0 THEN
    INSERT INTO public.pp_uk_complaints (
      tenant_id, purchase_batch_id, parcel_id, issue_type, qty, comment, status, created_by
    ) VALUES (
      p_tenant_id,
      v_parcel.purchase_batch_id,
      p_parcel_id,
      'parcel_lost',
      v_lost_add,
      NULLIF(trim(coalesce(p_comment, '')), ''),
      'open',
      auth.uid()
    );
  END IF;

  PERFORM public.pp_recompute_order_line_placement(p_tenant_id, v_parcel.order_line_id);

  RETURN jsonb_build_object('ok', true, 'parcel_id', p_parcel_id, 'lost_qty', v_lost_add);
END;
$$;

GRANT EXECUTE ON FUNCTION public.mark_pp_batch_parcel_lost(bigint, bigint, text) TO authenticated, service_role;

-- Backfill Parcel 1 for batches without a parcel linked to the batch
INSERT INTO public.pp_origin_parcels (
  tenant_id, order_line_id, purchase_batch_id, tracking_number, status, allocated_qty
)
SELECT
  b.tenant_id,
  b.order_line_id,
  b.id,
  'Parcel 1',
  'pending',
  b.placed_qty
FROM public.pp_purchase_batches b
WHERE b.deleted_at IS NULL
  AND NOT EXISTS (
    SELECT 1
    FROM public.pp_origin_parcels p
    WHERE p.tenant_id = b.tenant_id
      AND p.purchase_batch_id = b.id
  );

CREATE OR REPLACE FUNCTION public._pp_order_line_allocatable_qty(p_tenant_id bigint, p_line_id bigint)
RETURNS numeric
LANGUAGE sql
STABLE
AS $$
  SELECT GREATEST(
    l.needed_qty
      - public._pp_order_line_batch_refund_sum(p_tenant_id, p_line_id)
      - public._pp_order_line_batch_lost_sum(p_tenant_id, p_line_id),
    0
  )
  FROM public.pp_order_lines l
  WHERE l.tenant_id = p_tenant_id
    AND l.id = p_line_id
    AND l.deleted_at IS NULL;
$$;

CREATE OR REPLACE FUNCTION public.pp_recompute_order_line_placement(p_tenant_id bigint, p_line_id bigint)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $$
DECLARE
  v_line public.pp_order_lines%ROWTYPE;
  v_needed numeric;
  v_refund numeric;
  v_uk_lost numeric;
  v_local numeric;
  v_damaged numeric;
  v_has_active_transit boolean;
  v_placement text;
BEGIN
  SELECT * INTO v_line
  FROM public.pp_order_lines l
  WHERE l.id = p_line_id
    AND l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RETURN;
  END IF;

  IF v_line.placement_status IN ('cancelled', 'draft')
     OR v_line.status IN ('draft', 'cancelled') THEN
    RETURN;
  END IF;

  v_needed := v_line.needed_qty;
  v_refund := public._pp_order_line_batch_refund_sum(p_tenant_id, p_line_id);
  v_uk_lost := public._pp_order_line_batch_lost_sum(p_tenant_id, p_line_id);
  v_local := public._pp_order_line_local_received_sum(p_tenant_id, p_line_id);

  SELECT COALESCE(sum(sl.local_damaged_qty), 0),
         COALESCE(bool_or(s.status <> 'delivered'), false)
  INTO v_damaged, v_has_active_transit
  FROM public.pp_shipment_line sl
  INNER JOIN public.pp_shipment s
    ON s.id = sl.shipment_id
    AND s.tenant_id = p_tenant_id
    AND s.deleted_at IS NULL
    AND s.status <> 'cancelled'
  WHERE sl.tenant_id = p_tenant_id
    AND sl.order_line_id = p_line_id
    AND sl.deleted_at IS NULL;

  IF NOT v_has_active_transit
     AND v_refund + v_uk_lost + v_local + v_damaged + (
       SELECT COALESCE(sum(
         CASE WHEN s.status IN ('cargo_warehouse', 'in_flight', 'local_warehouse', 'delivered')
           THEN GREATEST(0, sl.qty - sl.cargo_received_qty)
           ELSE 0 END
       ), 0)
       + COALESCE(sum(
         CASE WHEN s.status IN ('local_warehouse', 'delivered')
           THEN GREATEST(0, sl.cargo_received_qty - sl.local_received_qty - sl.local_damaged_qty)
           ELSE 0 END
       ), 0)
       FROM public.pp_shipment_line sl
       INNER JOIN public.pp_shipment s ON s.id = sl.shipment_id
         AND s.tenant_id = p_tenant_id AND s.deleted_at IS NULL AND s.status <> 'cancelled'
       WHERE sl.tenant_id = p_tenant_id AND sl.order_line_id = p_line_id AND sl.deleted_at IS NULL
     ) >= v_needed THEN
    v_placement := 'delivered';
  ELSE
    v_placement := public._pp_derive_placement_from_quantities(
      v_line.placement_status,
      v_line.status,
      v_line.needed_qty,
      v_line.cart_qty,
      v_line.placed_qty,
      public._pp_order_line_uk_good_sum(p_tenant_id, p_line_id),
      v_refund,
      v_uk_lost,
      v_line.in_flight_qty,
      v_line.local_warehouse_qty,
      v_line.delivered_qty,
      v_line.local_lost_qty,
      v_line.local_damaged_qty
    );
  END IF;

  IF v_placement IS DISTINCT FROM v_line.placement_status
     AND v_placement IN (
       'added_to_cart', 'order_placed', 'cargo_warehouse', 'in_flight',
       'local_warehouse', 'delivered', 'lost', 'processing'
     ) THEN
    UPDATE public.pp_order_lines l
    SET placement_status = v_placement,
        status = public.pp_derive_order_line_status_from_placement(v_placement),
        updated_at = now()
    WHERE l.id = p_line_id
      AND l.tenant_id = p_tenant_id;
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public._pp_order_line_to_json(
    l public.pp_order_lines,
    p_shipment_id bigint DEFAULT NULL::bigint,
    p_shipment_status text DEFAULT NULL::text
) RETURNS jsonb
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT jsonb_build_object(
    'id', l.id,
    'purchase_request_id', l.purchase_request_id,
    'pp_customer_group_id', l.pp_customer_group_id,
    'url', l.url,
    'tracking_url', COALESCE(l.tracking_urls[1], l.tracking_url),
    'tracking_urls', to_jsonb(COALESCE(l.tracking_urls, '{}'::text[])),
    'tracking_id', COALESCE(l.tracking_ids[1], l.tracking_id),
    'tracking_ids', to_jsonb(COALESCE(l.tracking_ids, '{}'::text[])),
    'needed_qty', l.needed_qty,
    'cart_qty', l.cart_qty,
    'description', l.description,
    'product_name', l.product_name,
    'image_url', l.image_url,
    'unit_price', l.unit_price,
    'web_purchase_price', l.web_purchase_price,
    'currency_code', l.currency_code,
    'pp_supplier_group_id', l.pp_supplier_group_id,
    'shipment_id', p_shipment_id,
    'shipment_status', p_shipment_status,
    'is_added_to_cart', l.is_added_to_cart,
    'added_to_cart_at', l.added_to_cart_at,
    'placement_status', l.placement_status,
    'placed_qty', l.placed_qty,
    'origin_order_number', l.origin_order_number,
    'payment_ref', l.payment_ref,
    'in_flight_qty', l.in_flight_qty,
    'local_warehouse_qty', l.local_warehouse_qty,
    'delivered_qty', l.delivered_qty,
    'local_lost_qty', l.local_lost_qty,
    'local_damaged_qty', l.local_damaged_qty,
    'bill_id', l.bill_id,
    'ar_bill_id', l.ar_bill_id,
    'status', l.status,
    'created_at', l.created_at
  );
$$;

CREATE OR REPLACE FUNCTION public.flag_pp_uk_complaint(
  p_tenant_id bigint,
  p_purchase_batch_id bigint,
  p_issue_type text,
  p_qty numeric,
  p_parcel_id bigint DEFAULT NULL,
  p_comment text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public, pg_temp
AS $$
DECLARE
  v_batch record;
  v_open_complaint_qty numeric;
  v_uk_good numeric;
  v_uk_pending numeric;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  IF p_issue_type NOT IN ('missing', 'damaged', 'wrong_item', 'parcel_lost', 'store_cancelled_post_checkout') THEN
    RAISE EXCEPTION 'Invalid issue_type: %', p_issue_type USING ERRCODE = '22023';
  END IF;

  IF p_qty IS NULL OR p_qty <= 0 THEN
    RAISE EXCEPTION 'Complaint qty must be greater than 0' USING ERRCODE = '22023';
  END IF;

  SELECT b.id, b.placed_qty, b.uk_refund_qty, b.uk_lost_qty
  INTO v_batch
  FROM public.pp_purchase_batches b
  WHERE b.id = p_purchase_batch_id
    AND b.tenant_id = p_tenant_id;

  IF v_batch.id IS NULL THEN
    RAISE EXCEPTION 'Purchase batch % not found', p_purchase_batch_id USING ERRCODE = 'P0002';
  END IF;

  v_uk_good := public._pp_batch_uk_good_sum(p_tenant_id, p_purchase_batch_id);

  SELECT COALESCE(SUM(c.qty), 0)
  INTO v_open_complaint_qty
  FROM public.pp_uk_complaints c
  WHERE c.purchase_batch_id = p_purchase_batch_id
    AND c.tenant_id = p_tenant_id
    AND c.status = 'open';

  v_uk_pending := COALESCE(v_batch.placed_qty, 0)
    - v_uk_good
    - v_open_complaint_qty
    - COALESCE(v_batch.uk_refund_qty, 0)
    - COALESCE(v_batch.uk_lost_qty, 0);

  IF p_qty > v_uk_pending THEN
    RAISE EXCEPTION 'Cannot flag % units; only % uk_pending_qty available on batch %', p_qty, v_uk_pending, p_purchase_batch_id USING ERRCODE = '22023';
  END IF;

  IF p_issue_type = 'parcel_lost' AND p_parcel_id IS NOT NULL THEN
    UPDATE public.pp_origin_parcels
    SET status = 'lost',
        updated_at = now()
    WHERE id = p_parcel_id
      AND tenant_id = p_tenant_id;
  END IF;

  INSERT INTO public.pp_uk_complaints (
    tenant_id, purchase_batch_id, parcel_id, issue_type, qty, comment,
    liability_party, status, created_by
  ) VALUES (
    p_tenant_id,
    p_purchase_batch_id,
    CASE WHEN p_issue_type = 'store_cancelled_post_checkout' THEN NULL ELSE p_parcel_id END,
    p_issue_type,
    p_qty,
    NULLIF(trim(p_comment), ''),
    CASE WHEN p_issue_type = 'store_cancelled_post_checkout' THEN 'store' ELSE NULL END,
    'open',
    auth.uid()
  );

  RETURN jsonb_build_object('ok', true);
END;
$$;