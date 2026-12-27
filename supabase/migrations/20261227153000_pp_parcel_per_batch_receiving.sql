-- Fix shared multi-batch parcel receiving/unreceiving so marking one item
-- arrived or undoing arrival does not mark/unmark all other batches in the same parcel.

CREATE OR REPLACE FUNCTION public._pp_order_line_purchase_batches_json(
  p_tenant_id bigint,
  p_order_line_id bigint
) RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO public
AS $$
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', b.id,
        'order_line_id', b.order_line_id,
        'origin_order_number', b.origin_order_number,
        'placed_qty', b.placed_qty,
        'web_purchase_price', b.web_purchase_price,
        'order_url', b.order_url,
        'currency_code', b.currency_code,
        'payment_ref', b.payment_ref,
        'tracking_urls', to_jsonb(b.tracking_urls),
        'tracking_ids', to_jsonb(b.tracking_ids),
        'uk_good_received', COALESCE((
          SELECT SUM(opi.received_qty)
          FROM public.pp_origin_parcel_items opi
          WHERE opi.purchase_batch_id = b.id
            AND opi.tenant_id = p_tenant_id
            AND opi.item_condition = 'good'
        ), 0),
        'uk_refund_qty', COALESCE(b.uk_refund_qty, 0),
        'uk_lost_qty', COALESCE(b.uk_lost_qty, 0),
        'store_delivery_charge', COALESCE(b.store_delivery_charge, 0),
        'store_tax_amount', COALESCE(b.store_tax_amount, 0),
        'store_other_fee', COALESCE(b.store_other_fee, 0),
        'has_issued_ap_bill', EXISTS (
          SELECT 1
          FROM money_kernel.bill_lines bl
          JOIN money_kernel.bills mb ON mb.id = bl.bill_id
          WHERE bl.source_entity IN ('public.pp_purchase_batches', 'pp_purchase_batches')
            AND bl.source_id = b.id::text
            AND mb.status NOT IN ('draft', 'void', 'cancelled')
        ),
        'ap_bill_invoice_no', (
          SELECT mb.invoice_no
          FROM money_kernel.bill_lines bl
          JOIN money_kernel.bills mb ON mb.id = bl.bill_id
          WHERE bl.source_entity IN ('public.pp_purchase_batches', 'pp_purchase_batches')
            AND bl.source_id = b.id::text
            AND mb.status NOT IN ('void', 'cancelled')
          ORDER BY mb.id DESC
          LIMIT 1
        ),
        'parcels', COALESCE((
          SELECT jsonb_agg(
            jsonb_build_object(
              'id', p.id,
              'tracking_number', p.tracking_number,
              'tracking_url', p.tracking_url,
              'status', CASE
                WHEN p.status = 'lost' THEN 'lost'
                WHEN EXISTS (
                  SELECT 1
                  FROM public.pp_origin_parcel_items opi
                  WHERE opi.parcel_id = p.id
                    AND opi.purchase_batch_id = b.id
                    AND opi.tenant_id = p_tenant_id
                    AND opi.received_qty > 0
                ) THEN 'received'
                WHEN p.status = 'received' AND NOT EXISTS (
                  SELECT 1
                  FROM public.pp_origin_parcel_items opi2
                  WHERE opi2.parcel_id = p.id
                    AND opi2.tenant_id = p_tenant_id
                ) THEN 'received'
                ELSE 'pending'
              END,
              'allocated_qty', COALESCE(a.allocated_qty, 0),
              'dispatched_at', p.dispatched_at,
              'estimated_arrival_at', p.estimated_arrival_at,
              'received_at', p.received_at,
              'received_qty', COALESCE((
                SELECT SUM(opi.received_qty)
                FROM public.pp_origin_parcel_items opi
                WHERE opi.parcel_id = p.id
                  AND opi.purchase_batch_id = b.id
                  AND opi.tenant_id = p_tenant_id
              ), 0)
            )
            ORDER BY p.id ASC
          )
          FROM public.pp_batch_parcel_alloc a
          INNER JOIN public.pp_origin_parcels p
            ON p.id = a.parcel_id
            AND p.tenant_id = p_tenant_id
          WHERE a.purchase_batch_id = b.id
            AND a.tenant_id = p_tenant_id
        ), '[]'::jsonb),
        'created_at', b.created_at
      )
      ORDER BY b.id ASC
    ),
    '[]'::jsonb
  )
  FROM public.pp_purchase_batches b
  WHERE b.tenant_id = p_tenant_id
    AND b.order_line_id = p_order_line_id
    AND b.deleted_at IS NULL;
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
  v_touched_batch_ids bigint[] := ARRAY[]::bigint[];
  v_all_received boolean;
  v_affected_line_id bigint;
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

      v_touched_batch_ids := array_append(v_touched_batch_ids, v_batch_id);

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

  -- Roll up parcel status: 'received' only when all allocated batches in this parcel are received.
  SELECT NOT EXISTS (
    SELECT 1
    FROM public.pp_batch_parcel_alloc a
    WHERE a.parcel_id = p_parcel_id
      AND a.tenant_id = p_tenant_id
      AND NOT EXISTS (
        SELECT 1
        FROM public.pp_origin_parcel_items opi
        WHERE opi.parcel_id = p_parcel_id
          AND opi.purchase_batch_id = a.purchase_batch_id
          AND opi.tenant_id = p_tenant_id
          AND opi.received_qty > 0
      )
  ) INTO v_all_received;

  IF v_all_received THEN
    UPDATE public.pp_origin_parcels
    SET status = 'received',
        received_at = COALESCE(received_at, now()),
        received_by = COALESCE(received_by, auth.uid()),
        updated_at = now()
    WHERE id = p_parcel_id
      AND tenant_id = p_tenant_id;
  ELSE
    UPDATE public.pp_origin_parcels
    SET status = 'pending',
        updated_at = now()
    WHERE id = p_parcel_id
      AND tenant_id = p_tenant_id;
  END IF;

  FOR v_affected_line_id IN
    SELECT DISTINCT b.order_line_id
    FROM public.pp_purchase_batches b
    WHERE b.tenant_id = p_tenant_id
      AND b.id = ANY(v_touched_batch_ids)
      AND b.order_line_id IS NOT NULL
    UNION
    SELECT v_line_id WHERE v_line_id IS NOT NULL
  LOOP
    PERFORM public.pp_recompute_order_line_placement(p_tenant_id, v_affected_line_id);
  END LOOP;

  RETURN jsonb_build_object('ok', true, 'parcel_id', p_parcel_id);
