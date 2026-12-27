-- Fix unit_price and line_total on unpaid proxy_purchase_ap bill_lines where unit_price was stored as web_purchase_price * placed_qty (e.g. AP-PP-20261204-00002).
SET LOCAL session_replication_role = replica;

DO $$
DECLARE
  v_bill_id bigint;
  v_new_total numeric(18, 4);
BEGIN
  FOR v_bill_id IN
    SELECT DISTINCT b.id
    FROM money_kernel.bills b
    JOIN money_kernel.bill_lines bl ON bl.bill_id = b.id AND bl.tenant_id = b.tenant_id
    JOIN public.pp_purchase_batches pb
      ON bl.source_entity = 'public.pp_purchase_batches'
     AND bl.source_id = pb.id::text
    WHERE b.kind = 'proxy_purchase_ap'
      AND b.paid_amount = 0
      AND b.status IN ('draft', 'issued')
      AND (
        abs(bl.unit_price - pb.web_purchase_price) > 0.001
        OR abs(bl.line_total - round(bl.quantity * pb.web_purchase_price, 2)) > 0.01
      )
  LOOP
    UPDATE money_kernel.bill_lines bl
    SET unit_price = pb.web_purchase_price,
        line_total = round(bl.quantity * pb.web_purchase_price, 2)
    FROM public.pp_purchase_batches pb
    WHERE bl.bill_id = v_bill_id
      AND bl.source_entity = 'public.pp_purchase_batches'
      AND bl.source_id = pb.id::text
      AND pb.web_purchase_price IS NOT NULL;

    SELECT COALESCE(SUM(line_total), 0)
      INTO v_new_total
      FROM money_kernel.bill_lines
     WHERE bill_id = v_bill_id;

    UPDATE money_kernel.bills
    SET total_amount = v_new_total,
        due_amount = GREATEST(0, v_new_total - paid_amount - COALESCE(written_off_amount, 0)),
        updated_at = now()
    WHERE id = v_bill_id;
  END LOOP;
END;
$$;

SET LOCAL session_replication_role = origin;
