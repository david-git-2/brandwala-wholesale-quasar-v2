-- Fix auth, login, membership, and permission bugs across public & proxy_purchase

-- 1. pp_people_group.is_active for temporary suspension
ALTER TABLE public.pp_people_group
  ADD COLUMN IF NOT EXISTS is_active boolean NOT NULL DEFAULT true;

-- 2. current_user_email(): reject explicitly unverified emails
CREATE OR REPLACE FUNCTION public.current_user_email() RETURNS text
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'auth'
    AS $$
declare
  v_email text;
  v_uid uuid;
  v_claims jsonb;
  v_user_confirmed_at timestamptz;
  v_user_meta jsonb;
begin
  begin
    v_claims := auth.jwt();
  exception when others then
    v_claims := null;
  end;

  if v_claims is null then
    begin
      v_claims := nullif(current_setting('request.jwt.claims', true), '')::jsonb;
    exception when others then
      v_claims := null;
    end;
  end if;

  if lower(coalesce(v_claims -> 'user_metadata' ->> 'email_verified', '')) = 'false' then
    return null;
  end if;

  v_email := nullif(trim(coalesce(v_claims ->> 'email', '')), '');

  begin
    v_uid := auth.uid();
  exception when others then
    v_uid := null;
  end;
  if v_uid is null then
    begin
      v_uid := nullif(current_setting('request.jwt.claim.sub', true), '')::uuid;
    exception when others then
      v_uid := null;
    end;
  end if;
  if v_uid is null and v_claims is not null then
    begin
      v_uid := nullif(v_claims ->> 'sub', '')::uuid;
    exception when others then
      v_uid := null;
    end;
  end if;

  if v_uid is not null then
    select
      coalesce(v_email, u.email),
      u.email_confirmed_at,
      u.raw_user_meta_data
    into v_email, v_user_confirmed_at, v_user_meta
    from auth.users u
    where u.id = v_uid;

    if found then
      if v_user_confirmed_at is null
         or lower(coalesce(v_user_meta ->> 'email_verified', '')) = 'false' then
        return null;
      end if;
    else
      v_email := nullif(trim(coalesce(v_claims ->> 'email', '')), '');
    end if;
  end if;

  return lower(trim(v_email));
end;
$$;

-- 3. membership_email_matches_current_user(): remove prefix LIKE matching
CREATE OR REPLACE FUNCTION public.membership_email_matches_current_user(p_membership_email text) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'auth'
    AS $$
  select case
    when p_membership_email is null or trim(p_membership_email) = '' then false
    else lower(trim(p_membership_email)) = public.current_user_email()
  end;
$$;

-- 4. get_tenant_permission_version(): include parent version for child tenants
CREATE OR REPLACE FUNCTION public.get_tenant_permission_version(p_tenant_id bigint) RETURNS bigint
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  v_parent_id bigint;
  v_version bigint;
  v_parent_version bigint;
begin
  select parent_id into v_parent_id
  from public.tenants
  where id = p_tenant_id;

  select version into v_version
  from public.tenant_permission_versions
  where tenant_id = p_tenant_id;

  if v_parent_id is not null then
    select version into v_parent_version
    from public.tenant_permission_versions
    where tenant_id = v_parent_id;
    return coalesce(v_version, 1) + coalesce(v_parent_version, 1);
  end if;

  return coalesce(v_version, 1);
end;
$$;

-- 5. list_tenants_by_membership(): filter active tenants (and active parent for inherited children)
CREATE OR REPLACE FUNCTION public.list_tenants_by_membership(
    p_tenant_id bigint DEFAULT NULL::bigint,
    p_email text DEFAULT NULL::text,
    p_role public.app_role DEFAULT NULL::public.app_role
) RETURNS TABLE(
    id bigint,
    name text,
    slug text,
    public_domain text,
    is_active boolean,
    parent_id bigint,
    preference jsonb,
    created_at timestamp with time zone,
    updated_at timestamp with time zone
)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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
      and (p_email is null or lower(trim(m.email)) = lower(trim(p_email)))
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
      and (p_email is null or lower(trim(owner_m.email)) = lower(trim(p_email)))
      and (p_tenant_id is null or child.id = p_tenant_id)
  )
  select * from direct
  union
  select * from inherited_children
  order by id asc;
$$;

-- 6. check_login_membership(): bind identity to current_user_email()
CREATE OR REPLACE FUNCTION public.check_login_membership(p_email text, p_scope text)
RETURNS TABLE(
    has_match boolean,
    matched_role public.app_role,
    member_id bigint,
    member_email text,
    member_tenant_id bigint,
    member_is_active boolean,
    member_created_at timestamp with time zone,
    member_updated_at timestamp with time zone
)
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  v_roles public.app_role[];
  v_email text;
