-- Customer group members: staff RPCs scoped by tenant + customer_group_id (no direct table patch by id).

CREATE OR REPLACE FUNCTION public._staff_assert_customer_group_member_manage(
  p_tenant_id bigint,
  p_customer_group_id bigint
)
RETURNS public.customer_groups
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO public
AS $$
DECLARE
  v_books_id bigint;
  v_group public.customer_groups;
BEGIN
  IF p_tenant_id IS NULL OR p_customer_group_id IS NULL THEN
    RAISE EXCEPTION 'tenant_id and customer_group_id are required';
  END IF;

  v_books_id := public.resolve_books_tenant_id(p_tenant_id);

  IF NOT public.can_manage_customer_group(v_books_id) THEN
    RAISE EXCEPTION 'access denied';
  END IF;

  SELECT * INTO v_group
  FROM public.customer_groups cg
  WHERE cg.id = p_customer_group_id
    AND cg.deleted_at IS NULL;

  IF v_group.id IS NULL THEN
    RAISE EXCEPTION 'customer group not found';
  END IF;

  IF v_group.tenant_id IS DISTINCT FROM v_books_id THEN
    RAISE EXCEPTION 'customer group not in tenant scope';
  END IF;

  RETURN v_group;
END;
$$;

REVOKE ALL ON FUNCTION public._staff_assert_customer_group_member_manage(bigint, bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION public.list_customer_group_members_for_staff(
  p_tenant_id bigint,
  p_customer_group_id bigint
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO public
AS $$
BEGIN
  PERFORM public._staff_assert_customer_group_member_manage(p_tenant_id, p_customer_group_id);

  RETURN coalesce(
  (
    SELECT jsonb_agg(to_jsonb(m) ORDER BY m.id)
    FROM public.customer_group_members m
    WHERE m.customer_group_id = p_customer_group_id
  ),
  '[]'::jsonb
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.create_customer_group_member_for_staff(
  p_tenant_id bigint,
  p_customer_group_id bigint,
  p_name text,
  p_email text,
  p_role public.customer_group_role,
  p_is_active boolean DEFAULT true,
  p_tenant_role_id bigint DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $$
DECLARE
  v_group public.customer_groups;
  v_books_id bigint;
  v_role public.tenant_roles;
  v_member public.customer_group_members;
BEGIN
  v_group := public._staff_assert_customer_group_member_manage(p_tenant_id, p_customer_group_id);
  v_books_id := v_group.tenant_id;

  IF nullif(trim(p_name), '') IS NULL OR nullif(trim(p_email), '') IS NULL THEN
    RAISE EXCEPTION 'name and email are required';
  END IF;

  IF p_tenant_role_id IS NOT NULL THEN
    SELECT * INTO v_role FROM public.tenant_roles WHERE id = p_tenant_role_id;
    IF v_role.id IS NULL THEN
      RAISE EXCEPTION 'role not found';
    END IF;
    IF public.resolve_books_tenant_id(v_role.tenant_id) IS DISTINCT FROM v_books_id THEN
      RAISE EXCEPTION 'role must belong to the same tenant as the customer group';
    END IF;
    IF v_role.scope <> 'shop' THEN
      RAISE EXCEPTION 'role scope must be shop for customer group members';
    END IF;
  END IF;

  INSERT INTO public.customer_group_members (
    customer_group_id, name, email, role, is_active, tenant_role_id
  ) VALUES (
    p_customer_group_id,
    trim(p_name),
    lower(trim(p_email)),
    p_role,
    coalesce(p_is_active, true),
    p_tenant_role_id
  )
  RETURNING * INTO v_member;

  PERFORM public.bump_tenant_permission_version(v_books_id);

  RETURN to_jsonb(v_member);
END;
$$;

CREATE OR REPLACE FUNCTION public.update_customer_group_member_for_staff(
  p_tenant_id bigint,
  p_customer_group_id bigint,
  p_member_id bigint,
  p_name text DEFAULT NULL,
  p_email text DEFAULT NULL,
  p_role public.customer_group_role DEFAULT NULL,
  p_is_active boolean DEFAULT NULL,
  p_tenant_role_id bigint DEFAULT NULL,
  p_clear_tenant_role_id boolean DEFAULT false
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $$
DECLARE
  v_group public.customer_groups;
  v_books_id bigint;
  v_member public.customer_group_members;
  v_role public.tenant_roles;
BEGIN
  v_group := public._staff_assert_customer_group_member_manage(p_tenant_id, p_customer_group_id);
  v_books_id := v_group.tenant_id;

  SELECT * INTO v_member
  FROM public.customer_group_members
  WHERE id = p_member_id
    AND customer_group_id = p_customer_group_id
  FOR UPDATE;

  IF v_member.id IS NULL THEN
    RAISE EXCEPTION 'member not found in customer group';
  END IF;

  IF p_tenant_role_id IS NOT NULL THEN
    SELECT * INTO v_role FROM public.tenant_roles WHERE id = p_tenant_role_id;
    IF v_role.id IS NULL THEN
      RAISE EXCEPTION 'role not found';
    END IF;
    IF public.resolve_books_tenant_id(v_role.tenant_id) IS DISTINCT FROM v_books_id THEN
      RAISE EXCEPTION 'role must belong to the same tenant as the customer group';
    END IF;
    IF v_role.scope <> 'shop' THEN
      RAISE EXCEPTION 'role scope must be shop for customer group members';
    END IF;
  END IF;

  UPDATE public.customer_group_members
  SET
    name = coalesce(nullif(trim(p_name), ''), name),
    email = coalesce(lower(trim(p_email)), email),
    role = coalesce(p_role, role),
    is_active = coalesce(p_is_active, is_active),
    tenant_role_id = CASE
      WHEN p_clear_tenant_role_id THEN NULL
      WHEN p_tenant_role_id IS NOT NULL THEN p_tenant_role_id
      ELSE tenant_role_id
    END,
    updated_at = now()
  WHERE id = p_member_id
  RETURNING * INTO v_member;

  PERFORM public.bump_tenant_permission_version(v_books_id);

  RETURN to_jsonb(v_member);
END;
$$;

CREATE OR REPLACE FUNCTION public.delete_customer_group_member_for_staff(
  p_tenant_id bigint,
  p_customer_group_id bigint,
  p_member_id bigint
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $$
DECLARE
  v_group public.customer_groups;
  v_books_id bigint;
  v_deleted_id bigint;
BEGIN
  v_group := public._staff_assert_customer_group_member_manage(p_tenant_id, p_customer_group_id);
  v_books_id := v_group.tenant_id;

  DELETE FROM public.customer_group_members
  WHERE id = p_member_id
    AND customer_group_id = p_customer_group_id
  RETURNING id INTO v_deleted_id;

  IF v_deleted_id IS NULL THEN
    RAISE EXCEPTION 'member not found in customer group';
  END IF;

  PERFORM public.bump_tenant_permission_version(v_books_id);

  RETURN jsonb_build_object('success', true, 'id', v_deleted_id);
END;
$$;

REVOKE ALL ON FUNCTION public.list_customer_group_members_for_staff(bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_customer_group_members_for_staff(bigint, bigint) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.create_customer_group_member_for_staff(
  bigint, bigint, text, text, public.customer_group_role, boolean, bigint
) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.create_customer_group_member_for_staff(
  bigint, bigint, text, text, public.customer_group_role, boolean, bigint
) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.update_customer_group_member_for_staff(
  bigint, bigint, bigint, text, text, public.customer_group_role, boolean, bigint, boolean
) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.update_customer_group_member_for_staff(
  bigint, bigint, bigint, text, text, public.customer_group_role, boolean, bigint, boolean
) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.delete_customer_group_member_for_staff(bigint, bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.delete_customer_group_member_for_staff(bigint, bigint, bigint) TO authenticated, service_role;