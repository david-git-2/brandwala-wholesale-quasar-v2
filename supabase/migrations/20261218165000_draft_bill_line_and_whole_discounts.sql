-- Support per-line and whole-bill discounts on draft bills in money_kernel_v2
-- and expose discount_amount / subtotal_amount / line_discount_amount in kernel bill reads.

CREATE OR REPLACE FUNCTION public.rpc_create_bill(p_payload jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_books_rate numeric(15,6);
  v_exchange_rate numeric(15,6);
  v_tenant_id     bigint := (p_payload->>'tenant_id')::bigint;
  v_kind          text   := p_payload->>'kind';
  v_idem          text   := p_payload->>'idempotency_key';
  v_source_entity text   := nullif(btrim(p_payload->>'source_entity'), '');
  v_source_type   text   := nullif(btrim(p_payload->>'source_type'), '');
  v_source_id     text   := nullif(btrim(p_payload->>'source_id'), '');
  v_source_key    text   := nullif(btrim(p_payload->>'source_key'), '');
  v_bill money_kernel.bills;
  v_existing      bills;
  v_registry      bill_kind_registry;
  v_invoice_no    text;
  v_total         numeric(18,4) := 0;
  v_lines_sum     numeric(18,4) := 0;
  v_bill_discount numeric(18,4) := 0;
  v_line_discount numeric(18,4) := 0;
  v_lines         jsonb;
  v_line          jsonb;
  v_line_no       int := 0;
  v_line_total    numeric(18,4);
  v_qty           numeric(18,4);
  v_price         numeric(18,4);
  v_meta          jsonb := COALESCE(p_payload->'meta', '{}'::jsonb);
  v_required_key  text;
BEGIN
  IF v_tenant_id IS NULL THEN RAISE EXCEPTION 'invalid_arguments: tenant_id required'; END IF;
  PERFORM public.assert_kernel_money_access(v_tenant_id, 'bills');
  IF v_kind IS NULL THEN RAISE EXCEPTION 'invalid_arguments: kind required'; END IF;

  SELECT * INTO v_registry FROM money_kernel.bill_kind_registry
    WHERE kind = v_kind AND is_active = true;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'invalid_arguments: unknown or inactive kind %', v_kind;
  END IF;

  FOREACH v_required_key IN ARRAY v_registry.required_meta LOOP
    IF NOT (v_meta ? v_required_key) THEN
      RAISE EXCEPTION
        'invalid_arguments: kind % requires meta key %', v_kind, v_required_key;
    END IF;
  END LOOP;

  IF v_idem IS NOT NULL THEN
    SELECT * INTO v_existing FROM money_kernel.bills
      WHERE tenant_id = v_tenant_id AND idempotency_key = v_idem
        AND status <> 'voided';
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

  v_lines := COALESCE(p_payload->'lines', '[]'::jsonb);
  FOR v_line IN SELECT * FROM jsonb_array_elements(v_lines) LOOP
    v_qty   := COALESCE((v_line->>'quantity')::numeric,   1);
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

  IF v_kind = 'credit_note' THEN
    IF (p_payload->>'parent_bill_id') IS NULL THEN
      RAISE EXCEPTION 'invalid_arguments: credit_note requires parent_bill_id';
    END IF;
    SELECT * INTO v_existing FROM money_kernel.bills
     WHERE id = (p_payload->>'parent_bill_id')::bigint
       AND tenant_id = v_tenant_id;
    IF v_existing.id IS NULL THEN
      RAISE EXCEPTION 'not_found: parent_bill_id %', (p_payload->>'parent_bill_id')::bigint;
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
    IF (p_payload->>'currency_code') IS NOT NULL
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

  IF COALESCE((p_payload->>'auto_issue')::boolean, false) THEN
    RETURN public.rpc_issue_bill(v_tenant_id, v_bill.id);
  END IF;

  RETURN jsonb_build_object(
    'bill_id', v_bill.id,
    'invoice_no', v_bill.invoice_no,
    'status', v_bill.status,
    'kind', v_bill.kind,
    'total_amount', v_bill.total_amount,
    'due_amount', v_bill.due_amount,
    'idempotent', false
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.rpc_update_draft_bill_v2(
  p_tenant_id bigint,
  p_bill_id   bigint,
  p_payload   jsonb
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_bill          money_kernel.bills;
  v_lines         jsonb;
  v_line          jsonb;
  v_total         numeric(18,4) := 0;
  v_lines_sum     numeric(18,4) := 0;
  v_bill_discount numeric(18,4) := 0;
  v_line_discount numeric(18,4) := 0;
  v_line_total    numeric(18,4);
  v_qty           numeric(18,4);
  v_price         numeric(18,4);
  v_meta          jsonb;
  v_registry      bill_kind_registry;
  v_parent        money_kernel.bills;
BEGIN
  IF p_tenant_id IS NULL OR p_bill_id IS NULL THEN
    RAISE EXCEPTION 'invalid_arguments: tenant_id and bill_id required';
  END IF;
  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  SELECT * INTO v_bill FROM money_kernel.bills
    WHERE id = p_bill_id AND tenant_id = p_tenant_id
    FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: bill % in tenant %', p_bill_id, p_tenant_id;
  END IF;
  IF v_bill.status <> 'draft' THEN
    RAISE EXCEPTION 'invalid_state: only draft bills can be updated (got %)', v_bill.status;
  END IF;

  SELECT * INTO v_registry FROM money_kernel.bill_kind_registry
    WHERE kind = v_bill.kind AND is_active = true;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'invalid_state: inactive kind %', v_bill.kind;
  END IF;

  v_lines := COALESCE(p_payload->'lines', '[]'::jsonb);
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

  v_meta := COALESCE(v_bill.meta, '{}'::jsonb) || COALESCE(p_payload->'meta', '{}'::jsonb);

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

  IF v_bill.kind = 'credit_note' AND v_bill.parent_bill_id IS NOT NULL THEN
    SELECT * INTO v_parent FROM money_kernel.bills
     WHERE id = v_bill.parent_bill_id AND tenant_id = p_tenant_id;
    IF v_parent.id IS NOT NULL THEN
      IF NULLIF(p_payload->>'currency_code', '') IS NOT NULL
         AND (p_payload->>'currency_code') <> v_parent.currency_code THEN
        RAISE EXCEPTION 'invalid_arguments: credit_note currency must match parent';
      END IF;
      IF ((p_payload->>'from_profile_id') IS NOT NULL AND (p_payload->>'from_profile_id')::bigint IS DISTINCT FROM v_parent.to_profile_id)
         OR ((p_payload->>'to_profile_id') IS NOT NULL AND (p_payload->>'to_profile_id')::bigint IS DISTINCT FROM v_parent.from_profile_id) THEN
        RAISE EXCEPTION 'invalid_arguments: credit_note from/to must be swap of parent (from=parent.to, to=parent.from)';
      END IF;
      IF v_total > v_parent.total_amount THEN
        RAISE EXCEPTION 'invalid_amount: credit_note total % exceeds parent bill total %', v_total, v_parent.total_amount;
      END IF;
    END IF;
  END IF;

  UPDATE money_kernel.bills
     SET invoice_date = COALESCE((p_payload->>'invoice_date')::date, invoice_date),
         due_date     = COALESCE((p_payload->>'due_date')::date, due_date),
         note         = COALESCE(p_payload->>'note', note),
         currency_code = COALESCE(NULLIF(p_payload->>'currency_code', ''), currency_code),
         from_profile_id = COALESCE((p_payload->>'from_profile_id')::bigint, from_profile_id),
         to_profile_id   = COALESCE((p_payload->>'to_profile_id')::bigint, to_profile_id),
         counterparty_profile_id = COALESCE(
           (p_payload->>'counterparty_profile_id')::bigint,
           counterparty_profile_id
         ),
         total_amount = v_total,
         due_amount   = v_total - paid_amount - written_off_amount,
         meta         = v_meta,
         updated_at   = now()
   WHERE id = p_bill_id;

  DELETE FROM money_kernel.bill_lines
   WHERE tenant_id = p_tenant_id AND bill_id = p_bill_id;

  INSERT INTO money_kernel.bill_lines (
    tenant_id, bill_id, line_no, item_kind, product_id,
    description, quantity, unit_price, line_total,
    shipment_item_id, global_stock_id, shipment_id,
    source_entity, source_id, meta
  )
  SELECT
    p_tenant_id,
    p_bill_id,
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

  SELECT * INTO v_bill FROM money_kernel.bills WHERE id = p_bill_id;

  RETURN jsonb_build_object(
    'bill_id', v_bill.id,
    'invoice_no', v_bill.invoice_no,
    'status', v_bill.status,
    'kind', v_bill.kind,
    'total_amount', v_bill.total_amount,
    'due_amount', v_bill.due_amount,
    'updated', true
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.rpc_update_draft_bill_discounts(
  p_tenant_id            bigint,
  p_bill_id              bigint,
  p_bill_discount_amount numeric DEFAULT NULL,
  p_line_discounts       jsonb   DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_bill          money_kernel.bills;
  v_elem          jsonb;
  v_line_id       bigint;
  v_line_disc     numeric(18,4);
  v_lines_sum     numeric(18,4) := 0;
  v_bill_discount numeric(18,4) := 0;
  v_total         numeric(18,4) := 0;
  v_due           numeric(18,4) := 0;
  v_meta          jsonb;
BEGIN
  IF p_tenant_id IS NULL OR p_bill_id IS NULL THEN
    RAISE EXCEPTION 'invalid_arguments: tenant_id and bill_id required';
  END IF;
  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  SELECT * INTO v_bill FROM money_kernel.bills
   WHERE id = p_bill_id AND tenant_id = p_tenant_id
   FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: bill % in tenant %', p_bill_id, p_tenant_id;
  END IF;
  IF v_bill.status NOT IN ('draft', 'proforma_generated') THEN
    RAISE EXCEPTION 'invalid_state: only draft bills can be updated (got %)', v_bill.status;
  END IF;
  IF v_bill.kind IN ('credit_note', 'debit_note') THEN
    RAISE EXCEPTION 'invalid_state: discounts are not supported on %', v_bill.kind;
  END IF;

  IF p_line_discounts IS NOT NULL THEN
    IF jsonb_typeof(p_line_discounts) <> 'array' THEN
      RAISE EXCEPTION 'invalid_arguments: p_line_discounts must be a jsonb array';
    END IF;
    FOR v_elem IN SELECT * FROM jsonb_array_elements(p_line_discounts) LOOP
      v_line_id := NULLIF(v_elem->>'line_id', '')::bigint;
      IF v_line_id IS NULL THEN
        CONTINUE;
      END IF;
      v_line_disc := GREATEST(COALESCE(NULLIF(v_elem->>'line_discount_amount', '')::numeric, 0), 0);
      UPDATE money_kernel.bill_lines
         SET line_total = GREATEST(
               GREATEST(quantity * unit_price, 0) - LEAST(v_line_disc, GREATEST(quantity * unit_price, 0)),
               0
             ),
             meta = COALESCE(meta, '{}'::jsonb) || jsonb_build_object(
               'line_discount_amount',
               LEAST(v_line_disc, GREATEST(quantity * unit_price, 0))
             )
       WHERE id = v_line_id
         AND bill_id = p_bill_id
         AND tenant_id = p_tenant_id;
    END LOOP;
  END IF;

  SELECT COALESCE(SUM(line_total), 0)
    INTO v_lines_sum
    FROM money_kernel.bill_lines
   WHERE tenant_id = p_tenant_id
     AND bill_id = p_bill_id;

  v_meta := COALESCE(v_bill.meta, '{}'::jsonb);
  IF p_bill_discount_amount IS NOT NULL THEN
    v_bill_discount := LEAST(GREATEST(p_bill_discount_amount, 0), v_lines_sum);
  ELSE
    v_bill_discount := LEAST(
      GREATEST(COALESCE(NULLIF(v_meta->>'discount_amount', '')::numeric, 0), 0),
      v_lines_sum
    );
  END IF;

  v_total := GREATEST(v_lines_sum - v_bill_discount, 0);
  v_due   := GREATEST(v_total - COALESCE(v_bill.paid_amount, 0) - COALESCE(v_bill.written_off_amount, 0), 0);
  v_meta  := v_meta || jsonb_build_object(
    'subtotal_amount', v_lines_sum,
    'discount_amount', v_bill_discount
  );

  UPDATE money_kernel.bills
     SET total_amount = v_total,
         due_amount   = v_due,
         meta         = v_meta,
         updated_at   = now()
   WHERE id = p_bill_id
     AND tenant_id = p_tenant_id;

  RETURN jsonb_build_object(
    'bill_id', p_bill_id,
    'subtotal_amount', v_lines_sum,
    'discount_amount', v_bill_discount,
    'total_amount', v_total,
    'due_amount', v_due
  );
END;
$$;

REVOKE ALL ON FUNCTION public.rpc_update_draft_bill_discounts(bigint, bigint, numeric, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_update_draft_bill_discounts(bigint, bigint, numeric, jsonb) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public._get_bill_detail_bundle_from_kernel(
  p_tenant_id bigint,
  p_bill_id bigint
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_parent_id bigint;
  v_b money_kernel.bills;
  v_parent_b money_kernel.bills;
  v_invoice_type text;
  v_invoice_status text;
  v_payment_status text;
  v_counterparty_id bigint;
  v_bill_json jsonb;
  v_bill_lines jsonb := '[]'::jsonb;
  v_adjustments jsonb := '[]'::jsonb;
  v_stock_items jsonb := '[]'::jsonb;
  v_ap_kind text;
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

  v_counterparty_id := COALESCE(
    v_b.counterparty_profile_id,
    CASE
      WHEN v_b.kind IN ('credit_note', 'debit_note') AND v_invoice_type = 'ap' THEN v_b.from_profile_id
      WHEN v_b.kind IN ('credit_note', 'debit_note') THEN v_b.to_profile_id
      WHEN v_invoice_type = 'ap' THEN v_b.to_profile_id
      ELSE v_b.from_profile_id
    END
  );
  v_invoice_status := CASE v_b.status
    WHEN 'draft' THEN 'draft'
    WHEN 'voided' THEN 'voided'
    WHEN 'proforma_generated' THEN 'draft'
    ELSE 'issued'
  END;
  v_payment_status := public._desk_kernel_status_payment(v_b.status, v_b.due_amount);
  v_ap_kind := COALESCE(v_b.meta->>'ap_kind', NULL);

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
    'subtotal_amount', COALESCE((v_b.meta->>'subtotal_amount')::numeric, v_b.total_amount),
    'discount_amount', COALESCE((v_b.meta->>'discount_amount')::numeric, 0),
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
      'name_snapshot', COALESCE(
        NULLIF(
          CASE
            WHEN trim(lower(bl.description)) IN ('item', 'line') THEN NULL
            ELSE nullif(trim(bl.description), '')
          END,
          ''
        ),
        nullif(trim(gsi.name), ''),
        nullif(trim(p.name), ''),
        'Line'
      ),
      'currency_code', upper(v_b.currency_code),
      'line_total_amount', bl.line_total,
      'books_amount', bl.line_total,
      'quantity', bl.quantity,
      'sell_price_amount', bl.unit_price,
      'line_discount_amount', COALESCE((bl.meta->>'line_discount_amount')::numeric, 0),
      'global_stock_id', bl.global_stock_id,
      'product_id', coalesce(bl.product_id, gsi.product_id),
      'shipment_item_id', bl.shipment_item_id,
      'shipment_id', bl.shipment_id,
      'image_url', coalesce(nullif(trim(gsi.image_url), ''), nullif(trim(p.image_url), '')),
      'sku', CASE
        WHEN bl.global_stock_id IS NOT NULL AND bl.global_stock_id > 0 THEN
          public.format_global_stock_sku(
            bl.global_stock_id,
            coalesce(bl.shipment_id, gsi.shipment_id),
            coalesce(bl.product_id, gsi.product_id),
            coalesce(bl.shipment_item_id, gs.shipment_item_id),
            t.slug,
            t.name,
            gs.grade_tag_id
          )
        ELSE NULL
      END,
      'meta', coalesce(bl.meta, '{}'::jsonb)
    )
    ORDER BY bl.line_no
  ), '[]'::jsonb)
  INTO v_bill_lines
  FROM money_kernel.bill_lines bl
  LEFT JOIN public.global_stocks gs ON gs.id = bl.global_stock_id
  LEFT JOIN public.global_shipment_items gsi ON gsi.id = coalesce(bl.shipment_item_id, gs.shipment_item_id)
  LEFT JOIN public.tags t ON t.id = gs.grade_tag_id
  LEFT JOIN public.products p ON p.id = coalesce(bl.product_id, gsi.product_id)
  WHERE bl.bill_id = p_bill_id AND bl.tenant_id = v_parent_id;

  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'id', c.id,
      'invoice_no', c.invoice_no,
      'document_kind', c.kind,
      'invoice_status', CASE c.status
        WHEN 'draft' THEN 'draft'
        WHEN 'voided' THEN 'voided'
        WHEN 'proforma_generated' THEN 'draft'
        ELSE 'issued'
      END,
      'total_amount', c.total_amount,
      'due_amount', c.due_amount,
      'paid_amount', c.paid_amount
    )
    ORDER BY c.id
  ), '[]'::jsonb)
  INTO v_adjustments
  FROM money_kernel.bills c
  WHERE c.parent_bill_id = p_bill_id
    AND c.tenant_id = v_parent_id
    AND c.kind IN ('credit_note', 'debit_note')
    AND c.status <> 'voided';

  IF v_b.kind LIKE 'sales_invoice_%' THEN
    SELECT COALESCE(
      jsonb_agg(
        jsonb_build_object(
          'id', bl.id,
          'invoice_id', p_bill_id,
          'global_stock_id', COALESCE(bl.global_stock_id, 0),
          'name_snapshot', COALESCE(
            NULLIF(
              CASE
                WHEN trim(lower(bl.description)) IN ('item', 'line') THEN NULL
                ELSE nullif(trim(bl.description), '')
              END,
              ''
            ),
            nullif(trim(gsi.name), ''),
            nullif(trim(p.name), ''),
            'Line'
          ),
          'quantity', bl.quantity,
          'sell_price_amount', COALESCE(bl.unit_price, 0),
          'line_discount_amount', COALESCE((bl.meta->>'line_discount_amount')::numeric, 0),
          'line_total_amount', bl.line_total,
          'return_quantity', 0,
          'shipment_item_id', bl.shipment_item_id,
          'shipment_id', bl.shipment_id,
          'product_id', coalesce(bl.product_id, gsi.product_id),
          'image_url', coalesce(nullif(trim(gsi.image_url), ''), nullif(trim(p.image_url), '')),
          'sku', CASE
            WHEN bl.global_stock_id IS NOT NULL AND bl.global_stock_id > 0 THEN
              public.format_global_stock_sku(
                bl.global_stock_id,
                coalesce(bl.shipment_id, gsi.shipment_id),
                coalesce(bl.product_id, gsi.product_id),
                coalesce(bl.shipment_item_id, gs.shipment_item_id),
                t.slug,
                t.name,
                gs.grade_tag_id
              )
            ELSE NULL
          END
        )
        ORDER BY bl.line_no
      ),
      '[]'::jsonb
    )
    INTO v_stock_items
    FROM money_kernel.bill_lines bl
    LEFT JOIN public.global_stocks gs ON gs.id = bl.global_stock_id
    LEFT JOIN public.global_shipment_items gsi ON gsi.id = coalesce(bl.shipment_item_id, gs.shipment_item_id)
    LEFT JOIN public.tags t ON t.id = gs.grade_tag_id
    LEFT JOIN public.products p ON p.id = coalesce(bl.product_id, gsi.product_id)
    WHERE bl.bill_id = p_bill_id
      AND bl.tenant_id = v_parent_id;
  ELSE
    SELECT COALESCE(
      jsonb_agg(
        jsonb_build_object(
          'id', bl.id,
          'global_stock_id', bl.global_stock_id,
          'quantity', bl.quantity,
          'sell_price_amount', bl.unit_price,
          'image_url', coalesce(nullif(trim(gsi.image_url), ''), nullif(trim(p.image_url), '')),
          'sku', public.format_global_stock_sku(
            bl.global_stock_id,
            coalesce(bl.shipment_id, gsi.shipment_id),
            coalesce(bl.product_id, gsi.product_id),
            coalesce(bl.shipment_item_id, gs.shipment_item_id),
            t.slug,
            t.name,
            gs.grade_tag_id
          )
        )
        ORDER BY bl.line_no
      ),
      '[]'::jsonb
    )
    INTO v_stock_items
    FROM money_kernel.bill_lines bl
    LEFT JOIN public.global_stocks gs ON gs.id = bl.global_stock_id
    LEFT JOIN public.global_shipment_items gsi ON gsi.id = coalesce(bl.shipment_item_id, gs.shipment_item_id)
    LEFT JOIN public.tags t ON t.id = gs.grade_tag_id
    LEFT JOIN public.products p ON p.id = coalesce(bl.product_id, gsi.product_id)
    WHERE bl.bill_id = p_bill_id
      AND bl.tenant_id = v_parent_id
      AND bl.global_stock_id IS NOT NULL
      AND bl.quantity > 0;
  END IF;

  RETURN jsonb_build_object(
    'bill', v_bill_json,
    'payment_history', public._desk_kernel_payment_history_json(v_parent_id, p_bill_id),
    'net_balances', public._desk_kernel_net_balances_json(p_bill_id),
    'adjustments', v_adjustments,
    'stock_items', v_stock_items,
    'bill_lines', v_bill_lines,
    'pay_cashbook_legs', public._desk_bill_pay_cashbook_legs_json(
      p_tenant_id,
      v_invoice_type,
      v_b.from_profile_id,
      v_b.to_profile_id,
      v_b.currency_code
    )
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.list_global_invoice_items(p_invoice_id bigint)
RETURNS TABLE(
  id bigint,
  invoice_id bigint,
  global_stock_id bigint,
  name_snapshot text,
  quantity numeric,
  sell_price_amount numeric,
  recipient_price_amount numeric,
  line_face_total_amount numeric,
  line_discount_amount numeric,
  line_total_amount numeric,
  return_quantity numeric,
  image_url text,
  shipment_id bigint,
  shipment_item_id bigint,
  purchase_price numeric,
  product_weight numeric,
  package_weight numeric,
  ordered_quantity integer,
  shipment_type text,
  product_conversion_rate numeric,
  cargo_conversion_rate numeric,
  cargo_rate numeric,
  received_weight numeric,
  transaction_rate numeric,
  available_atp numeric,
  unit_cost_price numeric
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO public, money_kernel
AS $$
DECLARE
  v_books_tenant_id bigint;
  v_status text;
BEGIN
  SELECT kb.tenant_id, kb.status
  INTO v_books_tenant_id, v_status
  FROM money_kernel.bills kb
  WHERE kb.id = p_invoice_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Invoice with ID % not found', p_invoice_id;
  END IF;

  IF NOT (
    public.user_can_manage_books_tenant(v_books_tenant_id)
    OR public.membership_has_module_action(v_books_tenant_id, 'global_invoice', 'view')
  ) THEN
    RAISE EXCEPTION 'Access denied for invoice with ID %', p_invoice_id;
  END IF;

  RETURN QUERY
  SELECT
    bl.id,
    bl.bill_id AS invoice_id,
    bl.global_stock_id,
    bl.description AS name_snapshot,
    bl.quantity,
    bl.unit_price AS sell_price_amount,
    nullif(bl.meta->>'resell_price_amount', '')::numeric AS recipient_price_amount,
    (bl.quantity * nullif(bl.meta->>'resell_price_amount', '')::numeric) AS line_face_total_amount,
    COALESCE((bl.meta->>'line_discount_amount')::numeric, 0) AS line_discount_amount,
    bl.line_total AS line_total_amount,
    0::numeric AS return_quantity,
    CASE
      WHEN bl.item_kind = 'stock' THEN coalesce(gsi.image_url, p.image_url)
      ELSE NULL::text
    END AS image_url,
    coalesce(bl.shipment_id, gsi.shipment_id) AS shipment_id,
    coalesce(bl.shipment_item_id, gsi.id) AS shipment_item_id,
    gsi.purchase_price,
    gsi.product_weight,
    gsi.package_weight,
    gsi.ordered_quantity,
    gship.type::text AS shipment_type,
    NULL::numeric AS product_conversion_rate,
    NULL::numeric AS cargo_conversion_rate,
    NULL::numeric AS cargo_rate,
    gship.received_weight,
    NULL::numeric AS transaction_rate,
    CASE
      WHEN bl.global_stock_id IS NULL THEN 0::numeric
      WHEN v_status = 'draft'
        THEN (
          coalesce(public.global_stock_atp_qty(bl.global_stock_id), gs.quantity, 0) + bl.quantity
        )::numeric
      ELSE (coalesce(public.global_stock_atp_qty(bl.global_stock_id), gs.quantity, 0))::numeric
    END AS available_atp,
    coalesce(gsi.landed_cost_bdt, gsi.purchase_price, 0)::numeric AS unit_cost_price
  FROM money_kernel.bill_lines bl
  LEFT JOIN public.global_stocks gs ON gs.id = bl.global_stock_id
  LEFT JOIN public.global_shipment_items gsi
    ON gsi.id = coalesce(
      bl.shipment_item_id,
      nullif(bl.meta->'shipment_ref'->>'shipment_item_id', '')::bigint,
      gs.shipment_item_id
    )
  LEFT JOIN public.global_shipments gship ON gship.id = coalesce(bl.shipment_id, gsi.shipment_id)
  LEFT JOIN public.products p ON p.id = bl.product_id
  WHERE bl.bill_id = p_invoice_id
    AND bl.item_kind IN ('stock', 'charge')
  ORDER BY bl.line_no, bl.id;
END;
$$;
