-- BP17: sales bill stock commit before kernel issue (warehouse orchestration).

CREATE OR REPLACE FUNCTION public._bill_line_global_stock_id(p_line public.bill_lines)
RETURNS bigint
LANGUAGE sql
STABLE
AS $$
  SELECT coalesce(
    NULLIF(p_line.global_stock_id, 0),
    nullif(p_line.line_meta->'stock_ref'->>'global_stock_id', '')::bigint
  );
$$;

CREATE OR REPLACE FUNCTION public.commit_sales_bill_stock(p_bill_id bigint)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public, money_kernel
AS $$
declare
  v_invoice public.bills;
  v_kernel money_kernel.bills;
  v_db_item public.bill_lines%rowtype;
  v_kline money_kernel.bill_lines%rowtype;
  v_stock_id bigint;
  v_qty integer;
  v_stock record;
  v_mov_id bigint;
  v_mov_no text;
  v_parent_id bigint;
  v_has_stock boolean := false;
  v_line_label text;
  v_is_dropship boolean := false;
  v_use_kernel boolean := false;
  v_pick_id bigint;
  v_held_stock_id bigint;
begin
  select * into v_kernel from money_kernel.bills where id = p_bill_id for update;

  if found then
    v_use_kernel := true;
    if v_kernel.status not in ('draft') then
      raise exception 'Only draft bills can commit stock';
    end if;

    v_parent_id := v_kernel.tenant_id;
    v_is_dropship := v_kernel.kind = 'sales_invoice_dropship';
  else
    select * into v_invoice from public.bills where id = p_bill_id for update;
    if not found then
      raise exception 'Invoice not found';
    end if;

    if v_invoice.invoice_status not in ('draft'::public.global_invoice_status, 'proforma_generated'::public.global_invoice_status) then
      raise exception 'Only draft or proforma invoices can commit stock';
    end if;

    v_parent_id := coalesce(v_invoice.tenant_id, v_invoice.issued_by_tenant_id);
    v_is_dropship := v_invoice.invoice_type = 'dropship'::public.global_invoice_type;
  end if;

  select sm.id
  into v_mov_id
  from public.stock_movements sm
  where sm.reference_type = 'sales_invoice'
    and sm.reference_id = p_bill_id::text
    and sm.is_posted = true
  order by sm.id desc
  limit 1;

  if v_mov_id is not null then
    return v_mov_id;
  end if;

  if not v_use_kernel then
    select exists (
      select 1
      from public.bill_lines bl
      where bl.invoice_id = p_bill_id
        and public._bill_line_global_stock_id(bl) is not null
    ) into v_has_stock;
  else
    select exists (
      select 1
      from money_kernel.bill_lines bl
      where bl.bill_id = p_bill_id
        and bl.global_stock_id is not null
    ) into v_has_stock;
  end if;

  if not v_has_stock then
    return null;
  end if;

  v_mov_no := public.next_stock_movement_number(v_parent_id, 'stock_movement');

  insert into public.stock_movements (
    tenant_id,
    movement_no,
    movement_type,
    reference_type,
    reference_id,
    notes,
    created_by_email,
    is_posted,
    posted_at
  ) values (
    v_parent_id,
    v_mov_no,
    'adjustment'::public.stock_movement_type,
    'sales_invoice',
    p_bill_id::text,
    'Issued sales invoice #' || coalesce(
      case when v_use_kernel then v_kernel.invoice_no else v_invoice.invoice_no end,
      p_bill_id::text
    ),
    public.current_user_email(),
    true,
    now()
  ) returning id into v_mov_id;

  if not v_use_kernel then
    for v_db_item in select * from public.bill_lines where invoice_id = p_bill_id loop
      v_stock_id := public._bill_line_global_stock_id(v_db_item);
      if v_stock_id is null then
        continue;
      end if;

      v_qty := ceil(v_db_item.quantity)::integer;
      v_line_label := v_db_item.name_snapshot;

      select * into v_stock from public.global_stocks where id = v_stock_id for update;
      if v_stock.id is null then
        raise exception 'Stock % not found for line %', v_stock_id, v_line_label;
      end if;

      if v_is_dropship and v_stock.availability <> 'held'::public.stock_availability then
        raise exception 'dropship invoice stock % must be held before issue', v_stock_id;
      end if;

      if v_stock.quantity < v_qty then
        raise exception 'Insufficient stock for % (requested %, available %)', v_line_label, v_qty, v_stock.quantity;
      end if;

      update public.global_stocks
      set quantity = quantity - v_qty
      where id = v_stock_id;

      insert into public.stock_movement_lines (
        movement_id, stock_id, quantity,
        from_location_id, to_location_id, from_availability, to_availability
      ) values (
        v_mov_id, v_stock_id, v_qty,
        v_stock.location_id, v_stock.location_id,
        v_stock.availability, v_stock.availability
      );
    end loop;
  else
    for v_kline in
      select * from money_kernel.bill_lines
      where bill_id = p_bill_id and global_stock_id is not null
    loop
      v_qty := ceil(v_kline.quantity)::integer;
      v_line_label := coalesce(v_kline.description, 'Line');
      v_stock_id := v_kline.global_stock_id;
      v_pick_id := nullif(coalesce(v_kline.meta->>'shop_order_item_stock_pick_id', ''), '')::bigint;
      v_held_stock_id := null;

      if v_pick_id is not null then
        select sp.held_stock_id
        into v_held_stock_id
        from public.shop_order_item_stock_picks sp
        where sp.id = v_pick_id;

        if v_held_stock_id is not null then
          v_stock_id := v_held_stock_id;
        else
          raise exception 'Catalog pick % has no held stock for line %', v_pick_id, v_line_label;
        end if;
      end if;

      if v_stock_id is null then
        continue;
      end if;

      select * into v_stock from public.global_stocks where id = v_stock_id for update;
      if v_stock.id is null then
        raise exception 'Stock % not found for line %', v_stock_id, v_line_label;
      end if;

      if v_is_dropship and v_stock.availability <> 'held'::public.stock_availability then
        raise exception 'dropship invoice stock % must be held before issue', v_stock_id;
      end if;

      if v_stock.quantity < v_qty then
        raise exception 'Insufficient stock for % (requested %, available %)', v_line_label, v_qty, v_stock.quantity;
      end if;

      update public.global_stocks
      set quantity = quantity - v_qty
      where id = v_stock_id;

      insert into public.stock_movement_lines (
        movement_id, stock_id, quantity,
        from_location_id, to_location_id, from_availability, to_availability
      ) values (
        v_mov_id, v_stock_id, v_qty,
        v_stock.location_id, v_stock.location_id,
        v_stock.availability, v_stock.availability
      );
    end loop;
  end if;

  return v_mov_id;
