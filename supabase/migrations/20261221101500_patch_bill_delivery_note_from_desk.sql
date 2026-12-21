-- Persist delivery note line batch codes in money_kernel.bills.meta -> delivery_note.line_batches
CREATE OR REPLACE FUNCTION public.patch_bill_delivery_note_from_desk(
  p_tenant_id bigint,
  p_bill_id bigint,
  p_line_batches jsonb DEFAULT '{}'::jsonb
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO money_kernel, public, pg_temp
AS $$
DECLARE
  v_kernel money_kernel.bills;
  v_books_id bigint;
  v_meta_patch jsonb;
BEGIN
  IF p_tenant_id IS NULL OR p_bill_id IS NULL THEN
    RAISE EXCEPTION 'tenant_id and bill_id are required';
  END IF;

  v_books_id := public.resolve_books_tenant_id(p_tenant_id);

  SELECT * INTO v_kernel FROM money_kernel.bills WHERE id = p_bill_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'bill not found';
  END IF;

  IF v_kernel.tenant_id IS DISTINCT FROM v_books_id AND v_kernel.tenant_id IS DISTINCT FROM p_tenant_id THEN
    RAISE EXCEPTION 'Invoice not found for this tenant.';
  END IF;

  IF NOT public.user_can_manage_books_tenant(v_kernel.tenant_id) THEN
    RAISE EXCEPTION 'Permission denied';
  END IF;

  v_meta_patch := jsonb_build_object(
    'delivery_note',
    jsonb_build_object(
      'line_batches',
      COALESCE(p_line_batches, '{}'::jsonb)
    )
  );

  PERFORM public._kernel_patch_bill_header(p_bill_id, NULL, v_meta_patch, NULL);
END;
$$;

GRANT EXECUTE ON FUNCTION public.patch_bill_delivery_note_from_desk(bigint, bigint, jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.patch_bill_delivery_note_from_desk(bigint, bigint, jsonb) TO service_role;
