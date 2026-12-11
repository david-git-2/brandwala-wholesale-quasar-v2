-- Staff can undo UK parcel arrival when qty is not on a cargo shipment.

CREATE OR REPLACE FUNCTION public.unreceive_pp_origin_parcel(
  p_tenant_id bigint,
  p_parcel_id bigint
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

  IF v_parcel.status <> 'received' THEN
    RAISE EXCEPTION 'Parcel is not marked arrived' USING ERRCODE = '22023';
  END IF;

  SELECT COALESCE(SUM(i.received_qty), 0) INTO v_this_good
  FROM public.pp_origin_parcel_items i
  WHERE i.parcel_id = p_parcel_id
    AND i.item_condition = 'good';

  v_after_good := GREATEST(
    0,
    public._pp_order_line_uk_good_sum(p_tenant_id, v_parcel.order_line_id) - v_this_good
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
    AND sl.order_line_id = v_parcel.order_line_id
    AND sl.deleted_at IS NULL;

  IF v_shipped > v_after_good THEN
    RAISE EXCEPTION
      'Cannot undo arrival: qty is already on a cargo shipment. Remove it from the flight first.'
      USING ERRCODE = '22023';
  END IF;

  DELETE FROM public.pp_uk_complaints c
  WHERE c.tenant_id = p_tenant_id
    AND c.parcel_id = p_parcel_id
    AND c.status = 'open'
    AND c.issue_type IN ('damaged', 'wrong_item');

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

  PERFORM public.pp_recompute_order_line_placement(p_tenant_id, v_parcel.order_line_id);

  RETURN jsonb_build_object('ok', true, 'parcel_id', p_parcel_id);
END;
$$;

GRANT EXECUTE ON FUNCTION public.unreceive_pp_origin_parcel(bigint, bigint)
  TO authenticated, service_role;
