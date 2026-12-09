-- Phase 1 schema & guard fixes for Suite 1 (MK-SCHEMA-01, 03, 04, 08):
-- - P3-2: Composite (currency_id, currency_code) FKs on cash_bundles, pays, bills
-- - P3-3 / P1-4: Positive CHECKs on pays (books_amount, books_rate, exchange_rate) and pay_bundle_lines (books_amount > 0)
-- - P3-4 / Clarif #4: voided-exempt status-amount CHECKs on bills
-- - P1-4 / Clarif #1 / P2-4: pay_bundle_lines.balance_after column + trg_pay_bundle_lines_immutable

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.global_currencies'::regclass
      AND conname = 'uq_global_currencies_id_code'
  ) THEN
    ALTER TABLE public.global_currencies
      ADD CONSTRAINT uq_global_currencies_id_code UNIQUE (id, code);
  END IF;
END;
$$;

-- P3-2: Composite currency FKs
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'money_kernel.cash_bundles'::regclass
      AND conname = 'fk_cash_bundles_currency_pair'
  ) THEN
    ALTER TABLE money_kernel.cash_bundles
      ADD CONSTRAINT fk_cash_bundles_currency_pair
      FOREIGN KEY (currency_id, currency_code)
      REFERENCES public.global_currencies (id, code);
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'money_kernel.pays'::regclass
      AND conname = 'fk_pays_currency_pair'
  ) THEN
    ALTER TABLE money_kernel.pays
      ADD CONSTRAINT fk_pays_currency_pair
      FOREIGN KEY (currency_id, currency_code)
      REFERENCES public.global_currencies (id, code);
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'money_kernel.bills'::regclass
      AND conname = 'fk_bills_currency_pair'
  ) THEN
    ALTER TABLE money_kernel.bills
      ADD CONSTRAINT fk_bills_currency_pair
      FOREIGN KEY (currency_id, currency_code)
      REFERENCES public.global_currencies (id, code);
  END IF;
END;
$$;

-- P3-3: Positive books_amount, books_rate, exchange_rate on pays
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'money_kernel.pays'::regclass
      AND conname = 'chk_pays_positive_amounts_rates'
  ) THEN
    ALTER TABLE money_kernel.pays
      ADD CONSTRAINT chk_pays_positive_amounts_rates
      CHECK (books_amount > 0 AND books_rate > 0 AND exchange_rate > 0);
  END IF;
END;
$$;

-- P1-4: pay_bundle_lines.books_amount > 0 + balance_after column
ALTER TABLE money_kernel.pay_bundle_lines
  ADD COLUMN IF NOT EXISTS balance_after numeric(18, 4);

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'money_kernel.pay_bundle_lines'::regclass
      AND conname = 'chk_pay_bundle_lines_books_amount_positive'
  ) THEN
    ALTER TABLE money_kernel.pay_bundle_lines
      ADD CONSTRAINT chk_pay_bundle_lines_books_amount_positive
      CHECK (books_amount > 0);
  END IF;
END;
$$;

-- P3-4 / Clarif #4: bills status-amount CHECKs (voided-exempt)
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'money_kernel.bills'::regclass
      AND conname = 'chk_bills_draft_amounts'
  ) THEN
    ALTER TABLE money_kernel.bills
      ADD CONSTRAINT chk_bills_draft_amounts
      CHECK (status <> 'draft' OR (paid_amount = 0 AND written_off_amount = 0));
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'money_kernel.bills'::regclass
      AND conname = 'chk_bills_paid_amounts'
  ) THEN
    ALTER TABLE money_kernel.bills
      ADD CONSTRAINT chk_bills_paid_amounts
      CHECK (status <> 'paid' OR (due_amount = 0 AND paid_amount > 0));
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'money_kernel.bills'::regclass
      AND conname = 'chk_bills_written_off_amounts'
  ) THEN
    ALTER TABLE money_kernel.bills
      ADD CONSTRAINT chk_bills_written_off_amounts
      CHECK (status <> 'written_off' OR (due_amount = 0 AND written_off_amount > 0));
  END IF;
END;
$$;

-- P1-4 / Clarif #1: trg_pay_bundle_lines_immutable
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
