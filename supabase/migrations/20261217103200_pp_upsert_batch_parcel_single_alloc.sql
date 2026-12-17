-- One pp_batch_parcel_alloc row per batch: repointing replaces the prior parcel link.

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
  v_tracking text := nullif(btrim(coalesce(p_tracking_number, '')), '');
  v_url text := nullif(btrim(coalesce(p_tracking_url, '')), '');
  v_alloc numeric;
  v_parcel_id bigint;
  v_existing_parcel_id bigint;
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

  v_alloc := p_allocated_qty;
  IF v_alloc IS NULL THEN
    v_alloc := COALESCE(v_batch.placed_qty, 0);
  END IF;
  IF v_alloc < 0 THEN
    RAISE EXCEPTION 'Allocated qty cannot be negative' USING ERRCODE = '22023';
  END IF;
  IF v_alloc > COALESCE(v_batch.placed_qty, 0) + 0.0001 THEN
    RAISE EXCEPTION 'Allocated qty cannot exceed placed qty' USING ERRCODE = '22023';
  END IF;

  v_parcel_id := p_parcel_id;

  IF v_parcel_id IS NULL THEN
    v_existing_parcel_id := public._pp_find_order_parcel_by_tracking(
      p_tenant_id,
      v_batch.pp_supplier_group_id,
      v_batch.origin_order_number,
      v_tracking
    );
    IF v_existing_parcel_id IS NOT NULL THEN
      v_parcel_id := v_existing_parcel_id;
    END IF;
  END IF;

  IF v_parcel_id IS NOT NULL THEN
    UPDATE public.pp_origin_parcels p
    SET tracking_number = v_tracking,
        tracking_url = v_url,
        dispatched_at = p_dispatched_at,
        estimated_arrival_at = p_estimated_arrival_at,
        origin_order_number = COALESCE(p.origin_order_number, v_batch.origin_order_number),
        pp_supplier_group_id = COALESCE(p.pp_supplier_group_id, v_batch.pp_supplier_group_id),
        purchase_batch_id = COALESCE(p.purchase_batch_id, p_batch_id),
        updated_at = now()
    WHERE p.id = v_parcel_id
      AND p.tenant_id = p_tenant_id;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Parcel not found' USING ERRCODE = 'P0002';
    END IF;
  ELSE
    IF EXISTS (
      SELECT 1
      FROM public.pp_origin_parcels p
      WHERE p.tenant_id = p_tenant_id
        AND p.pp_supplier_group_id = v_batch.pp_supplier_group_id
        AND lower(btrim(p.origin_order_number)) = lower(btrim(v_batch.origin_order_number))
        AND lower(btrim(p.tracking_number)) = lower(v_tracking)
    ) THEN
      RAISE EXCEPTION 'Tracking ID already exists on this order' USING ERRCODE = '22023';
    END IF;

    INSERT INTO public.pp_origin_parcels (
      tenant_id, order_line_id, purchase_batch_id, origin_order_number, pp_supplier_group_id,
      tracking_number, tracking_url, dispatched_at, estimated_arrival_at, allocated_qty
    ) VALUES (
      p_tenant_id, v_batch.order_line_id, p_batch_id, v_batch.origin_order_number, v_batch.pp_supplier_group_id,
      v_tracking, v_url, p_dispatched_at, p_estimated_arrival_at, v_alloc
    )
    RETURNING id INTO v_parcel_id;
  END IF;

  INSERT INTO public.pp_batch_parcel_alloc (tenant_id, purchase_batch_id, parcel_id, allocated_qty)
  VALUES (p_tenant_id, p_batch_id, v_parcel_id, v_alloc)
  ON CONFLICT (purchase_batch_id) DO UPDATE
  SET parcel_id = EXCLUDED.parcel_id,
      allocated_qty = EXCLUDED.allocated_qty,
      updated_at = now();

  UPDATE public.pp_origin_parcels p
  SET allocated_qty = CASE
        WHEN p.status = 'pending' THEN (
          SELECT COALESCE(SUM(a.allocated_qty), 0)
          FROM public.pp_batch_parcel_alloc a
          WHERE a.parcel_id = p.id
        )
        ELSE p.allocated_qty
      END,
      updated_at = now()
  WHERE p.id = v_parcel_id;

  PERFORM public._pp_sync_tracking_from_parcels(p_tenant_id, v_batch.order_line_id, p_batch_id);
  RETURN public._pp_order_line_purchase_batches_json(p_tenant_id, v_batch.order_line_id);
END;
$$;