end;
$$;

CREATE OR REPLACE FUNCTION public.reverse_committed_sales_bill_stock(p_bill_id bigint)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public, money_kernel
AS $$
declare
  v_issue_mov_id bigint;
  v_void_mov_id bigint;
  v_mov_no text;
  v_parent_id bigint;
  v_invoice_no text;
  v_line record;
  v_stock record;
  v_pick record;
  v_qty integer;
  v_to_avail public.stock_availability;
  v_item_id bigint;
  v_item_ids bigint[] := '{}';
  v_sibling_id bigint;
  v_release_qty integer;
begin
  select sm.id
  into v_void_mov_id
  from public.stock_movements sm
  where sm.reference_type = 'sales_invoice_void'
    and sm.reference_id = p_bill_id::text
    and sm.is_posted = true
  order by sm.id desc
  limit 1;

  if v_void_mov_id is not null then
    if exists (
      select 1 from public.stock_movement_lines sml
      where sml.movement_id = v_void_mov_id
    ) then
      return v_void_mov_id;
    end if;
    delete from public.stock_movements where id = v_void_mov_id;
    v_void_mov_id := null;
  end if;

  select sm.id, sm.tenant_id
  into v_issue_mov_id, v_parent_id
  from public.stock_movements sm
  where sm.reference_type = 'sales_invoice'
    and sm.reference_id = p_bill_id::text
    and sm.movement_type = 'adjustment'::public.stock_movement_type
    and sm.is_posted = true
  order by sm.id desc
  limit 1;

  if v_issue_mov_id is null then
    return null;
  end if;

  select coalesce(kb.invoice_no, p_bill_id::text)
  into v_invoice_no
  from money_kernel.bills kb
  where kb.id = p_bill_id;

  if v_invoice_no is null then
    v_invoice_no := p_bill_id::text;
  end if;

  v_mov_no := public.next_stock_movement_number(v_parent_id, 'stock_movement');

  insert into public.stock_movements (
    tenant_id,
    movement_no,
    movement_type,
    reference_type,
    reference_id,
    notes,
    created_by_email,
    is_posted,
    posted_at
  ) values (
    v_parent_id,
    v_mov_no,
    'adjustment'::public.stock_movement_type,
    'sales_invoice_void',
    p_bill_id::text,
    'Voided sales invoice #' || v_invoice_no,
    public.current_user_email(),
    true,
    now()
  ) returning id into v_void_mov_id;

  for v_line in
    select sml.*
    from public.stock_movement_lines sml
    where sml.movement_id = v_issue_mov_id
    order by sml.id
  loop
    v_qty := ceil(v_line.quantity)::integer;

    if v_line.stock_id is null or v_qty <= 0 then
      continue;
    end if;

    select * into v_stock from public.global_stocks where id = v_line.stock_id for update;
    if v_stock.id is null then
      continue;
    end if;

    v_to_avail := v_stock.availability;
    if v_stock.availability = 'held'::public.stock_availability
       and not exists (
         select 1
         from money_kernel.bill_lines bl
         join money_kernel.bills b on b.id = bl.bill_id
         where bl.global_stock_id = v_line.stock_id
           and b.id <> p_bill_id
           and b.status in ('issued', 'partial', 'paid', 'written_off')
       )
    then
      v_to_avail := 'sellable'::public.stock_availability;
    end if;

    update public.global_stocks
    set quantity = quantity + v_qty,
        updated_at = now()
    where id = v_line.stock_id;

    v_sibling_id := null;
    if v_to_avail = 'sellable'::public.stock_availability
       and v_stock.availability = 'held'::public.stock_availability
    then
      select gs.id
      into v_sibling_id
      from public.global_stocks gs
      where gs.id <> v_line.stock_id
        and gs.outcome_id is not distinct from v_stock.outcome_id
        and gs.availability = 'sellable'::public.stock_availability
        and gs.location_id is not distinct from v_stock.location_id
        and gs.grade_tag_id is not distinct from v_stock.grade_tag_id
      for update;

      select quantity into v_release_qty
      from public.global_stocks
      where id = v_line.stock_id;

      if v_sibling_id is not null then
        update public.global_stocks
        set quantity = quantity + v_release_qty,
            updated_at = now()
        where id = v_sibling_id;

        update public.global_stocks
        set quantity = 0,
            updated_at = now()
        where id = v_line.stock_id;
      else
        update public.global_stocks
        set availability = 'sellable'::public.stock_availability,
            updated_at = now()
        where id = v_line.stock_id;
      end if;
    end if;

    insert into public.stock_movement_lines (
      movement_id, stock_id, quantity,
      from_location_id, to_location_id, from_availability, to_availability
    ) values (
      v_void_mov_id,
      coalesce(v_sibling_id, v_line.stock_id),
      v_qty,
      coalesce(v_line.from_location_id, v_stock.location_id),
      coalesce(v_line.to_location_id, v_stock.location_id),
      coalesce(v_line.from_availability, v_stock.availability),
      v_to_avail
    );

    if v_to_avail = 'sellable'::public.stock_availability
       and v_stock.availability = 'held'::public.stock_availability
    then
      for v_pick in
        select sp.id, sp.order_item_id, sp.order_id
        from public.shop_order_item_stock_picks sp
        where sp.held_stock_id = v_line.stock_id
           or sp.global_stock_id = v_line.stock_id
      loop
        if exists (
          select 1
          from money_kernel.bills b
          where b.source_type = 'shop_order'
            and b.source_id = v_pick.order_id::text
            and b.status in ('issued', 'partial', 'paid', 'written_off')
        ) then
          continue;
        end if;

        delete from public.shop_order_item_stock_picks where id = v_pick.id;
        if not v_pick.order_item_id = any(v_item_ids) then
          v_item_ids := v_item_ids || v_pick.order_item_id;
        end if;
      end loop;
    end if;
  end loop;

  foreach v_item_id in array v_item_ids loop
    perform public._recompute_shop_order_item_fulfillment(v_item_id);
  end loop;

  if not exists (
    select 1 from public.stock_movement_lines sml
    where sml.movement_id = v_void_mov_id
  ) then
    delete from public.stock_movements where id = v_void_mov_id;
    return null;
  end if;

  return v_void_mov_id;