begin
  case lower(coalesce(p_scope, ''))
    when 'platform' then
      v_roles := array['superadmin'::public.app_role];
    when 'app' then
      v_roles := array[
        'owner'::public.app_role,
        'manager'::public.app_role,
        'staff'::public.app_role,
        'viewer'::public.app_role
      ];
    else
      v_roles := array[]::public.app_role[];
  end case;

  v_email := public.current_user_email();
  if v_email is null or v_email = '' then
    has_match := false;
    return next;
    return;
  end if;
  if p_email is not null and trim(p_email) <> '' and lower(trim(p_email)) <> v_email then
    raise exception 'email mismatch';
  end if;

  select
    m.role,
    m.id,
    m.email,
    m.tenant_id,
    m.is_active,
    m.created_at,
    m.updated_at
  into
    matched_role,
    member_id,
    member_email,
    member_tenant_id,
    member_is_active,
    member_created_at,
    member_updated_at
  from public.memberships m
  where lower(trim(m.email)) = v_email
    and m.is_active = true
    and m.role = any(v_roles)
  order by
    case m.role
      when 'owner' then 1
      when 'manager' then 2
      when 'staff' then 3
      when 'viewer' then 4
      else 99
    end,
    m.id asc
  limit 1;

  has_match := matched_role is not null;
  return next;
end;
$$;

-- 7. get_effective_grants(): Option A - require explicit tenant membership (no is_superadmin bypass)
CREATE OR REPLACE FUNCTION public.get_effective_grants(p_tenant_id bigint)
RETURNS TABLE(module_key text, action text)
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  v_member_id bigint;
  v_tenant_role_id bigint;
  v_role_is_admin boolean;
  v_member_role public.app_role;
begin
  select m.id, m.tenant_role_id, tr.is_admin, m.role
  into v_member_id, v_tenant_role_id, v_role_is_admin, v_member_role
  from public.memberships m
  left join public.tenant_roles tr on tr.id = m.tenant_role_id
  where m.tenant_id = p_tenant_id
    and public.membership_email_matches_current_user(m.email)
    and m.is_active = true;

  if public.is_network_owner(p_tenant_id)
     or v_member_role = 'manager'::public.app_role
     or coalesce(v_role_is_admin, false) = true then
    return query
    select ma.module_key, ma.action
    from public.module_actions ma
    join public.tenant_modules tm on tm.module_key = ma.module_key
    where tm.tenant_id = p_tenant_id
      and tm.is_active = true
      and ma.is_active = true
      and (ma.scope <> 'platform' or public.is_superadmin())
      and not (
        exists (
          select 1
          from public.tenants
          where id = p_tenant_id
            and parent_id is not null
        ) and ma.module_key in (
          'global_shipment', 'global_stock', 'global_stock_type', 'procurement_stock',
          'shipment_reports', 'parent_dashboard', 'investor_reports',
          'investor_profiles', 'investor_capital_ledger', 'investor_shipment_share', 'investor_portal'
        )
      );
    return;
  end if;

  return query
  with role_allowed as (
    select rg.module_key, rg.action
    from public.tenant_role_grants rg
    where rg.tenant_role_id = v_tenant_role_id
      and rg.allowed = true
  ),
  with_overrides as (
    select ra.module_key, ra.action from role_allowed ra
    union
    select mg.module_key, mg.action
    from public.membership_grants mg
    where mg.membership_id = v_member_id
      and mg.effect = 'allow'
  ),
  effective as (
    select wo.module_key, wo.action from with_overrides wo
    except
    select mg.module_key, mg.action
    from public.membership_grants mg
    where mg.membership_id = v_member_id
      and mg.effect = 'deny'
  )
  select e.module_key, e.action
  from effective e
  join public.module_actions ma on ma.module_key = e.module_key and ma.action = e.action
  join public.tenant_modules tm on tm.module_key = e.module_key
  where tm.tenant_id = p_tenant_id
    and tm.is_active = true
    and ma.is_active = true
    and (ma.scope <> 'platform' or public.is_superadmin())
    and not (
      exists (
        select 1
        from public.tenants
        where id = p_tenant_id
          and parent_id is not null
      ) and ma.module_key in (
        'global_shipment', 'global_stock', 'global_stock_type', 'procurement_stock',
        'shipment_reports', 'parent_dashboard', 'investor_reports',
        'investor_profiles', 'investor_capital_ledger', 'investor_shipment_share', 'investor_portal'
      )
    );
end;
$$;

-- 8. get_app_bootstrap_context(): bind email, filter active tenants, use get_tenant_permission_version
CREATE OR REPLACE FUNCTION public.get_app_bootstrap_context(
    p_email text DEFAULT NULL::text,
    p_tenant_id bigint DEFAULT NULL::bigint,
    p_membership_id bigint DEFAULT NULL::bigint
) RETURNS TABLE(
    member_id bigint,
    member_email text,
    member_role public.app_role,
    member_is_active boolean,
    member_preference jsonb,
    tenant_id bigint,
    tenant_name text,
    tenant_slug text,
    tenant_is_active boolean,
    tenant_preference jsonb,
    active_module_keys text[],
    tenant_role_id bigint,
    is_admin boolean,
    effective_grants jsonb,
    permission_version bigint
)
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  v_email text;
  v_member record;
  v_target_tenant_id bigint;
  v_grants jsonb;
  v_perm_version bigint;
  v_is_admin boolean;
