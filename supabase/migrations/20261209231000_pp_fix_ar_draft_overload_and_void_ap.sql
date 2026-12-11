-- Phase 3 gap fixes:
-- 1) Drop old 13-arg update_pp_ar_bill_draft overload (keep 14-arg with p_request_nonce)
-- 2) Update void_pp_store_ap_bill to void proxy_purchase_ap bills via money_kernel.rpc_void_bill

DROP FUNCTION IF EXISTS public.update_pp_ar_bill_draft(
  bigint,
  bigint,
  bigint[],
  numeric,
  numeric,
  text,
  date,
  jsonb,
  numeric,
  numeric,
  numeric,
  boolean,
  jsonb
);

CREATE OR REPLACE FUNCTION public.void_pp_store_ap_bill(
  p_tenant_id bigint,
  p_bill_id bigint
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'money_kernel', 'pg_temp'
AS $function$
DECLARE
  v_bill money_kernel.bills%ROWTYPE;
  v_void_res jsonb;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'void');

  SELECT * INTO v_bill
  FROM money_kernel.bills b
  WHERE b.id = p_bill_id
    AND b.tenant_id = p_tenant_id
    AND b.kind = 'proxy_purchase_ap'
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'AP Bill % not found', p_bill_id USING ERRCODE = 'P0002';
  END IF;

  IF v_bill.status = 'voided' THEN
    RETURN jsonb_build_object(
      'ok', true,
      'bill_id', p_bill_id,
      'status', 'voided',
      'idempotent', true
    );
  END IF;

  IF COALESCE(v_bill.paid_amount, 0) > 0 THEN
    RAISE EXCEPTION 'Cannot void Store AP Bill % with paid_amount > 0; issue an AP Vendor Credit Note instead',
      p_bill_id USING ERRCODE = '22023';
  END IF;

  v_void_res := public.rpc_void_bill(
    p_tenant_id,
    p_bill_id,
    'Voided Store AP Bill',
    false
  );

  RETURN v_void_res || jsonb_build_object('ok', true);
END;
$function$;
