-- Suite 6 fix: derive_bill_status returns 'written_off' whenever due=0 and written_off>0, and fn_bills_guard_financial_spine allows written_off -> partial/issued on payment void

CREATE OR REPLACE FUNCTION money_kernel.derive_bill_status(
  p_total       numeric,
  p_paid        numeric,
  p_due         numeric,
  p_written_off numeric
) RETURNS text
LANGUAGE plpgsql
IMMUTABLE
SET search_path = money_kernel, pg_temp
AS $$
BEGIN
  IF p_due = 0 THEN
    IF p_written_off > 0 THEN
      RETURN 'written_off';
    END IF;
    RETURN 'paid';
  END IF;

  IF p_paid > 0 OR p_written_off > 0 THEN
    RETURN 'partial';
  END IF;
  RETURN 'issued';
END;
$$;

CREATE OR REPLACE FUNCTION money_kernel.fn_bills_guard_financial_spine()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = money_kernel, pg_temp
AS $$
DECLARE
  v_has_settlements boolean;
BEGIN
  IF OLD.status = 'voided' THEN
    IF NEW.tenant_id             IS DISTINCT FROM OLD.tenant_id
       OR NEW.invoice_no         IS DISTINCT FROM OLD.invoice_no
       OR NEW.kind               IS DISTINCT FROM OLD.kind
       OR NEW.parent_bill_id     IS DISTINCT FROM OLD.parent_bill_id
       OR NEW.currency_code      IS DISTINCT FROM OLD.currency_code
       OR NEW.from_profile_id    IS DISTINCT FROM OLD.from_profile_id
       OR NEW.to_profile_id      IS DISTINCT FROM OLD.to_profile_id
       OR NEW.counterparty_profile_id IS DISTINCT FROM OLD.counterparty_profile_id
       OR NEW.counterparty_tenant_id  IS DISTINCT FROM OLD.counterparty_tenant_id
       OR NEW.source_entity      IS DISTINCT FROM OLD.source_entity
       OR NEW.source_type        IS DISTINCT FROM OLD.source_type
       OR NEW.source_id          IS DISTINCT FROM OLD.source_id
       OR NEW.source_key         IS DISTINCT FROM OLD.source_key
       OR NEW.total_amount       IS DISTINCT FROM OLD.total_amount
       OR NEW.due_amount         IS DISTINCT FROM OLD.due_amount
       OR NEW.paid_amount        IS DISTINCT FROM OLD.paid_amount
       OR NEW.written_off_amount IS DISTINCT FROM OLD.written_off_amount
       OR NEW.status             IS DISTINCT FROM OLD.status
       OR NEW.note               IS DISTINCT FROM OLD.note
       OR NEW.meta               IS DISTINCT FROM OLD.meta
       OR NEW.created_by         IS DISTINCT FROM OLD.created_by THEN
      RAISE EXCEPTION 'voided bill % cannot be updated', OLD.id;
    END IF;
    RETURN NEW;
  END IF;

  IF OLD.status = 'draft' THEN
    IF NEW.status IS DISTINCT FROM OLD.status
       AND NEW.status NOT IN ('issued', 'voided') THEN
      RAISE EXCEPTION
        'illegal status transition for bill %: draft → %', OLD.id, NEW.status;
    END IF;
    RETURN NEW;
  END IF;

  IF NEW.tenant_id             <> OLD.tenant_id
     OR NEW.invoice_no         <> OLD.invoice_no
     OR NEW.kind               <> OLD.kind
     OR NEW.parent_bill_id     IS DISTINCT FROM OLD.parent_bill_id
     OR NEW.currency_code      <> OLD.currency_code
     OR NEW.from_profile_id    IS DISTINCT FROM OLD.from_profile_id
     OR NEW.to_profile_id      IS DISTINCT FROM OLD.to_profile_id
     OR NEW.counterparty_profile_id IS DISTINCT FROM OLD.counterparty_profile_id
     OR NEW.counterparty_tenant_id  IS DISTINCT FROM OLD.counterparty_tenant_id
     OR NEW.source_entity      IS DISTINCT FROM OLD.source_entity
     OR NEW.source_type        IS DISTINCT FROM OLD.source_type
     OR NEW.source_id          IS DISTINCT FROM OLD.source_id
     OR NEW.source_key         IS DISTINCT FROM OLD.source_key THEN
    RAISE EXCEPTION
      'issued bill % — structural columns are immutable (void and recreate if needed)', OLD.id;
  END IF;

  IF NEW.total_amount IS DISTINCT FROM OLD.total_amount THEN
    SELECT EXISTS (
      SELECT 1 FROM money_kernel.bill_settlements
       WHERE bill_id = OLD.id OR source_bill_id = OLD.id
    ) INTO v_has_settlements;
    IF v_has_settlements THEN
      RAISE EXCEPTION
        'bill % has settlements — total_amount cannot change', OLD.id;
    END IF;
  END IF;

  IF NEW.status <> OLD.status THEN
    IF NOT (
      (OLD.status = 'issued' AND NEW.status IN ('partial', 'paid', 'written_off', 'voided')) OR
      (OLD.status = 'partial' AND NEW.status IN ('issued', 'paid', 'written_off', 'voided')) OR
      (OLD.status = 'paid' AND NEW.status IN ('partial', 'issued', 'voided')) OR
      (OLD.status = 'written_off' AND NEW.status IN ('partial', 'issued', 'voided'))
    ) THEN
      RAISE EXCEPTION
        'illegal status transition for bill %: % → %', OLD.id, OLD.status, NEW.status;
    END IF;
  END IF;

  RETURN NEW;
END;
$$;
