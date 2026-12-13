-- Update customer group + billing profile only (tenant + group scope).

CREATE OR REPLACE FUNCTION public.update_customer_account_for_staff(
  p_tenant_id bigint,
  p_customer_group_id bigint,
  p_group_name text,
  p_phone text DEFAULT NULL,
  p_phone_country_code text DEFAULT '+880',
  p_address text DEFAULT NULL,
  p_accent_color text DEFAULT NULL,
  p_is_active boolean DEFAULT NULL,
  p_profile_id bigint DEFAULT NULL,
  p_admin_name text DEFAULT NULL,
  p_email text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $$
DECLARE
  v_group public.customer_groups;
  v_profile public.profiles;
  v_books_id bigint;
  v_clean_group_name text;
  v_clean_phone text;
  v_clean_code text;
  v_clean_color text;
  v_clean_admin_name text;
BEGIN
  v_group := public._staff_assert_customer_group_member_manage(p_tenant_id, p_customer_group_id);
  v_books_id := public.resolve_books_tenant_id(p_tenant_id);

  v_clean_group_name := trim(coalesce(p_group_name, ''));
  IF v_clean_group_name = '' THEN
    RAISE EXCEPTION 'Group / Company name is required';
  END IF;

  v_clean_phone := nullif(regexp_replace(trim(coalesce(p_phone, '')), '[^0-9]', '', 'g'), '');
  v_clean_code := coalesce(nullif(trim(coalesce(p_phone_country_code, '')), ''), '+880');
  IF v_clean_code NOT LIKE '+%' THEN
    v_clean_code := '+' || v_clean_code;
  END IF;

  IF v_clean_phone IS NULL THEN
    RAISE EXCEPTION 'Phone is required';
  END IF;

  v_clean_color := coalesce(nullif(trim(coalesce(p_accent_color, '')), ''), coalesce(v_group.accent_color, '#B45F34'));
  v_clean_admin_name := coalesce(nullif(trim(coalesce(p_admin_name, '')), ''), v_clean_group_name);

  IF p_profile_id IS NOT NULL THEN
    SELECT * INTO v_profile
    FROM public.profiles pr
    WHERE pr.id = p_profile_id
      AND pr.profile_type = 'customer'::public.profile_party_type
      AND pr.customer_group_id = p_customer_group_id
      AND pr.tenant_id = v_books_id;

    IF v_profile.id IS NULL THEN
      RAISE EXCEPTION 'billing profile not found in customer group';
    END IF;
  ELSE
    SELECT * INTO v_profile
    FROM public.profiles pr
    WHERE pr.customer_group_id = p_customer_group_id
      AND pr.profile_type = 'customer'::public.profile_party_type
      AND pr.tenant_id = v_books_id
    ORDER BY pr.id ASC
    LIMIT 1;

    IF v_profile.id IS NULL THEN
      RAISE EXCEPTION 'billing profile not found in customer group';
    END IF;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.profiles pr
    LEFT JOIN public.customer_groups cg ON cg.id = pr.customer_group_id
    WHERE pr.profile_type = 'customer'::public.profile_party_type
      AND pr.tenant_id = v_books_id
      AND pr.phone_country_code = v_clean_code
      AND pr.phone = v_clean_phone
      AND pr.is_phone_unique
      AND pr.id IS DISTINCT FROM v_profile.id
      AND (cg.id IS NULL OR cg.deleted_at IS NULL)
  ) THEN
    RAISE EXCEPTION 'This phone is already used by another customer';
  END IF;

  UPDATE public.customer_groups
  SET
    name = v_clean_group_name,
    accent_color = v_clean_color,
    is_active = coalesce(p_is_active, v_group.is_active),
    updated_at = now()
  WHERE id = p_customer_group_id
    AND deleted_at IS NULL;

  UPDATE public.profiles
  SET
    name = v_clean_admin_name,
    phone = v_clean_phone,
    phone_country_code = v_clean_code,
    address = coalesce(nullif(trim(coalesce(p_address, '')), ''), address),
    email = CASE
      WHEN p_email IS NOT NULL THEN nullif(trim(p_email), '')
      ELSE email
    END,
    updated_at = now()
  WHERE id = v_profile.id;
END;
$$;

REVOKE ALL ON FUNCTION public.update_customer_account_for_staff(
  bigint, bigint, text, text, text, text, text, boolean, bigint, text, text
) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.update_customer_account_for_staff(
  bigint, bigint, text, text, text, text, text, boolean, bigint, text, text
) TO authenticated, service_role;