begin
  v_email := public.current_user_email();
  if v_email is null or v_email = '' then
    return;
  end if;
  if p_email is not null and trim(p_email) <> '' and lower(trim(p_email)) <> v_email then
    raise exception 'email mismatch';
  end if;
  v_target_tenant_id := p_tenant_id;

  select
    m.id,
    lower(trim(m.email)) as email,
    m.role,
    m.is_active,
    m.preference as member_preference,
    m.tenant_role_id,
    t.id as tenant_id,
    t.name as tenant_name,
    t.slug as tenant_slug,
    t.is_active as tenant_is_active,
    t.preference as tenant_preference,
    tr.is_admin
  into v_member
  from public.memberships m
  inner join public.tenants t on t.id = m.tenant_id
  left join public.tenant_roles tr on tr.id = m.tenant_role_id
  where lower(trim(m.email)) = v_email
    and m.is_active = true
    and t.is_active = true
    and m.role in ('owner', 'manager', 'staff', 'viewer')
    and (p_tenant_id is null or m.tenant_id = p_tenant_id)
    and (p_membership_id is null or m.id = p_membership_id)
  order by
    case m.role
      when 'owner' then 1
      when 'manager' then 2
      when 'staff' then 3
      when 'viewer' then 4
      else 99
    end,
    m.id asc
  limit 1;

  if v_member.id is null and p_tenant_id is not null and public.is_network_owner(p_tenant_id) then
    select
      m.id,
      lower(trim(m.email)) as email,
      m.role,
      m.is_active,
      m.preference as member_preference,
      m.tenant_role_id,
      t.id as tenant_id,
      t.name as tenant_name,
      t.slug as tenant_slug,
      t.is_active as tenant_is_active,
      t.preference as tenant_preference,
      tr.is_admin
    into v_member
    from public.memberships m
    inner join public.tenants t on t.id = m.tenant_id
    left join public.tenant_roles tr on tr.id = m.tenant_role_id
    where lower(trim(m.email)) = v_email
      and m.is_active = true
      and t.is_active = true
      and m.role = 'owner'::public.app_role
      and m.tenant_id = public.resolve_books_tenant_id(p_tenant_id)
    order by m.id asc
    limit 1;

    if v_member.id is not null then
      select child.id, child.name, child.slug, child.is_active, child.preference
      into v_target_tenant_id, v_member.tenant_name, v_member.tenant_slug,
           v_member.tenant_is_active, v_member.tenant_preference
      from public.tenants child
      where child.id = p_tenant_id
        and child.is_active = true;

      if v_target_tenant_id is null then
        return;
      end if;
    end if;
  end if;

  if v_member.id is null then
    return;
  end if;

  select coalesce(
    jsonb_agg(jsonb_build_object('module_key', module_key, 'action', action)),
    '[]'::jsonb
  )
  into v_grants
  from public.get_effective_grants(coalesce(v_target_tenant_id, v_member.tenant_id));

  v_perm_version := public.get_tenant_permission_version(coalesce(v_target_tenant_id, v_member.tenant_id));

  v_is_admin := v_member.role in ('owner'::public.app_role, 'manager'::public.app_role)
    or coalesce(v_member.is_admin, false);

  member_id := v_member.id;
  member_email := v_member.email;
  member_role := v_member.role;
  member_is_active := v_member.is_active;
  member_preference := coalesce(v_member.member_preference, '{}'::jsonb);
  tenant_id := coalesce(v_target_tenant_id, v_member.tenant_id);
  tenant_name := v_member.tenant_name;
  tenant_slug := v_member.tenant_slug;
  tenant_is_active := v_member.tenant_is_active;
  tenant_preference := coalesce(v_member.tenant_preference, '{}'::jsonb);
  active_module_keys := coalesce(
    public.get_active_module_keys_for_tenant(coalesce(v_target_tenant_id, v_member.tenant_id)),
    '{}'::text[]
  );
  tenant_role_id := v_member.tenant_role_id;
  is_admin := v_is_admin;
  effective_grants := v_grants;
  permission_version := v_perm_version;

  return next;
end;
$$;

-- 9. get_app_login_bundle(): bind email, allow child-only workspace, resolve tenant-specific role
CREATE OR REPLACE FUNCTION public.get_app_login_bundle(
    p_email text DEFAULT NULL::text,
    p_requested_tenant_slug text DEFAULT NULL::text
) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  v_email text;
  v_slug text;
  v_login record;
  v_tenants jsonb := '[]'::jsonb;
  v_membership_tenant_id bigint;
  v_membership_parent_id bigint;
  v_workspace_tenant_id bigint;
  v_bootstrap jsonb;
  v_membership_id bigint;
