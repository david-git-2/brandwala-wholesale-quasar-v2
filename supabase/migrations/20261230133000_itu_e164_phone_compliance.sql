-- ITU-T E.164 — Phone Numbers Compliance
-- 1. Canonical E.164 normalization, country-code validation, and format-check helpers.
-- 2. Enforce E.164 normalization on write and deduplication across profiles (customer, supplier,
--    tenant, investor, cargo, pp_*), vendors, cargo_companies, investors, and invoice_brands.
-- 3. Update customer & profile RPCs to deduplicate on canonical E.164 (+8801XXXXXXXXX).

-- ============================================================================
-- 1. Canonical ITU-T E.164 SQL helpers
-- ============================================================================

CREATE OR REPLACE FUNCTION public.normalize_phone_country_code(p_code text)
RETURNS text
LANGUAGE plpgsql
IMMUTABLE
SET search_path TO 'public'
AS $$
DECLARE
  v_raw text;
  v_digits text;
BEGIN
  v_raw := btrim(coalesce(p_code, ''));
  IF v_raw = '' THEN
    RETURN '+880';
  END IF;

  -- Strip leading '+' or international access prefix '00', then non-digits and leading zeros
  IF left(v_raw, 1) = '+' THEN
    v_raw := substr(v_raw, 2);
  ELSIF left(v_raw, 2) = '00' THEN
    v_raw := substr(v_raw, 3);
  END IF;

  v_digits := regexp_replace(regexp_replace(v_raw, '[^0-9]', '', 'g'), '^0+', '');

  IF v_digits !~ '^[1-9][0-9]{0,2}$' THEN
    RAISE EXCEPTION 'Invalid E.164 country calling code: %', p_code
      USING ERRCODE = '22023';
  END IF;

  RETURN '+' || v_digits;
END;
$$;

CREATE OR REPLACE FUNCTION public.is_valid_e164_phone(p_phone text)
RETURNS boolean
LANGUAGE sql
IMMUTABLE
SET search_path TO 'public'
AS $$
  SELECT coalesce(p_phone ~ '^\+[1-9][0-9]{6,14}$', false);
$$;

CREATE OR REPLACE FUNCTION public.default_phone_country_code_for_market(p_market_code text)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path TO 'public'
AS $$
  SELECT CASE upper(btrim(coalesce(p_market_code, '')))
    WHEN 'BD' THEN '+880'
    WHEN 'GB' THEN '+44'
    WHEN 'UK' THEN '+44'
    WHEN 'US' THEN '+1'
    WHEN 'CA' THEN '+1'
    WHEN 'AE' THEN '+971'
    WHEN 'KR' THEN '+82'
    WHEN 'CN' THEN '+86'
    WHEN 'IN' THEN '+91'
    WHEN 'JP' THEN '+81'
    WHEN 'AU' THEN '+61'
    WHEN 'DE' THEN '+49'
    WHEN 'FR' THEN '+33'
    WHEN 'IT' THEN '+39'
    WHEN 'SG' THEN '+65'
    WHEN 'MY' THEN '+60'
    WHEN 'SA' THEN '+966'
    WHEN 'PK' THEN '+92'
    WHEN 'TR' THEN '+90'
    ELSE '+880'
  END;
$$;

CREATE OR REPLACE FUNCTION public.normalize_e164_phone(
  p_phone text,
  p_default_country_code text DEFAULT '+880'
)
RETURNS text
LANGUAGE plpgsql
IMMUTABLE
SET search_path TO 'public'
AS $$
DECLARE
  v_raw text;
  v_cc text;
  v_cc_digits text;
  v_digits text;
  v_national text;
  v_e164 text;
