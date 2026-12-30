-- ITU-T E.164 — Phone Numbers Compliance Test Suite
-- Covers: normalize_phone_country_code, normalize_e164_phone, is_valid_e164_phone,
--         public.profiles, public.vendors, public.cargo_companies, public.investors,
--         public.invoice_brands, create_customer_account, find_customer_create_conflict,
--         update_customer_account_for_staff, upsert_profile_for_party
-- Tests:
--   E164-01: normalize_phone_country_code normalizes valid codes and rejects malformed codes
--   E164-02: normalize_e164_phone canonicalizes BD/UK/US/00-prefixed/repeated-CC inputs & rejects invalid
--   E164-03: profiles trigger normalizes phone, phone_country_code, phone_e164 across all party types
--   E164-04: profiles unique index deduplicates equivalent phone formats per tenant, allows cross-tenant & non-unique
--   E164-05: customer RPCs (create, conflict check, staff update) normalize and deduplicate via E.164
--   E164-06: vendors, cargo_companies, investors, invoice_brands normalize to E.164 & deduplicate per tenant
--   E164-07: vendor->profile sync derives market country code (GB -> +44) without corrupting to +880

BEGIN;

SELECT plan(7);

CREATE TEMP TABLE e164_results (
  test_id text PRIMARY KEY,
  passed  boolean NOT NULL,
  detail  text
);

CREATE OR REPLACE FUNCTION pg_temp._e164_rec(p_id text, p_ok boolean, p_detail text DEFAULT NULL)
RETURNS void LANGUAGE sql AS $$
  INSERT INTO e164_results (test_id, passed, detail) VALUES (p_id, p_ok, p_detail);
$$;

-- ============================================================================
-- E164-01: normalize_phone_country_code
-- ============================================================================
DO $$
BEGIN
  IF public.normalize_phone_country_code('880') <> '+880' THEN
    RAISE EXCEPTION '880 failed';
  END IF;
  IF public.normalize_phone_country_code('00880') <> '+880' THEN
    RAISE EXCEPTION '00880 failed';
  END IF;
  IF public.normalize_phone_country_code(' +44 ') <> '+44' THEN
    RAISE EXCEPTION '+44 failed';
  END IF;
  IF public.normalize_phone_country_code(NULL) <> '+880' THEN
    RAISE EXCEPTION 'NULL fallback failed';
  END IF;
  IF public.normalize_phone_country_code('   ') <> '+880' THEN
    RAISE EXCEPTION 'blank fallback failed';
  END IF;

  BEGIN
    PERFORM public.normalize_phone_country_code('+0');
    RAISE EXCEPTION '+0 should have failed';
  EXCEPTION WHEN invalid_parameter_value THEN NULL;
  END;

  BEGIN
    PERFORM public.normalize_phone_country_code('abc');
    RAISE EXCEPTION 'abc should have failed';
  EXCEPTION WHEN invalid_parameter_value THEN NULL;
  END;

  BEGIN
    PERFORM public.normalize_phone_country_code('+1234');
    RAISE EXCEPTION '+1234 should have failed';
  EXCEPTION WHEN invalid_parameter_value THEN NULL;
  END;

  PERFORM pg_temp._e164_rec('E164-01', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._e164_rec('E164-01', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM e164_results WHERE test_id = 'E164-01'),
  'E164-01: normalize_phone_country_code normalizes valid codes and rejects malformed codes' ||
  COALESCE(' [' || (SELECT detail FROM e164_results WHERE test_id = 'E164-01') || ']', '')
);

