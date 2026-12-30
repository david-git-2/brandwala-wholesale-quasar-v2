-- OWASP ASVS Level 2 — Phase 3: Immutable Security & Financial Void Audit Trails
-- Covers: AUD-01 (permission changes, admin actions, purge log immutability), AUD-02 (financial void auditability)

-- ---------------------------------------------------------------------------
-- 1. Central append-only public.security_audit_logs
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.security_audit_logs (
  id             bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  tenant_id      bigint REFERENCES public.tenants (id) ON DELETE SET NULL,
  actor_user_id  uuid DEFAULT auth.uid(),
  actor_email    text DEFAULT public.current_user_email(),
  event_category text NOT NULL CHECK (event_category IN ('permission', 'admin', 'financial_void', 'auth')),
  action         text NOT NULL,
  target_table   text NOT NULL,
  target_id      text,
  before_state   jsonb,
  after_state    jsonb,
  reason         text,
  created_at     timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_security_audit_logs_tenant_created
  ON public.security_audit_logs (tenant_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_security_audit_logs_category_created
  ON public.security_audit_logs (event_category, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_security_audit_logs_target
  ON public.security_audit_logs (target_table, target_id, created_at DESC);

CREATE OR REPLACE FUNCTION public.fn_prevent_audit_log_mutation()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public, pg_temp
AS $$
BEGIN
  RAISE EXCEPTION '% is append-only; UPDATE and DELETE are prohibited', TG_TABLE_NAME
    USING ERRCODE = '42501';
END;
$$;

DROP TRIGGER IF EXISTS trg_security_audit_logs_immutable ON public.security_audit_logs;
CREATE TRIGGER trg_security_audit_logs_immutable
  BEFORE UPDATE OR DELETE ON public.security_audit_logs
  FOR EACH ROW
  EXECUTE FUNCTION public.fn_prevent_audit_log_mutation();

ALTER TABLE public.security_audit_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.security_audit_logs FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS security_audit_logs_select_admin ON public.security_audit_logs;
CREATE POLICY security_audit_logs_select_admin ON public.security_audit_logs
  FOR SELECT TO authenticated
  USING (
    public.is_superadmin()
    OR (tenant_id IS NOT NULL AND public.user_is_tenant_admin(tenant_id))
  );

REVOKE ALL ON TABLE public.security_audit_logs FROM PUBLIC, anon;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON TABLE public.security_audit_logs FROM authenticated;
GRANT SELECT ON TABLE public.security_audit_logs TO authenticated;
GRANT SELECT, INSERT ON TABLE public.security_audit_logs TO service_role;

-- ---------------------------------------------------------------------------
-- 2. Immutability trigger on existing public.tenant_data_purge_logs
-- ---------------------------------------------------------------------------
DO $$
BEGIN
  IF to_regclass('public.tenant_data_purge_logs') IS NOT NULL THEN
    EXECUTE 'DROP TRIGGER IF EXISTS trg_tenant_data_purge_logs_immutable ON public.tenant_data_purge_logs';
    EXECUTE 'CREATE TRIGGER trg_tenant_data_purge_logs_immutable BEFORE UPDATE OR DELETE ON public.tenant_data_purge_logs FOR EACH ROW EXECUTE FUNCTION public.fn_prevent_audit_log_mutation()';
    EXECUTE 'ALTER TABLE public.tenant_data_purge_logs FORCE ROW LEVEL SECURITY';
  END IF;
END;
$$;

-- ---------------------------------------------------------------------------
-- 3. Internal helper to write security_audit_logs from triggers & SECURITY DEFINER RPCs
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public._write_security_audit_log(
  p_tenant_id      bigint,
  p_event_category text,
  p_action         text,
  p_target_table   text,
  p_target_id      text,
  p_before_state   jsonb DEFAULT NULL,
  p_after_state    jsonb DEFAULT NULL,
  p_reason         text  DEFAULT NULL
) RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
  v_email text;
BEGIN
  v_email := NULLIF(btrim(COALESCE(public.current_user_email(), '')), '');
  IF v_email IS NULL AND auth.uid() IS NOT NULL THEN
    SELECT lower(btrim(u.email)) INTO v_email FROM auth.users u WHERE u.id = auth.uid();
  END IF;

  INSERT INTO public.security_audit_logs (
    tenant_id,
    actor_user_id,
    actor_email,
    event_category,
    action,
    target_table,
    target_id,
    before_state,
    after_state,
    reason
  ) VALUES (
    p_tenant_id,
    auth.uid(),
    COALESCE(v_email, current_user),
    p_event_category,
    p_action,
    p_target_table,
    p_target_id,
    p_before_state,
    p_after_state,
    p_reason
  );
END;
$$;

REVOKE ALL ON FUNCTION public._write_security_audit_log(bigint, text, text, text, text, jsonb, jsonb, text)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._write_security_audit_log(bigint, text, text, text, text, jsonb, jsonb, text)
  TO service_role;

-- ---------------------------------------------------------------------------
-- 4. Automatic audit triggers for permission & admin tables
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.trg_fn_audit_security_change()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
  v_category   text := COALESCE(TG_ARGV[0], 'admin');
  v_old        jsonb := CASE WHEN TG_OP IN ('UPDATE', 'DELETE') THEN to_jsonb(OLD) ELSE NULL END;
  v_new        jsonb := CASE WHEN TG_OP IN ('INSERT', 'UPDATE') THEN to_jsonb(NEW) ELSE NULL END;
  v_row        jsonb := COALESCE(v_new, v_old);
  v_tenant_id  bigint;
  v_target_id  text;
BEGIN
  IF TG_OP = 'UPDATE' AND v_old IS NOT DISTINCT FROM v_new THEN
    RETURN NEW;
  END IF;

  IF TG_TABLE_NAME = 'tenants' THEN
    v_tenant_id := NULLIF(v_row->>'id', '')::bigint;
  ELSIF v_row ? 'tenant_id' THEN
    v_tenant_id := NULLIF(v_row->>'tenant_id', '')::bigint;
  ELSIF TG_TABLE_NAME = 'membership_grants' AND (v_row ? 'membership_id') THEN
    SELECT m.tenant_id INTO v_tenant_id
      FROM public.memberships m
     WHERE m.id = (v_row->>'membership_id')::bigint;
  ELSIF TG_TABLE_NAME = 'tenant_role_grants' AND (v_row ? 'tenant_role_id') THEN
    SELECT r.tenant_id INTO v_tenant_id
      FROM public.tenant_roles r
     WHERE r.id = (v_row->>'tenant_role_id')::bigint;
  END IF;

  v_target_id := COALESCE(v_row->>'id', v_row->>'membership_id', v_row->>'tenant_role_id');

  PERFORM public._write_security_audit_log(
    v_tenant_id,
    v_category,
    lower(TG_OP),
    TG_TABLE_SCHEMA || '.' || TG_TABLE_NAME,
    v_target_id,
    v_old,
    v_new,
    NULL
  );

  RETURN COALESCE(NEW, OLD);
END;
$$;

REVOKE ALL ON FUNCTION public.trg_fn_audit_security_change() FROM PUBLIC, anon, authenticated;

DO $$
DECLARE
  rec record;
BEGIN
  FOR rec IN
    SELECT * FROM (VALUES
      ('memberships', 'permission'),
      ('membership_grants', 'permission'),
      ('tenant_roles', 'permission'),
      ('tenant_role_grants', 'permission'),
      ('tenants', 'admin'),
      ('tenant_module_submodules', 'admin')
    ) AS t(tbl, cat)
  LOOP
    IF to_regclass('public.' || rec.tbl) IS NOT NULL THEN
      EXECUTE format('DROP TRIGGER IF EXISTS trg_audit_%s ON public.%I', rec.tbl, rec.tbl);
      EXECUTE format(
        'CREATE TRIGGER trg_audit_%s AFTER INSERT OR UPDATE OR DELETE ON public.%I FOR EACH ROW EXECUTE FUNCTION public.trg_fn_audit_security_change(%L)',
        rec.tbl, rec.tbl, rec.cat
      );
    END IF;
  END LOOP;
END;
$$;

-- ---------------------------------------------------------------------------
-- 5. AUD-02: Populate money_kernel.pays.voided_by & audit settlement/pay/invoice voids
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.trg_fn_audit_money_kernel_voids()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, auth, pg_temp
AS $$
BEGIN
  IF TG_TABLE_NAME = 'pays' AND TG_OP = 'UPDATE'
     AND NEW.status = 'voided' AND OLD.status IS DISTINCT FROM 'voided' THEN
    PERFORM public._write_security_audit_log(
      NEW.tenant_id,
      'financial_void',
      'void_pays',
      'money_kernel.pays',
      NEW.id::text,
      jsonb_build_object('status', OLD.status, 'amount', OLD.amount, 'currency_code', OLD.currency_code, 'kind', OLD.kind),
      jsonb_build_object('status', NEW.status, 'voided_at', NEW.voided_at, 'voided_by', NEW.voided_by),
      NULLIF(btrim(COALESCE(NEW.meta->>'void_reason', '')), '')
    );
  ELSIF TG_TABLE_NAME = 'bills' AND TG_OP = 'UPDATE'
        AND NEW.status = 'voided' AND OLD.status IS DISTINCT FROM 'voided' THEN
    PERFORM public._write_security_audit_log(
      NEW.tenant_id,
      'financial_void',
      'void_bill',
      'money_kernel.bills',
      NEW.id::text,
      jsonb_build_object('status', OLD.status, 'invoice_no', OLD.invoice_no, 'total_amount', OLD.total_amount, 'due_amount', OLD.due_amount),
      jsonb_build_object('status', NEW.status, 'due_amount', NEW.due_amount),
      NULLIF(btrim(COALESCE(NEW.note, '')), '')
    );
  ELSIF TG_TABLE_NAME = 'bill_settlements' AND TG_OP = 'DELETE' THEN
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
  END IF;

  RETURN COALESCE(NEW, OLD);
END;
$$;

REVOKE ALL ON FUNCTION public.trg_fn_audit_money_kernel_voids() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_audit_mk_pays_void ON money_kernel.pays;
CREATE TRIGGER trg_audit_mk_pays_void
  AFTER UPDATE ON money_kernel.pays
  FOR EACH ROW
  EXECUTE FUNCTION public.trg_fn_audit_money_kernel_voids();

DROP TRIGGER IF EXISTS trg_audit_mk_bills_void ON money_kernel.bills;
CREATE TRIGGER trg_audit_mk_bills_void
  AFTER UPDATE ON money_kernel.bills
  FOR EACH ROW
  EXECUTE FUNCTION public.trg_fn_audit_money_kernel_voids();

DROP TRIGGER IF EXISTS trg_audit_mk_settlements_delete ON money_kernel.bill_settlements;
CREATE TRIGGER trg_audit_mk_settlements_delete
  AFTER DELETE ON money_kernel.bill_settlements
  FOR EACH ROW
  EXECUTE FUNCTION public.trg_fn_audit_money_kernel_voids();

-- Ensure money_kernel.pays.voided_by is automatically populated on void transition
CREATE OR REPLACE FUNCTION money_kernel.fn_pays_stamp_voided_by()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = money_kernel, public, pg_temp
AS $$
BEGIN
  IF NEW.status = 'voided' AND OLD.status IS DISTINCT FROM 'voided' THEN
    IF NEW.voided_by IS NULL THEN
      NEW.voided_by := auth.uid();
    END IF;
    IF NEW.voided_at IS NULL THEN
      NEW.voided_at := now();
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_pays_stamp_voided_by ON money_kernel.pays;
CREATE TRIGGER trg_pays_stamp_voided_by
  BEFORE UPDATE ON money_kernel.pays
  FOR EACH ROW
  EXECUTE FUNCTION money_kernel.fn_pays_stamp_voided_by();
