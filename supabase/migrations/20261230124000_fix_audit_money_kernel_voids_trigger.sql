-- Fix PL/pgSQL trigger compilation error in trg_fn_audit_money_kernel_voids:
-- On DELETE FROM money_kernel.bill_settlements, referencing NEW.status in the same
-- boolean expression as TG_TABLE_NAME = 'pays' fails with: record "new" has no field "status".
-- Use nested IF blocks / jsonb access so bill_settlements DELETE never resolves NEW.status.

CREATE OR REPLACE FUNCTION public.trg_fn_audit_money_kernel_voids()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, auth, pg_temp
AS $$
DECLARE
  v_new jsonb;
  v_old jsonb;
BEGIN
  IF TG_TABLE_NAME = 'bill_settlements' AND TG_OP = 'DELETE' THEN
    PERFORM public._write_security_audit_log(
      OLD.tenant_id,
      'financial_void',
      'delete_bill_settlement',
      'money_kernel.bill_settlements',
      OLD.id::text,
      to_jsonb(OLD),
      NULL,
      'settlement_voided'
    );
    RETURN OLD;
  END IF;

  IF TG_OP = 'UPDATE' THEN
    v_new := to_jsonb(NEW);
    v_old := to_jsonb(OLD);

    IF TG_TABLE_NAME = 'pays'
       AND (v_new ->> 'status') = 'voided'
       AND (v_old ->> 'status') IS DISTINCT FROM 'voided' THEN
      PERFORM public._write_security_audit_log(
        NULLIF(v_new ->> 'tenant_id', '')::bigint,
        'financial_void',
        'void_pays',
        'money_kernel.pays',
        v_new ->> 'id',
        jsonb_build_object(
          'status', v_old ->> 'status',
          'amount', v_old -> 'amount',
          'currency_code', v_old ->> 'currency_code',
          'kind', v_old ->> 'kind'
        ),
        jsonb_build_object(
          'status', v_new ->> 'status',
          'voided_at', v_new -> 'voided_at',
          'voided_by', v_new -> 'voided_by'
        ),
        NULLIF(btrim(COALESCE(v_new -> 'meta' ->> 'void_reason', '')), '')
      );
    ELSIF TG_TABLE_NAME = 'bills'
          AND (v_new ->> 'status') = 'voided'
          AND (v_old ->> 'status') IS DISTINCT FROM 'voided' THEN
      PERFORM public._write_security_audit_log(
        NULLIF(v_new ->> 'tenant_id', '')::bigint,
        'financial_void',
        'void_bill',
        'money_kernel.bills',
        v_new ->> 'id',
        jsonb_build_object(
          'status', v_old ->> 'status',
          'invoice_no', v_old ->> 'invoice_no',
          'total_amount', v_old -> 'total_amount',
          'due_amount', v_old -> 'due_amount'
        ),
        jsonb_build_object(
          'status', v_new ->> 'status',
          'due_amount', v_new -> 'due_amount'
        ),
        NULLIF(btrim(COALESCE(v_new ->> 'note', '')), '')
      );
    END IF;
  END IF;

  RETURN COALESCE(NEW, OLD);
END;
$$;
