CREATE OR REPLACE FUNCTION public.list_pp_ap_bills(
    p_tenant_id bigint,
    p_limit integer DEFAULT 100
) RETURNS jsonb
    LANGUAGE plpgsql
    STABLE
    SECURITY DEFINER
    SET search_path TO public, money_kernel, pg_temp
    AS $$
DECLARE
  v_limit integer;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  v_limit := greatest(1, least(COALESCE(p_limit, 100), 500));

  RETURN (
    SELECT COALESCE(jsonb_agg(q.row_json ORDER BY q.bill_id DESC), '[]'::jsonb)
    FROM (
      SELECT
        b.id AS bill_id,
        jsonb_build_object(
          'bill_id', b.id,
          'kind', b.kind,
          'status', b.status,
          'invoice_no', b.invoice_no,
          'invoice_date', b.invoice_date,
          'currency_code', b.currency_code,
          'total_amount', b.total_amount,
          'paid_amount', b.paid_amount,
          'due_amount', b.due_amount,
          'note', b.note,
          'created_at', b.created_at,
          'updated_at', b.updated_at
        ) AS row_json
      FROM money_kernel.bills b
      WHERE b.tenant_id = p_tenant_id
        AND b.kind = 'proxy_purchase_ap'
        AND b.status <> 'voided'
      ORDER BY b.id DESC
      LIMIT v_limit
    ) q
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public.list_pp_ap_bills(bigint, integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.list_pp_ap_bills(bigint, integer) TO service_role;