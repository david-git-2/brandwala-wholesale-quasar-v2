-- Allow CASCADE deletion of tenant_roles when the owning tenant itself is being deleted
-- (e.g. via delete_tenant_for_superadmin), while still blocking standalone deletion of
-- the final active admin role for an existing tenant.

CREATE OR REPLACE FUNCTION public.trg_fn_tenant_role_guardrails()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_count int;
begin
  if tg_op = 'DELETE' then
    if old.is_admin = true and old.is_active = true then
      if exists (select 1 from public.tenants t where t.id = old.tenant_id) then
        raise exception 'Cannot delete the final active admin role for this scope';
      end if;
    end if;
    return old;
  elsif tg_op = 'UPDATE' then
    if old.is_admin = true and old.is_active = true and (new.is_admin = false or new.is_active = false) then
      select count(*) into v_count
      from public.tenant_roles
      where tenant_id = old.tenant_id
        and scope = old.scope
        and is_admin = true
        and is_active = true
        and id <> old.id;
      if v_count = 0 then
        raise exception 'Cannot deactivate or downgrade the final active admin role for this scope';
      end if;
    end if;
    return new;
  end if;
  return new;
end;
$function$;