begin
  v_email := public.current_user_email();
  if v_email is null or v_email = '' then
    return jsonb_build_object('has_match', false);
  end if;
  if p_email is not null and trim(p_email) <> '' and lower(trim(p_email)) <> v_email then
    raise exception 'email mismatch';
  end if;
  v_slug := lower(trim(coalesce(p_requested_tenant_slug, '')));

  select coalesce(jsonb_agg(to_jsonb(t) order by t.id), '[]'::jsonb)
  into v_tenants
  from public.list_tenants_by_membership(null::bigint, v_email, null::public.app_role) t;

  if coalesce(jsonb_array_length(v_tenants), 0) = 0 then
    return jsonb_build_object('has_match', false);
  end if;

  if v_slug <> '' then
    select t.id, t.parent_id
    into v_membership_tenant_id, v_membership_parent_id
    from public.list_tenants_by_membership(null::bigint, v_email, null::public.app_role) t
    where lower(trim(t.slug)) = v_slug
    limit 1;

    if v_membership_tenant_id is null then
      select *
      into v_login
      from public.check_login_membership(v_email, 'app')
      limit 1;

      return jsonb_build_object(
        'has_match', true,
        'error_code', 'invalid_tenant',
        'login', jsonb_build_object(
          'matched_role', v_login.matched_role,
          'member_id', v_login.member_id,
          'member_email', v_login.member_email,
          'member_tenant_id', v_login.member_tenant_id,
          'member_is_active', v_login.member_is_active,
          'member_created_at', v_login.member_created_at,
          'member_updated_at', v_login.member_updated_at
        ),
        'tenants', v_tenants
      );
    end if;
  else
    select t.id, t.parent_id
    into v_membership_tenant_id, v_membership_parent_id
    from public.list_tenants_by_membership(null::bigint, v_email, null::public.app_role) t
    where t.parent_id is null
    order by t.id
    limit 1;

    if v_membership_tenant_id is null then
      select t.id, t.parent_id
      into v_membership_tenant_id, v_membership_parent_id
      from public.list_tenants_by_membership(null::bigint, v_email, null::public.app_role) t
      order by t.id
      limit 1;
    end if;
  end if;

  if v_membership_tenant_id is null then
    return jsonb_build_object(
      'has_match', false,
      'error_code', 'no_tenant_access',
      'tenants', v_tenants
    );
  end if;

  if v_membership_parent_id is null then
    v_workspace_tenant_id := v_membership_tenant_id;
  else
    select t.id
    into v_workspace_tenant_id
    from public.list_tenants_by_membership(null::bigint, v_email, null::public.app_role) t
    where t.id = v_membership_parent_id
    limit 1;

    if v_workspace_tenant_id is null then
      v_workspace_tenant_id := v_membership_tenant_id;
    end if;
  end if;

  select
    true as has_match,
    m.role as matched_role,
    m.id as member_id,
    m.email as member_email,
    m.tenant_id as member_tenant_id,
    m.is_active as member_is_active,
    m.created_at as member_created_at,
    m.updated_at as member_updated_at
  into v_login
  from public.memberships m
  where lower(trim(m.email)) = v_email
    and m.is_active = true
    and m.tenant_id = v_workspace_tenant_id
    and m.role in ('owner', 'manager', 'staff', 'viewer')
  order by
    case m.role
      when 'owner' then 1
      when 'manager' then 2
      when 'staff' then 3
      when 'viewer' then 4
      else 99
    end,
    m.id asc
  limit 1;

  if v_login.member_id is null and public.is_network_owner(v_workspace_tenant_id) then
    select
      true as has_match,
      m.role as matched_role,
      m.id as member_id,
      m.email as member_email,
      m.tenant_id as member_tenant_id,
      m.is_active as member_is_active,
      m.created_at as member_created_at,
      m.updated_at as member_updated_at
    into v_login
    from public.memberships m
    where lower(trim(m.email)) = v_email
      and m.is_active = true
      and m.role = 'owner'::public.app_role
      and m.tenant_id = public.resolve_books_tenant_id(v_workspace_tenant_id)
    order by m.id asc
    limit 1;
  end if;

  if v_login.member_id is null then
    return jsonb_build_object(
      'has_match', false,
      'error_code', 'no_workspace',
      'tenants', v_tenants
    );
  end if;

  v_membership_id := case
    when v_login.member_tenant_id = v_workspace_tenant_id then v_login.member_id
    else null
  end;

  select to_jsonb(b)
  into v_bootstrap
  from public.get_app_bootstrap_context(v_email, v_workspace_tenant_id, v_membership_id) b
  limit 1;

  if v_bootstrap is null or (v_bootstrap->>'member_id') is null then
    return jsonb_build_object(
      'has_match', true,
      'error_code', 'bootstrap_failed',
      'tenants', v_tenants,
      'workspace_tenant_id', v_workspace_tenant_id
    );
  end if;

  return jsonb_build_object(
    'has_match', true,
    'login', jsonb_build_object(
      'matched_role', v_login.matched_role,
      'member_id', v_login.member_id,
      'member_email', v_login.member_email,
      'member_tenant_id', v_login.member_tenant_id,
      'member_is_active', v_login.member_is_active,
      'member_created_at', v_login.member_created_at,
      'member_updated_at', v_login.member_updated_at
    ),
    'tenants', v_tenants,
    'workspace_tenant_id', v_workspace_tenant_id,
    'bootstrap', v_bootstrap
  );
end;
$$;

-- 10. get_shop_effective_grants(): include allow overrides from with_overrides
CREATE OR REPLACE FUNCTION public.get_shop_effective_grants(
    p_tenant_id bigint,
    p_customer_group_member_id bigint
) RETURNS TABLE(module_key text, action text)
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_tenant_role_id bigint;
  v_role_is_admin boolean;
  v_cgm_role public.customer_group_role;