-- ============================================================================
-- E164-02: normalize_e164_phone & is_valid_e164_phone
-- ============================================================================
DO $$
BEGIN
  -- All equivalent BD formats -> +8801712345678
  IF public.normalize_e164_phone('01712345678', '+880') <> '+8801712345678' THEN
    RAISE EXCEPTION '01712345678 failed';
  END IF;
  IF public.normalize_e164_phone('1712-345-678', '+880') <> '+8801712345678' THEN
    RAISE EXCEPTION '1712-345-678 failed';
  END IF;
  IF public.normalize_e164_phone('8801712345678', '+880') <> '+8801712345678' THEN
    RAISE EXCEPTION '8801712345678 failed';
  END IF;
  IF public.normalize_e164_phone('88001712345678', '+880') <> '+8801712345678' THEN
    RAISE EXCEPTION '88001712345678 failed';
  END IF;
  IF public.normalize_e164_phone('+880 01712 345678', '+880') <> '+8801712345678' THEN
    RAISE EXCEPTION '+880 01712 345678 failed';
  END IF;
  IF public.normalize_e164_phone('008801712345678', '+880') <> '+8801712345678' THEN
    RAISE EXCEPTION '008801712345678 failed';
  END IF;

  -- UK & US formats
  IF public.normalize_e164_phone('+44 (0) 7904 246157', '+880') <> '+447904246157' THEN
    RAISE EXCEPTION 'UK +44 (0) format failed';
  END IF;
  IF public.normalize_e164_phone('07904 246157', '+44') <> '+447904246157' THEN
    RAISE EXCEPTION 'UK national format failed';
  END IF;
  IF public.normalize_e164_phone('(415) 555-2671', '+1') <> '+14155552671' THEN
    RAISE EXCEPTION 'US national format failed';
  END IF;

  -- Empty/null -> NULL
  IF public.normalize_e164_phone(NULL, '+880') IS NOT NULL THEN
    RAISE EXCEPTION 'NULL should return NULL';
  END IF;
  IF public.normalize_e164_phone('   ', '+880') IS NOT NULL THEN
    RAISE EXCEPTION 'blank should return NULL';
  END IF;

  -- Reject too short & too long (>15 digits)
  BEGIN
    PERFORM public.normalize_e164_phone('123', '+880');
    RAISE EXCEPTION 'too-short number 123 was allowed';
  EXCEPTION WHEN invalid_parameter_value THEN NULL;
  END;

  BEGIN
    PERFORM public.normalize_e164_phone('+88012345678901234', '+880');
    RAISE EXCEPTION '17-digit number was allowed';
  EXCEPTION WHEN invalid_parameter_value THEN NULL;
  END;

  IF NOT public.is_valid_e164_phone('+8801712345678') THEN
    RAISE EXCEPTION 'is_valid_e164_phone rejected valid BD number';
  END IF;
  IF public.is_valid_e164_phone('01712345678') OR public.is_valid_e164_phone('+012345678') THEN
    RAISE EXCEPTION 'is_valid_e164_phone accepted non-E.164 string';
  END IF;

  PERFORM pg_temp._e164_rec('E164-02', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._e164_rec('E164-02', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM e164_results WHERE test_id = 'E164-02'),
  'E164-02: normalize_e164_phone canonicalizes BD/UK/US/00-prefixed/repeated-CC inputs & rejects invalid' ||
  COALESCE(' [' || (SELECT detail FROM e164_results WHERE test_id = 'E164-02') || ']', '')
);

-- ============================================================================
-- E164-03: profiles trigger normalizes phone across all party types (tenant, customer, pp_supplier)
-- ============================================================================
DO $$
DECLARE
  v_ctx jsonb;
  v_tenant_id bigint;
  v_prof_id bigint;
  v_row public.profiles;
