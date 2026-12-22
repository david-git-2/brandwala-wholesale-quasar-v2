-- Hold and release warehouse stock (sellable <-> held) for product_based_costing_file draft bills.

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
    OR v_bill.source_type = 'product_based_costing_file'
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
        tenant_id, shipment_item_id, stock_type_id, quantity, is_usable,
        availability, location_id, grade_tag_id, outcome_id, is_archived, product_id
      ) VALUES (
        v_src.tenant_id, v_src.shipment_item_id, v_src.stock_type_id, v_qty, v_src.is_usable,
        'held'::public.stock_availability, v_src.location_id, v_src.grade_tag_id, v_src.outcome_id, false, v_src.product_id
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

  IF NOT (
    v_bill.kind = 'manual_warehouse_sale'
    OR v_bill.source_type = 'compose'
    OR v_bill.source_type = 'product_based_costing_file'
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
        tenant_id, shipment_item_id, stock_type_id, quantity, is_usable,
        availability, location_id, grade_tag_id, outcome_id, is_archived, product_id
      ) VALUES (
        v_held.tenant_id, v_held.shipment_item_id, v_held.stock_type_id, v_release_qty, v_held.is_usable,
        'sellable'::public.stock_availability, v_held.location_id, v_held.grade_tag_id, v_held.outcome_id, false, v_held.product_id
      )
      RETURNING id INTO v_sellable_id;
    END IF;

    UPDATE money_kernel.bill_lines
       SET global_stock_id = v_sellable_id
     WHERE id = v_line.id;
  END LOOP;
END;
$$;
