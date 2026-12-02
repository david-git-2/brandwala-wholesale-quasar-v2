-- Allow deleting a draft proxy purchase AP bill and unlinking its order lines.

CREATE OR REPLACE FUNCTION "public"."delete_pp_ap_bill_draft"(
    "p_tenant_id" bigint,
    "p_bill_id" bigint
) RETURNS "void"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_bill money_kernel.bills%ROWTYPE;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  SELECT * INTO v_bill
  FROM money_kernel.bills b
  WHERE b.id = p_bill_id
    AND b.tenant_id = p_tenant_id
    AND b.kind = 'proxy_purchase_ap'
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: proxy purchase AP bill %', p_bill_id USING ERRCODE = 'P0002';
  END IF;

  IF v_bill.status IS DISTINCT FROM 'draft' THEN
    RAISE EXCEPTION 'invalid_state: only draft bills can be deleted (got %)', v_bill.status;
  END IF;

  UPDATE public.pp_order_lines l
  SET bill_id = NULL,
      updated_at = now()
  WHERE l.tenant_id = p_tenant_id
    AND l.bill_id = p_bill_id
    AND l.deleted_at IS NULL;

  DELETE FROM public.pp_report_ap_bill_snapshot s
  WHERE s.tenant_id = p_tenant_id
    AND s.ap_bill_id = p_bill_id;

  PERFORM money_kernel.fn_kernel_settlement_delete_allowed();
  DELETE FROM money_kernel.bill_lines
  WHERE bill_id = p_bill_id
    AND tenant_id = p_tenant_id;
  DELETE FROM money_kernel.bills
  WHERE id = p_bill_id
    AND tenant_id = p_tenant_id;
END;
$$;

ALTER FUNCTION "public"."delete_pp_ap_bill_draft"(bigint, bigint) OWNER TO "postgres";

GRANT ALL ON FUNCTION "public"."delete_pp_ap_bill_draft"(bigint, bigint) TO "anon", "authenticated", "service_role";
