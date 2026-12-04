-- Add profit_rate (default 8) to pp_people_group and expose it in list/create/update RPCs.

ALTER TABLE public.pp_people_group
  ADD COLUMN IF NOT EXISTS profit_rate numeric DEFAULT 8 NOT NULL;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_constraint
    WHERE conname = 'pp_people_group_profit_rate_nonneg'
      AND conrelid = 'public.pp_people_group'::regclass
  ) THEN
    ALTER TABLE public.pp_people_group
      ADD CONSTRAINT pp_people_group_profit_rate_nonneg CHECK (profit_rate >= 0);
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.list_pp_people_groups(
  p_tenant_id bigint,
  p_type text
) RETURNS jsonb
  LANGUAGE plpgsql
  STABLE
  SECURITY DEFINER
  SET search_path TO 'public'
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
          'profit_rate', g.profit_rate,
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

DROP FUNCTION IF EXISTS public.create_pp_people_group(bigint, text, text);

CREATE OR REPLACE FUNCTION public.create_pp_people_group(
  p_tenant_id bigint,
  p_name text,
  p_type text,
  p_profit_rate numeric DEFAULT 8
) RETURNS jsonb
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public'
AS $$
DECLARE
  v_name text := trim(coalesce(p_name, ''));
  v_type text := lower(trim(coalesce(p_type, '')));
  v_profit_rate numeric := COALESCE(p_profit_rate, 8);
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

  IF v_profit_rate < 0 THEN
    RAISE EXCEPTION 'Profit rate must be zero or greater' USING ERRCODE = '22023';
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

  INSERT INTO public.pp_people_group (id, tenant_id, name, type, profile_id, profit_rate)
  VALUES (v_group_id, p_tenant_id, v_name, v_type, v_profile_id, v_profit_rate)
  RETURNING * INTO v_row;

  RETURN jsonb_build_object(
    'id', v_row.id,
    'tenant_id', v_row.tenant_id,
    'name', v_row.name,
    'type', v_row.type,
    'profile_id', v_row.profile_id,
    'profit_rate', v_row.profit_rate,
    'member_count', 0::bigint,
    'created_at', v_row.created_at
  );
END;
$$;

ALTER FUNCTION public.create_pp_people_group(bigint, text, text, numeric) OWNER TO postgres;
GRANT ALL ON FUNCTION public.create_pp_people_group(bigint, text, text, numeric) TO anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.update_pp_people_group_profit_rate(
  p_tenant_id bigint,
  p_people_group_id bigint,
  p_profit_rate numeric
) RETURNS jsonb
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public'
AS $$
DECLARE
  v_row public.pp_people_group%ROWTYPE;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  IF p_profit_rate IS NULL OR p_profit_rate < 0 THEN
    RAISE EXCEPTION 'Profit rate must be zero or greater' USING ERRCODE = '22023';
  END IF;

  UPDATE public.pp_people_group
  SET profit_rate = p_profit_rate,
      updated_at = now()
  WHERE id = p_people_group_id
    AND tenant_id = p_tenant_id
    AND deleted_at IS NULL
  RETURNING * INTO v_row;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'People group % not found', p_people_group_id USING ERRCODE = 'P0002';
  END IF;

  RETURN jsonb_build_object(
    'id', v_row.id,
    'tenant_id', v_row.tenant_id,
    'name', v_row.name,
    'type', v_row.type,
    'profile_id', v_row.profile_id,
    'profit_rate', v_row.profit_rate,
    'member_count', (
      SELECT count(*)::bigint
      FROM public.pp_people_group_member m
      WHERE m.people_group_id = v_row.id
        AND m.deleted_at IS NULL
    ),
    'created_at', v_row.created_at
  );
END;
$$;

ALTER FUNCTION public.update_pp_people_group_profit_rate(bigint, bigint, numeric) OWNER TO postgres;
GRANT ALL ON FUNCTION public.update_pp_people_group_profit_rate(bigint, bigint, numeric) TO anon, authenticated, service_role;
