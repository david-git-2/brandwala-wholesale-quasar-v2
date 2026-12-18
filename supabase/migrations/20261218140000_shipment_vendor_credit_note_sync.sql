-- Sync shipment outcome vendor credits with draft/issued credit_note bills in money_kernel.bills.
-- 1. Add credit_note_id FK to global_shipment_outcome_vendor_credits.
-- 2. apply_shipment_outcome_vendor_discount creates/updates a DRAFT credit_note under the section's Material AP bill.
--    If existing credit_note(s) are already issued/partial/paid, creates a NEW draft credit_note.
-- 3. delete_shipment_outcome_vendor_credit removes the line from a draft credit_note (voiding if empty),
--    and blocks deletion if the linked credit_note is issued/partial/paid.
-- 4. list_shipment_outcome_vendor_credits returns credit_note_id, credit_note_no, credit_note_status.

ALTER TABLE public.global_shipment_outcome_vendor_credits
  ADD COLUMN IF NOT EXISTS credit_note_id bigint REFERENCES money_kernel.bills(id) ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS global_shipment_outcome_vendor_credits_cn_idx
  ON public.global_shipment_outcome_vendor_credits (credit_note_id);

CREATE OR REPLACE FUNCTION public.apply_shipment_outcome_vendor_discount(
  p_shipment_id bigint,
  p_source_outcome_id bigint,
  p_quantity integer,
  p_new_purchase_price numeric
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_ship public.global_shipments%rowtype;
  v_src public.global_shipment_item_outcomes%rowtype;
  v_gsi public.global_shipment_items%rowtype;
  v_parent bigint;
  v_prev_price numeric;
  v_unit_drop numeric;
  v_credit numeric;
  v_credited_qty integer;
  v_row_id bigint;
  v_parent_ap money_kernel.bills%rowtype;
  v_draft_cn_id bigint;
  v_cn_id bigint;
  v_cn_no text;
  v_cn_status text;
  v_desc text;
  v_new_line jsonb;
  v_existing_lines jsonb;
  v_merged_lines jsonb;
  v_rpc jsonb;
BEGIN
  IF p_quantity IS NULL OR p_quantity < 1 THEN
    RAISE EXCEPTION 'quantity must be at least 1';
  END IF;

  IF p_new_purchase_price IS NULL OR p_new_purchase_price < 0 THEN
    RAISE EXCEPTION 'purchase price must be >= 0';
  END IF;

  SELECT * INTO v_ship FROM public.global_shipments WHERE id = p_shipment_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'shipment not found';
  END IF;

  v_parent := v_ship.tenant_id;
  IF NOT public.user_can_manage_books_tenant(v_parent) THEN
    RAISE EXCEPTION 'not allowed';
  END IF;

  IF v_ship.status = 'cancelled' THEN
    RAISE EXCEPTION 'shipment is cancelled';
  END IF;

  IF coalesce(v_ship.is_closed, false) THEN
    RAISE EXCEPTION 'shipment is closed';
  END IF;

  IF v_ship.status <> 'received' THEN
    RAISE EXCEPTION 'shipment must be received to record vendor credit';
  END IF;

  SELECT o.* INTO v_src
  FROM public.global_shipment_item_outcomes o
  INNER JOIN public.global_shipment_items gsi ON gsi.id = o.shipment_item_id
  WHERE o.id = p_source_outcome_id
    AND gsi.shipment_id = p_shipment_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'outcome not found on shipment';
  END IF;

  IF v_src.reason = 'ordered'::public.global_shipment_outcome_reason THEN
    RAISE EXCEPTION 'cannot credit ordered row';
  END IF;

  IF v_src.kind <> 'sellable'::public.global_shipment_outcome_kind THEN
    RAISE EXCEPTION 'outcome must be sellable';
  END IF;

  IF p_quantity > v_src.quantity THEN
    RAISE EXCEPTION 'quantity % exceeds split qty %', p_quantity, v_src.quantity;
  END IF;

  SELECT coalesce(sum(c.quantity), 0)::integer INTO v_credited_qty
  FROM public.global_shipment_outcome_vendor_credits c
  WHERE c.outcome_id = v_src.id;

  IF v_credited_qty + p_quantity > v_src.quantity THEN
    RAISE EXCEPTION 'credited quantity % exceeds split qty % (already credited %)',
      v_credited_qty + p_quantity, v_src.quantity, v_credited_qty;
  END IF;

  v_prev_price := coalesce(v_src.purchase_price, 0);
  IF p_new_purchase_price >= v_prev_price THEN
    RAISE EXCEPTION 'new purchase price (%) must be lower than current price (%)',
      p_new_purchase_price, v_prev_price;
  END IF;

  SELECT * INTO v_gsi FROM public.global_shipment_items WHERE id = v_src.shipment_item_id;

  -- Resolve the Material AP bill for this shipment/section (never attach to Freight AP).
  SELECT b.* INTO v_parent_ap
  FROM money_kernel.bills b
  WHERE b.tenant_id = v_parent
    AND b.kind = 'shipment_cost_ap'
    AND b.status <> 'voided'
    AND b.source_type = 'shipment_cost'
    AND b.source_id = p_shipment_id::text
    AND b.meta->>'ap_kind' = 'material'
    AND (
      v_gsi.section_id IS NULL
      OR (b.meta->>'section_id')::bigint IS NOT DISTINCT FROM v_gsi.section_id
      OR b.meta->>'section_id' IS NULL
    )
  ORDER BY
    CASE WHEN (b.meta->>'section_id')::bigint IS NOT DISTINCT FROM v_gsi.section_id THEN 0 ELSE 1 END,
    b.id DESC
  LIMIT 1
  FOR UPDATE;

  IF NOT FOUND THEN
    v_parent_ap.id := NULL;
  END IF;

  v_unit_drop := round(v_prev_price - p_new_purchase_price, 4);
  v_credit := round(v_unit_drop * p_quantity, 4);

  INSERT INTO public.global_shipment_outcome_vendor_credits (
    tenant_id,
    shipment_id,
    shipment_item_id,
    outcome_id,
    quantity,
    previous_purchase_price,
    new_purchase_price,
    credit_amount,
    created_by_email
  ) VALUES (
    v_parent,
    p_shipment_id,
    v_src.shipment_item_id,
    v_src.id,
    p_quantity,
    v_prev_price,
    p_new_purchase_price,
    v_credit,
    public.current_user_email()
  )
  RETURNING id INTO v_row_id;

  IF v_parent_ap.id IS NOT NULL THEN
    v_desc := coalesce(nullif(btrim(v_gsi.name), ''), 'Shipment item')
      || ' · ' || p_quantity || ' pcs ('
      || to_char(round(v_prev_price, 2), 'FM999999990.00')
      || ' -> '
      || to_char(round(p_new_purchase_price, 2), 'FM999999990.00')
      || ')';

    v_new_line := jsonb_strip_nulls(jsonb_build_object(
      'item_kind', 'charge',
      'product_id', v_gsi.product_id,
      'description', v_desc,
      'quantity', p_quantity,
      'unit_price', v_unit_drop,
      'line_total', v_credit,
      'shipment_item_id', v_src.shipment_item_id,
      'shipment_id', p_shipment_id,
      'meta', jsonb_build_object('vendor_credit_id', v_row_id, 'outcome_id', v_src.id)
    ));

    SELECT id INTO v_draft_cn_id
    FROM money_kernel.bills
    WHERE tenant_id = v_parent
      AND kind = 'credit_note'
      AND parent_bill_id = v_parent_ap.id
      AND status = 'draft'
    ORDER BY id DESC
    LIMIT 1
    FOR UPDATE;

    IF v_draft_cn_id IS NULL THEN
      v_rpc := public.rpc_create_bill(jsonb_strip_nulls(jsonb_build_object(
        'tenant_id', v_parent,
        'kind', 'credit_note',
        'parent_bill_id', v_parent_ap.id,
        'currency_code', v_parent_ap.currency_code,
        'note', 'Vendor credit — Shipment ' || coalesce(nullif(btrim(v_ship.name), ''), '#' || p_shipment_id::text),
        'auto_issue', false,
        'meta', jsonb_build_object(
          'shipment_id', p_shipment_id,
          'section_id', v_gsi.section_id,
          'reason', 'Shipment vendor credit',
          'source', 'shipment_outcome_vendor_credit'
        ),
        'lines', jsonb_build_array(v_new_line)
      )));
      v_cn_id := nullif(v_rpc->>'bill_id', '')::bigint;
      IF v_cn_id IS NULL THEN
        RAISE EXCEPTION 'failed to create draft credit_note: %', coalesce(v_rpc->>'error', 'unknown error');
      END IF;
    ELSE
      SELECT coalesce(
        jsonb_agg(
          jsonb_strip_nulls(jsonb_build_object(
            'item_kind', bl.item_kind,
            'product_id', bl.product_id,
            'description', bl.description,
            'quantity', bl.quantity,
            'unit_price', bl.unit_price,
            'line_total', bl.line_total,
            'shipment_item_id', bl.shipment_item_id,
            'global_stock_id', bl.global_stock_id,
            'shipment_id', bl.shipment_id,
            'source_entity', bl.source_entity,
            'source_id', bl.source_id,
            'meta', bl.meta
          ))
          ORDER BY bl.line_no, bl.id
        ),
        '[]'::jsonb
      )
      INTO v_existing_lines
      FROM money_kernel.bill_lines bl
      WHERE bl.tenant_id = v_parent
        AND bl.bill_id = v_draft_cn_id;

      v_merged_lines := v_existing_lines || jsonb_build_array(v_new_line);

      PERFORM public.rpc_update_draft_bill_v2(
        v_parent,
        v_draft_cn_id,
        jsonb_build_object('lines', v_merged_lines)
      );
      v_cn_id := v_draft_cn_id;
    END IF;

    UPDATE public.global_shipment_outcome_vendor_credits
    SET credit_note_id = v_cn_id
    WHERE id = v_row_id;

    SELECT invoice_no, status INTO v_cn_no, v_cn_status
    FROM money_kernel.bills
    WHERE id = v_cn_id;
  END IF;

  RETURN jsonb_build_object(
    'mode', 'record',
    'id', v_row_id,
    'shipment_id', p_shipment_id,
    'outcome_id', v_src.id,
    'quantity', p_quantity,
    'previous_purchase_price', v_prev_price,
    'new_purchase_price', p_new_purchase_price,
    'credit_amount', v_credit,
    'credit_note_id', v_cn_id,
    'credit_note_no', v_cn_no,
    'credit_note_status', v_cn_status
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.delete_shipment_outcome_vendor_credit(p_credit_id bigint) RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_credit public.global_shipment_outcome_vendor_credits%rowtype;
  v_ship public.global_shipments%rowtype;
  v_cn money_kernel.bills%rowtype;
  v_remaining_lines jsonb;
BEGIN
  IF p_credit_id IS NULL THEN
    RAISE EXCEPTION 'credit id required';
  END IF;

  SELECT * INTO v_credit
  FROM public.global_shipment_outcome_vendor_credits
  WHERE id = p_credit_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'vendor credit not found';
  END IF;

  SELECT * INTO v_ship
  FROM public.global_shipments
  WHERE id = v_credit.shipment_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'shipment not found';
  END IF;

  IF NOT public.user_can_manage_books_tenant(v_ship.tenant_id) THEN
    RAISE EXCEPTION 'not allowed';
  END IF;

  IF v_ship.status = 'cancelled' THEN
    RAISE EXCEPTION 'shipment is cancelled';
  END IF;

  IF coalesce(v_ship.is_closed, false) THEN
    RAISE EXCEPTION 'shipment is closed';
  END IF;

  IF v_ship.status <> 'received' THEN
    RAISE EXCEPTION 'shipment must be received to remove vendor credit';
  END IF;

  IF v_credit.credit_note_id IS NOT NULL THEN
    SELECT * INTO v_cn
    FROM money_kernel.bills
    WHERE id = v_credit.credit_note_id
    FOR UPDATE;

    IF FOUND THEN
      IF v_cn.status IN ('issued', 'partial', 'paid') THEN
        RAISE EXCEPTION 'Credit note % is already %. Void it before removing this vendor credit.',
          v_cn.invoice_no, v_cn.status;
      END IF;

      IF v_cn.status = 'draft' THEN
        SELECT coalesce(
          jsonb_agg(
            jsonb_strip_nulls(jsonb_build_object(
              'item_kind', bl.item_kind,
              'product_id', bl.product_id,
              'description', bl.description,
              'quantity', bl.quantity,
              'unit_price', bl.unit_price,
              'line_total', bl.line_total,
              'shipment_item_id', bl.shipment_item_id,
              'global_stock_id', bl.global_stock_id,
              'shipment_id', bl.shipment_id,
              'source_entity', bl.source_entity,
              'source_id', bl.source_id,
              'meta', bl.meta
            ))
            ORDER BY bl.line_no, bl.id
          ),
          '[]'::jsonb
        )
        INTO v_remaining_lines
        FROM money_kernel.bill_lines bl
        WHERE bl.tenant_id = v_ship.tenant_id
          AND bl.bill_id = v_cn.id
          AND coalesce((bl.meta->>'vendor_credit_id')::bigint, -1) <> p_credit_id;

        IF jsonb_array_length(v_remaining_lines) > 0 THEN
          PERFORM public.rpc_update_draft_bill_v2(
            v_ship.tenant_id,
            v_cn.id,
            jsonb_build_object('lines', v_remaining_lines)
          );
        ELSE
          PERFORM public.rpc_void_bill(
            v_ship.tenant_id,
            v_cn.id,
            'Removed last vendor credit',
            false
          );
        END IF;
      END IF;
    END IF;
  END IF;

  DELETE FROM public.global_shipment_outcome_vendor_credits
  WHERE id = p_credit_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.list_shipment_outcome_vendor_credits(p_shipment_id bigint) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_ship public.global_shipments%rowtype;
BEGIN
  SELECT * INTO v_ship
  FROM public.global_shipments
  WHERE id = p_shipment_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'shipment not found';
  END IF;

  IF NOT public.user_can_manage_books_tenant(v_ship.tenant_id)
     AND NOT public.has_active_tenant_membership(v_ship.tenant_id)
     AND NOT public.is_superadmin() THEN
    RAISE EXCEPTION 'not allowed';
  END IF;

  RETURN coalesce(
    (
      SELECT jsonb_agg(row_to_json(r) ORDER BY r.created_at DESC)
      FROM (
        SELECT
          c.id,
          c.shipment_id,
          c.shipment_item_id,
          c.outcome_id,
          c.quantity,
          c.previous_purchase_price,
          c.new_purchase_price,
          c.credit_amount,
          c.credit_note_id,
          cn.invoice_no AS credit_note_no,
          cn.status AS credit_note_status,
          c.created_by_email,
          c.created_at,
          gsi.name AS item_name
        FROM public.global_shipment_outcome_vendor_credits c
        INNER JOIN public.global_shipment_items gsi ON gsi.id = c.shipment_item_id
        LEFT JOIN money_kernel.bills cn ON cn.id = c.credit_note_id
        WHERE c.shipment_id = p_shipment_id
      ) r
    ),
    '[]'::jsonb
  );
END;
$$;
