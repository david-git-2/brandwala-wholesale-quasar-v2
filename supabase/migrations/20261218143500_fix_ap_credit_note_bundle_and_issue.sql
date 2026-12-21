-- Fix AP credit_note invoice_type in _get_bill_detail_bundle_from_kernel
-- and allow issuing draft AP credit notes via issue_ap_bill_from_desk.

CREATE OR REPLACE FUNCTION public._get_bill_detail_bundle_from_kernel(
  p_tenant_id bigint,
  p_bill_id bigint
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public, money_kernel, pg_temp
AS $$
DECLARE
  v_parent_id bigint;
  v_b money_kernel.bills%rowtype;
  v_parent_b money_kernel.bills%rowtype;
  v_invoice_type text;
  v_invoice_status text;
  v_payment_status text;
  v_ap_kind text;
  v_counterparty_id bigint;
  v_bill_json jsonb;
  v_lines_json jsonb;
  v_payments_json jsonb;
  v_allocs_json jsonb;
  v_adjustments_json jsonb;
  v_alloc_total numeric;
  v_applied_credit numeric;
  v_credit_open numeric;
  v_refund_received numeric;
  v_net_settled numeric;
  v_net_due numeric;
  v_overpaid numeric;
  v_balances_json jsonb;
BEGIN
  v_parent_id := public.resolve_books_tenant_id(p_tenant_id);

  IF NOT (
    public.user_can_manage_books_tenant(v_parent_id)
    OR public.membership_has_module_action(v_parent_id, 'global_invoice', 'view')
  ) THEN
    RAISE EXCEPTION 'Access denied';
  END IF;

  SELECT * INTO v_b
  FROM money_kernel.bills
  WHERE id = p_bill_id AND tenant_id = v_parent_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'bill not found';
  END IF;

  v_invoice_type := NULL;
  IF v_b.kind IN ('credit_note', 'debit_note') AND v_b.parent_bill_id IS NOT NULL THEN
    SELECT * INTO v_parent_b
    FROM money_kernel.bills
    WHERE id = v_b.parent_bill_id AND tenant_id = v_parent_id;
    IF FOUND THEN
      v_invoice_type := public._desk_kernel_kind_invoice_type(v_parent_b.kind);
    END IF;
  END IF;
  v_invoice_type := COALESCE(v_invoice_type, public._desk_kernel_kind_invoice_type(v_b.kind));

  v_invoice_status := CASE v_b.status
    WHEN 'draft' THEN 'draft'
    WHEN 'voided' THEN 'voided'
    WHEN 'proforma_generated' THEN 'draft'
    ELSE 'issued'
  END;
  v_payment_status := public._desk_kernel_status_payment(v_b.status, v_b.due_amount);
  v_ap_kind := COALESCE(v_b.meta->>'ap_kind', NULL);

  v_counterparty_id := COALESCE(
    v_b.counterparty_profile_id,
    CASE
      WHEN v_b.kind IN ('credit_note', 'debit_note') AND v_invoice_type = 'ap' THEN v_b.from_profile_id
      WHEN v_b.kind IN ('credit_note', 'debit_note') THEN v_b.to_profile_id
      WHEN v_invoice_type = 'ap' THEN v_b.to_profile_id
      ELSE v_b.from_profile_id
    END
  );

  v_bill_json := jsonb_build_object(
    'id', v_b.id,
    'tenant_id', v_b.tenant_id,
    'invoice_no', v_b.invoice_no,
    'invoice_date', v_b.invoice_date,
    'due_date', v_b.due_date,
    'invoice_type', v_invoice_type,
    'invoice_status', v_invoice_status,
    'payment_status', v_payment_status,
    'document_kind', CASE v_b.kind WHEN 'credit_note' THEN 'credit_note' WHEN 'debit_note' THEN 'debit_note' ELSE 'standard' END,
    'total_amount', v_b.total_amount,
    'due_amount', v_b.due_amount,
    'paid_amount', v_b.paid_amount,
    'written_off_amount', COALESCE(v_b.written_off_amount, 0),
    'currency_code', v_b.currency_code,
    'from_profile_id', v_b.from_profile_id,
    'to_profile_id', v_b.to_profile_id,
    'profile_id', v_counterparty_id,
    'source_type', v_b.source_type,
    'source_id', v_b.source_id,
    'source_key', v_b.source_key,
    'parent_bill_id', v_b.parent_bill_id,
    'ap_kind', v_ap_kind,
    'channel_meta', coalesce(v_b.meta, '{}'::jsonb) || jsonb_build_object('money_kernel_v2', true),
    'settlement_kind', nullif(v_b.meta->>'delivery_kind', ''),
    'note', v_b.note,
    'spine', 'kernel',
    'kernel_kind', v_b.kind
  )
  || jsonb_build_object(
    'profiles', public._desk_profile_json_public(v_counterparty_id),
    'from_profile', public._desk_profile_json_public(v_b.from_profile_id),
    'to_profile', public._desk_profile_json_public(v_b.to_profile_id)
  );

  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'id', bl.id,
      'invoice_id', bl.bill_id,
      'line_kind', bl.item_kind,
      'name_snapshot', bl.description,
      'quantity', bl.quantity,
      'sell_price_amount', bl.unit_price,
      'line_discount_amount', 0,
      'line_total_amount', bl.line_total,
      'return_quantity', 0,
      'currency_code', v_b.currency_code,
      'books_amount', bl.line_total,
      'global_stock_id', bl.global_stock_id,
      'shipment_item_id', bl.shipment_item_id,
      'product_id', bl.product_id,
      'line_meta', bl.meta
    )
    ORDER BY bl.line_no, bl.id
  ), '[]'::jsonb)
  INTO v_lines_json
  FROM money_kernel.bill_lines bl
  WHERE bl.bill_id = v_b.id AND bl.tenant_id = v_parent_id;

  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'id', bs.id,
      'tenant_id', bs.tenant_id,
      'payment_id', bs.pays_id,
      'invoice_id', bs.bill_id,
      'global_invoice_id', bs.bill_id,
      'bill_id', bs.bill_id,
      'amount', bs.allocated_books_amount,
      'allocated_amount', bs.allocated_amount,
      'allocated_books_amount', bs.allocated_books_amount,
      'settlement_kind', bs.settlement_kind,
      'source_bill_id', bs.source_bill_id,
      'created_at', bs.created_at
    )
    ORDER BY bs.created_at DESC, bs.id DESC
  ), '[]'::jsonb)
  INTO v_allocs_json
  FROM money_kernel.bill_settlements bs
  WHERE bs.bill_id = v_b.id AND bs.tenant_id = v_parent_id;

  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'id', p.id,
      'tenant_id', p.tenant_id,
      'payment_no', p.pay_no,
      'direction', p.direction,
      'source', COALESCE(p.refs->>'source', p.purpose),
      'status', p.status,
      'received_on', p.paid_on,
      'paid_on', p.paid_on,
      'amount', p.books_amount,
      'txn_amount', p.amount,
      'currency_code', p.currency_code,
      'exchange_rate', p.books_rate,
      'note', p.note,
      'profile_id', COALESCE(p.from_profile_id, p.to_profile_id),
      'created_at', p.created_at,
      'allocation_amount', bs.allocated_books_amount
    )
    ORDER BY p.paid_on DESC, p.id DESC
  ), '[]'::jsonb)
  INTO v_payments_json
  FROM money_kernel.bill_settlements bs
  JOIN money_kernel.pays p ON p.id = bs.pays_id AND p.tenant_id = bs.tenant_id
  WHERE bs.bill_id = v_b.id AND bs.tenant_id = v_parent_id;

  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'id', c.id,
      'invoice_no', c.invoice_no,
      'invoice_date', c.invoice_date,
      'invoice_status', CASE c.status WHEN 'draft' THEN 'draft' WHEN 'voided' THEN 'voided' ELSE 'issued' END,
      'payment_status', public._desk_kernel_status_payment(c.status, c.due_amount),
      'document_kind', c.kind,
      'total_amount', c.total_amount,
      'due_amount', c.due_amount,
      'paid_amount', c.paid_amount,
      'note', c.note,
      'parent_bill_id', c.parent_bill_id,
      'currency_code', c.currency_code
    )
    ORDER BY c.id DESC
  ), '[]'::jsonb)
  INTO v_adjustments_json
  FROM money_kernel.bills c
  WHERE c.parent_bill_id = v_b.id
    AND c.tenant_id = v_parent_id
    AND c.kind IN ('credit_note', 'debit_note');

  SELECT COALESCE(SUM(bs.allocated_amount), 0)
  INTO v_alloc_total
  FROM money_kernel.bill_settlements bs
  JOIN money_kernel.pays p ON p.id = bs.pays_id AND p.tenant_id = bs.tenant_id
  WHERE bs.bill_id = v_b.id
    AND bs.tenant_id = v_parent_id
    AND bs.settlement_kind = 'pay'
    AND p.status = 'posted';

  SELECT COALESCE(SUM(bs.allocated_amount), 0)
  INTO v_applied_credit
  FROM money_kernel.bill_settlements bs
  WHERE bs.bill_id = v_b.id
    AND bs.tenant_id = v_parent_id
    AND bs.settlement_kind = 'credit_apply';

  SELECT COALESCE(SUM(c.due_amount), 0)
  INTO v_credit_open
  FROM money_kernel.bills c
  WHERE c.parent_bill_id = v_b.id
    AND c.tenant_id = v_parent_id
    AND c.kind = 'credit_note'
    AND c.status IN ('issued', 'partial');

  SELECT COALESCE(SUM(p.amount), 0)
  INTO v_refund_received
  FROM money_kernel.bills c
  JOIN money_kernel.bill_settlements bs ON bs.bill_id = c.id AND bs.tenant_id = c.tenant_id
  JOIN money_kernel.pays p ON p.id = bs.pays_id AND p.tenant_id = bs.tenant_id
  WHERE c.parent_bill_id = v_b.id
    AND c.tenant_id = v_parent_id
    AND c.kind = 'credit_note'
    AND p.status = 'posted';

  v_net_settled := COALESCE(v_b.paid_amount, 0);
  v_net_due := GREATEST(COALESCE(v_b.due_amount, 0), 0);
  v_overpaid := GREATEST(COALESCE(v_b.paid_amount, 0) - COALESCE(v_b.total_amount, 0), 0);

  v_balances_json := jsonb_build_object(
    'total_amount', v_b.total_amount,
    'allocated_payments', v_alloc_total,
    'applied_credit', v_applied_credit,
    'written_off_amount', COALESCE(v_b.written_off_amount, 0),
    'net_settled', v_net_settled,
    'net_due', v_net_due,
    'overpaid', v_overpaid,
    'credit_open', v_credit_open,
    'refund_received', v_refund_received
  );

  RETURN jsonb_build_object(
    'bill', v_bill_json,
    'billLines', v_lines_json,
    'payments', v_payments_json,
    'allocations', v_allocs_json,
    'adjustments', v_adjustments_json,
    'balances', v_balances_json,
    'spine', 'kernel'
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.issue_ap_bill_from_desk(
  p_bill_id bigint
) RETURNS public.bills
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public, money_kernel, pg_temp
AS $$
DECLARE
  v_bill   public.bills;
  v_kernel money_kernel.bills;
  v_parent money_kernel.bills;
  v_result public.bills;
  v_issue  jsonb;
  v_shipment_id bigint;
  v_is_ap_credit_note boolean := false;
BEGIN
  SELECT * INTO v_kernel
    FROM money_kernel.bills
   WHERE id = p_bill_id
   FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'bill not found';
  END IF;

  IF v_kernel.kind = 'credit_note' AND v_kernel.parent_bill_id IS NOT NULL THEN
    SELECT * INTO v_parent
      FROM money_kernel.bills
     WHERE id = v_kernel.parent_bill_id AND tenant_id = v_kernel.tenant_id;
    IF FOUND AND public._desk_kernel_kind_invoice_type(v_parent.kind) = 'ap' THEN
      v_is_ap_credit_note := true;
    END IF;
  END IF;

  IF NOT v_is_ap_credit_note AND public._desk_kernel_kind_invoice_type(v_kernel.kind) IS DISTINCT FROM 'ap' THEN
    RAISE EXCEPTION 'Only AP bills can be issued from the bills desk';
  END IF;

  IF v_kernel.kind IN ('credit_note', 'debit_note') AND NOT v_is_ap_credit_note THEN
    RAISE EXCEPTION 'Only standard AP bills or AP credit notes can be issued from the bills desk';
  END IF;

  IF v_kernel.status IS DISTINCT FROM 'draft' THEN
    RAISE EXCEPTION 'Only draft AP bills can be issued from the bills desk';
  END IF;

  IF COALESCE(v_kernel.total_amount, 0) <= 0 THEN
    RAISE EXCEPTION 'Bill total must be greater than zero';
  END IF;

  IF NOT public.user_can_manage_books_tenant(v_kernel.tenant_id) THEN
    RAISE EXCEPTION 'Permission denied';
  END IF;

  IF NOT v_is_ap_credit_note THEN
    v_shipment_id := NULLIF(v_kernel.meta->>'shipment_id', '')::bigint;
    IF v_shipment_id IS NULL AND v_kernel.source_type = 'shipment_cost' THEN
      v_shipment_id := NULLIF(BTRIM(v_kernel.source_id), '')::bigint;
    END IF;
    IF v_shipment_id IS NOT NULL THEN
      PERFORM public._assert_shipment_ap_issue_allowed(v_shipment_id);
    END IF;
  END IF;

  PERFORM set_config('app.bill_desk_issue_shipment_ap', '1', true);
  PERFORM set_config('app.shipment_ap_issue', '1', true);
  BEGIN
    v_issue := public.rpc_issue_bill(v_kernel.tenant_id, p_bill_id);
  EXCEPTION
    WHEN OTHERS THEN
      PERFORM set_config('app.bill_desk_issue_shipment_ap', '0', true);
      PERFORM set_config('app.shipment_ap_issue', '0', true);
      RAISE;
  END;
  PERFORM set_config('app.bill_desk_issue_shipment_ap', '0', true);
  PERFORM set_config('app.shipment_ap_issue', '0', true);

  IF COALESCE((v_issue->>'success')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION 'Could not issue AP bill: %', COALESCE(v_issue::text, 'unknown error');
  END IF;

  SELECT * INTO v_result FROM public.bills WHERE id = p_bill_id;
  RETURN v_result;
END;
$$;
