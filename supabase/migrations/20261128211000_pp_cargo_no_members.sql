-- Cargo pp_people_group: profile/bill party only — no portal members.

CREATE OR REPLACE FUNCTION public.create_pp_people_group_member(
    p_tenant_id bigint,
    p_people_group_id bigint,
    p_name text,
    p_email text,
    p_role text
) RETURNS jsonb
    LANGUAGE plpgsql
    SECURITY DEFINER
    SET search_path TO public
    AS $$
DECLARE
  v_name text := trim(coalesce(p_name, ''));
  v_email text := lower(trim(coalesce(p_email, '')));
  v_role text := lower(trim(coalesce(p_role, '')));
  v_group public.pp_people_group%ROWTYPE;
  v_row public.pp_people_group_member%ROWTYPE;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_group
  FROM public.pp_people_group g
  WHERE g.id = p_people_group_id
    AND g.tenant_id = p_tenant_id
    AND g.deleted_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'People group not found' USING ERRCODE = 'P0002';
  END IF;

  IF v_group.type = 'cargo' THEN
    RAISE EXCEPTION 'Cargo groups do not use portal members' USING ERRCODE = '22023';
  END IF;

  IF length(v_name) = 0 THEN
    RAISE EXCEPTION 'Member name is required' USING ERRCODE = '22023';
  END IF;

  IF length(v_email) = 0 THEN
    RAISE EXCEPTION 'Member email is required' USING ERRCODE = '22023';
  END IF;

  IF v_role NOT IN ('admin', 'staff') THEN
    RAISE EXCEPTION 'Invalid member role: %', p_role USING ERRCODE = '22023';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.pp_people_group_member m
    WHERE m.people_group_id = p_people_group_id
      AND lower(trim(m.email)) = v_email
      AND m.deleted_at IS NULL
  ) THEN
    RAISE EXCEPTION 'A member with this email already exists in the group' USING ERRCODE = '23505';
  END IF;

  INSERT INTO public.pp_people_group_member (
    tenant_id,
    people_group_id,
    name,
    email,
    role
  )
  VALUES (v_group.tenant_id, p_people_group_id, v_name, v_email, v_role)
  RETURNING * INTO v_row;

  RETURN jsonb_build_object(
    'id', v_row.id,
    'people_group_id', v_row.people_group_id,
    'name', v_row.name,
    'email', v_row.email,
    'role', v_row.role,
    'is_active', v_row.is_active,
    'created_at', v_row.created_at
  );
END;
$$;