BEGIN
  v_raw := btrim(coalesce(p_phone, ''));
  IF v_raw = '' THEN
    RETURN NULL;
  END IF;

  -- Remove optional trunk-prefix notation like "(0)" in "+44 (0) 7904 246157"
  v_raw := regexp_replace(v_raw, '\(\s*0\s*\)', '', 'g');

  IF left(v_raw, 1) = '+' THEN
    v_digits := regexp_replace(substr(v_raw, 2), '[^0-9]', '', 'g');
    -- Collapse accidental trunk 0 after BD country code (+880 017...)
    IF v_digits ~ '^8800[1-9][0-9]{9}$' THEN
      v_digits := '880' || substr(v_digits, 5);
    END IF;
    v_e164 := '+' || v_digits;
  ELSIF left(v_raw, 2) = '00' AND length(regexp_replace(v_raw, '[^0-9]', '', 'g')) >= 9 THEN
    v_digits := regexp_replace(substr(v_raw, 3), '[^0-9]', '', 'g');
    IF v_digits ~ '^8800[1-9][0-9]{9}$' THEN
      v_digits := '880' || substr(v_digits, 5);
    END IF;
    v_e164 := '+' || v_digits;
  ELSE
    v_cc := public.normalize_phone_country_code(p_default_country_code);
    v_cc_digits := substr(v_cc, 2);
    v_digits := regexp_replace(v_raw, '[^0-9]', '', 'g');

    IF v_digits = '' THEN
      RETURN NULL;
    END IF;

    -- Avoid duplicating the country calling code when caller passed e.g. 8801712345678 with +880
    IF left(v_digits, length(v_cc_digits)) = v_cc_digits
       AND length(v_digits) >= length(v_cc_digits) + 6
       AND (
         v_cc_digits <> '880'
         OR v_digits ~ '^8800?[1-9][0-9]{8,9}$'
       )
    THEN
      v_national := regexp_replace(substr(v_digits, length(v_cc_digits) + 1), '^0+', '');
      v_e164 := v_cc || v_national;
    ELSE
      v_national := regexp_replace(v_digits, '^0+', '');
      v_e164 := v_cc || v_national;
    END IF;
  END IF;

  IF NOT public.is_valid_e164_phone(v_e164) THEN
    RAISE EXCEPTION 'Invalid ITU-T E.164 phone number: %', p_phone
      USING ERRCODE = '22023';
  END IF;

  RETURN v_e164;
END;
$$;

CREATE OR REPLACE FUNCTION public.try_normalize_e164_phone(
  p_phone text,
  p_default_country_code text DEFAULT '+880'
)
RETURNS text
LANGUAGE plpgsql
IMMUTABLE
SET search_path TO 'public'
AS $$
BEGIN
  RETURN public.normalize_e164_phone(p_phone, p_default_country_code);
EXCEPTION WHEN OTHERS THEN
  RETURN NULL;
END;
$$;

