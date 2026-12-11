-- Parcel allocated_qty in JSON + upsert RPC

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
        'origin_order_number', b.origin_order_number,
        'order_url', b.order_url,
        'placed_qty', b.placed_qty,
        'web_purchase_price', b.web_purchase_price,
        'currency_code', b.currency_code,
        'payment_ref', b.payment_ref,
        'tracking_urls', to_jsonb(COALESCE(b.tracking_urls, '{}'::text[])),
        'tracking_ids', to_jsonb(COALESCE(b.tracking_ids, '{}'::text[])),
        'uk_good_received', COALESCE((
          SELECT SUM(opi.received_qty)
          FROM public.pp_origin_parcel_items opi
          WHERE opi.purchase_batch_id = b.id
            AND opi.tenant_id = p_tenant_id
            AND opi.item_condition = 'good'
        ), 0),
        'uk_refund_qty', COALESCE(b.uk_refund_qty, 0),
        'uk_lost_qty', COALESCE(b.uk_lost_qty, 0),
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
              'status', p.status,
              'allocated_qty', COALESCE(p.allocated_qty, 0),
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
          FROM public.pp_origin_parcels p
          WHERE p.tenant_id = p_tenant_id
            AND p.purchase_batch_id = b.id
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

DROP FUNCTION IF EXISTS public.upsert_pp_batch_parcel(
  bigint, bigint, text, text, timestamptz, timestamptz, bigint, bigint
);

CREATE OR REPLACE FUNCTION public.upsert_pp_batch_parcel(
  p_tenant_id bigint,
  p_batch_id bigint,
  p_tracking_number text,
  p_tracking_url text DEFAULT NULL,
  p_dispatched_at timestamptz DEFAULT NULL,
  p_estimated_arrival_at timestamptz DEFAULT NULL,
  p_parcel_id bigint DEFAULT NULL,
  p_people_group_member_id bigint DEFAULT NULL,
  p_allocated_qty numeric DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $$
DECLARE
  v_batch public.pp_purchase_batches%ROWTYPE;
  v_line public.pp_order_lines%ROWTYPE;
  v_supplier_group_id bigint;
  v_tracking text := nullif(trim(coalesce(p_tracking_number, '')), '');
  v_url text := nullif(trim(coalesce(p_tracking_url, '')), '');
  v_other_allocated numeric := 0;
  v_alloc numeric;
BEGIN
  IF v_tracking IS NULL THEN
    RAISE EXCEPTION 'Tracking ID is required' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_batch
  FROM public.pp_purchase_batches b
  WHERE b.id = p_batch_id AND b.tenant_id = p_tenant_id AND b.deleted_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Purchase batch not found' USING ERRCODE = 'P0002';
  END IF;

  SELECT * INTO v_line
  FROM public.pp_order_lines l
  WHERE l.id = v_batch.order_line_id AND l.tenant_id = p_tenant_id AND l.deleted_at IS NULL;

  IF p_people_group_member_id IS NOT NULL THEN
    SELECT r.people_group_id INTO v_supplier_group_id
    FROM public._pp_resolve_proxy_supplier_member(p_tenant_id, p_people_group_member_id) r
    LIMIT 1;
    IF v_supplier_group_id IS NULL OR v_line.pp_supplier_group_id IS DISTINCT FROM v_supplier_group_id THEN
      RAISE EXCEPTION 'Not allowed for this order line' USING ERRCODE = '42501';
    END IF;
  ELSIF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  SELECT COALESCE(SUM(p.allocated_qty), 0) INTO v_other_allocated
  FROM public.pp_origin_parcels p
  WHERE p.tenant_id = p_tenant_id
    AND p.purchase_batch_id = p_batch_id
    AND p.status IN ('pending', 'received')
    AND (p_parcel_id IS NULL OR p.id <> p_parcel_id);

  v_alloc := p_allocated_qty;
  IF v_alloc IS NULL AND p_parcel_id IS NULL THEN
    v_alloc := GREATEST(0, COALESCE(v_batch.placed_qty, 0) - v_other_allocated);
  END IF;
  IF v_alloc IS NULL THEN
    v_alloc := 0;
  END IF;
  IF v_alloc < 0 THEN
    RAISE EXCEPTION 'Allocated qty cannot be negative' USING ERRCODE = '22023';
  END IF;
  IF v_other_allocated + v_alloc > COALESCE(v_batch.placed_qty, 0) + 0.0001 THEN
    RAISE EXCEPTION 'Allocated qty cannot exceed placed qty' USING ERRCODE = '22023';
  END IF;

  IF p_parcel_id IS NOT NULL THEN
    UPDATE public.pp_origin_parcels p
    SET tracking_number = v_tracking,
        tracking_url = v_url,
        dispatched_at = p_dispatched_at,
        estimated_arrival_at = p_estimated_arrival_at,
        purchase_batch_id = p_batch_id,
        allocated_qty = CASE WHEN p.status = 'pending' THEN v_alloc ELSE p.allocated_qty END,
        updated_at = now()
    WHERE p.id = p_parcel_id
      AND p.tenant_id = p_tenant_id
      AND p.order_line_id = v_batch.order_line_id;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Parcel not found' USING ERRCODE = 'P0002';
    END IF;
  ELSE
    INSERT INTO public.pp_origin_parcels (
      tenant_id, order_line_id, purchase_batch_id, tracking_number, tracking_url,
      dispatched_at, estimated_arrival_at, allocated_qty
    ) VALUES (
      p_tenant_id, v_batch.order_line_id, p_batch_id, v_tracking, v_url,
      p_dispatched_at, p_estimated_arrival_at, v_alloc
    )
    ON CONFLICT (tenant_id, order_line_id, tracking_number)
    DO UPDATE SET
      purchase_batch_id = EXCLUDED.purchase_batch_id,
      tracking_url = COALESCE(EXCLUDED.tracking_url, public.pp_origin_parcels.tracking_url),
      dispatched_at = COALESCE(EXCLUDED.dispatched_at, public.pp_origin_parcels.dispatched_at),
      estimated_arrival_at = COALESCE(EXCLUDED.estimated_arrival_at, public.pp_origin_parcels.estimated_arrival_at),
      allocated_qty = CASE
        WHEN public.pp_origin_parcels.status = 'pending' THEN EXCLUDED.allocated_qty
        ELSE public.pp_origin_parcels.allocated_qty
      END,
      updated_at = now();
  END IF;

  PERFORM public._pp_sync_tracking_from_parcels(p_tenant_id, v_batch.order_line_id, p_batch_id);
  RETURN public._pp_order_line_purchase_batches_json(p_tenant_id, v_batch.order_line_id);
END;
$$;

GRANT ALL ON FUNCTION public.upsert_pp_batch_parcel(
  bigint, bigint, text, text, timestamptz, timestamptz, bigint, bigint, numeric
) TO anon, authenticated, service_role;