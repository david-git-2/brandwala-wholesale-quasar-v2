CREATE OR REPLACE FUNCTION "public"."delete_pp_shipment"(
    "p_tenant_id" bigint,
    "p_shipment_id" bigint
) RETURNS "void"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'money_kernel', 'public', 'pg_temp'
    AS $$
DECLARE
  v_ship public.pp_shipment%ROWTYPE;
  v_bill money_kernel.bills%ROWTYPE;
  v_line_id bigint;
  v_affected_line_ids bigint[];
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_ship
  FROM public.pp_shipment s
  WHERE s.id = p_shipment_id
    AND s.tenant_id = p_tenant_id
    AND s.deleted_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Shipment not found' USING ERRCODE = 'P0002';
  END IF;

  IF v_ship.cargo_bill_id IS NOT NULL THEN
    SELECT * INTO v_bill
    FROM money_kernel.bills b
    WHERE b.id = v_ship.cargo_bill_id
      AND b.tenant_id = p_tenant_id
    FOR UPDATE;

    IF FOUND THEN
      IF v_bill.status IS DISTINCT FROM 'draft' THEN
        RAISE EXCEPTION 'Cannot delete shipment: connected cargo bill #% is % (only draft bills can be deleted)',
          v_ship.cargo_bill_id, v_bill.status USING ERRCODE = '22023';
      END IF;

      PERFORM money_kernel.fn_kernel_settlement_delete_allowed();
      DELETE FROM money_kernel.bill_lines
      WHERE bill_id = v_ship.cargo_bill_id
        AND tenant_id = p_tenant_id;
      DELETE FROM money_kernel.bills
      WHERE id = v_ship.cargo_bill_id
        AND tenant_id = p_tenant_id;
    END IF;
  END IF;

  SELECT array_agg(DISTINCT sl.order_line_id) INTO v_affected_line_ids
  FROM public.pp_shipment_line sl
  WHERE sl.tenant_id = p_tenant_id
    AND sl.shipment_id = p_shipment_id
    AND sl.deleted_at IS NULL;

  UPDATE public.pp_shipment_line sl
  SET deleted_at = now(),
      updated_at = now()
  WHERE sl.tenant_id = p_tenant_id
    AND sl.shipment_id = p_shipment_id
    AND sl.deleted_at IS NULL;

  UPDATE public.pp_shipment s
  SET deleted_at = now(),
      cargo_bill_id = NULL,
      updated_at = now()
  WHERE s.id = p_shipment_id
    AND s.tenant_id = p_tenant_id;

  IF v_affected_line_ids IS NOT NULL THEN
    FOREACH v_line_id IN ARRAY v_affected_line_ids LOOP
      PERFORM public.pp_recompute_order_line_placement(p_tenant_id, v_line_id);
    END LOOP;
  END IF;
END;
$$;

GRANT ALL ON FUNCTION "public"."delete_pp_shipment"(bigint, bigint) TO "anon";
GRANT ALL ON FUNCTION "public"."delete_pp_shipment"(bigint, bigint) TO "authenticated";
GRANT ALL ON FUNCTION "public"."delete_pp_shipment"(bigint, bigint) TO "service_role";