END;
$$;

DROP FUNCTION IF EXISTS public.unreceive_pp_origin_parcel(bigint, bigint);

CREATE OR REPLACE FUNCTION public.unreceive_pp_origin_parcel(
  p_tenant_id bigint,
  p_parcel_id bigint,
  p_purchase_batch_id bigint DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $$
DECLARE
  v_parcel public.pp_origin_parcels%ROWTYPE;
  v_this_good numeric;
  v_after_good numeric;
  v_shipped numeric;
  v_target_line_id bigint;
  v_has_remaining boolean;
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

  IF p_purchase_batch_id IS NOT NULL THEN
    IF v_parcel.status <> 'received' AND NOT EXISTS (
      SELECT 1
      FROM public.pp_origin_parcel_items i
      WHERE i.parcel_id = p_parcel_id
        AND i.purchase_batch_id = p_purchase_batch_id
        AND i.tenant_id = p_tenant_id
    ) THEN
      RAISE EXCEPTION 'Item is not marked arrived' USING ERRCODE = '22023';
    END IF;

    SELECT b.order_line_id INTO v_target_line_id
    FROM public.pp_purchase_batches b
    WHERE b.id = p_purchase_batch_id
      AND b.tenant_id = p_tenant_id;

    v_target_line_id := COALESCE(v_target_line_id, v_parcel.order_line_id);

    SELECT COALESCE(SUM(i.received_qty), 0) INTO v_this_good
    FROM public.pp_origin_parcel_items i
    WHERE i.parcel_id = p_parcel_id
      AND i.purchase_batch_id = p_purchase_batch_id
      AND i.tenant_id = p_tenant_id
      AND i.item_condition = 'good';

    v_after_good := GREATEST(
      0,
      public._pp_order_line_uk_good_sum(p_tenant_id, v_target_line_id) - v_this_good
    );

    SELECT COALESCE(SUM(GREATEST(0, sl.qty - COALESCE(sl.returned_to_uk_qty, 0))), 0)
    INTO v_shipped
    FROM public.pp_shipment_line sl
    INNER JOIN public.pp_shipment s
      ON s.id = sl.shipment_id
      AND s.tenant_id = p_tenant_id
      AND s.deleted_at IS NULL
      AND s.status <> 'cancelled'
    WHERE sl.tenant_id = p_tenant_id
      AND sl.order_line_id = v_target_line_id
      AND sl.deleted_at IS NULL;

    IF v_shipped > v_after_good THEN
      RAISE EXCEPTION
        'Cannot undo arrival: qty is already on a cargo shipment. Remove it from the flight first.'
        USING ERRCODE = '22023';
    END IF;

    DELETE FROM public.pp_uk_complaints c
    WHERE c.tenant_id = p_tenant_id
      AND c.parcel_id = p_parcel_id
      AND c.purchase_batch_id = p_purchase_batch_id
      AND c.status = 'open'
      AND c.issue_type IN ('damaged', 'wrong_item');

    DELETE FROM public.pp_origin_parcel_items i
    WHERE i.parcel_id = p_parcel_id
      AND i.purchase_batch_id = p_purchase_batch_id
      AND i.tenant_id = p_tenant_id;

    SELECT EXISTS (
      SELECT 1
      FROM public.pp_origin_parcel_items i
      WHERE i.parcel_id = p_parcel_id
        AND i.tenant_id = p_tenant_id
    ) INTO v_has_remaining;

    UPDATE public.pp_origin_parcels
    SET status = 'pending',
        received_at = CASE WHEN v_has_remaining THEN received_at ELSE NULL END,
        received_by = CASE WHEN v_has_remaining THEN received_by ELSE NULL END,
        updated_at = now()
    WHERE id = p_parcel_id
      AND tenant_id = p_tenant_id;

    IF v_target_line_id IS NOT NULL THEN
      PERFORM public.pp_recompute_order_line_placement(p_tenant_id, v_target_line_id);
    END IF;

    RETURN jsonb_build_object('ok', true, 'parcel_id', p_parcel_id);
  END IF;

  IF v_parcel.status <> 'received' AND NOT EXISTS (
    SELECT 1
    FROM public.pp_origin_parcel_items i
    WHERE i.parcel_id = p_parcel_id
      AND i.tenant_id = p_tenant_id
  ) THEN
    RAISE EXCEPTION 'Parcel is not marked arrived' USING ERRCODE = '22023';
  END IF;

  FOR v_target_line_id IN
    SELECT DISTINCT COALESCE(b.order_line_id, v_parcel.order_line_id)
    FROM public.pp_origin_parcel_items i
    LEFT JOIN public.pp_purchase_batches b
      ON b.id = i.purchase_batch_id
      AND b.tenant_id = p_tenant_id
    WHERE i.parcel_id = p_parcel_id
      AND i.tenant_id = p_tenant_id
    UNION
    SELECT v_parcel.order_line_id WHERE v_parcel.order_line_id IS NOT NULL
  LOOP
    SELECT COALESCE(SUM(i.received_qty), 0) INTO v_this_good
    FROM public.pp_origin_parcel_items i
    LEFT JOIN public.pp_purchase_batches b
      ON b.id = i.purchase_batch_id
      AND b.tenant_id = p_tenant_id
    WHERE i.parcel_id = p_parcel_id
      AND i.tenant_id = p_tenant_id
      AND i.item_condition = 'good'
      AND COALESCE(b.order_line_id, v_parcel.order_line_id) = v_target_line_id;

    v_after_good := GREATEST(
      0,
      public._pp_order_line_uk_good_sum(p_tenant_id, v_target_line_id) - v_this_good
    );

    SELECT COALESCE(SUM(GREATEST(0, sl.qty - COALESCE(sl.returned_to_uk_qty, 0))), 0)
    INTO v_shipped
    FROM public.pp_shipment_line sl
    INNER JOIN public.pp_shipment s
      ON s.id = sl.shipment_id
      AND s.tenant_id = p_tenant_id
      AND s.deleted_at IS NULL
      AND s.status <> 'cancelled'
    WHERE sl.tenant_id = p_tenant_id
      AND sl.order_line_id = v_target_line_id
      AND sl.deleted_at IS NULL;

    IF v_shipped > v_after_good THEN
      RAISE EXCEPTION
        'Cannot undo arrival: qty is already on a cargo shipment. Remove it from the flight first.'
        USING ERRCODE = '22023';
    END IF;
  END LOOP;

  DELETE FROM public.pp_uk_complaints c
  WHERE c.tenant_id = p_tenant_id
    AND c.parcel_id = p_parcel_id
    AND c.status = 'open'
    AND c.issue_type IN ('damaged', 'wrong_item');

  CREATE TEMP TABLE IF NOT EXISTS _pp_unreceive_lines (line_id bigint) ON COMMIT DROP;
  TRUNCATE _pp_unreceive_lines;
  INSERT INTO _pp_unreceive_lines (line_id)
  SELECT DISTINCT COALESCE(b.order_line_id, v_parcel.order_line_id)
  FROM public.pp_origin_parcel_items i
  LEFT JOIN public.pp_purchase_batches b
    ON b.id = i.purchase_batch_id
    AND b.tenant_id = p_tenant_id
  WHERE i.parcel_id = p_parcel_id
    AND i.tenant_id = p_tenant_id
    AND COALESCE(b.order_line_id, v_parcel.order_line_id) IS NOT NULL
  UNION
  SELECT v_parcel.order_line_id WHERE v_parcel.order_line_id IS NOT NULL;

  DELETE FROM public.pp_origin_parcel_items i
  WHERE i.parcel_id = p_parcel_id
    AND i.tenant_id = p_tenant_id;

  UPDATE public.pp_origin_parcels
  SET status = 'pending',
      received_at = NULL,
      received_by = NULL,
      updated_at = now()
  WHERE id = p_parcel_id
    AND tenant_id = p_tenant_id;

  FOR v_target_line_id IN SELECT line_id FROM _pp_unreceive_lines
  LOOP
    PERFORM public.pp_recompute_order_line_placement(p_tenant_id, v_target_line_id);
  END LOOP;

  RETURN jsonb_build_object('ok', true, 'parcel_id', p_parcel_id);
END;
$$;

GRANT EXECUTE ON FUNCTION public.unreceive_pp_origin_parcel(bigint, bigint, bigint)
  TO authenticated, service_role;
