-- Lot balance apply (replaces pot apply). Requires pay_bundle_lines in same txn (DEFERRED trigger).

DROP TRIGGER IF EXISTS trg_lot_guard ON money_kernel.cash_bundles;
DROP TRIGGER IF EXISTS trg_pot_guard ON money_kernel.cash_bundles;
DROP FUNCTION IF EXISTS money_kernel.fn_lot_guard();

CREATE OR REPLACE FUNCTION money_kernel.fn_bundle_guard()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = money_kernel, pg_temp
AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF NEW.amount IS DISTINCT FROM 0 THEN
      RAISE EXCEPTION 'bundle_insert_requires_zero_amount';
    END IF;
    RETURN NEW;
  END IF;

  IF TG_OP = 'UPDATE' AND OLD.amount IS DISTINCT FROM NEW.amount THEN
    IF current_setting('money.bundle_writer', true) IS DISTINCT FROM '1' THEN
      RAISE EXCEPTION
        'cash_bundles.amount may only be modified by fn_pays_apply';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_bundle_guard ON money_kernel.cash_bundles;
CREATE TRIGGER trg_bundle_guard
  BEFORE INSERT OR UPDATE OF amount ON money_kernel.cash_bundles
  FOR EACH ROW
  EXECUTE FUNCTION money_kernel.fn_bundle_guard();

CREATE OR REPLACE FUNCTION money_kernel.fn_pays_apply()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, pg_temp
AS $$
DECLARE
  line        record;
  v_to_credit numeric(18, 4);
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
        v_to_credit := line.amount;
        IF NEW.kind = 'transfer'
           AND NEW.to_cash_bundle_id IS NOT NULL
           AND line.cash_bundle_id = NEW.to_cash_bundle_id THEN
          v_to_credit := COALESCE(
            nullif(NEW.refs ->> 'exact_to_amount', '')::numeric(18, 4),
            round(NEW.amount * NEW.exchange_rate, 4)
          );
        END IF;
        UPDATE money_kernel.cash_bundles
           SET amount = amount + v_to_credit,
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
        v_to_credit := line.amount;
        IF OLD.kind = 'transfer'
           AND OLD.to_cash_bundle_id IS NOT NULL
           AND line.cash_bundle_id = OLD.to_cash_bundle_id THEN
          v_to_credit := COALESCE(
            nullif(OLD.refs ->> 'exact_to_amount', '')::numeric(18, 4),
            round(OLD.amount * OLD.exchange_rate, 4)
          );
        END IF;
        UPDATE money_kernel.cash_bundles
           SET amount = amount - v_to_credit,
               updated_at = now()
         WHERE id = line.cash_bundle_id
           AND tenant_id = line.tenant_id
           AND amount >= v_to_credit;
        IF NOT FOUND THEN
          RAISE EXCEPTION
            'insufficient_balance: cannot void pays %; lot % missing credit %',
            OLD.id, line.cash_bundle_id, v_to_credit;
        END IF;
      END IF;
    END LOOP;
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_pays_apply ON money_kernel.pays;
CREATE CONSTRAINT TRIGGER trg_pays_apply
  AFTER INSERT OR UPDATE OF status ON money_kernel.pays
  DEFERRABLE INITIALLY DEFERRED
  FOR EACH ROW
  EXECUTE FUNCTION money_kernel.fn_pays_apply();

CREATE OR REPLACE FUNCTION money_kernel.fn_validate_default_bundle()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = money_kernel, pg_temp
AS $$
BEGIN
  IF NEW.default_cash_bundle_id IS NOT NULL THEN
    PERFORM 1
      FROM money_kernel.cash_bundles cl
      JOIN money_kernel.cash_locations loc ON loc.id = cl.cash_location_id
     WHERE cl.id = NEW.default_cash_bundle_id
       AND loc.cashbook_id = NEW.id;
    IF NOT FOUND THEN
      RAISE EXCEPTION
        'default_cash_bundle_id % does not belong to account %',
        NEW.default_cash_bundle_id, NEW.id;
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_validate_default_pot ON money_kernel.cashbooks;
DROP TRIGGER IF EXISTS trg_validate_default_lot ON money_kernel.cashbooks;
DROP FUNCTION IF EXISTS money_kernel.fn_validate_default_lot();
DROP TRIGGER IF EXISTS trg_validate_default_bundle ON money_kernel.cashbooks;
CREATE TRIGGER trg_validate_default_bundle
  BEFORE INSERT OR UPDATE OF default_cash_bundle_id
  ON money_kernel.cashbooks
  FOR EACH ROW
  EXECUTE FUNCTION money_kernel.fn_validate_default_bundle();

DROP TRIGGER IF EXISTS trg_tenant_id_immutable_cashbook_lots ON money_kernel.cash_bundles;
DROP TRIGGER IF EXISTS trg_tenant_id_immutable_cash_bundles ON money_kernel.cash_bundles;
CREATE TRIGGER trg_tenant_id_immutable_cash_bundles
  BEFORE UPDATE OF tenant_id ON money_kernel.cash_bundles
  FOR EACH ROW
  EXECUTE FUNCTION money_kernel.fn_tenant_id_immutable();

CREATE OR REPLACE FUNCTION money_kernel.fn_pay_bundle_lines_immutable()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = money_kernel, pg_temp
AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN
    IF current_setting('money.allow_kernel_delete', true) = '1' THEN
      RETURN OLD;
    END IF;
    RAISE EXCEPTION 'immutable: pay_bundle_lines cannot be deleted';
  END IF;

  IF TG_OP = 'UPDATE' THEN
    IF current_setting('money.bundle_writer', true) = '1'
       AND OLD.balance_after IS NULL
       AND NEW.balance_after IS DISTINCT FROM OLD.balance_after
       AND NEW.id IS NOT DISTINCT FROM OLD.id
       AND NEW.tenant_id IS NOT DISTINCT FROM OLD.tenant_id
       AND NEW.pay_id IS NOT DISTINCT FROM OLD.pay_id
       AND NEW.direction IS NOT DISTINCT FROM OLD.direction
       AND NEW.cash_bundle_id IS NOT DISTINCT FROM OLD.cash_bundle_id
       AND NEW.amount IS NOT DISTINCT FROM OLD.amount
       AND NEW.books_rate IS NOT DISTINCT FROM OLD.books_rate
       AND NEW.books_amount IS NOT DISTINCT FROM OLD.books_amount
       AND NEW.created_at IS NOT DISTINCT FROM OLD.created_at THEN
      RETURN NEW;
    END IF;
    RAISE EXCEPTION 'immutable: pay_bundle_lines cannot be updated';
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_pay_bundle_lines_immutable ON money_kernel.pay_bundle_lines;
CREATE TRIGGER trg_pay_bundle_lines_immutable
  BEFORE UPDATE OR DELETE ON money_kernel.pay_bundle_lines
  FOR EACH ROW
  EXECUTE FUNCTION money_kernel.fn_pay_bundle_lines_immutable();