BEGIN
  SELECT cgm.tenant_role_id, tr.is_admin, cgm.role
  INTO v_tenant_role_id, v_role_is_admin, v_cgm_role
  FROM public.customer_group_members cgm
  LEFT JOIN public.tenant_roles tr ON tr.id = cgm.tenant_role_id
  WHERE cgm.id = p_customer_group_member_id
    AND cgm.is_active = true;

  IF coalesce(v_role_is_admin, v_cgm_role = 'admin', false) = true THEN
    RETURN QUERY
    SELECT ma.module_key, ma.action
    FROM public.module_actions ma
    JOIN public.tenant_modules tm ON tm.module_key = ma.module_key OR tm.module_key = (
      SELECT mo.parent_module_key FROM public.modules mo WHERE mo.key = ma.module_key LIMIT 1
    )
    WHERE tm.tenant_id = p_tenant_id
      AND tm.is_active = true
      AND ma.is_active = true
      AND ma.scope = 'shop';
    RETURN;
  END IF;

  RETURN QUERY
  WITH role_allowed AS (
    SELECT rg.module_key, rg.action
    FROM public.tenant_role_grants rg
    WHERE rg.tenant_role_id = v_tenant_role_id
      AND rg.allowed = true
  ),
  with_overrides AS (
    SELECT ra.module_key, ra.action FROM role_allowed ra
    UNION
    SELECT g.module_key, g.action
    FROM public.customer_group_member_grants g
    WHERE g.customer_group_member_id = p_customer_group_member_id
      AND g.effect = 'allow'
  ),
  effective AS (
    SELECT wo.module_key, wo.action FROM with_overrides wo
    EXCEPT
    SELECT g.module_key, g.action
    FROM public.customer_group_member_grants g
    WHERE g.customer_group_member_id = p_customer_group_member_id
      AND g.effect = 'deny'
  )
  SELECT e.module_key, e.action
  FROM effective e
  JOIN public.module_actions ma ON ma.module_key = e.module_key AND ma.action = e.action
  JOIN public.tenant_modules tm ON tm.module_key = e.module_key OR tm.module_key = (
    SELECT mo.parent_module_key FROM public.modules mo WHERE mo.key = e.module_key LIMIT 1
  )
  WHERE tm.tenant_id = p_tenant_id
    AND tm.is_active = true
    AND ma.is_active = true
    AND ma.scope = 'shop';
END;
$$;

-- 11. check_shop_login_access() & get_shop_bootstrap_context(): bind email, enforce active tenant
CREATE OR REPLACE FUNCTION public.check_shop_login_access(
    p_email text,
    p_tenant_id bigint DEFAULT NULL::bigint,
    p_shop_type public.shop_type_enum DEFAULT NULL::public.shop_type_enum
) RETURNS TABLE(
    has_match boolean,
    matched_role public.customer_group_role,
    member_id bigint,
    member_name text,
    member_email text,
    member_tenant_id bigint,
    customer_group_id bigint,
    customer_group_name text,
    member_is_active boolean,
    customer_group_is_active boolean,
    member_created_at timestamp with time zone,
    member_updated_at timestamp with time zone
)
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  v_email text;
begin
  v_email := public.current_user_email();
  if v_email is null or v_email = '' then
    return;
  end if;
  if p_email is not null and trim(p_email) <> '' and lower(trim(p_email)) <> v_email then
    raise exception 'email mismatch';
  end if;

  return query
  select
    true,
    cgm.role,
    cgm.id,
    coalesce(
      nullif(trim(cgm.name), ''),
      (select coalesce(u.raw_user_meta_data->>'full_name', u.raw_user_meta_data->>'name') from auth.users u where u.email = v_email limit 1)
    ),
    lower(trim(cgm.email)),
    cg.tenant_id,
    cg.id,
    cg.name,
    cgm.is_active,
    cg.is_active,
    cgm.created_at,
    cgm.updated_at
  from public.customer_group_members cgm
  inner join public.customer_groups cg
    on cg.id = cgm.customer_group_id
  inner join public.tenants cg_t
    on cg_t.id = cg.tenant_id
  where lower(trim(cgm.email)) = v_email
    and cgm.is_active = true
    and cg.is_active = true
    and cg.deleted_at is null
    and cg_t.is_active = true
    and exists (
      select 1
      from public.shop_customer_group_access scga
      inner join public.shops s on s.id = scga.shop_id
      inner join public.tenants st on st.id = s.tenant_id
      left join public.customer_group_shop_profiles profile
        on profile.customer_group_id = cg.id and profile.tenant_id = s.tenant_id
      where scga.customer_group_id = cg.id
        and scga.status = true
        and s.is_active = true
        and s.deleted_at is null
        and st.is_active = true
        and (p_tenant_id is null or s.tenant_id = p_tenant_id)
        and (
          p_tenant_id is null
          or cg.tenant_id = public.resolve_books_tenant_id(p_tenant_id)
        )
        and (p_shop_type is null or s.shop_type = p_shop_type)
        and coalesce(profile.is_active, true) = true
        and coalesce(scga.can_browse, profile.default_can_browse, false) = true
    )
  order by
    cg.name asc,
    cg.id asc,
    case cgm.role
      when 'admin' then 1
      when 'manager' then 2
      when 'staff' then 3
      else 99
    end asc,
    cgm.id asc;
end;
$$;

CREATE OR REPLACE FUNCTION public.get_shop_bootstrap_context(
    p_email text DEFAULT NULL::text,
    p_tenant_id bigint DEFAULT NULL::bigint,
    p_customer_group_member_id bigint DEFAULT NULL::bigint,
    p_shop_type public.shop_type_enum DEFAULT NULL::public.shop_type_enum
) RETURNS TABLE(
    member_id bigint,
    member_name text,
    member_email text,
    member_role public.customer_group_role,
    member_is_active boolean,
    customer_group_id bigint,
    customer_group_name text,
    customer_group_is_active boolean,
    customer_group_accent_color text,
    tenant_id bigint,
    tenant_name text,
    tenant_slug text,
    tenant_is_active boolean,
    active_module_keys text[],
    tenant_role_id bigint,
    is_admin boolean,
    effective_grants jsonb,
    permission_version bigint
)
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  v_email text;
  v_member record;
  v_grants jsonb;
  v_perm_version bigint;
