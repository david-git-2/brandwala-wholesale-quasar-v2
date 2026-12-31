-- Forward migration:
-- 1. create_catalog_shop_order_wholesale_draft_bill: pass shop_order_id in payload so rpc_create_bill sets source_entity
-- 2. create_bill_adjustment: pass from_profile_id, to_profile_id (swapped for credit_note), and counterparty_profile_id from parent bill

CREATE OR REPLACE FUNCTION public.create_catalog_shop_order_wholesale_draft_bill(
  p_tenant_id bigint,
  p_order_id bigint,
  p_settlement_kind public.bill_settlement_kind DEFAULT 'take'::public.bill_settlement_kind
)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'money_kernel', 'public', 'pg_temp'
AS $function$
DECLARE
  v_order public.shop_orders%rowtype;
  v_built jsonb;
  v_payload jsonb;
  v_result jsonb;
  v_invoice_id bigint;
  v_bill public.bills%rowtype;
BEGIN
  IF p_tenant_id IS NULL OR p_order_id IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'tenant_id and order_id required');
  END IF;

  IF NOT public.is_tenant_staff(p_tenant_id) THEN
    RETURN jsonb_build_object('success', false, 'error', 'access denied');
  END IF;

  SELECT * INTO v_order FROM public.shop_orders WHERE id = p_order_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'error', 'order not found');
  END IF;

  IF v_order.tenant_id IS DISTINCT FROM p_tenant_id THEN
    RETURN jsonb_build_object('success', false, 'error', 'tenant mismatch');
  END IF;

  v_built := public.build_catalog_shop_order_wholesale_draft_payload(p_order_id, p_settlement_kind);
  IF coalesce(v_built->>'success', 'false') <> 'true' THEN
    RETURN v_built;
  END IF;

  v_payload := (v_built->'payload') || jsonb_build_object('shop_order_id', p_order_id);
  v_result := public.create_sales_invoice_from_payload(p_tenant_id, v_payload);

  IF coalesce(v_result->>'success', 'false') <> 'true' THEN
    RETURN coalesce(
      v_result,
      jsonb_build_object('success', false, 'error', 'failed to create draft bill')
    );
  END IF;

  v_invoice_id := nullif(v_result->>'invoice_id', '')::bigint;
  IF v_invoice_id IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'invoice_id missing');
  END IF;

  UPDATE money_kernel.bills
  SET
    source_entity = 'public.shop_orders',
    source_type = 'shop_order',
    source_id = p_order_id::text,
    meta = coalesce(meta, '{}'::jsonb) || jsonb_build_object('shop_order_id', p_order_id),
    updated_at = now()
  WHERE id = v_invoice_id;

  SELECT * INTO v_bill FROM public.bills WHERE id = v_invoice_id;

  RETURN jsonb_build_object(
    'success', true,
    'invoice_id', v_invoice_id,
    'invoice_no', v_bill.invoice_no,
    'invoice_status', v_bill.invoice_status,
    'settlement_kind', v_bill.settlement_kind,
    'order_id', p_order_id
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.create_bill_adjustment(
  p_parent_bill_id bigint,
  p_kind text,
  p_amount numeric,
  p_reason text,
  p_issue boolean DEFAULT true,
  p_refund_amount numeric DEFAULT NULL::numeric,
  p_cashbook_point_id bigint DEFAULT NULL::bigint,
  p_lines jsonb DEFAULT '[]'::jsonb
)
 RETURNS public.bills
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'money_kernel', 'public', 'pg_temp'
AS $function$
DECLARE
  v_parent money_kernel.bills;
  v_kind text;
  v_amount numeric(12, 2);
  v_reason text;
  v_rpc jsonb;
  v_bill_id bigint;
  v_row public.bills;
BEGIN
  IF p_parent_bill_id IS NULL THEN
    RAISE EXCEPTION 'parent_bill_id is required';
  END IF;

  v_kind := CASE lower(trim(coalesce(p_kind, '')))
    WHEN 'credit_note' THEN 'credit_note'
    WHEN 'credit' THEN 'credit_note'
    WHEN 'debit_note' THEN 'debit_note'
    WHEN 'debit' THEN 'debit_note'
    ELSE NULL
  END;
  IF v_kind IS NULL THEN
    RAISE EXCEPTION 'kind must be credit_note or debit_note';
  END IF;

  v_reason := nullif(trim(coalesce(p_reason, '')), '');
  IF v_reason IS NULL THEN
    RAISE EXCEPTION 'reason is required';
  END IF;

  SELECT * INTO v_parent FROM money_kernel.bills WHERE id = p_parent_bill_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'bill not found';
  END IF;
  IF v_parent.status NOT IN ('issued', 'partial', 'paid', 'written_off') THEN
    RAISE EXCEPTION 'parent bill must be issued';
  END IF;

  IF NOT (
    coalesce(auth.role(), '') = 'service_role'
    OR public.user_can_manage_books_tenant(v_parent.tenant_id)
    OR public.membership_has_module_action(v_parent.tenant_id, 'global_invoice', 'edit')
  ) THEN
    RAISE EXCEPTION 'Permission denied';
  END IF;

  v_amount := round(coalesce(p_amount, 0), 2);
  IF v_amount <= 0 THEN
    RAISE EXCEPTION 'amount must be greater than zero';
  END IF;

  v_rpc := public.rpc_create_bill(jsonb_strip_nulls(jsonb_build_object(
    'tenant_id', v_parent.tenant_id,
    'kind', v_kind,
    'parent_bill_id', p_parent_bill_id,
    'from_profile_id', CASE WHEN v_kind = 'credit_note' THEN v_parent.to_profile_id ELSE v_parent.from_profile_id END,
    'to_profile_id', CASE WHEN v_kind = 'credit_note' THEN v_parent.from_profile_id ELSE v_parent.to_profile_id END,
    'counterparty_profile_id', v_parent.counterparty_profile_id,
    'currency_code', v_parent.currency_code,
    'note', v_reason,
    'auto_issue', coalesce(p_issue, true),
    'meta', jsonb_build_object(
      'reason', v_reason,
      'adjustment_reason', v_reason,
      'subtotal_amount', v_amount
    ),
    'lines', jsonb_build_array(jsonb_build_object(
      'item_kind', 'charge',
      'description', v_reason,
      'quantity', 1,
      'unit_price', v_amount,
      'line_total', v_amount
    ))
  )));

  v_bill_id := nullif(v_rpc->>'bill_id', '')::bigint;
  IF v_bill_id IS NULL THEN
    RAISE EXCEPTION '%', coalesce(v_rpc->>'error', 'create_bill_adjustment failed');
  END IF;

  SELECT * INTO v_row FROM public.bills WHERE id = v_bill_id;
  RETURN v_row;
END;
$function$;
