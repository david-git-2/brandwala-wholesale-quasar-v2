-- Restore required_meta, source idempotency, and credit_note parent/profile-swap
-- guards in rpc_create_bill that were omitted when hold_draft_sales_bill_stock was added.
CREATE OR REPLACE FUNCTION public.rpc_create_bill(
  p_payload jsonb
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_tenant_id     bigint := (p_payload->>'tenant_id')::bigint;
  v_kind          text   := p_payload->>'kind';
  v_source_entity text   := NULLIF(btrim(p_payload->>'source_entity'), '');
  v_source_type   text   := NULLIF(btrim(p_payload->>'source_type'), '');
  v_source_id     text   := NULLIF(btrim(p_payload->>'source_id'), '');
  v_source_key    text   := NULLIF(btrim(p_payload->>'source_key'), '');
  v_idem          text   := NULLIF(btrim(p_payload->>'idempotency_key'), '');
  v_lines         jsonb  := COALESCE(p_payload->'lines', '[]'::jsonb);
  v_line          jsonb;
  v_total         numeric(18,4) := 0;
  v_lines_sum     numeric(18,4) := 0;
  v_bill_discount numeric(18,4) := 0;
  v_line_discount numeric(18,4) := 0;
  v_line_total    numeric(18,4);
  v_qty           numeric(18,4);
  v_price         numeric(18,4);
  v_meta          jsonb  := COALESCE(p_payload->'meta', '{}'::jsonb);
  v_invoice_no    text;
  v_bill          money_kernel.bills;
  v_existing      money_kernel.bills;
  v_registry      bill_kind_registry;
  v_required_key  text;
BEGIN
  IF v_tenant_id IS NULL OR v_kind IS NULL THEN
    RAISE EXCEPTION 'invalid_arguments: tenant_id and kind are required';
  END IF;
  PERFORM public.assert_kernel_money_access(v_tenant_id, 'bills');

  SELECT * INTO v_registry FROM money_kernel.bill_kind_registry
    WHERE kind = v_kind AND is_active = true;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'invalid_arguments: unknown or inactive bill kind %', v_kind;
  END IF;

  FOREACH v_required_key IN ARRAY v_registry.required_meta LOOP
    IF NOT (v_meta ? v_required_key) THEN
      RAISE EXCEPTION
        'invalid_arguments: kind % requires meta key %', v_kind, v_required_key;
    END IF;
  END LOOP;

  IF v_idem IS NOT NULL THEN
    SELECT * INTO v_existing FROM money_kernel.bills
     WHERE tenant_id = v_tenant_id AND idempotency_key = v_idem AND status <> 'voided';
    IF FOUND THEN
      RETURN jsonb_build_object(
        'bill_id', v_existing.id, 'invoice_no', v_existing.invoice_no,
        'status', v_existing.status, 'kind', v_existing.kind,
        'total_amount', v_existing.total_amount, 'due_amount', v_existing.due_amount,
        'idempotent', true
      );
    END IF;
  END IF;

  IF v_source_id IS NOT NULL
     AND (v_source_entity IS NOT NULL OR v_source_type IS NOT NULL) THEN
    SELECT * INTO v_existing FROM money_kernel.bills
      WHERE tenant_id = v_tenant_id
        AND source_id = v_source_id
        AND COALESCE(source_key, '') = COALESCE(v_source_key, '')
        AND status <> 'voided'
        AND (
          (v_source_entity IS NOT NULL AND source_entity IS NOT DISTINCT FROM v_source_entity)
          OR (v_source_entity IS NULL AND source_type IS NOT DISTINCT FROM v_source_type)
        );
    IF FOUND THEN
      RETURN jsonb_build_object(
        'bill_id', v_existing.id, 'invoice_no', v_existing.invoice_no,
        'status', v_existing.status, 'kind', v_existing.kind,
        'total_amount', v_existing.total_amount, 'due_amount', v_existing.due_amount,
        'idempotent', true
      );
    END IF;
  END IF;

  FOR v_line IN SELECT * FROM jsonb_array_elements(v_lines) LOOP
    v_qty   := COALESCE((v_line->>'quantity')::numeric, 1);
    v_price := COALESCE((v_line->>'unit_price')::numeric, 0);
    v_line_discount := GREATEST(COALESCE(
      (v_line->>'line_discount_amount')::numeric,
      (v_line->'meta'->>'line_discount_amount')::numeric,
      0
    ), 0);
    v_line_total := COALESCE(
      (v_line->>'line_total')::numeric,
      GREATEST((v_qty * v_price) - v_line_discount, 0)
    );
    v_lines_sum := v_lines_sum + v_line_total;
    PERFORM money_kernel.validate_bill_source_plug(
      v_line->>'source_entity', NULL, v_line->>'source_id', NULL
    );
  END LOOP;

  v_bill_discount := LEAST(
    GREATEST(COALESCE(
      (p_payload->>'discount_amount')::numeric,
      (v_meta->>'discount_amount')::numeric,
      0
    ), 0),
    v_lines_sum
  );
  v_total := GREATEST(v_lines_sum - v_bill_discount, 0);
  IF v_bill_discount > 0 OR v_meta ? 'discount_amount' THEN
    v_meta := v_meta || jsonb_build_object(
      'subtotal_amount', v_lines_sum,
      'discount_amount', v_bill_discount
    );
  END IF;

  IF (p_payload->>'total_amount') IS NOT NULL
     AND ABS((p_payload->>'total_amount')::numeric - v_total) > 0.01 THEN
    RAISE EXCEPTION 'invalid_amount: header total_amount % does not match lines total %',
      (p_payload->>'total_amount')::numeric, v_total;
  END IF;

  IF v_kind = 'credit_note' THEN
    IF (p_payload->>'parent_bill_id') IS NULL THEN
      RAISE EXCEPTION 'invalid_arguments: credit_note requires parent_bill_id';
    END IF;
    SELECT * INTO v_existing FROM money_kernel.bills
     WHERE id = (p_payload->>'parent_bill_id')::bigint AND tenant_id = v_tenant_id;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'not_found: parent_bill_id % in tenant %',
        (p_payload->>'parent_bill_id')::bigint, v_tenant_id;
    END IF;
    IF v_existing.status NOT IN ('issued','partial','paid','written_off') THEN
      RAISE EXCEPTION
        'invalid_state: credit_note parent must be issued/partial/paid/written_off, got %',
        v_existing.status;
    END IF;
    IF (p_payload->>'from_profile_id') IS NULL
       <> ((p_payload->>'to_profile_id') IS NULL) THEN
      RAISE EXCEPTION 'invalid_arguments: credit_note from/to must both be set or both omitted';
    END IF;
    IF (p_payload->>'from_profile_id') IS NOT NULL AND (
         (p_payload->>'from_profile_id')::bigint IS DISTINCT FROM v_existing.to_profile_id
      OR (p_payload->>'to_profile_id')::bigint IS DISTINCT FROM v_existing.from_profile_id
    ) THEN
      RAISE EXCEPTION
        'invalid_arguments: credit_note from/to must be swap of parent (from=parent.to, to=parent.from)';
    END IF;
    IF NULLIF(p_payload->>'currency_code', '') IS NOT NULL
       AND (p_payload->>'currency_code') <> v_existing.currency_code THEN
      RAISE EXCEPTION 'invalid_arguments: credit_note currency must match parent';
    END IF;
    IF v_total > v_existing.total_amount THEN
      RAISE EXCEPTION 'invalid_amount: credit_note total % exceeds parent bill total %', v_total, v_existing.total_amount;
    END IF;
  END IF;

  PERFORM money_kernel.validate_bill_source_plug(
    v_source_entity, v_source_type, v_source_id, v_source_key
  );

  v_invoice_no := public.rpc_allocate_invoice_no(v_tenant_id, v_kind);

  BEGIN
    INSERT INTO money_kernel.bills (
      tenant_id, kind, status,
      invoice_no, invoice_date, due_date,
      from_profile_id, to_profile_id,
      counterparty_profile_id, counterparty_tenant_id,
      currency_code, total_amount, paid_amount, due_amount, written_off_amount,
      parent_bill_id,
      source_entity, source_type, source_id, source_key, idempotency_key,
      meta, note, created_by
    ) VALUES (
      v_tenant_id, v_kind, 'draft',
      v_invoice_no,
      COALESCE((p_payload->>'invoice_date')::date, money_kernel.fn_tenant_payment_date(v_tenant_id)),
      (p_payload->>'due_date')::date,
      CASE WHEN v_kind = 'credit_note' AND (p_payload->>'from_profile_id') IS NULL
           THEN v_existing.to_profile_id
           ELSE (p_payload->>'from_profile_id')::bigint END,
      CASE WHEN v_kind = 'credit_note' AND (p_payload->>'to_profile_id') IS NULL
           THEN v_existing.from_profile_id
           ELSE (p_payload->>'to_profile_id')::bigint END,
      (p_payload->>'counterparty_profile_id')::bigint,
      (p_payload->>'counterparty_tenant_id')::bigint,
      CASE WHEN v_kind = 'credit_note' THEN v_existing.currency_code
           ELSE COALESCE(p_payload->>'currency_code', 'BDT') END,
      v_total, 0, v_total, 0,
      (p_payload->>'parent_bill_id')::bigint,
      v_source_entity, v_source_type, v_source_id, v_source_key, v_idem,
      v_meta,
      p_payload->>'note',
      auth.uid()
    ) RETURNING * INTO v_bill;
  EXCEPTION WHEN unique_violation THEN
    IF v_idem IS NOT NULL THEN
      SELECT * INTO v_bill FROM money_kernel.bills
       WHERE tenant_id = v_tenant_id AND idempotency_key = v_idem AND status <> 'voided';
    END IF;
    IF v_bill.id IS NULL AND v_source_id IS NOT NULL
       AND (v_source_entity IS NOT NULL OR v_source_type IS NOT NULL) THEN
      SELECT * INTO v_bill FROM money_kernel.bills
       WHERE tenant_id = v_tenant_id
         AND source_id = v_source_id
         AND COALESCE(source_key, '') = COALESCE(v_source_key, '')
         AND status <> 'voided'
         AND (
           (v_source_entity IS NOT NULL AND source_entity IS NOT DISTINCT FROM v_source_entity)
           OR (v_source_entity IS NULL AND source_type IS NOT DISTINCT FROM v_source_type)
         );
    END IF;
    IF v_bill.id IS NULL THEN RAISE; END IF;
    RETURN jsonb_build_object(
      'bill_id', v_bill.id, 'invoice_no', v_bill.invoice_no,
      'status', v_bill.status, 'kind', v_bill.kind,
      'total_amount', v_bill.total_amount, 'due_amount', v_bill.due_amount,
      'idempotent', true
    );
  END;

  INSERT INTO money_kernel.bill_lines (
    tenant_id, bill_id, line_no, item_kind, product_id,
    description, quantity, unit_price, line_total,
    shipment_item_id, global_stock_id, shipment_id,
    source_entity, source_id, meta
  )
  SELECT
    v_tenant_id,
    v_bill.id,
    a.ord::int,
    COALESCE(a.elem->>'item_kind', 'charge'),
    (a.elem->>'product_id')::bigint,
    a.elem->>'description',
    COALESCE((a.elem->>'quantity')::numeric, 1),
    COALESCE((a.elem->>'unit_price')::numeric, 0),
    COALESCE(
      (a.elem->>'line_total')::numeric,
      COALESCE((a.elem->>'quantity')::numeric, 1)
        * COALESCE((a.elem->>'unit_price')::numeric, 0)
    ),
    COALESCE(
      NULLIF(a.elem->>'shipment_item_id', '')::bigint,
      NULLIF(a.elem->'meta'->>'shipment_item_id', '')::bigint
    ),
    COALESCE(
      NULLIF(a.elem->>'global_stock_id', '')::bigint,
      NULLIF(a.elem->'meta'->>'global_stock_id', '')::bigint,
      NULLIF(a.elem->'meta'->'stock_ref'->>'global_stock_id', '')::bigint
    ),
    COALESCE(
      NULLIF(a.elem->>'shipment_id', '')::bigint,
      NULLIF(a.elem->'meta'->>'shipment_id', '')::bigint,
      gsi.shipment_id
    ),
    NULLIF(btrim(a.elem->>'source_entity'), ''),
    NULLIF(btrim(a.elem->>'source_id'), ''),
    COALESCE(a.elem->'meta', '{}'::jsonb)
  FROM jsonb_array_elements(v_lines) WITH ORDINALITY AS a(elem, ord)
  LEFT JOIN public.global_shipment_items gsi
    ON gsi.id = COALESCE(
      NULLIF(a.elem->>'shipment_item_id', '')::bigint,
      NULLIF(a.elem->'meta'->>'shipment_item_id', '')::bigint
    );

  PERFORM public.hold_draft_sales_bill_stock(v_bill.id);

  IF (p_payload->>'auto_issue')::boolean = true AND v_registry.can_be_issued THEN
    PERFORM public.rpc_issue_bill(v_tenant_id, v_bill.id);
    SELECT * INTO v_bill FROM money_kernel.bills WHERE id = v_bill.id;
  END IF;

  RETURN jsonb_build_object(
    'bill_id', v_bill.id, 'invoice_no', v_bill.invoice_no,
    'status', v_bill.status, 'kind', v_bill.kind,
    'total_amount', v_bill.total_amount, 'due_amount', v_bill.due_amount,
    'idempotent', false
  );
END;
$$;