begin
  v_email := public.current_user_email();
  if v_email is null or v_email = '' then
    return;
  end if;
  if p_email is not null and trim(p_email) <> '' and lower(trim(p_email)) <> v_email then
    raise exception 'email mismatch';
  end if;

  if p_tenant_id is null or p_customer_group_member_id is null then
    return;
  end if;

  select
    cgm.id,
    coalesce(
      nullif(trim(cgm.name), ''),
      (select coalesce(u.raw_user_meta_data->>'full_name', u.raw_user_meta_data->>'name') from auth.users u where u.email = v_email limit 1)
    ) as name,
    lower(trim(cgm.email)) as email,
    cgm.role,
    cgm.is_active,
    cgm.tenant_role_id,
    cg.id as customer_group_id,
    cg.name as customer_group_name,
    cg.is_active as customer_group_is_active,
    cg.accent_color as customer_group_accent_color,
    t.id as tenant_id,
    t.name as tenant_name,
    t.slug as tenant_slug,
    t.is_active as tenant_is_active,
    coalesce(tr.is_admin, cgm.role = 'admin', false) as is_admin
  into v_member
  from public.customer_group_members cgm
  inner join public.customer_groups cg on cg.id = cgm.customer_group_id
  inner join public.tenants t on t.id = p_tenant_id
  left join public.tenant_roles tr on tr.id = cgm.tenant_role_id
  where p_tenant_id is not null
    and lower(trim(cgm.email)) = v_email
    and cgm.is_active = true
    and cg.is_active = true
    and cg.deleted_at is null
    and t.is_active = true
    and cgm.id = p_customer_group_member_id
    and cg.tenant_id = public.resolve_books_tenant_id(p_tenant_id)
    and exists (
      select 1
      from public.shop_customer_group_access scga
      inner join public.shops s on s.id = scga.shop_id
      left join public.customer_group_shop_profiles profile
        on profile.customer_group_id = cg.id and profile.tenant_id = s.tenant_id
      where scga.customer_group_id = cg.id
        and scga.status = true
        and s.tenant_id = p_tenant_id
        and s.is_active = true
        and s.deleted_at is null
        and (p_shop_type is null or s.shop_type = p_shop_type)
        and coalesce(profile.is_active, true) = true
        and coalesce(scga.can_browse, profile.default_can_browse, false) = true
    )
  order by
    case cgm.role
      when 'admin' then 1
      when 'manager' then 2
      when 'staff' then 3
      else 99
    end,
    cgm.id asc
  limit 1;

  if v_member.id is null then
    return;
  end if;

  select coalesce(
    jsonb_agg(jsonb_build_object('module_key', module_key, 'action', action)),
    '[]'::jsonb
  )
  into v_grants
  from public.get_shop_effective_grants(v_member.tenant_id, v_member.id);

  v_perm_version := public.get_tenant_permission_version(v_member.tenant_id);

  return query
  select
    v_member.id as member_id,
    v_member.name as member_name,
    v_member.email as member_email,
    v_member.role as member_role,
    v_member.is_active as member_is_active,
    v_member.customer_group_id,
    v_member.customer_group_name,
    v_member.customer_group_is_active,
    v_member.customer_group_accent_color,
    v_member.tenant_id,
    v_member.tenant_name,
    v_member.tenant_slug,
    v_member.tenant_is_active,
    coalesce(public.get_active_module_keys_for_tenant(v_member.tenant_id), array[]::text[]) as active_module_keys,
    v_member.tenant_role_id,
    v_member.is_admin,
    v_grants as effective_grants,
    v_perm_version as permission_version;
end;
$$;

