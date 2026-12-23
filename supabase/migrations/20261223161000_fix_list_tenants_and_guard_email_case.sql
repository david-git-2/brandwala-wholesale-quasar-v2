-- Restrict list_tenants_by_membership to caller's own memberships (unless superadmin/service_role)
-- and fold letter case on current_user_email() in guard_membership_update.

CREATE OR REPLACE FUNCTION "public"."list_tenants_by_membership"("p_tenant_id" bigint DEFAULT NULL::bigint, "p_email" "text" DEFAULT NULL::"text", "p_role" "public"."app_role" DEFAULT NULL::"public"."app_role") RETURNS TABLE("id" bigint, "name" "text", "slug" "text", "public_domain" "text", "is_active" boolean, "parent_id" bigint, "preference" "jsonb", "created_at" timestamp with time zone, "updated_at" timestamp with time zone)
    LANGUAGE "plpgsql" STABLE SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
  v_caller_email text := lower(trim(nullif(public.current_user_email(), '')));
  v_req_email text := lower(trim(nullif(p_email, '')));
  v_is_privileged boolean := public.is_superadmin()
    or coalesce(current_setting('role', true), '') = 'service_role';
  v_target_email text;
begin
  if not v_is_privileged then
    if v_caller_email is null then
      return;
    end if;
    if v_req_email is not null and v_req_email is distinct from v_caller_email then
      raise exception 'Permission denied: cannot list tenants for another user' using errcode = '42501';
    end if;
    v_target_email := v_caller_email;
  else
    v_target_email := v_req_email;
  end if;

  return query
  with direct as (
    select distinct
      t.id,
      t.name,
      t.slug,
      t.public_domain,
      t.is_active,
      t.parent_id,
      t.preference,
      t.created_at,
      t.updated_at
    from public.tenants t
    inner join public.memberships m on m.tenant_id = t.id
    where m.is_active = true
      and t.is_active = true
      and (p_tenant_id is null or t.id = p_tenant_id)
      and (v_target_email is null or lower(trim(m.email)) = v_target_email)
      and (p_role is null or m.role = p_role)
  ),
  inherited_children as (
    select distinct
      child.id,
      child.name,
      child.slug,
      child.public_domain,
      child.is_active,
      child.parent_id,
      child.preference,
      child.created_at,
      child.updated_at
    from public.memberships owner_m
    inner join public.tenants parent_t on parent_t.id = owner_m.tenant_id
    inner join public.tenants child on child.parent_id = owner_m.tenant_id
    where owner_m.is_active = true
      and parent_t.is_active = true
      and child.is_active = true
      and owner_m.role = 'owner'::public.app_role
      and (v_target_email is null or lower(trim(owner_m.email)) = v_target_email)
      and (p_tenant_id is null or child.id = p_tenant_id)
  )
  select * from direct
  union
  select * from inherited_children
  order by id asc;
end;
$$;

CREATE OR REPLACE FUNCTION "public"."guard_membership_update"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
begin
  if public.is_superadmin() then
    return new;
  end if;

  if coalesce(current_setting('app.sync_investor_profile_membership', true), '') = '1' then
    return new;
  end if;

  if old.tenant_id is distinct from new.tenant_id then
    raise exception 'Only superadmin can move memberships across tenants';
  end if;

  if lower(trim(old.email)) = lower(trim(public.current_user_email()))
    and old.email is not distinct from new.email
    and old.role is not distinct from new.role
    and old.is_active is not distinct from new.is_active
    and old.investor_id is not distinct from new.investor_id
    and old.tenant_role_id is not distinct from new.tenant_role_id
    and old.accent_color is not distinct from new.accent_color
    and old.preference is distinct from new.preference
  then
    return new;
  end if;

  if exists (
    select 1
    from public.memberships m
    where m.tenant_id = public.resolve_books_tenant_id(old.tenant_id)
      and lower(trim(m.email)) = lower(trim(public.current_user_email()))
      and m.role = 'owner'::public.app_role
      and m.is_active = true
  ) then
    if old.role = 'owner'::public.app_role and new.role is distinct from old.role then
      raise exception 'Use transfer_network_owner to change the network owner';
    end if;
    if new.role = 'owner'::public.app_role then
      raise exception 'Only transfer_network_owner can assign owner';
    end if;
    return new;
  end if;

  if exists (
    select 1
    from public.memberships m
    where m.tenant_id = old.tenant_id
      and lower(trim(m.email)) = lower(trim(public.current_user_email()))
      and m.role = 'manager'::public.app_role
      and m.is_active = true
  ) then
    if old.role in ('owner'::public.app_role, 'manager'::public.app_role) then
      raise exception 'Managers cannot modify owner or manager memberships';
    end if;
    if new.role in ('owner'::public.app_role, 'manager'::public.app_role) then
      raise exception 'Managers cannot promote memberships to owner or manager';
    end if;
    return new;
  end if;

  if not public.is_tenant_admin(old.tenant_id) then
    raise exception 'Only tenant admins can update tenant memberships';
  end if;

  if old.role not in ('staff', 'viewer') then
    raise exception 'Tenant admins can only update staff or viewer memberships';
  end if;

  if new.role not in ('staff', 'viewer') then
    raise exception 'Tenant admins cannot promote membership role beyond staff/viewer';
  end if;

  return new;
end;
$$;
