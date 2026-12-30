-- OWASP ASVS Level 2 — Phase 1: RLS, Auth Hook, and Legacy Void RPC Hardening
-- Covers: RLS-01, RLS-02, RLS-03, RLS-04, RLS-05 (critical subset), AUTH-01

-- ---------------------------------------------------------------------------
-- 1. RLS-03: Enable RLS & tenant-scoped SELECT on public.pp_shipment_line
-- ---------------------------------------------------------------------------
ALTER TABLE public.pp_shipment_line ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS pp_shipment_line_select ON public.pp_shipment_line;
CREATE POLICY pp_shipment_line_select ON public.pp_shipment_line
  FOR SELECT TO authenticated
  USING (public.has_active_tenant_membership(tenant_id));

REVOKE ALL ON TABLE public.pp_shipment_line FROM PUBLIC, anon;
REVOKE INSERT, UPDATE, DELETE ON TABLE public.pp_shipment_line FROM authenticated;
GRANT SELECT ON TABLE public.pp_shipment_line TO authenticated;
GRANT ALL ON TABLE public.pp_shipment_line TO service_role;

-- ---------------------------------------------------------------------------
-- 2. RLS-01: Replace USING (true) WITH CHECK (true) on legacy financial tables
--    (guarded with to_regclass in case legacy tables were already dropped)
-- ---------------------------------------------------------------------------
DO $$
BEGIN
  IF to_regclass('public.cashbook_accounts') IS NOT NULL THEN
    EXECUTE 'DROP POLICY IF EXISTS wallet_accounts_authenticated_policy ON public.cashbook_accounts';
    EXECUTE $pol$
      CREATE POLICY wallet_accounts_authenticated_policy ON public.cashbook_accounts
        TO authenticated
        USING (
          public.has_active_tenant_membership(tenant_id)
          OR public.user_can_manage_books_tenant(tenant_id)
        )
        WITH CHECK (
          public.has_active_tenant_membership(tenant_id)
          OR public.user_can_manage_books_tenant(tenant_id)
        )
    $pol$;
  END IF;

  IF to_regclass('public.cashbook_points') IS NOT NULL THEN
    EXECUTE 'DROP POLICY IF EXISTS cashbook_points_authenticated_policy ON public.cashbook_points';
    EXECUTE $pol$
      CREATE POLICY cashbook_points_authenticated_policy ON public.cashbook_points
        TO authenticated
        USING (
          public.has_active_tenant_membership(tenant_id)
          OR public.user_can_manage_books_tenant(tenant_id)
        )
        WITH CHECK (
          public.has_active_tenant_membership(tenant_id)
          OR public.user_can_manage_books_tenant(tenant_id)
        )
    $pol$;
  END IF;

  IF to_regclass('public.cashbook_point_pots') IS NOT NULL THEN
    EXECUTE 'DROP POLICY IF EXISTS cashbook_point_pots_authenticated_policy ON public.cashbook_point_pots';
    EXECUTE $pol$
      CREATE POLICY cashbook_point_pots_authenticated_policy ON public.cashbook_point_pots
        TO authenticated
        USING (
          public.has_active_tenant_membership(tenant_id)
          OR public.user_can_manage_books_tenant(tenant_id)
        )
        WITH CHECK (
          public.has_active_tenant_membership(tenant_id)
          OR public.user_can_manage_books_tenant(tenant_id)
        )
    $pol$;
  END IF;

  IF to_regclass('public.books_exchange_rates') IS NOT NULL THEN
    EXECUTE 'DROP POLICY IF EXISTS books_exchange_rates_authenticated_policy ON public.books_exchange_rates';
    EXECUTE $pol$
      CREATE POLICY books_exchange_rates_authenticated_policy ON public.books_exchange_rates
        TO authenticated
        USING (
          public.has_active_tenant_membership(tenant_id)
          OR public.user_can_manage_books_tenant(tenant_id)
        )
        WITH CHECK (
          public.has_active_tenant_membership(tenant_id)
          OR public.user_can_manage_books_tenant(tenant_id)
        )
    $pol$;
  END IF;
END;
$$;

-- ---------------------------------------------------------------------------
-- 3. RLS-02: Replace USING (true) / WITH CHECK (true) on catalog, offers & perm versions
-- ---------------------------------------------------------------------------
DROP POLICY IF EXISTS product_brands_insert_authenticated ON public.product_brands;
CREATE POLICY product_brands_insert_authenticated ON public.product_brands
  FOR INSERT TO authenticated
  WITH CHECK (
    public.has_active_tenant_membership(tenant_id)
    OR public.user_can_manage_books_tenant(tenant_id)
  );

