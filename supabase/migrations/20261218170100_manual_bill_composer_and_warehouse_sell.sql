-- Manual Bill Composer & Warehouse Sell Flow:
-- 1. Register dedicated bill kinds in money_kernel.bill_kind_registry
-- 2. Add rpc_ensure_external_profile(p_tenant_id) for External party fallback profile
-- 3. Update rpc_issue_bill to commit_sales_bill_stock for manual_warehouse_sale / compose stock bills

INSERT INTO money_kernel.bill_kind_registry
  (kind, numbering_prefix, required_meta, can_be_paid, description)
VALUES
  ('manual_warehouse_sale', 'INV-MW', '{}', true, 'Manual warehouse stock sale'),
  ('manual_ar', 'INV-MN', '{}', true, 'Manual AR descriptive bill'),
  ('manual_ap', 'AP-MN', '{}', true, 'Manual AP descriptive bill')
ON CONFLICT (kind) DO NOTHING;

CREATE OR REPLACE FUNCTION public.rpc_ensure_external_profile(
  p_tenant_id bigint
) RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, money_kernel, pg_temp
AS $$
DECLARE
  v_profile_id bigint;
BEGIN
  IF p_tenant_id IS NULL THEN
    RAISE EXCEPTION 'invalid_arguments: tenant_id required';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  SELECT p.id
    INTO v_profile_id
    FROM public.profiles p
   WHERE p.tenant_id = p_tenant_id
     AND p.profile_type = 'external'::public.profile_party_type
     AND p.deleted_at IS NULL
   ORDER BY p.id ASC
   LIMIT 1;

  IF v_profile_id IS NOT NULL THEN
    RETURN v_profile_id;
  END IF;

  v_profile_id := public.upsert_profile_for_party(
    p_tenant_id,
    'external'::public.profile_party_type,
    p_tenant_id,
    'External',
    NULL,
    NULL,
    '+880',
    NULL,
    false,
    NULL,
    true,
    NULL
  );

  RETURN v_profile_id;
END;
$$;

GRANT EXECUTE ON FUNCTION public.rpc_ensure_external_profile(bigint) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.rpc_issue_bill(
  p_tenant_id bigint,
  p_bill_id   bigint
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_books_rate numeric(15,6);
  v_exchange_rate numeric(15,6);
  v_bill money_kernel.bills;
  v_registry bill_kind_registry;
BEGIN
  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  SELECT * INTO v_bill FROM money_kernel.bills
    WHERE id = p_bill_id AND tenant_id = p_tenant_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: bill % in tenant %', p_bill_id, p_tenant_id;
  END IF;

  IF v_bill.status = 'issued' THEN
    RETURN jsonb_build_object(
      'bill_id', v_bill.id, 'invoice_no', v_bill.invoice_no,
      'status', 'issued', 'idempotent', true
    );
  END IF;
  IF v_bill.status <> 'draft' THEN
    RAISE EXCEPTION 'invalid_state: cannot issue bill with status %', v_bill.status;
  END IF;
  IF v_bill.from_profile_id IS NULL OR v_bill.to_profile_id IS NULL THEN
    RAISE EXCEPTION 'invalid_arguments: from_profile_id and to_profile_id required before issue';
  END IF;

  IF v_bill.total_amount IS NULL OR v_bill.total_amount <= 0 THEN
    RAISE EXCEPTION 'invalid_arguments: bill must have total_amount > 0 before issue';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM money_kernel.bill_lines bl
    WHERE bl.tenant_id = p_tenant_id AND bl.bill_id = p_bill_id
  ) THEN
    RAISE EXCEPTION 'invalid_arguments: at least one line is required before issue';
  END IF;

  SELECT * INTO v_registry FROM money_kernel.bill_kind_registry WHERE kind = v_bill.kind;
  IF NOT v_registry.can_be_issued THEN
    RAISE EXCEPTION 'invalid_state: kind % cannot be issued', v_bill.kind;
  END IF;

  IF EXISTS (
    SELECT 1
      FROM money_kernel.bill_lines bl
      LEFT JOIN public.global_shipment_items gsi ON gsi.id = bl.shipment_item_id
     WHERE bl.bill_id = p_bill_id
       AND bl.item_kind = 'stock'
       AND (
         bl.shipment_item_id IS NULL
         OR bl.global_stock_id IS NULL
         OR (
           bl.shipment_id IS NOT NULL
           AND gsi.id IS NOT NULL
           AND bl.shipment_id IS DISTINCT FROM gsi.shipment_id
         )
       )
  ) THEN
    RAISE EXCEPTION
      'invalid_arguments: stock bill lines require shipment_item_id, global_stock_id, and consistent shipment_id';
  END IF;

  IF (
    v_bill.kind = 'manual_warehouse_sale'
    OR (
      v_bill.source_type = 'compose'
      AND EXISTS (
        SELECT 1
          FROM money_kernel.bill_lines bl
         WHERE bl.bill_id = p_bill_id
           AND bl.global_stock_id IS NOT NULL
      )
    )
  ) THEN
    PERFORM public.commit_sales_bill_stock(p_bill_id);
  END IF;

  UPDATE money_kernel.bills
     SET status = 'issued', updated_at = now()
   WHERE id = p_bill_id;

  RETURN jsonb_build_object(
    'bill_id', v_bill.id, 'invoice_no', v_bill.invoice_no,
    'status', 'issued', 'idempotent', false
  );
END;
$$;
