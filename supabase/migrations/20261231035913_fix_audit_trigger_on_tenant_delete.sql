-- Avoid FK violation on security_audit_logs.tenant_id when logging AFTER DELETE on public.tenants:
-- the deleted tenant ID is still preserved in target_id and old_values.

CREATE OR REPLACE FUNCTION public.trg_fn_audit_security_change()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'pg_temp'
AS $function$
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
    v_tenant_id := CASE WHEN TG_OP = 'DELETE' THEN NULL ELSE NULLIF(v_row->>'id', '')::bigint END;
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
$function$;
