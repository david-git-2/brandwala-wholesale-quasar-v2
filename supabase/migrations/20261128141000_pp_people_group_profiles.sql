-- Proxy purchase: profiles on pp_people_group (requires 20261128140000_pp_profile_party_types.sql).

ALTER TABLE public.pp_people_group
  ADD COLUMN IF NOT EXISTS profile_id bigint;

CREATE OR REPLACE FUNCTION public.profile_auto_provisions_cashbook(p_profile_id bigint)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO public
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.profiles pr
    WHERE pr.id = p_profile_id
      AND pr.is_active = true
      AND pr.deleted_at IS NULL
      AND pr.cashbook_enabled = true
      AND pr.profile_type IN (
        'tenant'::public.profile_party_type,
        'customer'::public.profile_party_type,
        'courier'::public.profile_party_type,
        'investor'::public.profile_party_type,
        'pp_customer'::public.profile_party_type,
        'pp_supplier'::public.profile_party_type
      )
  );
$$;
CREATE OR REPLACE FUNCTION public.upsert_profile_for_party(
  p_tenant_id bigint,
  p_profile_type public.profile_party_type,
  p_subject_id bigint,
  p_name text,
  p_email text DEFAULT NULL::text,
  p_phone text DEFAULT NULL::text,
  p_phone_country_code text DEFAULT '+880'::text,
  p_address text DEFAULT NULL::text,
  p_is_phone_unique boolean DEFAULT true,
  p_accent_color text DEFAULT NULL::text,
  p_is_active boolean DEFAULT true,
  p_deleted_at timestamp with time zone DEFAULT NULL::timestamp with time zone
) RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $$
DECLARE
  v_profile_id bigint;
  v_phone_unique boolean;
  v_cashbook_enabled boolean;
BEGIN
  IF p_tenant_id IS NULL OR p_subject_id IS NULL THEN
    RETURN NULL;
  END IF;

  IF nullif(btrim(coalesce(p_name, '')), '') IS NULL THEN
    RAISE EXCEPTION 'profile name is required';
  END IF;

  v_phone_unique := coalesce(p_is_phone_unique, true);
  IF p_phone IS NULL OR btrim(p_phone) = '' THEN
    v_phone_unique := false;
  END IF;

  v_cashbook_enabled := p_profile_type IN (
    'tenant'::public.profile_party_type,
    'customer'::public.profile_party_type,
    'investor'::public.profile_party_type,
    'courier'::public.profile_party_type,
    'pp_customer'::public.profile_party_type,
    'pp_supplier'::public.profile_party_type
  );

  INSERT INTO public.profiles (
    tenant_id,
    profile_type,
    subject_id,
    name,
    email,
    phone,
    phone_country_code,
    address,
    is_phone_unique,
    accent_color,
    is_active,
    deleted_at,
    cashbook_enabled
  )
  VALUES (
    p_tenant_id,
    p_profile_type,
    p_subject_id,
    btrim(p_name),
    nullif(btrim(coalesce(p_email, '')), ''),
    nullif(btrim(coalesce(p_phone, '')), ''),
    coalesce(nullif(btrim(coalesce(p_phone_country_code, '')), ''), '+880'),
    nullif(btrim(coalesce(p_address, '')), ''),
    v_phone_unique,
    nullif(btrim(coalesce(p_accent_color, '')), ''),
    coalesce(p_is_active, true),
    p_deleted_at,
    v_cashbook_enabled
  )
  ON CONFLICT (tenant_id, profile_type, subject_id) DO UPDATE SET
    name = excluded.name,
    email = excluded.email,
    phone = excluded.phone,
    phone_country_code = excluded.phone_country_code,
    address = excluded.address,
    is_phone_unique = excluded.is_phone_unique,
    accent_color = coalesce(excluded.accent_color, profiles.accent_color),
    is_active = excluded.is_active,
    deleted_at = excluded.deleted_at,
    updated_at = now()
  RETURNING id INTO v_profile_id;

  PERFORM public.fn_provision_profile_cashbook_defaults(p_tenant_id, v_profile_id);

  RETURN v_profile_id;
END;
$$;
CREATE OR REPLACE FUNCTION "public"."list_pp_people_groups"(
    "p_tenant_id" bigint,
    "p_type" "text"
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_type text := lower(trim(coalesce(p_type, '')));
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  IF v_type NOT IN ('customer', 'supplier') THEN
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

ALTER FUNCTION "public"."list_pp_people_groups"("p_tenant_id" bigint, "p_type" "text") OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."create_pp_people_group"(
    "p_tenant_id" bigint,
    "p_name" "text",
    "p_type" "text"
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_name text := trim(coalesce(p_name, ''));
  v_type text := lower(trim(coalesce(p_type, '')));
  v_row public.pp_people_group%ROWTYPE;
  v_ptype public.profile_party_type;
  v_profile_id bigint;
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  IF length(v_name) = 0 THEN
    RAISE EXCEPTION 'Group name is required' USING ERRCODE = '22023';
  END IF;

  IF v_type NOT IN ('customer', 'supplier') THEN
    RAISE EXCEPTION 'Invalid people group type: %', p_type USING ERRCODE = '22023';
  END IF;

  v_ptype := CASE v_type
    WHEN 'customer' THEN 'pp_customer'::public.profile_party_type
    ELSE 'pp_supplier'::public.profile_party_type
  END;

  INSERT INTO public.pp_people_group (tenant_id, name, type)
  VALUES (p_tenant_id, v_name, v_type)
  RETURNING * INTO v_row;

  v_profile_id := public.upsert_profile_for_party(
    p_tenant_id,
    v_ptype,
    v_row.id,
    v_name
  );
  IF v_profile_id IS NULL THEN
    RAISE EXCEPTION 'profile creation failed for people group %', v_row.id USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.pp_people_group
    SET profile_id = v_profile_id
    WHERE id = v_row.id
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

DO $$
DECLARE
  r record;
  v_ptype public.profile_party_type;
  v_profile_id bigint;
BEGIN
  FOR r IN
    SELECT g.id, g.tenant_id, g.name, g.type
    FROM public.pp_people_group g
    WHERE g.profile_id IS NULL
      AND g.deleted_at IS NULL
  LOOP
    v_ptype := CASE r.type
      WHEN 'customer' THEN 'pp_customer'::public.profile_party_type
      ELSE 'pp_supplier'::public.profile_party_type
    END;
    v_profile_id := public.upsert_profile_for_party(
      r.tenant_id,
      v_ptype,
      r.id,
      r.name
    );
    IF v_profile_id IS NULL THEN
      RAISE EXCEPTION 'profile backfill failed for pp_people_group %', r.id;
    END IF;
    UPDATE public.pp_people_group
      SET profile_id = v_profile_id
      WHERE id = r.id;
  END LOOP;
END;
$$;

ALTER TABLE public.pp_people_group
  ALTER COLUMN profile_id SET NOT NULL;

ALTER TABLE public.pp_people_group
  DROP CONSTRAINT IF EXISTS pp_people_group_profile_fkey;
ALTER TABLE public.pp_people_group
  ADD CONSTRAINT pp_people_group_profile_fkey
  FOREIGN KEY (tenant_id, profile_id) REFERENCES public.profiles (tenant_id, id);

CREATE UNIQUE INDEX IF NOT EXISTS pp_people_group_profile_id_uidx
  ON public.pp_people_group (profile_id)
  WHERE deleted_at IS NULL AND profile_id IS NOT NULL;