BEGIN
  v_ctx := public._test_money_kernel_bootstrap();
  v_tenant_id := (v_ctx ->> 'tenant_id')::bigint;

  -- Tenant profile via upsert_profile_for_party with formatted local phone
  v_prof_id := public.upsert_profile_for_party(
    v_tenant_id,
    'tenant'::public.profile_party_type,
    v_tenant_id,
    'Tenant E164 Test',
    NULL,
    '01711-223-344',
    '880',
    NULL,
    true,
    NULL,
    true,
    NULL
  );

  SELECT * INTO v_row FROM public.profiles WHERE id = v_prof_id;
  IF v_row.phone_country_code <> '+880' OR v_row.phone <> '1711223344' OR v_row.phone_e164 <> '+8801711223344' THEN
    RAISE EXCEPTION 'tenant profile not normalized: cc=%, phone=%, e164=%',
      v_row.phone_country_code, v_row.phone, v_row.phone_e164;
  END IF;

  -- pp_supplier profile with international +44 input
  v_prof_id := public.upsert_profile_for_party(
    v_tenant_id,
    'pp_supplier'::public.profile_party_type,
    999901,
    'UK PP Supplier',
    NULL,
    '+44 (0) 7904 112233',
    '+44',
    NULL,
    true,
    NULL,
    true,
    NULL
  );

  SELECT * INTO v_row FROM public.profiles WHERE id = v_prof_id;
  IF v_row.phone_country_code <> '+44' OR v_row.phone <> '7904112233' OR v_row.phone_e164 <> '+447904112233' THEN
    RAISE EXCEPTION 'pp_supplier profile not normalized: cc=%, phone=%, e164=%',
      v_row.phone_country_code, v_row.phone, v_row.phone_e164;
  END IF;

  -- Malformed phone rejected on write
  BEGIN
    PERFORM public.upsert_profile_for_party(
      v_tenant_id,
      'pp_supplier'::public.profile_party_type,
      999902,
      'Bad Phone Supplier',
      NULL,
      '12',
      '+880'
    );
    RAISE EXCEPTION 'malformed phone 12 was allowed on profiles';
  EXCEPTION WHEN invalid_parameter_value THEN NULL;
  END;

  PERFORM pg_temp._e164_rec('E164-03', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._e164_rec('E164-03', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM e164_results WHERE test_id = 'E164-03'),
  'E164-03: profiles trigger normalizes phone, phone_country_code, and phone_e164 across all party types' ||
  COALESCE(' [' || (SELECT detail FROM e164_results WHERE test_id = 'E164-03') || ']', '')
);

-- ============================================================================
-- E164-04: profiles deduplication across equivalent E.164 input formats
-- ============================================================================
DO $$
DECLARE
  v_ctx_a jsonb;
  v_ctx_b jsonb;
  v_tenant_a bigint;
  v_tenant_b bigint;
BEGIN
  v_ctx_a := public._test_money_kernel_bootstrap();
  v_tenant_a := (v_ctx_a ->> 'tenant_id')::bigint;
  v_ctx_b := public._test_money_kernel_bootstrap();
  v_tenant_b := (v_ctx_b ->> 'tenant_id')::bigint;

  -- Insert first unique profile with local '01755667788'
  PERFORM public.upsert_profile_for_party(
    v_tenant_a, 'customer'::public.profile_party_type, 880001, 'Cust One',
    NULL, '01755667788', '+880', NULL, true
  );

  -- Duplicate with '+880 1755-667-788' in SAME tenant must fail unique constraint
  BEGIN
    PERFORM public.upsert_profile_for_party(
      v_tenant_a, 'customer'::public.profile_party_type, 880002, 'Cust Dup',
      NULL, '+880 1755-667-788', '+880', NULL, true
    );
    RAISE EXCEPTION 'duplicate E.164 phone was allowed in same tenant';
  EXCEPTION WHEN unique_violation THEN NULL;
  END;

  -- Same E.164 phone with is_phone_unique = false in SAME tenant is allowed
  PERFORM public.upsert_profile_for_party(
    v_tenant_a, 'customer'::public.profile_party_type, 880003, 'Cust NonUnique',
    NULL, '008801755667788', '+880', NULL, false
  );

  -- Same E.164 phone in DIFFERENT tenant is allowed
  PERFORM public.upsert_profile_for_party(
    v_tenant_b, 'customer'::public.profile_party_type, 880004, 'Cust Other Tenant',
    NULL, '8801755667788', '+880', NULL, true
  );

  PERFORM pg_temp._e164_rec('E164-04', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._e164_rec('E164-04', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM e164_results WHERE test_id = 'E164-04'),
  'E164-04: profiles unique index deduplicates equivalent E.164 formats per tenant and allows cross-tenant / non-unique' ||
  COALESCE(' [' || (SELECT detail FROM e164_results WHERE test_id = 'E164-04') || ']', '')
);

-- ============================================================================
-- E164-05: Customer RPCs (create, conflict check, staff update) E.164 dedup
-- ============================================================================
DO $$
DECLARE
  v_ctx jsonb;
  v_tenant_id bigint;
  v_created jsonb;
  v_created2 jsonb;
  v_conflict jsonb;
