CREATE OR REPLACE FUNCTION "public"."delete_pp_cargo_bill_draft"(
    "p_tenant_id" bigint,
    "p_shipment_id" bigint
) RETURNS "void"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_ship public.pp_shipment%ROWTYPE;
  v_bill money_kernel.bills%ROWTYPE;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  SELECT * INTO v_ship
  FROM public.pp_shipment s
  WHERE s.id = p_shipment_id
    AND s.tenant_id = p_tenant_id
    AND s.deleted_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Shipment not found' USING ERRCODE = 'P0002';
  END IF;

  IF v_ship.cargo_bill_id IS NULL THEN
    RAISE EXCEPTION 'invalid_state: shipment has no cargo bill';
  END IF;

  SELECT * INTO v_bill
  FROM money_kernel.bills b
  WHERE b.id = v_ship.cargo_bill_id
    AND b.tenant_id = p_tenant_id
    AND b.kind = 'proxy_purchase_cargo'
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: cargo bill %', v_ship.cargo_bill_id USING ERRCODE = 'P0002';
  END IF;

  IF v_bill.status IS DISTINCT FROM 'draft' THEN
    RAISE EXCEPTION 'invalid_state: only draft bills can be deleted (got %)', v_bill.status;
  END IF;

  PERFORM money_kernel.fn_kernel_settlement_delete_allowed();
  DELETE FROM money_kernel.bill_lines
  WHERE bill_id = v_ship.cargo_bill_id
    AND tenant_id = p_tenant_id;
  DELETE FROM money_kernel.bills
  WHERE id = v_ship.cargo_bill_id
    AND tenant_id = p_tenant_id;

  UPDATE public.pp_shipment s
  SET cargo_bill_id = NULL,
      updated_at = now()
  WHERE s.id = p_shipment_id
    AND s.tenant_id = p_tenant_id;
END;
$$;

GRANT ALL ON FUNCTION "public"."delete_pp_cargo_bill_draft"(bigint, bigint) TO "anon";
GRANT ALL ON FUNCTION "public"."delete_pp_cargo_bill_draft"(bigint, bigint) TO "authenticated";
GRANT ALL ON FUNCTION "public"."delete_pp_cargo_bill_draft"(bigint, bigint) TO "service_role";