-- 12. get_investor_portfolio_summary() & get_investor_bootstrap_context()
CREATE OR REPLACE FUNCTION public.get_investor_portfolio_summary(p_investor_id bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  v_investor public.investors;
  v_deposits numeric(12,2) := 0;
  v_withdrawals numeric(12,2) := 0;
  v_deployed numeric(12,2) := 0;
  v_payouts numeric(12,2) := 0;
  v_realized_profit numeric(12,2) := 0;
  v_unrealized_profit numeric(12,2) := 0;
  v_wallet_available numeric(12,2) := 0;
  v_currency text := 'BDT';
begin
  select * into v_investor from public.investors where id = p_investor_id;
  if v_investor.id is null then
    raise exception 'investor not found';
  end if;

  if not (
    public.user_can_manage_books_tenant(v_investor.tenant_id)
    or (public.auth_investor_id() = p_investor_id)
  ) then
    raise exception 'not allowed';
  end if;

  v_currency := coalesce(nullif(trim(v_investor.currency_code), ''), 'BDT');

  v_deposits := public.investor_uwl_flow_total(v_investor.tenant_id, p_investor_id, 'in');
  v_withdrawals := public.investor_uwl_flow_total(v_investor.tenant_id, p_investor_id, 'out');

  select coalesce(sum(si.allocated_cost), 0) into v_deployed
  from public.shipment_investments si
  where si.investor_id = p_investor_id and si.status = 'active';

  select
    coalesce(sum(case when si.profit_status = 'realized' then si.computed_profit else 0 end), 0),
    coalesce(sum(case when si.profit_status in ('open', 'partial') then si.computed_profit else 0 end), 0)
  into v_realized_profit, v_unrealized_profit
  from public.shipment_investments si
  where si.investor_id = p_investor_id and si.status = 'active';

  select coalesce((
    public.get_cashbook_account_balances(v_investor.tenant_id, 'investor', p_investor_id, v_currency)
      ->> 'available_balance'
  )::numeric, 0) into v_wallet_available;

  return jsonb_build_object(
    'investor', row_to_json(v_investor),
    'balances', jsonb_build_object(
      'deposits', v_deposits,
      'withdrawals', v_withdrawals,
      'deployed', v_deployed,
      'available', v_wallet_available - v_deployed,
      'payouts', v_payouts,
      'realized_profit', v_realized_profit,
      'unrealized_profit', v_unrealized_profit,
      'withdrawable_balance', v_realized_profit - v_withdrawals
    ),
    'active_investments', (
      select coalesce(jsonb_agg(to_jsonb(si.*)), '[]'::jsonb)
      from public.shipment_investments si
      where si.investor_id = p_investor_id and si.status = 'active'
    )
  );
end;
$$;

CREATE OR REPLACE FUNCTION public.get_investor_bootstrap_context(p_tenant_id bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  v_membership public.memberships;
  v_tenant public.tenants;
  v_perm_version bigint;
begin
  select * into v_tenant from public.tenants where id = p_tenant_id;
  if v_tenant.id is null then raise exception 'tenant not found'; end if;

  if not coalesce(v_tenant.is_active, false) then
    return jsonb_build_object('authenticated', false, 'tenant', row_to_json(v_tenant));
  end if;

  if not exists (
    select 1
    from public.tenant_modules tm
    where tm.tenant_id = p_tenant_id
      and tm.module_key = 'investor_portal'
      and tm.is_active = true
  ) then
    return jsonb_build_object('authenticated', false, 'tenant', row_to_json(v_tenant));
  end if;

  select m.* into v_membership
  from public.memberships m
  inner join public.investors i
    on i.id = m.investor_id
    and i.tenant_id = p_tenant_id
    and i.is_active = true
  where m.tenant_id = p_tenant_id
    and public.membership_email_matches_current_user(m.email)
    and m.is_active = true
  limit 1;

  if v_membership.id is null or v_membership.investor_id is null then
    return jsonb_build_object('authenticated', false, 'tenant', row_to_json(v_tenant));
  end if;

  v_perm_version := public.get_tenant_permission_version(p_tenant_id);

  return jsonb_build_object(
    'authenticated', true,
    'tenant', row_to_json(v_tenant),
    'investor_account', row_to_json(v_membership),
    'portfolio', public.get_investor_portfolio_summary(v_membership.investor_id),
    'module_keys', jsonb_build_array('investor_portal'),
    'effective_grants', jsonb_build_array(
      jsonb_build_object('module_key', 'investor_portal', 'action', 'view')
    ),
    'permission_version', v_perm_version
  );
end;
$$;

-- 13. get_platform_bootstrap_context(): canonical platform bootstrap & freshness check
CREATE OR REPLACE FUNCTION public.get_platform_bootstrap_context() RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  v_email text;
  v_member record;
begin
  v_email := public.current_user_email();
  if v_email is null or v_email = '' then
    return jsonb_build_object('authenticated', false);
  end if;

  select m.id, m.email, m.role, m.is_active, m.created_at, m.updated_at
  into v_member
  from public.memberships m
  where lower(trim(m.email)) = v_email
    and m.role = 'superadmin'::public.app_role
    and m.is_active = true
  order by m.id asc
  limit 1;

  if v_member.id is null then
    return jsonb_build_object('authenticated', false);
  end if;

  return jsonb_build_object(
    'authenticated', true,
    'member_id', v_member.id,
    'member_email', lower(trim(v_member.email)),
    'matched_role', v_member.role,
    'member_is_active', v_member.is_active,
    'is_admin', true,
    'effective_grants', '[]'::jsonb
  );
end;
$$;

ALTER FUNCTION public.get_platform_bootstrap_context() OWNER TO postgres;

-- 14. Proxy portal login & bootstrap: bind email, filter g.is_active, preserve admin role
CREATE OR REPLACE FUNCTION public.check_proxy_login_access(
    p_email text,
    p_tenant_id bigint DEFAULT NULL::bigint
) RETURNS TABLE(
    has_match boolean,
    matched_role text,
    member_id bigint,
    member_name text,
    member_email text,
    member_tenant_id bigint,
    people_group_id bigint,
    people_group_name text,
    people_group_type text,
    member_is_active boolean,
    people_group_is_active boolean,
    member_created_at timestamp with time zone,
    member_updated_at timestamp with time zone
)
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_email text;
BEGIN
  v_email := public.current_user_email();

  IF v_email IS NULL OR length(v_email) = 0 THEN
    RETURN;
  END IF;
  IF p_email IS NOT NULL AND trim(p_email) <> '' AND lower(trim(p_email)) <> v_email THEN
    RAISE EXCEPTION 'email mismatch';
  END IF;

  RETURN QUERY
  SELECT
    true,
    m.role,
    m.id,
    coalesce(nullif(trim(m.name), ''), ''),
    lower(trim(m.email)),
    m.tenant_id,
    g.id,
    g.name,
    g.type,
    m.is_active,
    (g.is_active AND g.deleted_at IS NULL),
    m.created_at,
    m.updated_at
  FROM public.pp_people_group_member m
  INNER JOIN public.pp_people_group g
    ON g.id = m.people_group_id
  INNER JOIN public.tenants t
    ON t.id = m.tenant_id
  WHERE lower(trim(m.email)) = v_email
    AND m.is_active = true
    AND m.deleted_at IS NULL
    AND g.is_active = true
    AND g.deleted_at IS NULL
    AND t.is_active = true
    AND (p_tenant_id IS NULL OR m.tenant_id = p_tenant_id)
    AND EXISTS (
      SELECT 1
      FROM public.tenant_modules tm
      WHERE tm.tenant_id = m.tenant_id
        AND tm.module_key = 'proxy_purchase'
        AND tm.is_active = true
    )
  ORDER BY
    g.name ASC,
    g.id ASC,
    CASE m.role WHEN 'admin' THEN 1 WHEN 'staff' THEN 2 ELSE 99 END ASC,
    m.id ASC;
END;
$$;

CREATE OR REPLACE FUNCTION public.get_proxy_bootstrap_context(
    p_email text DEFAULT NULL::text,
    p_tenant_id bigint DEFAULT NULL::bigint,
    p_people_group_member_id bigint DEFAULT NULL::bigint
) RETURNS TABLE(
    member_id bigint,
    member_name text,
    member_email text,
    member_role text,
    member_is_active boolean,
    people_group_id bigint,
    people_group_name text,
    people_group_type text,
    people_group_is_active boolean,
    tenant_id bigint,
    tenant_name text,
    tenant_slug text,
    tenant_is_active boolean,
    active_module_keys text[],
    effective_grants jsonb,
    tenant_role_id bigint,
    is_admin boolean,
    permission_version bigint
)
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_email text;
  v_perm_version bigint;
BEGIN
  v_email := public.current_user_email();

  IF v_email IS NULL OR length(v_email) = 0 OR p_tenant_id IS NULL OR p_people_group_member_id IS NULL THEN
    RETURN;
  END IF;
  IF p_email IS NOT NULL AND trim(p_email) <> '' AND lower(trim(p_email)) <> v_email THEN
    RAISE EXCEPTION 'email mismatch';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM public.tenant_modules tm
    WHERE tm.tenant_id = p_tenant_id
      AND tm.module_key = 'proxy_purchase'
      AND tm.is_active = true
  ) THEN
    RETURN;
  END IF;

  v_perm_version := public.get_tenant_permission_version(p_tenant_id);

  RETURN QUERY
  SELECT
    m.id,
    coalesce(nullif(trim(m.name), ''), ''),
    lower(trim(m.email)),
    m.role,
    m.is_active,
    g.id,
    g.name,
    g.type,
    (g.is_active AND g.deleted_at IS NULL),
    t.id,
    t.name,
    t.slug,
    t.is_active,
    ARRAY['proxy_purchase']::text[],
    CASE
      WHEN m.role = 'admin' THEN jsonb_build_array(
        jsonb_build_object('module_key', 'proxy_purchase', 'action', 'view'),
        jsonb_build_object('module_key', 'proxy_purchase', 'action', 'manage')
      )
      ELSE jsonb_build_array(
        jsonb_build_object('module_key', 'proxy_purchase', 'action', 'view')
      )
    END,
    NULL::bigint,
    (m.role = 'admin'),
    v_perm_version
  FROM public.pp_people_group_member m
  INNER JOIN public.pp_people_group g ON g.id = m.people_group_id
  INNER JOIN public.tenants t ON t.id = m.tenant_id
  WHERE m.id = p_people_group_member_id
    AND m.tenant_id = p_tenant_id
    AND lower(trim(m.email)) = v_email
    AND m.is_active = true
    AND m.deleted_at IS NULL
    AND g.is_active = true
    AND g.deleted_at IS NULL
    AND t.is_active = true
  LIMIT 1;
END;
$$;

-- 15. Revoke PUBLIC / anon EXECUTE on all login & bootstrap RPCs
REVOKE ALL ON FUNCTION public.check_login_membership(text, text) FROM PUBLIC, anon;
GRANT ALL ON FUNCTION public.check_login_membership(text, text) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.get_app_login_bundle(text, text) FROM PUBLIC, anon;
GRANT ALL ON FUNCTION public.get_app_login_bundle(text, text) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.get_app_bootstrap_context(text, bigint, bigint) FROM PUBLIC, anon;
GRANT ALL ON FUNCTION public.get_app_bootstrap_context(text, bigint, bigint) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.check_shop_login_access(text, bigint, public.shop_type_enum) FROM PUBLIC, anon;
GRANT ALL ON FUNCTION public.check_shop_login_access(text, bigint, public.shop_type_enum) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.get_shop_bootstrap_context(text, bigint, bigint, public.shop_type_enum) FROM PUBLIC, anon;
GRANT ALL ON FUNCTION public.get_shop_bootstrap_context(text, bigint, bigint, public.shop_type_enum) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.check_proxy_login_access(text, bigint) FROM PUBLIC, anon;
GRANT ALL ON FUNCTION public.check_proxy_login_access(text, bigint) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.get_proxy_bootstrap_context(text, bigint, bigint) FROM PUBLIC, anon;
GRANT ALL ON FUNCTION public.get_proxy_bootstrap_context(text, bigint, bigint) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.get_platform_bootstrap_context() FROM PUBLIC, anon;
GRANT ALL ON FUNCTION public.get_platform_bootstrap_context() TO authenticated, service_role;