BEGIN
  v_ctx := public._test_money_kernel_bootstrap();
  PERFORM public._test_pgtap_auth();
  v_tenant_id := (v_ctx ->> 'tenant_id')::bigint;

  v_created := public.create_customer_account(
    v_tenant_id,
    'E164 Customer Alpha',
    NULL,
    NULL,
    '01719-887-766',
    NULL,
    '#B45F34',
    '+880'
  );

  IF (v_created ->> 'phone_e164') <> '+8801719887766' THEN
    RAISE EXCEPTION 'create_customer_account did not return canonical phone_e164: %', v_created ->> 'phone_e164';
  END IF;

  -- find_customer_create_conflict detects duplicate across 880-prefixed format
  v_conflict := public.find_customer_create_conflict(
    v_tenant_id,
    '8801719887766',
    '+880',
    NULL,
    NULL
  );
  IF (v_conflict ->> 'phone_group_name') <> 'E164 Customer Alpha' THEN
    RAISE EXCEPTION 'find_customer_create_conflict missed 880-prefixed duplicate: %', v_conflict;
  END IF;

  -- create_customer_account blocks duplicate passed as +880 01719 887766
  BEGIN
    PERFORM public.create_customer_account(
      v_tenant_id,
      'E164 Customer Duplicate',
      NULL,
      NULL,
      '+880 01719 887766',
      NULL,
      '#B45F34',
      '+880'
    );
    RAISE EXCEPTION 'duplicate customer phone was allowed by create_customer_account';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%already used%' THEN
      RAISE;
    END IF;
  END;

  -- Create second customer with distinct phone, then try updating it to Alpha's phone in another format
  v_created2 := public.create_customer_account(
    v_tenant_id,
    'E164 Customer Beta',
    NULL,
    NULL,
    '01819-001-122',
    NULL,
    '#B45F34',
    '+880'
  );

  BEGIN
    PERFORM public.update_customer_account_for_staff(
      v_tenant_id,
      (v_created2 ->> 'customer_group_id')::bigint,
      'E164 Customer Beta',
      '008801719887766',
      '+880'
    );
    RAISE EXCEPTION 'update_customer_account_for_staff allowed duplicate E.164 phone';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%already used%' THEN
      RAISE;
    END IF;
  END;

  PERFORM pg_temp._e164_rec('E164-05', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._e164_rec('E164-05', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM e164_results WHERE test_id = 'E164-05'),
  'E164-05: customer create/conflict/update RPCs normalize and deduplicate via canonical E.164' ||
  COALESCE(' [' || (SELECT detail FROM e164_results WHERE test_id = 'E164-05') || ']', '')
);

-- ============================================================================
-- E164-06: vendors, cargo_companies, investors, invoice_brands E.164 write & dedup
-- ============================================================================
DO $$
DECLARE
  v_ctx jsonb;
  v_tenant_id bigint;
  v_vendor_phone text;
  v_cargo_phone text;
  v_inv_phone text;
  v_brand_phone text;
  v_brand_wa text;
