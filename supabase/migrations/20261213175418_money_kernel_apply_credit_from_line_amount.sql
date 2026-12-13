-- Credit destination lots by pay_bundle_lines.amount (FX lives on the line, not a second apply formula).

CREATE OR REPLACE FUNCTION money_kernel.fn_pays_apply()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, pg_temp
AS $$
DECLARE
  line        record;
  v_from_bal     numeric(18, 4);
  v_to_bal       numeric(18, 4);
  v_line_cnt     int;
  v_cur_status   text;
  v_cur_from_bal numeric(18, 4);
  v_cur_to_bal   numeric(18, 4);
  v_debit_cnt    int;
  v_credit_cnt   int;
  v_debit_sum    numeric(18, 4);
  v_new_bal      numeric(18, 4);
  v_lock_ids     bigint[];
BEGIN
  IF TG_OP = 'INSERT' AND NEW.status = 'posted' THEN
    SELECT p.status, p.from_balance_after, p.to_balance_after
      INTO v_cur_status, v_cur_from_bal, v_cur_to_bal
      FROM money_kernel.pays p
     WHERE p.id = NEW.id;

    IF NOT FOUND
       OR v_cur_status <> 'posted'
       OR v_cur_from_bal IS NOT NULL
       OR v_cur_to_bal IS NOT NULL THEN
      RETURN NEW;
    END IF;

    PERFORM set_config('money.bundle_writer', '1', true);

    SELECT count(*)::int,
           count(*) FILTER (WHERE pll.direction = 'debit')::int,
           count(*) FILTER (WHERE pll.direction = 'credit')::int,
           COALESCE(sum(pll.amount) FILTER (WHERE pll.direction = 'debit'), 0)
      INTO v_line_cnt, v_debit_cnt, v_credit_cnt, v_debit_sum
      FROM money_kernel.pay_bundle_lines pll
     WHERE pll.tenant_id = NEW.tenant_id AND pll.pay_id = NEW.id;

    IF v_line_cnt = 0 THEN
      RAISE EXCEPTION 'pay_bundle_lines_required: pays % has no lot lines', NEW.id;
    END IF;

    IF NEW.kind = 'deposit' AND (v_debit_cnt > 0 OR v_credit_cnt = 0) THEN
      RAISE EXCEPTION 'invalid_arguments: deposit pays % requires credit lines only', NEW.id;
    ELSIF NEW.kind = 'withdrawal' AND (v_credit_cnt > 0 OR v_debit_cnt = 0 OR v_debit_sum <> NEW.amount) THEN
      RAISE EXCEPTION 'invalid_arguments: withdrawal pays % requires debit lines summing to %', NEW.id, NEW.amount;
    ELSIF NEW.kind IN ('transfer', 'payment') AND (v_debit_cnt = 0 OR v_debit_sum <> NEW.amount) THEN
      RAISE EXCEPTION 'invalid_arguments: % pays % requires debit lines summing to %', NEW.kind, NEW.id, NEW.amount;
    END IF;

    SELECT COALESCE(array_agg(x ORDER BY x), '{}')
      INTO v_lock_ids
      FROM (SELECT DISTINCT pll.cash_bundle_id AS x FROM money_kernel.pay_bundle_lines pll WHERE pll.tenant_id = NEW.tenant_id AND pll.pay_id = NEW.id) s;
    IF cardinality(v_lock_ids) > 0 THEN
      PERFORM 1 FROM money_kernel.cash_bundles WHERE tenant_id = NEW.tenant_id AND id = ANY(v_lock_ids) ORDER BY id FOR UPDATE;
    END IF;

    FOR line IN
      SELECT pll.id AS line_id, pll.direction, pll.cash_bundle_id, pll.amount, pll.tenant_id
        FROM money_kernel.pay_bundle_lines pll
       WHERE pll.tenant_id = NEW.tenant_id AND pll.pay_id = NEW.id
       ORDER BY pll.direction DESC, pll.cash_bundle_id, pll.id
    LOOP
      IF line.direction = 'debit' THEN
        UPDATE money_kernel.cash_bundles
           SET amount = amount - line.amount,
               updated_at = now()
         WHERE id = line.cash_bundle_id
           AND tenant_id = line.tenant_id
           AND closed_at IS NULL
           AND amount >= line.amount
        RETURNING amount INTO v_new_bal;
        IF NOT FOUND THEN
          RAISE EXCEPTION
            'insufficient_balance: lot % cannot cover debit % for pays %',
            line.cash_bundle_id, line.amount, NEW.id;
        END IF;
      ELSE
        UPDATE money_kernel.cash_bundles
           SET amount = amount + line.amount,
               updated_at = now()
         WHERE id = line.cash_bundle_id
           AND tenant_id = line.tenant_id
           AND closed_at IS NULL
        RETURNING amount INTO v_new_bal;
        IF NOT FOUND THEN
          RAISE EXCEPTION 'not_found: open lot % for pays credit', line.cash_bundle_id;
        END IF;
      END IF;

      UPDATE money_kernel.pay_bundle_lines
         SET balance_after = v_new_bal
       WHERE id = line.line_id
         AND balance_after IS NULL;
    END LOOP;

    IF NEW.from_cash_bundle_id IS NOT NULL THEN
      SELECT amount INTO v_from_bal
        FROM money_kernel.cash_bundles
       WHERE id = NEW.from_cash_bundle_id;
    END IF;
    IF NEW.to_cash_bundle_id IS NOT NULL THEN
      SELECT amount INTO v_to_bal
        FROM money_kernel.cash_bundles
       WHERE id = NEW.to_cash_bundle_id;
    END IF;

    UPDATE money_kernel.pays
       SET from_balance_after = v_from_bal,
           to_balance_after   = v_to_bal,
           updated_at         = now()
     WHERE id = NEW.id;
  END IF;

  IF TG_OP = 'UPDATE'
     AND NEW.status = 'voided'
     AND OLD.status = 'posted' THEN
    PERFORM set_config('money.bundle_writer', '1', true);

    SELECT COALESCE(array_agg(x ORDER BY x), '{}')
      INTO v_lock_ids
      FROM (SELECT DISTINCT pll.cash_bundle_id AS x FROM money_kernel.pay_bundle_lines pll WHERE pll.tenant_id = OLD.tenant_id AND pll.pay_id = OLD.id) s;
    IF cardinality(v_lock_ids) > 0 THEN
      PERFORM 1 FROM money_kernel.cash_bundles WHERE tenant_id = OLD.tenant_id AND id = ANY(v_lock_ids) ORDER BY id FOR UPDATE;
    END IF;

    FOR line IN
      SELECT pll.direction, pll.cash_bundle_id, pll.amount, pll.tenant_id
        FROM money_kernel.pay_bundle_lines pll
       WHERE pll.tenant_id = OLD.tenant_id AND pll.pay_id = OLD.id
       ORDER BY pll.direction, pll.cash_bundle_id
    LOOP
      IF line.direction = 'debit' THEN
        UPDATE money_kernel.cash_bundles
           SET amount = amount + line.amount,
               closed_at = NULL,
               updated_at = now()
         WHERE id = line.cash_bundle_id AND tenant_id = line.tenant_id;
      ELSE
        UPDATE money_kernel.cash_bundles
           SET amount = amount - line.amount,
               updated_at = now()
         WHERE id = line.cash_bundle_id
           AND tenant_id = line.tenant_id
           AND amount >= line.amount;
        IF NOT FOUND THEN
          RAISE EXCEPTION
            'insufficient_balance: cannot void pays %; lot % missing credit %',
            OLD.id, line.cash_bundle_id, line.amount;
        END IF;
      END IF;
    END LOOP;
  END IF;

  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.rpc_void_pays(
  p_tenant_id bigint,
  p_pays_id   bigint,
  p_reason    text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_pays money_kernel.pays;
  v_from_bal  numeric(18,4);
  v_to_bal    numeric(18,4);
  v_bill_ids  bigint[];
  v_impacts   jsonb := '[]'::jsonb;
  v_lot_ids   bigint[];
  v_credit_short money_kernel.pay_bundle_lines%ROWTYPE;
BEGIN
  PERFORM public.assert_kernel_money_access(p_tenant_id, 'void');

  -- Peek pays (no lock) so we can follow bills → pots → pays lock order
  SELECT * INTO v_pays FROM money_kernel.pays
    WHERE id = p_pays_id AND tenant_id = p_tenant_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: pays % in tenant %', p_pays_id, p_tenant_id;
  END IF;

  IF v_pays.status = 'voided' THEN
    SELECT amount INTO v_from_bal FROM money_kernel.cash_bundles WHERE id = v_pays.from_cash_bundle_id;
    SELECT amount INTO v_to_bal   FROM money_kernel.cash_bundles WHERE id = v_pays.to_cash_bundle_id;
    RETURN jsonb_build_object(
      'pays_id', v_pays.id, 'status', 'voided', 'kind', v_pays.kind,
      'from_balance_after', v_from_bal, 'to_balance_after', v_to_bal,
      'bill_impacts', '[]'::jsonb, 'idempotent', true
    );
  END IF;

  SELECT COALESCE(array_agg(bill_id ORDER BY bill_id), '{}')
    INTO v_bill_ids
    FROM (SELECT DISTINCT bill_id FROM money_kernel.bill_settlements WHERE pays_id = p_pays_id) s;

  SELECT COALESCE(array_agg(DISTINCT x ORDER BY x), '{}')
    INTO v_lot_ids
    FROM (
      SELECT unnest(ARRAY[v_pays.from_cash_bundle_id, v_pays.to_cash_bundle_id]) AS x
      UNION ALL
      SELECT pll.cash_bundle_id AS x
        FROM money_kernel.pay_bundle_lines pll
       WHERE pll.tenant_id = p_tenant_id
         AND pll.pay_id = p_pays_id
    ) s
   WHERE x IS NOT NULL;

  IF cardinality(v_bill_ids) > 0 THEN
    PERFORM 1 FROM money_kernel.bills WHERE id = ANY(v_bill_ids) ORDER BY id FOR UPDATE;
  END IF;
  IF cardinality(v_lot_ids) > 0 THEN
    PERFORM 1 FROM money_kernel.cash_bundles WHERE id = ANY(v_lot_ids) ORDER BY id FOR UPDATE;
  END IF;

  -- Lock pays last; re-check status under lock
  SELECT * INTO v_pays FROM money_kernel.pays
    WHERE id = p_pays_id AND tenant_id = p_tenant_id FOR UPDATE;
  IF v_pays.status = 'voided' THEN
    SELECT amount INTO v_from_bal FROM money_kernel.cash_bundles WHERE id = v_pays.from_cash_bundle_id;
    SELECT amount INTO v_to_bal   FROM money_kernel.cash_bundles WHERE id = v_pays.to_cash_bundle_id;
    RETURN jsonb_build_object(
      'pays_id', v_pays.id, 'status', 'voided', 'kind', v_pays.kind,
      'from_balance_after', v_from_bal, 'to_balance_after', v_to_bal,
      'bill_impacts', '[]'::jsonb, 'idempotent', true
    );
  END IF;

  -- Void apply subtracts credit line amounts; fail early if a lot cannot cover one
  SELECT pll.* INTO v_credit_short
    FROM money_kernel.pay_bundle_lines pll
    JOIN money_kernel.cash_bundles cb
      ON cb.id = pll.cash_bundle_id AND cb.tenant_id = pll.tenant_id
   WHERE pll.tenant_id = p_tenant_id
     AND pll.pay_id = p_pays_id
     AND pll.direction = 'credit'
     AND cb.amount < pll.amount
   ORDER BY pll.id
   LIMIT 1;
  IF FOUND THEN
    SELECT amount INTO v_to_bal FROM money_kernel.cash_bundles WHERE id = v_credit_short.cash_bundle_id;
    RAISE EXCEPTION
      'insufficient_balance: cannot void pays %; to_pot % has % but reverse needs %',
      p_pays_id, v_credit_short.cash_bundle_id, v_to_bal, v_credit_short.amount;
  END IF;

  PERFORM money_kernel.fn_kernel_settlement_delete_allowed();
  DELETE FROM money_kernel.bill_settlements
   WHERE pays_id = p_pays_id AND settlement_kind = 'pay';

  UPDATE money_kernel.pays
     SET status = 'voided',
         voided_at = now(),
         updated_at = now(),
         meta = COALESCE(meta, '{}'::jsonb)
                || jsonb_build_object('void_reason', p_reason)
                || CASE
                     WHEN EXISTS (
                       SELECT 1
                         FROM money_kernel.pay_bundle_lines pll
                         JOIN money_kernel.cash_bundles cb ON cb.id = pll.cash_bundle_id
                        WHERE pll.tenant_id = p_tenant_id
                          AND pll.pay_id = p_pays_id
                          AND pll.direction = 'debit'
                          AND cb.closed_at IS NOT NULL
                     ) THEN jsonb_build_object('reopened_by_pay_id', p_pays_id)
                     ELSE '{}'::jsonb
                   END
   WHERE id = p_pays_id;

  SET CONSTRAINTS money_kernel.trg_pays_apply IMMEDIATE;
  SET CONSTRAINTS money_kernel.trg_pays_apply DEFERRED;

  SELECT COALESCE(
           jsonb_agg(
             jsonb_build_object('bill_id', id, 'due_after', due_amount)
             ORDER BY id
           ),
           '[]'::jsonb
         )
    INTO v_impacts
    FROM money_kernel.bills
   WHERE id = ANY(v_bill_ids);

  IF v_pays.from_cash_bundle_id IS NOT NULL THEN
    SELECT amount INTO v_from_bal FROM money_kernel.cash_bundles WHERE id = v_pays.from_cash_bundle_id;
  END IF;
  IF v_pays.to_cash_bundle_id IS NOT NULL THEN
    SELECT amount INTO v_to_bal FROM money_kernel.cash_bundles WHERE id = v_pays.to_cash_bundle_id;
  END IF;

  RETURN jsonb_build_object(
    'pays_id', v_pays.id, 'kind', v_pays.kind, 'amount', v_pays.amount,
    'status', 'voided',
    'from_cash_bundle_id', v_pays.from_cash_bundle_id, 'to_cash_bundle_id', v_pays.to_cash_bundle_id,
    'from_balance_after', v_from_bal, 'to_balance_after', v_to_bal,
    'bill_impacts', v_impacts, 'idempotent', false
  );
END;
$$;
