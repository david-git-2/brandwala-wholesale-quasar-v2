-- get_bill_desk_row calls _get_bill_detail_bundle_from_kernel (cashbook provision).
-- STABLE ran in a read-only txn (SQLSTATE 25006) on bill preview/print.

CREATE OR REPLACE FUNCTION public.get_bill_desk_row(p_bill_id bigint)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_tenant_id bigint;
BEGIN
  SELECT tenant_id INTO v_tenant_id FROM money_kernel.bills WHERE id = p_bill_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'bill not found';
  END IF;
  RETURN public._get_bill_detail_bundle_from_kernel(v_tenant_id, p_bill_id)->'bill';
END;
$$;