BEGIN
  v_ctx := public._test_money_kernel_bootstrap();
  v_tenant_id := (v_ctx ->> 'tenant_id')::bigint;

  -- Vendor (BD market)
  INSERT INTO public.vendors (tenant_id, name, code, market_code, phone)
  VALUES (v_tenant_id, 'BD Vendor 1', 'BDV1', 'BD', '01722-334-455')
  RETURNING phone INTO v_vendor_phone;

  IF v_vendor_phone <> '+8801722334455' THEN
    RAISE EXCEPTION 'vendor phone not normalized: %', v_vendor_phone;
  END IF;

  -- Duplicate vendor phone in same tenant (different formatting) must fail
  BEGIN
    INSERT INTO public.vendors (tenant_id, name, code, market_code, phone)
    VALUES (v_tenant_id, 'BD Vendor 2', 'BDV2', 'BD', '+880 1722 334455');
    RAISE EXCEPTION 'duplicate vendor phone was allowed';
  EXCEPTION WHEN unique_violation THEN NULL;
  END;

  -- Cargo company
  INSERT INTO public.cargo_companies (tenant_id, name, code, phone)
  VALUES (v_tenant_id, 'Cargo E164', 'CE164', '01822-334-455')
  RETURNING phone INTO v_cargo_phone;

  IF v_cargo_phone <> '+8801822334455' THEN
    RAISE EXCEPTION 'cargo phone not normalized: %', v_cargo_phone;
  END IF;

  BEGIN
    INSERT INTO public.cargo_companies (tenant_id, name, code, phone)
    VALUES (v_tenant_id, 'Cargo E164 Dup', 'CE164D', '8801822334455');
    RAISE EXCEPTION 'duplicate cargo phone was allowed';
  EXCEPTION WHEN unique_violation THEN NULL;
  END;

  -- Investor
  INSERT INTO public.investors (tenant_id, name, phone)
  VALUES (v_tenant_id, 'Investor E164', '01922-334-455')
  RETURNING phone INTO v_inv_phone;

  IF v_inv_phone <> '+8801922334455' THEN
    RAISE EXCEPTION 'investor phone not normalized: %', v_inv_phone;
  END IF;

  BEGIN
    INSERT INTO public.investors (tenant_id, name, phone)
    VALUES (v_tenant_id, 'Investor E164 Dup', '+8801922334455');
    RAISE EXCEPTION 'duplicate investor phone was allowed';
  EXCEPTION WHEN unique_violation THEN NULL;
  END;

  -- Invoice brand (tenant contact phone + whatsapp)
  INSERT INTO public.invoice_brands (tenant_id, name, address, phone, whatsapp)
  VALUES (v_tenant_id, 'Brand E164', 'Dhaka', '01622-334-455', '008801622334456')
  RETURNING phone, whatsapp INTO v_brand_phone, v_brand_wa;

  IF v_brand_phone <> '+8801622334455' OR v_brand_wa <> '+8801622334456' THEN
    RAISE EXCEPTION 'invoice_brands phone/whatsapp not normalized: phone=%, wa=%', v_brand_phone, v_brand_wa;
  END IF;

  PERFORM pg_temp._e164_rec('E164-06', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._e164_rec('E164-06', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM e164_results WHERE test_id = 'E164-06'),
  'E164-06: vendors, cargo_companies, investors, and invoice_brands normalize to E.164 & deduplicate per tenant' ||
  COALESCE(' [' || (SELECT detail FROM e164_results WHERE test_id = 'E164-06') || ']', '')
);

-- ============================================================================
-- E164-07: vendor->profile sync uses market-derived country code (GB -> +44)
-- ============================================================================
DO $$
DECLARE
  v_ctx jsonb;
  v_tenant_id bigint;
  v_vendor_id bigint;
  v_prof public.profiles;
BEGIN
  v_ctx := public._test_money_kernel_bootstrap();
  v_tenant_id := (v_ctx ->> 'tenant_id')::bigint;

  INSERT INTO public.vendors (tenant_id, name, code, market_code, phone)
  VALUES (v_tenant_id, 'UK Wholesale Ltd', 'UKWL', 'GB', '07904 246157')
  RETURNING id INTO v_vendor_id;

  SELECT * INTO v_prof
  FROM public.profiles
  WHERE tenant_id = v_tenant_id
    AND profile_type = 'vendor'::public.profile_party_type
    AND subject_id = v_vendor_id;

  IF v_prof.phone_country_code <> '+44' OR v_prof.phone <> '7904246157' OR v_prof.phone_e164 <> '+447904246157' THEN
    RAISE EXCEPTION 'UK vendor profile sync corrupted: cc=%, phone=%, e164=%',
      v_prof.phone_country_code, v_prof.phone, v_prof.phone_e164;
  END IF;

  PERFORM pg_temp._e164_rec('E164-07', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._e164_rec('E164-07', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM e164_results WHERE test_id = 'E164-07'),
  'E164-07: vendor->profile sync derives market country code (GB -> +44) accurately' ||
  COALESCE(' [' || (SELECT detail FROM e164_results WHERE test_id = 'E164-07') || ']', '')
);

SELECT * FROM finish();
ROLLBACK;
