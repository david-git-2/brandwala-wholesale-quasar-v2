CREATE OR REPLACE FUNCTION "public"."get_pp_shipment"(
    "p_tenant_id" bigint,
    "p_shipment_id" bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_row public.pp_shipment%ROWTYPE;
  v_bill money_kernel.bills%ROWTYPE;
  v_base jsonb;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_row
  FROM public.pp_shipment s
  WHERE s.id = p_shipment_id
    AND s.tenant_id = p_tenant_id
    AND s.deleted_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Shipment not found' USING ERRCODE = 'P0002';
  END IF;

  v_base := public._pp_shipment_to_json(v_row);

  IF v_row.cargo_bill_id IS NULL THEN
    RETURN v_base;
  END IF;

  SELECT * INTO v_bill
  FROM money_kernel.bills b
  WHERE b.id = v_row.cargo_bill_id
    AND b.tenant_id = p_tenant_id;

  IF NOT FOUND THEN
    RETURN v_base;
  END IF;

  RETURN v_base || jsonb_build_object(
    'cargo_bill_invoice_no', v_bill.invoice_no,
    'cargo_bill_status', v_bill.status,
    'cargo_bill_currency_code', v_bill.currency_code,
    'cargo_bill_total_amount', v_bill.total_amount,
    'cargo_bill_note', v_bill.note
  );
END;
$$;