DROP POLICY IF EXISTS product_brands_update_authenticated ON public.product_brands;
CREATE POLICY product_brands_update_authenticated ON public.product_brands
  FOR UPDATE TO authenticated
  USING (
    public.has_active_tenant_membership(tenant_id)
    OR public.user_can_manage_books_tenant(tenant_id)
  )
  WITH CHECK (
    public.has_active_tenant_membership(tenant_id)
    OR public.user_can_manage_books_tenant(tenant_id)
  );

DROP POLICY IF EXISTS product_brands_delete_authenticated ON public.product_brands;
CREATE POLICY product_brands_delete_authenticated ON public.product_brands
  FOR DELETE TO authenticated
  USING (
    public.has_active_tenant_membership(tenant_id)
    OR public.user_can_manage_books_tenant(tenant_id)
  );

DROP POLICY IF EXISTS product_categories_insert_authenticated ON public.product_categories;
CREATE POLICY product_categories_insert_authenticated ON public.product_categories
  FOR INSERT TO authenticated
  WITH CHECK (
    public.has_active_tenant_membership(tenant_id)
    OR public.user_can_manage_books_tenant(tenant_id)
  );

DROP POLICY IF EXISTS product_categories_update_authenticated ON public.product_categories;
CREATE POLICY product_categories_update_authenticated ON public.product_categories
  FOR UPDATE TO authenticated
  USING (
    public.has_active_tenant_membership(tenant_id)
    OR public.user_can_manage_books_tenant(tenant_id)
  )
  WITH CHECK (
    public.has_active_tenant_membership(tenant_id)
    OR public.user_can_manage_books_tenant(tenant_id)
  );

DROP POLICY IF EXISTS product_categories_delete_authenticated ON public.product_categories;
CREATE POLICY product_categories_delete_authenticated ON public.product_categories
  FOR DELETE TO authenticated
  USING (
    public.has_active_tenant_membership(tenant_id)
    OR public.user_can_manage_books_tenant(tenant_id)
  );

DROP POLICY IF EXISTS shop_product_offers_all_staff ON public.shop_product_offers;
CREATE POLICY shop_product_offers_all_staff ON public.shop_product_offers
  FOR ALL TO authenticated
  USING (
    EXISTS (
      SELECT 1
        FROM public.shops s
       WHERE s.id = shop_product_offers.shop_id
         AND (
           public.has_active_tenant_membership(s.tenant_id)
           OR public.user_can_manage_books_tenant(s.tenant_id)
         )
    )
  )
  WITH CHECK (
    EXISTS (
      SELECT 1
        FROM public.shops s
       WHERE s.id = shop_product_offers.shop_id
         AND (
           public.has_active_tenant_membership(s.tenant_id)
           OR public.user_can_manage_books_tenant(s.tenant_id)
         )
    )
  );

DROP POLICY IF EXISTS "Allow authenticated users to read permission versions" ON public.tenant_permission_versions;
CREATE POLICY "Allow authenticated users to read permission versions" ON public.tenant_permission_versions
  FOR SELECT TO authenticated
  USING (
    public.is_superadmin()
    OR public.has_active_tenant_membership(tenant_id)
    OR public.user_can_manage_books_tenant(tenant_id)
  );

