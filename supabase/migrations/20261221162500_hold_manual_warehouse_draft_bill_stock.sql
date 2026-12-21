-- Hold stock (sellable -> held) when a manual_warehouse_sale / compose stock bill
-- is created or updated in draft status, and release it (held -> sellable) when
-- the draft is updated or voided.

CREATE OR REPLACE FUNCTION public.hold_draft_sales_bill_stock(p_bill_id bigint)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public, money_kernel, pg_temp
AS $$
DECLARE
  v_bill money_kernel.bills;
  v_line record;
  v_src public.global_stocks;
  v_held_id bigint;
  v_qty integer;
  v_line_label text;
BEGIN
  SELECT * INTO v_bill FROM money_kernel.bills WHERE id = p_bill_id FOR UPDATE;
  IF NOT FOUND OR v_bill.status <> 'draft' THEN
    RETURN;
  END IF;

  IF NOT (
    v_bill.kind = 'manual_warehouse_sale'
    OR (
      v_bill.source_type = 'compose'
      AND EXISTS (
        SELECT 1
          FROM money_kernel.bill_lines bl
         WHERE bl.bill_id = p_bill_id
           AND bl.item_kind = 'stock'
           AND bl.global_stock_id IS NOT NULL
      )
    )
  ) THEN
    RETURN;
  END IF;

  FOR v_line IN
    SELECT bl.*
      FROM money_kernel.bill_lines bl
     WHERE bl.bill_id = p_bill_id
       AND bl.item_kind = 'stock'
       AND bl.global_stock_id IS NOT NULL
     ORDER BY bl.line_no, bl.id
  LOOP
    v_qty := ceil(coalesce(v_line.quantity, 0))::integer;
    IF v_qty <= 0 THEN
      CONTINUE;
    END IF;

    v_line_label := coalesce(nullif(btrim(v_line.description), ''), 'line #' || v_line.id::text);

    SELECT * INTO v_src
      FROM public.global_stocks
     WHERE id = v_line.global_stock_id
     FOR UPDATE;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Stock % not found for %', v_line.global_stock_id, v_line_label;
    END IF;

    IF v_src.availability = 'held'::public.stock_availability THEN
      CONTINUE;
    END IF;

    IF v_src.availability <> 'sellable'::public.stock_availability THEN
      RAISE EXCEPTION 'Stock % must be sellable (got %) for %', v_src.id, v_src.availability, v_line_label;
    END IF;

    IF v_src.quantity < v_qty THEN
      RAISE EXCEPTION 'Insufficient stock for % (requested %, available %)', v_line_label, v_qty, v_src.quantity;
    END IF;

    UPDATE public.global_stocks
       SET quantity = quantity - v_qty,
           updated_at = now()
     WHERE id = v_src.id;

    SELECT gs.id
      INTO v_held_id
      FROM public.global_stocks gs
     WHERE gs.outcome_id IS NOT DISTINCT FROM v_src.outcome_id
       AND gs.availability = 'held'::public.stock_availability
       AND gs.location_id IS NOT DISTINCT FROM v_src.location_id
       AND gs.grade_tag_id IS NOT DISTINCT FROM v_src.grade_tag_id
       AND gs.shipment_item_id = v_src.shipment_item_id
     ORDER BY gs.is_usable DESC, gs.id ASC
     LIMIT 1
     FOR UPDATE;

    IF v_held_id IS NOT NULL THEN
      UPDATE public.global_stocks
         SET quantity = quantity + v_qty,
             updated_at = now()
       WHERE id = v_held_id;
    ELSE
      INSERT INTO public.global_stocks (
        tenant_id,
        shipment_item_id,
        stock_type_id,
        quantity,
        is_usable,
        availability,
        location_id,
        grade_tag_id,
        outcome_id,
        is_archived,
        product_id
      ) VALUES (
        v_src.tenant_id,
        v_src.shipment_item_id,
        v_src.stock_type_id,
        v_qty,
        v_src.is_usable,
        'held'::public.stock_availability,
        v_src.location_id,
        v_src.grade_tag_id,
        v_src.outcome_id,
        false,
        v_src.product_id
      )
      RETURNING id INTO v_held_id;
    END IF;

    UPDATE money_kernel.bill_lines
       SET global_stock_id = v_held_id,
           meta = coalesce(meta, '{}'::jsonb) || jsonb_build_object('sellable_stock_id', v_src.id)
     WHERE id = v_line.id;
  END LOOP;
END;
$$;

