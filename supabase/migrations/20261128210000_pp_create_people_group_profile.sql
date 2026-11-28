-- create_pp_people_group: profile_id is NOT NULL — allocate id, create profile, then insert.

CREATE OR REPLACE FUNCTION public.list_pp_people_groups(
    p_tenant_id bigint,
    p_type text
) RETURNS jsonb
    LANGUAGE plpgsql
    STABLE
    SECURITY DEFINER
    SET search_path TO public
    AS $$
DECLARE
  v_type text := lower(trim(coalesce(p_type, '')));
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  IF v_type NOT IN ('customer', 'supplier', 'cargo') THEN
    RAISE EXCEPTION 'Invalid people group type: %', p_type USING ERRCODE = '22023';
  END IF;

  RETURN (
    SELECT COALESCE(
      jsonb_agg(
        jsonb_build_object(
          'id', g.id,
          'tenant_id', g.tenant_id,
          'name', g.name,
          'type', g.type,
          'profile_id', g.profile_id,
          'member_count', (
            SELECT count(*)::bigint
            FROM public.pp_people_group_member m
            WHERE m.people_group_id = g.id
              AND m.deleted_at IS NULL
          ),
          'created_at', g.created_at
        )
        ORDER BY g.name ASC, g.id ASC
      ),
      '[]'::jsonb
    )
    FROM public.pp_people_group g
    WHERE g.tenant_id = p_tenant_id
      AND g.type = v_type
      AND g.deleted_at IS NULL
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.create_pp_people_group(
    p_tenant_id bigint,
    p_name text,
    p_type text
) RETURNS jsonb
    LANGUAGE plpgsql
    SECURITY DEFINER
    SET search_path TO public
    AS $$
DECLARE
  v_name text := trim(coalesce(p_name, ''));
  v_type text := lower(trim(coalesce(p_type, '')));
  v_row public.pp_people_group%ROWTYPE;
  v_ptype public.profile_party_type;
  v_profile_id bigint;
  v_group_id bigint;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  IF length(v_name) = 0 THEN
    RAISE EXCEPTION 'Group name is required' USING ERRCODE = '22023';
  END IF;

  IF v_type NOT IN ('customer', 'supplier', 'cargo') THEN
    RAISE EXCEPTION 'Invalid people group type: %', p_type USING ERRCODE = '22023';
  END IF;

  v_ptype := CASE v_type
    WHEN 'customer' THEN 'pp_customer'::public.profile_party_type
    WHEN 'supplier' THEN 'pp_supplier'::public.profile_party_type
    ELSE 'pp_cargo'::public.profile_party_type
  END;

  v_group_id := nextval('public.pp_people_group_id_seq'::regclass);

  v_profile_id := public.upsert_profile_for_party(
    p_tenant_id,
    v_ptype,
    v_group_id,
    v_name
  );
  IF v_profile_id IS NULL THEN
    RAISE EXCEPTION 'profile creation failed for people group %', v_group_id USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO public.pp_people_group (id, tenant_id, name, type, profile_id)
  VALUES (v_group_id, p_tenant_id, v_name, v_type, v_profile_id)
  RETURNING * INTO v_row;

  RETURN jsonb_build_object(
    'id', v_row.id,
    'tenant_id', v_row.tenant_id,
    'name', v_row.name,
    'type', v_row.type,
    'profile_id', v_row.profile_id,
    'member_count', 0::bigint,
    'created_at', v_row.created_at
  );
END;
$$;

-- Remove orphan row from failed insert (no profile_id), if any.
DELETE FROM public.pp_people_group
WHERE type = 'cargo'
  AND profile_id IS NULL;