REVOKE ALL ON FUNCTION public.normalize_phone_country_code(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.is_valid_e164_phone(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.default_phone_country_code_for_market(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.normalize_e164_phone(text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.try_normalize_e164_phone(text, text) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION public.normalize_phone_country_code(text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.is_valid_e164_phone(text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.default_phone_country_code_for_market(text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.normalize_e164_phone(text, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.try_normalize_e164_phone(text, text) TO authenticated, service_role;

-- ============================================================================
-- 2. public.profiles — canonical phone_e164 column, backfill, trigger, unique index
-- ============================================================================

ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS phone_e164 text;

-- Backfill phone_country_code, phone_e164, and normalized national phone on existing rows
UPDATE public.profiles p
SET
  phone_country_code = coalesce(
    CASE
      WHEN btrim(coalesce(p.phone_country_code, '')) = '' THEN '+880'
      WHEN p.phone_country_code ~ '^\+[1-9][0-9]{0,2}$' THEN p.phone_country_code
      ELSE coalesce(
        (SELECT '+' || regexp_replace(regexp_replace(btrim(p.phone_country_code), '[^0-9]', '', 'g'), '^0+', '')
         WHERE regexp_replace(regexp_replace(btrim(p.phone_country_code), '[^0-9]', '', 'g'), '^0+', '') ~ '^[1-9][0-9]{0,2}$'),
        '+880'
      )
    END,
    '+880'
  ),
  phone_e164 = public.try_normalize_e164_phone(
    p.phone,
    CASE
      WHEN p.phone_country_code ~ '^\+[1-9][0-9]{0,2}$' THEN p.phone_country_code
      ELSE '+880'
    END
  )
WHERE p.phone IS NOT NULL OR p.phone_country_code !~ '^\+[1-9][0-9]{0,2}$';

UPDATE public.profiles p
SET phone = substr(p.phone_e164, length(p.phone_country_code) + 1)
WHERE p.phone_e164 IS NOT NULL
  AND left(p.phone_e164, length(p.phone_country_code)) = p.phone_country_code
  AND p.phone IS DISTINCT FROM substr(p.phone_e164, length(p.phone_country_code) + 1);

-- Deduplicate any pre-existing legacy rows that collide on (tenant_id, phone_e164)
WITH ranked AS (
  SELECT
    id,
    row_number() OVER (PARTITION BY tenant_id, phone_e164 ORDER BY id ASC) AS rn
  FROM public.profiles
  WHERE phone_e164 IS NOT NULL
    AND is_phone_unique = true
)
UPDATE public.profiles p
SET is_phone_unique = false
FROM ranked r
WHERE p.id = r.id
  AND r.rn > 1;

ALTER TABLE public.profiles
  DROP CONSTRAINT IF EXISTS chk_profiles_phone_country_code_e164,
  DROP CONSTRAINT IF EXISTS chk_profiles_phone_e164_format;

ALTER TABLE public.profiles
  ADD CONSTRAINT chk_profiles_phone_country_code_e164
    CHECK (phone_country_code ~ '^\+[1-9][0-9]{0,2}$'),
  ADD CONSTRAINT chk_profiles_phone_e164_format
    CHECK (phone_e164 IS NULL OR phone_e164 ~ '^\+[1-9][0-9]{6,14}$');

CREATE UNIQUE INDEX IF NOT EXISTS profiles_tenant_phone_e164_uidx
  ON public.profiles USING btree (tenant_id, phone_e164)
  WHERE (phone_e164 IS NOT NULL AND is_phone_unique);

CREATE OR REPLACE FUNCTION public.trg_profiles_normalize_phone_e164()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public'
AS $$
DECLARE
  v_cc text;
  v_raw text;
  v_e164 text;
BEGIN
  v_cc := public.normalize_phone_country_code(NEW.phone_country_code);
  NEW.phone_country_code := v_cc;

  v_raw := nullif(btrim(coalesce(NEW.phone, '')), '');
  IF v_raw IS NULL THEN
    v_raw := nullif(btrim(coalesce(NEW.phone_e164, '')), '');
  END IF;

  IF v_raw IS NULL THEN
    NEW.phone := NULL;
    NEW.phone_e164 := NULL;
    RETURN NEW;
  END IF;

  v_e164 := public.normalize_e164_phone(v_raw, v_cc);
  NEW.phone_e164 := v_e164;

  IF left(v_e164, length(v_cc)) = v_cc THEN
    NEW.phone := substr(v_e164, length(v_cc) + 1);
  ELSE
    NEW.phone := v_e164;
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_customer_profiles_normalize_phone ON public.profiles;
DROP TRIGGER IF EXISTS trg_profiles_normalize_phone_e164 ON public.profiles;

CREATE TRIGGER trg_profiles_normalize_phone_e164
  BEFORE INSERT OR UPDATE OF phone, phone_country_code, phone_e164
  ON public.profiles
  FOR EACH ROW
  EXECUTE FUNCTION public.trg_profiles_normalize_phone_e164();

-- ============================================================================
-- 3. Suppliers (vendors, cargo_companies), investors, and invoice_brands
-- ============================================================================

-- 3a. public.vendors
UPDATE public.vendors
SET phone = public.try_normalize_e164_phone(
  phone,
  public.default_phone_country_code_for_market(market_code)
)
WHERE phone IS NOT NULL;

CREATE OR REPLACE FUNCTION public.normalize_vendor_fields()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public'
AS $$
BEGIN
  NEW.name := trim(NEW.name);
  NEW.code := upper(trim(NEW.code));
  NEW.market_code := upper(trim(NEW.market_code));

  IF NEW.email IS NOT NULL THEN
    NEW.email := nullif(lower(trim(NEW.email)), '');
  END IF;

  IF NEW.phone IS NOT NULL THEN
    NEW.phone := public.normalize_e164_phone(
      NEW.phone,
      public.default_phone_country_code_for_market(NEW.market_code)
    );
  END IF;

  IF NEW.address IS NOT NULL THEN
    NEW.address := nullif(trim(NEW.address), '');
  END IF;

  IF NEW.website IS NOT NULL THEN
    NEW.website := nullif(trim(NEW.website), '');
  END IF;

  RETURN NEW;
END;
$$;

ALTER TABLE public.vendors
  DROP CONSTRAINT IF EXISTS chk_vendors_phone_e164;

ALTER TABLE public.vendors
  ADD CONSTRAINT chk_vendors_phone_e164
    CHECK (phone IS NULL OR phone ~ '^\+[1-9][0-9]{6,14}$');

CREATE UNIQUE INDEX IF NOT EXISTS vendors_tenant_phone_e164_uidx
  ON public.vendors USING btree (tenant_id, phone)
  WHERE (tenant_id IS NOT NULL AND phone IS NOT NULL);

-- Update vendor -> profile sync to use market-derived default country code
CREATE OR REPLACE FUNCTION public.trg_sync_profile_from_vendor()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_books_id bigint;
BEGIN
  v_books_id := NEW.tenant_id;

  IF v_books_id IS NULL THEN
    RETURN NEW;
  END IF;

  PERFORM public.upsert_profile_for_party(
    v_books_id,
    'vendor'::public.profile_party_type,
    NEW.id,
    NEW.name,
    NEW.email,
    NEW.phone,
    public.default_phone_country_code_for_market(NEW.market_code),
    NEW.address,
    CASE WHEN NEW.phone IS NULL OR btrim(NEW.phone) = '' THEN false ELSE true END,
    NULL,
    true,
    NULL
  );

  RETURN NEW;
END;
$$;

-- 3b. public.cargo_companies
UPDATE public.cargo_companies
SET phone = public.try_normalize_e164_phone(phone, '+880')
WHERE phone IS NOT NULL;

CREATE OR REPLACE FUNCTION public.trg_cargo_companies_normalize_phone()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public'
AS $$
BEGIN
  IF NEW.phone IS NOT NULL THEN
    NEW.phone := public.normalize_e164_phone(NEW.phone, '+880');
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_cargo_companies_normalize_phone ON public.cargo_companies;
CREATE TRIGGER trg_cargo_companies_normalize_phone
  BEFORE INSERT OR UPDATE OF phone
  ON public.cargo_companies
  FOR EACH ROW
  EXECUTE FUNCTION public.trg_cargo_companies_normalize_phone();

ALTER TABLE public.cargo_companies
  DROP CONSTRAINT IF EXISTS chk_cargo_companies_phone_e164;

ALTER TABLE public.cargo_companies
  ADD CONSTRAINT chk_cargo_companies_phone_e164
    CHECK (phone IS NULL OR phone ~ '^\+[1-9][0-9]{6,14}$');

CREATE UNIQUE INDEX IF NOT EXISTS cargo_companies_tenant_phone_e164_uidx
  ON public.cargo_companies USING btree (tenant_id, phone)
  WHERE (phone IS NOT NULL);

-- 3c. public.investors
UPDATE public.investors
SET phone = public.try_normalize_e164_phone(phone, '+880')
WHERE phone IS NOT NULL;

CREATE OR REPLACE FUNCTION public.trg_investors_normalize_phone()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public'
AS $$
BEGIN
  IF NEW.phone IS NOT NULL THEN
    NEW.phone := public.normalize_e164_phone(NEW.phone, '+880');
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_investors_normalize_phone ON public.investors;
CREATE TRIGGER trg_investors_normalize_phone
  BEFORE INSERT OR UPDATE OF phone
  ON public.investors
  FOR EACH ROW
  EXECUTE FUNCTION public.trg_investors_normalize_phone();

ALTER TABLE public.investors
  DROP CONSTRAINT IF EXISTS chk_investors_phone_e164;

ALTER TABLE public.investors
  ADD CONSTRAINT chk_investors_phone_e164
    CHECK (phone IS NULL OR phone ~ '^\+[1-9][0-9]{6,14}$');

CREATE UNIQUE INDEX IF NOT EXISTS investors_tenant_phone_e164_uidx
  ON public.investors USING btree (tenant_id, phone)
  WHERE (phone IS NOT NULL);

-- 3d. public.invoice_brands (tenant invoice branding phone & whatsapp)
UPDATE public.invoice_brands
SET
  phone = public.try_normalize_e164_phone(phone, '+880'),
  whatsapp = public.try_normalize_e164_phone(whatsapp, '+880')
WHERE phone IS NOT NULL OR whatsapp IS NOT NULL;

CREATE OR REPLACE FUNCTION public.trg_invoice_brands_normalize_phone()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public'
AS $$
BEGIN
  IF NEW.phone IS NOT NULL THEN
    NEW.phone := public.normalize_e164_phone(NEW.phone, '+880');
  END IF;
  IF NEW.whatsapp IS NOT NULL THEN
    NEW.whatsapp := public.normalize_e164_phone(NEW.whatsapp, '+880');
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_invoice_brands_normalize_phone ON public.invoice_brands;
CREATE TRIGGER trg_invoice_brands_normalize_phone
  BEFORE INSERT OR UPDATE OF phone, whatsapp
  ON public.invoice_brands
  FOR EACH ROW
  EXECUTE FUNCTION public.trg_invoice_brands_normalize_phone();

ALTER TABLE public.invoice_brands
  DROP CONSTRAINT IF EXISTS chk_invoice_brands_phone_e164,
  DROP CONSTRAINT IF EXISTS chk_invoice_brands_whatsapp_e164;

ALTER TABLE public.invoice_brands
  ADD CONSTRAINT chk_invoice_brands_phone_e164
    CHECK (phone IS NULL OR phone ~ '^\+[1-9][0-9]{6,14}$'),
  ADD CONSTRAINT chk_invoice_brands_whatsapp_e164
    CHECK (whatsapp IS NULL OR whatsapp ~ '^\+[1-9][0-9]{6,14}$');

-- ============================================================================
-- 4. Update customer & profile RPCs for E.164 normalization & deduplication
-- ============================================================================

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
  v_clean_code text;
  v_e164 text;
  v_clean_phone text;
BEGIN
  IF p_tenant_id IS NULL OR p_subject_id IS NULL THEN
    RETURN NULL;
  END IF;

  IF nullif(btrim(coalesce(p_name, '')), '') IS NULL THEN
    RAISE EXCEPTION 'profile name is required';
  END IF;

  v_clean_code := public.normalize_phone_country_code(p_phone_country_code);
  v_e164 := public.normalize_e164_phone(p_phone, v_clean_code);

  IF v_e164 IS NULL THEN
    v_clean_phone := NULL;
  ELSIF left(v_e164, length(v_clean_code)) = v_clean_code THEN
    v_clean_phone := substr(v_e164, length(v_clean_code) + 1);
  ELSE
    v_clean_phone := v_e164;
  END IF;

  v_phone_unique := coalesce(p_is_phone_unique, true);
  IF v_e164 IS NULL THEN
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
    phone_e164,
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
    v_clean_phone,
    v_clean_code,
    v_e164,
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
    phone_e164 = excluded.phone_e164,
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

CREATE OR REPLACE FUNCTION public.create_customer_account(
  p_tenant_id bigint,
  p_group_name text,
  p_admin_name text DEFAULT NULL::text,
  p_admin_email text DEFAULT NULL::text,
  p_phone text DEFAULT NULL::text,
  p_address text DEFAULT NULL::text,
  p_accent_color text DEFAULT '#B45F34'::text,
  p_phone_country_code text DEFAULT '+880'::text
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_group public.customer_groups;
  v_profile public.profiles;
  v_books_id bigint;
  v_clean_phone text;
  v_clean_code text;
  v_e164 text;
  v_clean_group_name text;
  v_clean_color text;
BEGIN
  v_books_id := public.resolve_books_tenant_id(p_tenant_id);

  IF NOT public.can_administer_customer_group(v_books_id) THEN
    RAISE EXCEPTION 'Only parent tenant admins can create customer groups';
  END IF;

  v_clean_group_name := trim(coalesce(p_group_name, ''));
  v_clean_code := public.normalize_phone_country_code(p_phone_country_code);
  v_e164 := public.normalize_e164_phone(p_phone, v_clean_code);
  v_clean_color := coalesce(nullif(trim(coalesce(p_accent_color, '')), ''), '#B45F34');

  IF v_clean_group_name = '' THEN
    RAISE EXCEPTION 'Group / Company name is required';
  END IF;
  IF v_e164 IS NULL THEN
    RAISE EXCEPTION 'Phone is required';
  END IF;

  IF left(v_e164, length(v_clean_code)) = v_clean_code THEN
    v_clean_phone := substr(v_e164, length(v_clean_code) + 1);
  ELSE
    v_clean_phone := v_e164;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.profiles pr
    LEFT JOIN public.customer_groups cg ON cg.id = pr.customer_group_id
    WHERE pr.profile_type = 'customer'::public.profile_party_type
      AND pr.tenant_id = v_books_id
      AND pr.phone_e164 = v_e164
      AND pr.is_phone_unique
      AND (cg.id IS NULL OR cg.deleted_at IS NULL)
  ) THEN
    RAISE EXCEPTION 'This phone is already used by another customer';
  END IF;

  INSERT INTO public.customer_groups (
    tenant_id,
    name,
    accent_color,
    is_active
  ) VALUES (
    v_books_id,
    v_clean_group_name,
    v_clean_color,
    true
  )
  RETURNING * INTO v_group;

  SELECT * INTO v_profile
  FROM public.profiles
  WHERE customer_group_id = v_group.id
    AND profile_type = 'customer'::public.profile_party_type
  ORDER BY id ASC
  LIMIT 1;

  IF v_profile.id IS NULL THEN
    INSERT INTO public.profiles (
      tenant_id,
      profile_type,
      subject_id,
      customer_group_id,
      operating_tenant_id,
      name,
      phone,
      phone_country_code,
      phone_e164,
      address,
      accent_color,
      is_active,
      created_at,
      updated_at
    ) VALUES (
      v_books_id,
      'customer'::public.profile_party_type,
      v_group.id,
      v_group.id,
      v_books_id,
      v_clean_group_name,
      v_clean_phone,
      v_clean_code,
      v_e164,
      nullif(trim(coalesce(p_address, '')), ''),
      v_clean_color,
      true,
      now(),
      now()
    )
    RETURNING * INTO v_profile;

    UPDATE public.profiles
    SET subject_id = v_profile.id
    WHERE id = v_profile.id;
  ELSE
    UPDATE public.profiles
    SET
      name = v_clean_group_name,
      phone = v_clean_phone,
      phone_country_code = v_clean_code,
      phone_e164 = v_e164,
      tenant_id = v_books_id,
      operating_tenant_id = v_books_id,
      address = coalesce(nullif(trim(coalesce(p_address, '')), ''), address),
      updated_at = now()
    WHERE id = v_profile.id
    RETURNING * INTO v_profile;
  END IF;

  INSERT INTO public.cashbook_accounts (
    tenant_id,
    entity_type,
    entity_id,
    currency_code,
    available_balance,
    locked_balance,
    pending_balance
  ) VALUES (
    v_books_id,
    'customer',
    v_profile.id,
    'BDT',
    0.0000,
    0.0000,
    0.0000
  )
  ON CONFLICT (tenant_id, entity_type, entity_id, currency_code) DO NOTHING;

  RETURN jsonb_build_object(
    'id', v_group.id,
    'customer_group_id', v_group.id,
    'profile_id', v_profile.id,
    'group_name', v_group.name,
    'admin_name', v_profile.name,
    'email', v_profile.email,
    'phone', concat_ws(' ', v_profile.phone_country_code, v_profile.phone),
    'phone_e164', v_profile.phone_e164,
    'address', v_profile.address,
    'accent_color', coalesce(v_group.accent_color, '#B45F34'),
    'is_active', v_group.is_active,
    'member_count', 0,
    'wallet_available_balance', 0,
    'created_at', v_group.created_at
  );
END;
$$;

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
  v_e164 text;
  v_clean_color text;
  v_clean_admin_name text;
BEGIN
  v_group := public._staff_assert_customer_group_member_manage(p_tenant_id, p_customer_group_id);
  v_books_id := public.resolve_books_tenant_id(p_tenant_id);

  v_clean_group_name := trim(coalesce(p_group_name, ''));
  IF v_clean_group_name = '' THEN
    RAISE EXCEPTION 'Group / Company name is required';
  END IF;

  v_clean_code := public.normalize_phone_country_code(p_phone_country_code);
  v_e164 := public.normalize_e164_phone(p_phone, v_clean_code);

  IF v_e164 IS NULL THEN
    RAISE EXCEPTION 'Phone is required';
  END IF;

  IF left(v_e164, length(v_clean_code)) = v_clean_code THEN
    v_clean_phone := substr(v_e164, length(v_clean_code) + 1);
  ELSE
    v_clean_phone := v_e164;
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
      AND pr.phone_e164 = v_e164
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
    phone_e164 = v_e164,
    address = coalesce(nullif(trim(coalesce(p_address, '')), ''), address),
    email = CASE
      WHEN p_email IS NOT NULL THEN nullif(trim(p_email), '')
      ELSE email
    END,
    updated_at = now()
  WHERE id = v_profile.id;
END;
$$;

CREATE OR REPLACE FUNCTION public.find_customer_create_conflict(
  p_tenant_id bigint,
  p_phone text DEFAULT NULL::text,
  p_phone_country_code text DEFAULT NULL::text,
  p_group_name text DEFAULT NULL::text,
  p_exclude_customer_group_id bigint DEFAULT NULL::bigint
) RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_books_id bigint;
  v_e164 text;
  v_name text;
  v_phone_group text;
  v_name_group text;
BEGIN
  v_books_id := public.resolve_books_tenant_id(p_tenant_id);
  v_e164 := public.try_normalize_e164_phone(
    p_phone,
    coalesce(nullif(btrim(coalesce(p_phone_country_code, '')), ''), '+880')
  );
  v_name := nullif(trim(coalesce(p_group_name, '')), '');

  IF v_e164 IS NOT NULL THEN
    SELECT cg.name
    INTO v_phone_group
    FROM public.profiles pr
    LEFT JOIN public.customer_groups cg ON cg.id = pr.customer_group_id
    WHERE pr.profile_type = 'customer'::public.profile_party_type
      AND pr.tenant_id = v_books_id
      AND pr.phone_e164 = v_e164
      AND pr.is_phone_unique
      AND (cg.id IS NULL OR cg.deleted_at IS NULL)
      AND (p_exclude_customer_group_id IS NULL OR pr.customer_group_id IS DISTINCT FROM p_exclude_customer_group_id)
    ORDER BY pr.id
    LIMIT 1;
  END IF;

  IF v_name IS NOT NULL THEN
    SELECT cg.name
    INTO v_name_group
    FROM public.customer_groups cg
    WHERE cg.tenant_id = v_books_id
      AND cg.deleted_at IS NULL
      AND lower(cg.name) = lower(v_name)
      AND (p_exclude_customer_group_id IS NULL OR cg.id <> p_exclude_customer_group_id)
    ORDER BY cg.id
    LIMIT 1;
  END IF;

  RETURN jsonb_build_object(
    'phone_group_name', v_phone_group,
    'name_group_name', v_name_group
  );
END;
$$;