REVOKE ALL ON FUNCTION public.hold_draft_sales_bill_stock(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.hold_draft_sales_bill_stock(bigint) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.release_draft_sales_bill_stock(p_bill_id bigint)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public, money_kernel, pg_temp
AS $$
DECLARE
  v_bill money_kernel.bills;
  v_line record;
  v_held public.global_stocks;
  v_sellable_id bigint;
  v_pref_sellable_id bigint;
  v_qty integer;
  v_release_qty integer;
BEGIN
  SELECT * INTO v_bill FROM money_kernel.bills WHERE id = p_bill_id FOR UPDATE;
  IF NOT FOUND OR v_bill.status <> 'draft' THEN
    RETURN;
  END IF;

  IF NOT (v_bill.kind = 'manual_warehouse_sale' OR v_bill.source_type = 'compose') THEN
    RETURN;
  END IF;

  FOR v_line IN
    SELECT bl.*
      FROM money_kernel.bill_lines bl
     WHERE bl.bill_id = p_bill_id
       AND bl.item_kind = 'stock'
       AND bl.global_stock_id IS NOT NULL
     ORDER BY bl.line_no, bl.id
  LOOP
    v_qty := ceil(coalesce(v_line.quantity, 0))::integer;
    IF v_qty <= 0 THEN
      CONTINUE;
    END IF;

    SELECT * INTO v_held
      FROM public.global_stocks
     WHERE id = v_line.global_stock_id
     FOR UPDATE;

    IF NOT FOUND OR v_held.availability <> 'held'::public.stock_availability THEN
      CONTINUE;
    END IF;

    v_release_qty := least(v_held.quantity, v_qty);
    IF v_release_qty <= 0 THEN
      CONTINUE;
    END IF;

    UPDATE public.global_stocks
       SET quantity = quantity - v_release_qty,
           updated_at = now()
     WHERE id = v_held.id;

    v_sellable_id := NULL;
    v_pref_sellable_id := NULLIF(v_line.meta->>'sellable_stock_id', '')::bigint;

    IF v_pref_sellable_id IS NOT NULL THEN
      SELECT gs.id
        INTO v_sellable_id
        FROM public.global_stocks gs
       WHERE gs.id = v_pref_sellable_id
         AND gs.availability = 'sellable'::public.stock_availability
         AND gs.shipment_item_id = v_held.shipment_item_id
       FOR UPDATE;
    END IF;

    IF v_sellable_id IS NULL THEN
      SELECT gs.id
        INTO v_sellable_id
        FROM public.global_stocks gs
       WHERE gs.outcome_id IS NOT DISTINCT FROM v_held.outcome_id
         AND gs.availability = 'sellable'::public.stock_availability
         AND gs.location_id IS NOT DISTINCT FROM v_held.location_id
         AND gs.grade_tag_id IS NOT DISTINCT FROM v_held.grade_tag_id
         AND gs.shipment_item_id = v_held.shipment_item_id
       ORDER BY gs.is_usable DESC, gs.id ASC
       LIMIT 1
       FOR UPDATE;
    END IF;

    IF v_sellable_id IS NOT NULL THEN
      UPDATE public.global_stocks
         SET quantity = quantity + v_release_qty,
             updated_at = now()
       WHERE id = v_sellable_id;
    ELSE
      INSERT INTO public.global_stocks (
        tenant_id,
        shipment_item_id,
        stock_type_id,
        quantity,
        is_usable,
        availability,
        location_id,
        grade_tag_id,
        outcome_id,
        is_archived,
        product_id
      ) VALUES (
        v_held.tenant_id,
        v_held.shipment_item_id,
        v_held.stock_type_id,
        v_release_qty,
        v_held.is_usable,
        'sellable'::public.stock_availability,
        v_held.location_id,
        v_held.grade_tag_id,
        v_held.outcome_id,
        false,
        v_held.product_id
      )
      RETURNING id INTO v_sellable_id;
    END IF;

    UPDATE money_kernel.bill_lines
       SET global_stock_id = v_sellable_id
     WHERE id = v_line.id;
  END LOOP;
END;
$$;

REVOKE ALL ON FUNCTION public.release_draft_sales_bill_stock(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.release_draft_sales_bill_stock(bigint) TO authenticated, service_role;

-- Update rpc_create_bill: hold stock immediately when draft bill is created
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
  v_meta          jsonb;
  v_invoice_no    text;
  v_bill          money_kernel.bills;
  v_existing      money_kernel.bills;
  v_registry      bill_kind_registry;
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

  v_meta := COALESCE(p_payload->'meta', '{}'::jsonb);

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

-- Update rpc_update_draft_bill_v2: release prior held stock, replace lines, hold new stock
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

  PERFORM public.release_draft_sales_bill_stock(p_bill_id);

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

  PERFORM public.hold_draft_sales_bill_stock(p_bill_id);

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

-- Update rpc_void_bill: release held stock if voiding a draft bill
CREATE OR REPLACE FUNCTION public.rpc_void_bill(
  p_tenant_id        bigint,
  p_bill_id          bigint,
  p_reason           text    DEFAULT NULL,
  p_reverse_payments boolean DEFAULT true
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_books_rate numeric(15,6);
  v_exchange_rate numeric(15,6);
  v_bill money_kernel.bills;
  v_settlement    record;
  v_reversed_pays bigint[] := '{}';
  v_impact        jsonb := '[]'::jsonb;
BEGIN
  PERFORM public.assert_kernel_money_access(p_tenant_id, 'void');

  SELECT * INTO v_bill FROM money_kernel.bills
    WHERE id = p_bill_id AND tenant_id = p_tenant_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: bill % in tenant %', p_bill_id, p_tenant_id;
  END IF;

  IF v_bill.status = 'voided' THEN
    RETURN jsonb_build_object(
      'bill_id', p_bill_id, 'status', 'voided',
      'reversed_pays', '[]'::jsonb, 'idempotent', true
    );
  END IF;

  IF NOT p_reverse_payments AND EXISTS (
    SELECT 1 FROM money_kernel.bill_settlements
     WHERE bill_id = p_bill_id OR source_bill_id = p_bill_id
  ) THEN
    RAISE EXCEPTION
      'invalid_arguments: bill % has settlements; reverse_payments must be true',
      p_bill_id;
  END IF;

  IF p_reverse_payments AND EXISTS (
    SELECT 1
      FROM money_kernel.bill_settlements bs
      JOIN money_kernel.bill_settlements other
        ON other.pays_id = bs.pays_id
       AND other.settlement_kind = 'pay'
       AND other.bill_id <> p_bill_id
     WHERE bs.bill_id = p_bill_id
       AND bs.settlement_kind = 'pay'
       AND bs.pays_id IS NOT NULL
  ) THEN
    RAISE EXCEPTION
      'invalid_arguments: bill % is on a multi-bill pays; call rpc_void_pays on that pays first',
      p_bill_id;
  END IF;

  IF p_reverse_payments THEN
    FOR v_settlement IN
      SELECT id, settlement_kind, pays_id
        FROM money_kernel.bill_settlements
       WHERE bill_id = p_bill_id
    LOOP
      IF v_settlement.settlement_kind = 'pay' AND v_settlement.pays_id IS NOT NULL THEN
        PERFORM public.rpc_void_pays(
          p_tenant_id, v_settlement.pays_id,
          COALESCE(p_reason, 'parent bill voided')
        );
        v_reversed_pays := v_reversed_pays || v_settlement.pays_id;
      ELSIF v_settlement.settlement_kind = 'document' THEN
        PERFORM public.rpc_void_document_settlement(
          p_tenant_id, v_settlement.id,
          COALESCE(p_reason, 'parent bill voided')
        );
      END IF;
    END LOOP;
    FOR v_settlement IN
      SELECT id FROM money_kernel.bill_settlements
       WHERE source_bill_id = p_bill_id AND settlement_kind = 'document'
    LOOP
      PERFORM public.rpc_void_document_settlement(
        p_tenant_id, v_settlement.id,
        COALESCE(p_reason, 'credit note voided')
      );
    END LOOP;
  END IF;

  IF v_bill.status = 'draft' THEN
    PERFORM public.release_draft_sales_bill_stock(p_bill_id);
  END IF;

  PERFORM public.reverse_committed_sales_bill_stock(p_bill_id);

  UPDATE money_kernel.bills
     SET status             = 'voided',
         due_amount         = 0,
         written_off_amount = 0,
         updated_at         = now(),
         note               = COALESCE(note, '') || E'\n[voided] ' || COALESCE(p_reason, '')
   WHERE id = p_bill_id;

  RETURN jsonb_build_object(
    'bill_id', p_bill_id, 'status', 'voided',
    'reversed_pays', to_jsonb(v_reversed_pays),
    'payments_reversed', p_reverse_payments,
    'idempotent', false
  );
END;
$$;

-- Backfill existing draft manual_warehouse_sale / compose stock bills that still point to sellable stock
DO $$
DECLARE
  v_bill_id bigint;
BEGIN
  FOR v_bill_id IN
    SELECT DISTINCT b.id
      FROM money_kernel.bills b
      JOIN money_kernel.bill_lines bl ON bl.bill_id = b.id
      JOIN public.global_stocks gs ON gs.id = bl.global_stock_id
     WHERE b.status = 'draft'
       AND (b.kind = 'manual_warehouse_sale' OR b.source_type = 'compose')
       AND bl.item_kind = 'stock'
       AND gs.availability = 'sellable'::public.stock_availability
       AND gs.quantity >= ceil(coalesce(bl.quantity, 0))::integer
  LOOP
    PERFORM public.hold_draft_sales_bill_stock(v_bill_id);
  END LOOP;
END;
$$;
