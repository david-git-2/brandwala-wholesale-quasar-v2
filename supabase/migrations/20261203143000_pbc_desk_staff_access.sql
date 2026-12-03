-- PBC desk access: same gate as shop order staff list (`is_tenant_staff`).
-- Manager (and other desk roles with shop_order_mgmt view) can see/manage files.

CREATE OR REPLACE FUNCTION public.can_manage_costing(p_tenant_id bigint)
RETURNS boolean
LANGUAGE sql
STABLE
AS $$
  select public.is_tenant_staff(p_tenant_id)
$$;

CREATE OR REPLACE FUNCTION public.can_view_costing_internal(p_tenant_id bigint)
RETURNS boolean
LANGUAGE sql
STABLE
AS $$
  select public.is_tenant_staff(p_tenant_id)
$$;

GRANT ALL ON FUNCTION public.can_manage_costing(bigint) TO anon, authenticated, service_role;
GRANT ALL ON FUNCTION public.can_view_costing_internal(bigint) TO anon, authenticated, service_role;