end;
$$;

CREATE OR REPLACE FUNCTION public._kernel_backfill_stock_bill_lines(p_bill_id bigint)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO money_kernel, public, pg_temp
AS $$
DECLARE
  v_bill money_kernel.bills;
  v_line record;
  v_shipment_item_id bigint;
  v_shipment_id bigint;
  v_product_id bigint;
  v_ref jsonb;
BEGIN
  SELECT * INTO v_bill FROM money_kernel.bills WHERE id = p_bill_id;
  IF NOT FOUND THEN
    RETURN;
  END IF;

  FOR v_line IN
    SELECT bl.*
    FROM money_kernel.bill_lines bl
    WHERE bl.bill_id = p_bill_id
      AND bl.item_kind = 'stock'
    FOR UPDATE OF bl
  LOOP
    v_shipment_item_id := v_line.shipment_item_id;
    v_shipment_id := v_line.shipment_id;
    v_product_id := v_line.product_id;

    IF v_line.global_stock_id IS NOT NULL THEN
      SELECT
        coalesce(v_shipment_item_id, gs.shipment_item_id),
        coalesce(v_shipment_id, gsi.shipment_id),
        coalesce(v_product_id, gsi.product_id)
      INTO v_shipment_item_id, v_shipment_id, v_product_id
      FROM public.global_stocks gs
      LEFT JOIN public.global_shipment_items gsi ON gsi.id = gs.shipment_item_id
      WHERE gs.id = v_line.global_stock_id;
    END IF;

    IF v_shipment_item_id IS NULL THEN
      v_ref := coalesce(v_line.meta->'shipment_ref', '{}'::jsonb);
      IF nullif(v_ref->>'shipment_item_id', '') IS NOT NULL THEN
        v_shipment_item_id := (v_ref->>'shipment_item_id')::bigint;
        v_shipment_id := coalesce(
          v_shipment_id,
          nullif(v_ref->>'shipment_id', '')::bigint
        );
      END IF;
    END IF;

    IF v_shipment_item_id IS NULL AND v_product_id IS NOT NULL THEN
      v_ref := public.resolve_shipment_item_for_shop_order_product(
        v_bill.tenant_id,
        NULL,
        v_product_id
      );
      IF nullif(v_ref->>'shipment_item_id', '') IS NOT NULL THEN
        v_shipment_item_id := (v_ref->>'shipment_item_id')::bigint;
        v_shipment_id := coalesce(
          v_shipment_id,
          nullif(v_ref->>'shipment_id', '')::bigint
        );
      END IF;
    END IF;

    IF v_shipment_item_id IS NOT NULL AND v_shipment_id IS NULL THEN
      SELECT gsi.shipment_id
      INTO v_shipment_id
      FROM public.global_shipment_items gsi
      WHERE gsi.id = v_shipment_item_id;
    END IF;

    UPDATE money_kernel.bill_lines
    SET
      item_kind = CASE
        WHEN v_line.global_stock_id IS NOT NULL AND v_shipment_item_id IS NOT NULL THEN 'stock'
        ELSE item_kind
      END,
      shipment_item_id = coalesce(v_shipment_item_id, shipment_item_id),
      shipment_id = coalesce(v_shipment_id, shipment_id),
      product_id = coalesce(product_id, v_product_id)
    WHERE id = v_line.id;
  END LOOP;
END;
$$;

CREATE OR REPLACE FUNCTION public.commit_wholesale_bill_stock(p_bill_id bigint)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $$
begin
  return public.commit_sales_bill_stock(p_bill_id);
end;
$$;

GRANT EXECUTE ON FUNCTION public.commit_sales_bill_stock(bigint) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.reverse_committed_sales_bill_stock(bigint) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.commit_wholesale_bill_stock(bigint) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public._kernel_backfill_stock_bill_lines(bigint) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public._bill_line_global_stock_id(public.bill_lines) TO authenticated, service_role;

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

REVOKE ALL ON FUNCTION public.release_draft_sales_bill_stock(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.release_draft_sales_bill_stock(bigint) TO authenticated, service_role;