-- ---------------------------------------------------------------------------
-- 4. RLS-04 & RLS-05: Authorize void_sales_invoice / void_global_invoice & revoke anon
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.void_sales_invoice(p_invoice_id bigint) RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_invoice public.bills;
BEGIN
  IF auth.uid() IS NULL AND current_setting('role', true) IS DISTINCT FROM 'service_role' THEN
    RAISE EXCEPTION 'Not authenticated' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_invoice FROM public.bills WHERE id = p_invoice_id FOR UPDATE;
  IF v_invoice.id IS NULL THEN
    RAISE EXCEPTION 'invoice not found';
  END IF;

  IF current_setting('role', true) IS DISTINCT FROM 'service_role' THEN
    IF NOT public.has_active_tenant_membership(v_invoice.tenant_id)
       OR NOT public.membership_has_module_action(v_invoice.tenant_id, 'payments', 'void') THEN
      RAISE EXCEPTION 'Not authorized to void invoice in tenant %', v_invoice.tenant_id
        USING ERRCODE = '42501';
    END IF;
  END IF;

  IF v_invoice.invoice_status <> 'issued'::public.global_invoice_status THEN
    RAISE EXCEPTION 'only issued invoices can be voided';
  END IF;
  IF v_invoice.paid_amount > 0 THEN
    RAISE EXCEPTION 'cannot void a paid or partially paid invoice; reverse collections/payments first';
  END IF;

  IF v_invoice.document_kind = 'standard'::public.bill_document_kind
     AND EXISTS (
       SELECT 1 FROM public.bills n
       WHERE n.parent_bill_id = p_invoice_id
         AND n.invoice_status <> 'voided'::public.global_invoice_status
     ) THEN
    RAISE EXCEPTION 'void or issue credit on child notes before voiding this bill';
  END IF;

  UPDATE public.bills
  SET
    invoice_status = 'voided'::public.global_invoice_status,
    due_amount = 0.00
  WHERE id = p_invoice_id;

  IF v_invoice.parent_bill_id IS NOT NULL THEN
    PERFORM public.recompute_global_invoice_payment_status(v_invoice.parent_bill_id);
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.void_sales_invoice(bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.void_sales_invoice(bigint) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.void_global_invoice(bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.void_global_invoice(bigint) TO authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 5. AUTH-01: Strip stale app_metadata.tenant_id in custom_access_token_hook
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.custom_access_token_hook(event jsonb)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
  v_user_id             uuid;
  v_claims              jsonb;
  v_email               text;
  v_is_superadmin       boolean := false;
  v_requested_raw       text;
  v_requested_tenant_id bigint;
  v_tenant_id           bigint;
BEGIN
  v_user_id := NULLIF(btrim(COALESCE(event->>'user_id', '')), '')::uuid;
  v_claims  := COALESCE(event->'claims', '{}'::jsonb);
  v_email   := lower(btrim(COALESCE(v_claims->>'email', '')));

  IF v_email = '' AND v_user_id IS NOT NULL THEN
    SELECT lower(btrim(COALESCE(u.email, '')))
      INTO v_email
      FROM auth.users u
     WHERE u.id = v_user_id;
  END IF;

  IF v_email IS NULL OR v_email = '' THEN
    v_claims := v_claims - 'tenant_id';
    IF v_claims ? 'app_metadata' AND jsonb_typeof(v_claims->'app_metadata') = 'object' THEN
      v_claims := jsonb_set(v_claims, '{app_metadata}', (v_claims->'app_metadata') - 'tenant_id', true);
    END IF;
    RETURN jsonb_build_object('claims', v_claims);
  END IF;

  SELECT EXISTS (
    SELECT 1
      FROM public.memberships m
     WHERE lower(btrim(m.email)) = v_email
       AND m.role = 'superadmin'::public.app_role
       AND m.is_active = true
       AND m.tenant_id IS NULL
  ) INTO v_is_superadmin;

  v_requested_raw := btrim(COALESCE(v_claims->'app_metadata'->>'tenant_id', ''));
  IF v_requested_raw ~ '^[0-9]+$' THEN
    v_requested_tenant_id := v_requested_raw::bigint;
  END IF;

  IF v_requested_tenant_id IS NOT NULL THEN
    IF EXISTS (
      SELECT 1
        FROM public.tenants t
       WHERE t.id = v_requested_tenant_id
         AND t.is_active = true
         AND (
           v_is_superadmin
           OR EXISTS (
             SELECT 1
               FROM public.memberships m
              WHERE lower(btrim(m.email)) = v_email
                AND m.is_active = true
                AND (
                  m.tenant_id = t.id
                  OR (
                    m.role = 'owner'::public.app_role
                    AND m.tenant_id = public.resolve_books_tenant_id(t.id)
                  )
                )
           )
         )
    ) THEN
      v_tenant_id := v_requested_tenant_id;
    END IF;
  END IF;

  IF v_tenant_id IS NULL THEN
    SELECT m.tenant_id
      INTO v_tenant_id
      FROM public.memberships m
      JOIN public.tenants t ON t.id = m.tenant_id
     WHERE lower(btrim(m.email)) = v_email
       AND m.is_active = true
       AND m.tenant_id IS NOT NULL
       AND t.is_active = true
     ORDER BY (t.parent_id IS NOT NULL) ASC, m.id ASC
     LIMIT 1;
  END IF;

  IF v_tenant_id IS NULL AND v_is_superadmin THEN
    SELECT t.id
      INTO v_tenant_id
      FROM public.tenants t
     WHERE t.is_active = true
     ORDER BY (t.parent_id IS NOT NULL) ASC, t.id ASC
     LIMIT 1;
  END IF;

  IF v_tenant_id IS NOT NULL THEN
    v_claims := jsonb_set(v_claims, '{tenant_id}', to_jsonb(v_tenant_id), true);
  ELSE
    v_claims := v_claims - 'tenant_id';
    IF v_claims ? 'app_metadata' AND jsonb_typeof(v_claims->'app_metadata') = 'object' THEN
      v_claims := jsonb_set(v_claims, '{app_metadata}', (v_claims->'app_metadata') - 'tenant_id', true);
    END IF;
  END IF;

  RETURN jsonb_build_object('claims', v_claims);
END;
$$;

REVOKE ALL ON FUNCTION public.custom_access_token_hook(jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.custom_access_token_hook(jsonb) TO supabase_auth_admin;
