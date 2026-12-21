-- Voiding a sales bill restores quantities from the posted sales_invoice adjustment movement.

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
  v_qty integer;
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
    return v_void_mov_id;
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

    select * into v_stock from public.global_stocks where id = v_line.stock_id for update;
    if v_stock.id is null then
      raise exception 'Stock % not found when reversing bill %', v_line.stock_id, p_bill_id;
    end if;

    update public.global_stocks
    set quantity = quantity + v_qty
    where id = v_line.stock_id;

    insert into public.stock_movement_lines (
      movement_id, stock_id, quantity,
      from_location_id, to_location_id, from_availability, to_availability
    ) values (
      v_void_mov_id, v_line.stock_id, v_qty,
      coalesce(v_line.from_location_id, v_stock.location_id),
      coalesce(v_line.to_location_id, v_stock.location_id),
      coalesce(v_line.from_availability, v_stock.availability),
      coalesce(v_line.to_availability, v_stock.availability)
    );
  end loop;

  return v_void_mov_id;
end;
$$;

GRANT EXECUTE ON FUNCTION public.reverse_committed_sales_bill_stock(bigint) TO authenticated, service_role;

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