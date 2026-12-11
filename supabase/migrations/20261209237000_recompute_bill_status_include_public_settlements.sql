-- Include public.bill_settlements (legacy v1 pay/custody/CN allocations) alongside
-- money_kernel.bill_settlements in recompute_global_invoice_payment_status and
-- _kernel_bill_open_components so post_money_in / post_ap_payout_with_allocations /
-- apply_settlement_to_bill update money_kernel.bills paid_amount/due_amount/status.

CREATE OR REPLACE FUNCTION public.recompute_global_invoice_payment_status(p_global_invoice_id bigint)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_bill money_kernel.bills;
  v_root_id bigint;
  v_total numeric(18, 4);
  v_paid numeric(18, 4);
  v_written_off numeric(18, 4);
  v_credits numeric(18, 4);
  v_debits numeric(18, 4);
  v_due numeric(18, 4);
  v_child record;
  v_child_paid numeric(18, 4);
  v_child_written_off numeric(18, 4);
  v_child_cross numeric(18, 4);
  v_child_due numeric(18, 4);
  v_child_total numeric(18, 4);
  v_child_status text;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM money_kernel.bills kb WHERE kb.id = p_global_invoice_id
  ) THEN
    RETURN;
  END IF;

  SELECT * INTO v_bill FROM money_kernel.bills WHERE id = p_global_invoice_id;
  IF NOT FOUND THEN
    RETURN;
  END IF;

  v_root_id := coalesce(v_bill.parent_bill_id, v_bill.id);

  SELECT * INTO v_bill FROM money_kernel.bills WHERE id = v_root_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN;
  END IF;

  SELECT
    coalesce((
      SELECT sum(bs.allocated_amount)
      FROM money_kernel.bill_settlements bs
      WHERE bs.bill_id = v_root_id
    ), 0)
    + coalesce((
      SELECT sum(pbs.allocated_books_amount)
      FROM public.bill_settlements pbs
      WHERE pbs.bill_id = v_root_id
    ), 0)
  INTO v_paid;

  v_written_off := coalesce(v_bill.written_off_amount, 0);

  SELECT coalesce(sum(total_amount), 0) INTO v_credits
  FROM money_kernel.bills
  WHERE parent_bill_id = v_root_id
    AND kind = 'credit_note'
    AND status NOT IN ('draft', 'voided');

  SELECT coalesce(sum(total_amount), 0) INTO v_debits
  FROM money_kernel.bills
  WHERE parent_bill_id = v_root_id
    AND kind = 'debit_note'
    AND status NOT IN ('draft', 'voided');

  v_total := coalesce(v_bill.total_amount, 0);
  v_due := greatest(v_total - v_paid - v_written_off - v_credits + v_debits, 0);

  UPDATE money_kernel.bills
  SET
    paid_amount = v_paid,
    due_amount = v_due,
    status = CASE
      WHEN status = 'voided' THEN status
      ELSE money_kernel.derive_bill_status(v_total, v_paid, v_due, v_written_off)
    END,
    updated_at = now()
  WHERE id = v_root_id;

  FOR v_child IN
    SELECT id, kind, total_amount, status
    FROM money_kernel.bills
    WHERE parent_bill_id = v_root_id
    ORDER BY id
  LOOP
    SELECT
      coalesce((
        SELECT sum(bs.allocated_amount)
        FROM money_kernel.bill_settlements bs
        WHERE bs.bill_id = v_child.id
      ), 0)
      + coalesce((
        SELECT sum(pbs.allocated_books_amount)
        FROM public.bill_settlements pbs
        WHERE pbs.bill_id = v_child.id
      ), 0)
    INTO v_child_paid;

    SELECT coalesce(b.written_off_amount, 0) INTO v_child_written_off
    FROM money_kernel.bills b
    WHERE b.id = v_child.id;

    v_child_total := coalesce(v_child.total_amount, 0);
    v_child_cross := 0;
    IF v_child.kind = 'credit_note' THEN
      SELECT
        coalesce((
          SELECT sum(bs.allocated_amount)
          FROM money_kernel.bill_settlements bs
          WHERE bs.settlement_kind = 'document'
            AND bs.source_bill_id = v_child.id
        ), 0)
        + coalesce((
          SELECT sum(pbs.allocated_books_amount)
          FROM public.bill_settlements pbs
          WHERE pbs.allocator_kind = 'credit_note'
            AND pbs.allocator_id = v_child.id
        ), 0)
      INTO v_child_cross;
    END IF;

    v_child_status := v_child.status;
    IF v_child_status IN ('draft', 'voided') THEN
      v_child_due := 0;
    ELSIF v_due = 0 AND (v_written_off > 0 OR v_paid > 0) THEN
      v_child_due := 0;
    ELSE
      v_child_due := greatest(
        v_child_total - v_child_paid - v_child_written_off - v_child_cross,
        0
      );
    END IF;

    UPDATE money_kernel.bills
    SET
      paid_amount = v_child_paid,
      written_off_amount = v_child_written_off,
      due_amount = v_child_due,
      status = CASE
        WHEN v_child_status = 'voided' THEN status
        WHEN v_child_total <= 0 THEN 'paid'
        ELSE money_kernel.derive_bill_status(
          v_child_total,
          v_child_paid,
          v_child_due,
          v_child_written_off
        )
      END,
      updated_at = now()
    WHERE id = v_child.id;
  END LOOP;
