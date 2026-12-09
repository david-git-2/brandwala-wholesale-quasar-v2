-- Maintain money_kernel.bills chk_bill_amount_identity
-- (status = 'voided' OR paid_amount + due_amount + written_off_amount = total_amount)
-- in recompute_global_invoice_payment_status:
-- 1. Root bill due_amount must be total - paid - written_off (child CN/DN do not
--    mutate the root row's due_amount directly without a settlement/write-off).
-- 2. Credit note child bills count cross-applied document settlements in paid_amount
--    so paid_amount + due_amount + written_off_amount = total_amount holds.
-- 3. Draft bills must also satisfy paid_amount + due_amount + written_off_amount = total_amount.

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
  v_total := coalesce(v_bill.total_amount, 0);
  v_due := greatest(v_total - v_paid - v_written_off, 0);

  UPDATE money_kernel.bills
  SET
    paid_amount = v_paid,
    due_amount = v_due,
    status = CASE
      WHEN status IN ('draft', 'voided') THEN status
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
      v_child_paid := v_child_paid + v_child_cross;
    END IF;

    v_child_status := v_child.status;
    v_child_due := greatest(v_child_total - v_child_paid - v_child_written_off, 0);

    UPDATE money_kernel.bills
    SET
      paid_amount = v_child_paid,
      written_off_amount = v_child_written_off,
      due_amount = v_child_due,
      status = CASE
        WHEN v_child_status IN ('draft', 'voided') THEN v_child_status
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
