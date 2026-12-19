CREATE OR REPLACE FUNCTION public._desk_kernel_net_balances_json(p_bill_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'money_kernel', 'public', 'pg_temp'
AS $function$
DECLARE
  v_b money_kernel.bills;
  v_credits numeric(18, 4);
  v_debits numeric(18, 4);
  v_credit_open numeric(18, 4);
  v_base_currency text;
  v_bill_currency text;
  v_settlement_face numeric(18, 4) := 0;
  v_settlement_books numeric(18, 4) := 0;
  v_effective_rate numeric(15, 6);
  v_books_total numeric(18, 4);
  v_desk_rate numeric(15, 6);
BEGIN
  SELECT * INTO v_b FROM money_kernel.bills WHERE id = p_bill_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'bill not found';
  END IF;

  SELECT COALESCE(SUM(total_amount) FILTER (WHERE kind = 'credit_note'), 0),
         COALESCE(SUM(total_amount) FILTER (WHERE kind = 'debit_note'), 0),
         COALESCE(SUM(due_amount) FILTER (WHERE kind = 'credit_note'), 0)
    INTO v_credits, v_debits, v_credit_open
  FROM money_kernel.bills
  WHERE parent_bill_id = p_bill_id
    AND tenant_id = v_b.tenant_id
    AND kind IN ('credit_note', 'debit_note')
    AND status NOT IN ('voided', 'draft');

  v_base_currency := upper(coalesce(public.resolve_tenant_base_currency_code(v_b.tenant_id), 'BDT'));
  v_bill_currency := upper(coalesce(nullif(trim(v_b.currency_code), ''), v_base_currency));

  IF v_bill_currency = v_base_currency THEN
    v_effective_rate := 1.000000;
    v_books_total := v_b.total_amount;
  ELSE
    SELECT COALESCE(SUM(bs.allocated_amount), 0),
           COALESCE(SUM(bs.allocated_books_amount), 0)
      INTO v_settlement_face, v_settlement_books
    FROM money_kernel.bill_settlements bs
    LEFT JOIN money_kernel.pays p ON p.id = bs.pays_id
    WHERE bs.bill_id = p_bill_id
      AND bs.tenant_id = v_b.tenant_id
      AND (bs.pays_id IS NULL OR p.status <> 'voided')
      AND bs.allocated_books_amount IS NOT NULL
      AND bs.allocated_books_amount > 0;

    IF v_settlement_face > 0 AND v_settlement_books > 0 THEN
      v_effective_rate := round(v_settlement_books / v_settlement_face, 6);
    ELSE
      SELECT nullif(pb.books_exchange_rate, 0)
        INTO v_desk_rate
      FROM public.bills pb
      WHERE pb.id = p_bill_id;

      IF v_desk_rate IS NOT NULL AND v_desk_rate = 1.000000 THEN
        v_desk_rate := NULL;
      END IF;

      v_effective_rate := coalesce(
        nullif((v_b.meta ->> 'books_exchange_rate')::numeric, 0),
        v_desk_rate
      );

      IF v_effective_rate IS NULL AND v_b.parent_bill_id IS NOT NULL THEN
        SELECT round(SUM(bs2.allocated_books_amount) / NULLIF(SUM(bs2.allocated_amount), 0), 6)
          INTO v_effective_rate
        FROM money_kernel.bill_settlements bs2
        LEFT JOIN money_kernel.pays p2 ON p2.id = bs2.pays_id
        WHERE bs2.bill_id = v_b.parent_bill_id
          AND bs2.tenant_id = v_b.tenant_id
          AND (bs2.pays_id IS NULL OR p2.status <> 'voided')
          AND bs2.allocated_books_amount IS NOT NULL
          AND bs2.allocated_books_amount > 0;
      END IF;

      IF v_effective_rate IS NULL THEN
        BEGIN
          v_effective_rate := money_kernel.fn_resolve_books_rate(v_b.tenant_id, v_bill_currency);
        EXCEPTION WHEN OTHERS THEN
          v_effective_rate := NULL;
        END;
      END IF;
    END IF;

    IF v_settlement_face > 0 AND abs(v_settlement_face - v_b.total_amount) < 0.01 THEN
      v_books_total := v_settlement_books;
    ELSIF v_effective_rate IS NOT NULL AND v_effective_rate > 0 THEN
      v_books_total := round(v_b.total_amount * v_effective_rate, 2);
    END IF;
  END IF;

  RETURN jsonb_build_object(
    'bill_id', v_b.id,
    'invoice_no', v_b.invoice_no,
    'original_total', v_b.total_amount,
    'paid_amount', v_b.paid_amount,
    'written_off_amount', COALESCE(v_b.written_off_amount, 0),
    'credits_issued', v_credits,
    'debits_issued', v_debits,
    'due_amount', v_b.due_amount,
    'open_books', v_b.due_amount,
    'open_txn', v_b.due_amount,
    'credit_open', v_credit_open,
    'effective_books_rate', v_effective_rate,
    'books_total_amount', v_books_total,
    'settlement_books_amount', CASE WHEN v_settlement_books > 0 THEN v_settlement_books ELSE NULL END,
    'document_kind', CASE
      WHEN v_b.kind IN ('credit_note', 'debit_note') THEN v_b.kind
      ELSE 'standard'
    END
  );
END;
$function$;