END;
$$;

CREATE OR REPLACE FUNCTION public._kernel_bill_open_components(p_root_bill_id bigint)
RETURNS TABLE (
  credits_issued numeric(12, 2),
  debits_issued numeric(12, 2),
  settled_books numeric(12, 2),
  open_books numeric(12, 2),
  open_txn numeric(12, 2),
  credit_open numeric(12, 2)
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
declare
  v_root public.bills;
  v_kernel money_kernel.bills;
  v_credits numeric(12, 2);
  v_debits numeric(12, 2);
  v_credit_due numeric(12, 2);
  v_settled numeric(12, 2);
  v_due numeric(12, 2);
  v_open_txn numeric(12, 2);
  v_doc_settled numeric(12, 2);
  v_pub_settled numeric(12, 2);
begin
  select * into v_root from public.bills where id = p_root_bill_id;
  if v_root.id is null then
    credits_issued := 0;
    debits_issued := 0;
    settled_books := 0;
    open_books := 0;
    open_txn := 0;
    credit_open := 0;
    return next;
    return;
  end if;

  select * into v_kernel from money_kernel.bills where id = p_root_bill_id;

  select coalesce(sum(total_amount), 0.00), coalesce(sum(due_amount), 0.00)
  into v_credits, v_credit_due
  from public.bills
  where parent_bill_id = v_root.id
    and document_kind = 'credit_note'::public.bill_document_kind
    and invoice_status = 'issued'::public.global_invoice_status;

  select coalesce(sum(total_amount), 0.00) into v_debits
  from public.bills
  where parent_bill_id = v_root.id
    and document_kind = 'debit_note'::public.bill_document_kind
    and invoice_status = 'issued'::public.global_invoice_status;

  if v_kernel.id is not null and v_kernel.status not in ('voided', 'draft') then
    select coalesce(sum(bs.allocated_books_amount), 0.00) into v_settled
    from money_kernel.bill_settlements bs
    where bs.bill_id = p_root_bill_id
      and bs.settlement_kind = 'pay';

    select coalesce(sum(bs.allocated_books_amount), 0.00) into v_doc_settled
    from money_kernel.bill_settlements bs
    where bs.bill_id = p_root_bill_id
      and bs.settlement_kind = 'document';

    select coalesce(sum(pbs.allocated_books_amount), 0.00) into v_pub_settled
    from public.bill_settlements pbs
    where pbs.bill_id = p_root_bill_id;

    v_settled := v_settled + v_doc_settled + v_pub_settled + coalesce(v_kernel.written_off_amount, 0);
    v_due := greatest(coalesce(v_kernel.due_amount, 0), 0);
  else
    select coalesce(sum(bs.allocated_books_amount), 0.00) into v_settled
    from public.bill_settlements bs
    where bs.bill_id = v_root.id;

    v_due := greatest(coalesce(v_root.total_amount, 0) - v_settled - v_credits + v_debits, 0);
  end if;

  v_open_txn := case
    when coalesce(v_root.txn_total_amount, v_root.total_amount) is not null
      and coalesce(v_root.books_exchange_rate, 1) > 0
    then greatest(
      coalesce(v_root.txn_total_amount, v_root.total_amount)
        - coalesce((
          select sum(bs.allocated_txn_amount)
          from public.bill_settlements bs
          where bs.bill_id = v_root.id
        ), 0),
      0
    )
    else v_due
  end;

  credits_issued := v_credits;
  debits_issued := v_debits;
  settled_books := v_settled;
  open_books := v_due;
  open_txn := v_open_txn;
  credit_open := v_credit_due;
  return next;
end;
$$;
