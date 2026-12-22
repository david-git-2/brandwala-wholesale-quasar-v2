-- Ensure deleting a draft bill from desk releases any held stock on its lines back to sellable.

CREATE OR REPLACE FUNCTION public.delete_draft_bill_from_desk(p_bill_id bigint)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_b money_kernel.bills;
BEGIN
  SELECT * INTO v_b FROM money_kernel.bills WHERE id = p_bill_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'bill not found';
  END IF;
  IF NOT public.user_can_manage_books_tenant(v_b.tenant_id) THEN
    RAISE EXCEPTION 'Permission denied';
  END IF;
  IF v_b.status IS DISTINCT FROM 'draft' THEN
    RAISE EXCEPTION 'Only draft bills can be deleted';
  END IF;
  PERFORM money_kernel.fn_kernel_settlement_delete_allowed();
  PERFORM public.release_draft_sales_bill_stock(p_bill_id);
  DELETE FROM money_kernel.bill_lines WHERE bill_id = p_bill_id AND tenant_id = v_b.tenant_id;
  DELETE FROM money_kernel.bills WHERE id = p_bill_id AND tenant_id = v_b.tenant_id;
END;
$$;
