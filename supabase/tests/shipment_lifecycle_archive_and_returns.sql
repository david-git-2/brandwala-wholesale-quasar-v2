-- ============================================================================
-- Shipment Lifecycle, Archive, Purge, Vendor Returns, AP Bill v2,
-- Weight Balance, Bill References, and Progress Flows/Stages/Tags pgTAP Suite
-- ============================================================================
-- Covers:
--   1. create_shipment_draft
--   2. archive_shipment, unarchive_shipment, purge_archived_shipment
--   3. return_shipment_to_vendor
--   4. update_shipment_ap_bill_v2, void_shipment_ap_bill_v2
--   5. apply_global_shipment_weight_balance
--   6. check_shipment_bill_references
--   7. shipment_progress_flows / stages / tags RPCs
-- ============================================================================

BEGIN;

SELECT plan(71);

-- ----------------------------------------------------------------------------
-- Isolated test context & role-switching helpers
-- ----------------------------------------------------------------------------
CREATE TEMP TABLE _sl_ctx (
  tenant_id bigint,
  other_tenant_id bigint,
  tenant_profile_id bigint,
  customer_profile_id bigint,
  vendor_id bigint,
  other_vendor_id bigint,
  cargo_id bigint,
  other_cargo_id bigint,
  sellable_stock_type_id bigint,
  ship_draft_id bigint,
  ship_archive_id bigint,
  ship_archive_item_id bigint,
  ship_archive_stock_id bigint,
  ship_archive_ap_bill_id bigint,
  ship_archive_draft_ar_bill_id bigint,
  ship_return_id bigint,
  ship_return_item1_id bigint,
  ship_return_item2_id bigint,
  ship_return_stock1_id bigint,
  ship_return_stock2_id bigint,
  ship_other_same_tenant_id bigint,
  ship_other_same_tenant_stock_id bigint,
  ship_other_tenant_id bigint,
  ship_other_tenant_stock_id bigint,
  ship_ap_id bigint,
  ship_ap_section_id bigint,
  ship_ap_draft_bill_id bigint,
  ship_ap_issued_bill_id bigint,
  ship_weight_id bigint,
  ship_weight_item1_id bigint,
  ship_weight_item2_id bigint,
  ship_ref_id bigint,
  ship_ref_item_id bigint,
  ship_ref_active_invoice_no text,
  flow1_id bigint,
  flow2_id bigint,
  flow_archived_id bigint,
  other_flow_id bigint,
  stage1_id bigint,
  stage1_tag_id bigint,
  stage2_id bigint,
  stage2_tag_id bigint,
  stage_archived_id bigint,
  stage_archived_tag_id bigint,
  flow2_stage1_tag_id bigint,
  custom_tag1_id bigint,
  custom_tag2_id bigint
);

CREATE OR REPLACE FUNCTION pg_temp.as_owner(p_tenant_id bigint) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config(
    'request.jwt.claims',
    '{"email":"pgtap+money@kernel.test","sub":"00000000-0000-0000-0000-000000000001","role":"authenticated"}',
    true
  );
  PERFORM set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000001', true);
  PERFORM set_config('request.jwt.claim.role', 'authenticated', true);
  PERFORM set_config('request.headers', json_build_object('x-selected-tenant-id', p_tenant_id::text)::text, true);
  PERFORM set_config('request.jwt.claim.tenant_id', p_tenant_id::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
END;
$$;

CREATE OR REPLACE FUNCTION pg_temp.as_viewer(p_tenant_id bigint) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config(
    'request.jwt.claims',
    '{"email":"pgtap+viewer@kernel.test","sub":"00000000-0000-0000-0000-000000000002","role":"authenticated"}',
    true
  );
  PERFORM set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000002', true);
  PERFORM set_config('request.jwt.claim.role', 'authenticated', true);
  PERFORM set_config('request.headers', json_build_object('x-selected-tenant-id', p_tenant_id::text)::text, true);
  PERFORM set_config('request.jwt.claim.tenant_id', p_tenant_id::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
END;
$$;

CREATE OR REPLACE FUNCTION pg_temp.as_other_tenant(p_other_tenant_id bigint) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config(
    'request.jwt.claims',
    '{"email":"pgtap+other@kernel.test","sub":"00000000-0000-0000-0000-000000000003","role":"authenticated"}',
    true
  );
  PERFORM set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000003', true);
  PERFORM set_config('request.jwt.claim.role', 'authenticated', true);
  PERFORM set_config('request.headers', json_build_object('x-selected-tenant-id', p_other_tenant_id::text)::text, true);
  PERFORM set_config('request.jwt.claim.tenant_id', p_other_tenant_id::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
END;
$$;

CREATE OR REPLACE FUNCTION pg_temp.as_anon() RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config('request.jwt.claims', '{"role":"anon"}', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('request.jwt.claim.role', 'anon', true);
  PERFORM set_config('request.jwt.claim.tenant_id', '', true);
  PERFORM set_config('request.headers', '{}', true);
  EXECUTE 'SET LOCAL ROLE anon';
END;
$$;

GRANT SELECT, UPDATE ON _sl_ctx TO authenticated;
GRANT SELECT ON _sl_ctx TO anon;

-- ----------------------------------------------------------------------------
-- Fixture bootstrap (runs as postgres superuser before switching roles)
-- ----------------------------------------------------------------------------
DO $$
DECLARE
  v_ctx jsonb;
  v_tenant bigint;
  v_other_tenant bigint;
  v_self bigint;
  v_cust bigint;
  v_vendor_id bigint;
  v_other_vendor_id bigint;
  v_cargo_id bigint;
  v_other_cargo_id bigint;
  v_sellable_type_id bigint;
  v_ship_archive_id bigint;
  v_ship_archive_item_id bigint;
  v_ship_archive_stock_id bigint;
  v_ship_archive_ap_id bigint;
  v_ship_archive_draft_ar_id bigint;
  v_ship_return_id bigint;
  v_ship_return_item1_id bigint;
  v_ship_return_item2_id bigint;
  v_ship_return_stock1_id bigint;
  v_ship_return_stock2_id bigint;
  v_ship_other_same_id bigint;
  v_ship_other_same_item_id bigint;
  v_ship_other_same_stock_id bigint;
  v_ship_other_tenant_id bigint;
  v_ship_other_tenant_item_id bigint;
  v_ship_other_tenant_stock_id bigint;
  v_ship_ap_id bigint;
  v_ship_ap_section_id bigint;
  v_ship_ap_draft_bill_id bigint;
  v_ship_ap_issued_bill_id bigint;
  v_ship_weight_id bigint;
  v_ship_weight_item1_id bigint;
  v_ship_weight_item2_id bigint;
  v_ship_ref_id bigint;
  v_ship_ref_item_id bigint;
  v_ref_bill_active_id bigint;
  v_ref_bill_active_inv text;
  v_ref_bill_voided_id bigint;
  v_other_flow_id bigint;
BEGIN
  v_ctx := public._test_money_kernel_bootstrap();
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  v_self := (v_ctx ->> 'tenant_profile_id')::bigint;
  v_cust := (v_ctx ->> 'customer_profile_id')::bigint;

  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant);

  -- Unprivileged active viewer membership in primary tenant (staff without procurement_stock.manage)
  INSERT INTO public.memberships (tenant_id, role, is_active, email)
  VALUES (v_tenant, 'staff'::public.app_role, true, 'pgtap+viewer@kernel.test');

  -- Second tenant + its owner membership
  ALTER TABLE public.tenants DISABLE TRIGGER USER;
  INSERT INTO public.tenants (name, slug, is_active, parent_id)
  VALUES ('pgTAP Ship Other Tenant', 'pgtap-ship-other-' || substr(md5(random()::text), 1, 8), true, NULL)
  RETURNING id INTO v_other_tenant;
  ALTER TABLE public.tenants ENABLE TRIGGER USER;

  INSERT INTO public.memberships (tenant_id, role, is_active, email)
  VALUES (v_other_tenant, 'owner'::public.app_role, true, 'pgtap+other@kernel.test');

  -- Markets + vendors + cargo companies for both tenants
  INSERT INTO public.markets (code, name, is_active, is_system, region)
  VALUES ('BD', 'Bangladesh', true, false, 'Asia')
  ON CONFLICT (code) DO NOTHING;

  INSERT INTO public.vendors (tenant_id, name, code, market_code, is_default)
  VALUES (v_tenant, 'pgTAP Primary Vendor', 'PGTAPV1', 'BD', false)
  RETURNING id INTO v_vendor_id;

  INSERT INTO public.vendors (tenant_id, name, code, market_code, is_default)
  VALUES (v_other_tenant, 'pgTAP Other Vendor', 'PGTAPV2', 'BD', false)
  RETURNING id INTO v_other_vendor_id;

  INSERT INTO public.cargo_companies (tenant_id, name, code, is_default)
  VALUES (v_tenant, 'pgTAP Primary Cargo', 'PGTAPC1', false)
  RETURNING id INTO v_cargo_id;

  INSERT INTO public.cargo_companies (tenant_id, name, code, is_default)
  VALUES (v_other_tenant, 'pgTAP Other Cargo', 'PGTAPC2', false)
  RETURNING id INTO v_other_cargo_id;

  -- Provision vendor & cargo kernel profiles so create_shipment_ap_bill_v2 works
  PERFORM public.upsert_profile_for_party(
    v_tenant, 'vendor'::public.profile_party_type, v_vendor_id,
    'pgTAP Primary Vendor', NULL, NULL, '+880', NULL, false, NULL, true, NULL
  );
  PERFORM public.upsert_profile_for_party(
    v_tenant, 'cargo'::public.profile_party_type, v_cargo_id,
    'pgTAP Primary Cargo', NULL, NULL, '+880', NULL, false, NULL, true, NULL
  );

  -- Ensure a sellable global_stock_type exists
  SELECT id INTO v_sellable_type_id
  FROM public.global_stock_types
  WHERE is_sellable = true
  ORDER BY id ASC
  LIMIT 1;

  -- Allow stamping landed_cost_bdt during test fixture setup only
  PERFORM set_config('app.allow_landed_cost_stamp', '1', true);

  -- 1. Shipment for archive / unarchive / purge tests
  INSERT INTO public.global_shipments (tenant_id, name, type, vendor_id, cargo_company_id, status)
  VALUES (v_tenant, 'pgTAP Archive Purge Ship', 'international', v_vendor_id, v_cargo_id, 'received')
  RETURNING id INTO v_ship_archive_id;
  PERFORM public.ensure_global_shipment_default_section(v_ship_archive_id);

  INSERT INTO public.global_shipment_items (shipment_id, name, ordered_quantity, received_quantity, landed_cost_bdt)
  VALUES (v_ship_archive_id, 'Archive Item 1', 10, 10, 250)
  RETURNING id INTO v_ship_archive_item_id;

  INSERT INTO public.global_stocks (tenant_id, shipment_item_id, stock_type_id, quantity, is_usable, availability)
  VALUES (v_tenant, v_ship_archive_item_id, v_sellable_type_id, 10, true, 'sellable')
  RETURNING id INTO v_ship_archive_stock_id;

  -- Create an issued AP bill on archive shipment (so purge voids it)
  v_ship_archive_ap_id := (public.create_shipment_ap_bill_v2(
    v_ship_archive_id,
    'material',
    jsonb_build_object(
      'currency_code', 'BDT',
      'lines', jsonb_build_array(jsonb_build_object('cost_component', 'material', 'amount', 1500, 'description', 'Purge AP'))
    )
  ) ->> 'bill_id')::bigint;
  PERFORM public.rpc_issue_bill(v_tenant, v_ship_archive_ap_id);

  -- Create a draft AR bill referencing archive shipment's item/stock (so purge detaches it)
  v_ship_archive_draft_ar_id := (public.rpc_create_bill(jsonb_build_object(
    'tenant_id', v_tenant,
    'kind', 'sales_invoice_wholesale',
    'currency_code', 'BDT',
    'from_profile_id', v_self,
    'to_profile_id', v_cust,
    'counterparty_profile_id', v_cust,
    'auto_issue', false,
    'lines', jsonb_build_array(jsonb_build_object(
      'item_kind', 'product',
      'description', 'Draft line referencing archive stock',
      'quantity', 2,
      'unit_price', 300,
      'line_total', 600,
      'shipment_item_id', v_ship_archive_item_id,
      'global_stock_id', v_ship_archive_stock_id
    ))
  )) ->> 'bill_id')::bigint;

  -- 2. Shipments for vendor return tests
  INSERT INTO public.global_shipments (tenant_id, name, type, vendor_id, cargo_company_id, status)
  VALUES (v_tenant, 'pgTAP Vendor Return Ship', 'international', v_vendor_id, v_cargo_id, 'received')
  RETURNING id INTO v_ship_return_id;

  INSERT INTO public.global_shipment_items (shipment_id, name, ordered_quantity, received_quantity, landed_cost_bdt)
  VALUES (v_ship_return_id, 'Return Item 1', 10, 10, 120)
  RETURNING id INTO v_ship_return_item1_id;

  INSERT INTO public.global_shipment_items (shipment_id, name, ordered_quantity, received_quantity, landed_cost_bdt)
  VALUES (v_ship_return_id, 'Return Item 2', 8, 8, 200)
  RETURNING id INTO v_ship_return_item2_id;

  INSERT INTO public.global_stocks (tenant_id, shipment_item_id, stock_type_id, quantity, is_usable, availability)
  VALUES (v_tenant, v_ship_return_item1_id, v_sellable_type_id, 10, true, 'sellable')
  RETURNING id INTO v_ship_return_stock1_id;

  INSERT INTO public.global_stocks (tenant_id, shipment_item_id, stock_type_id, quantity, is_usable, availability)
  VALUES (v_tenant, v_ship_return_item2_id, v_sellable_type_id, 8, true, 'sellable')
  RETURNING id INTO v_ship_return_stock2_id;

  -- Another shipment in the SAME tenant (for cross-shipment stock injection test)
  INSERT INTO public.global_shipments (tenant_id, name, type, vendor_id, cargo_company_id, status)
  VALUES (v_tenant, 'pgTAP Same-Tenant Sibling Ship', 'international', v_vendor_id, v_cargo_id, 'received')
  RETURNING id INTO v_ship_other_same_id;

  INSERT INTO public.global_shipment_items (shipment_id, name, ordered_quantity, received_quantity, landed_cost_bdt)
  VALUES (v_ship_other_same_id, 'Sibling Item', 5, 5, 100)
  RETURNING id INTO v_ship_other_same_item_id;

  INSERT INTO public.global_stocks (tenant_id, shipment_item_id, stock_type_id, quantity, is_usable, availability)
  VALUES (v_tenant, v_ship_other_same_item_id, v_sellable_type_id, 5, true, 'sellable')
  RETURNING id INTO v_ship_other_same_stock_id;

  -- Another shipment in OTHER tenant (for cross-tenant stock injection test)
  INSERT INTO public.global_shipments (tenant_id, name, type, vendor_id, cargo_company_id, status)
  VALUES (v_other_tenant, 'pgTAP Other Tenant Ship', 'international', v_other_vendor_id, v_other_cargo_id, 'received')
  RETURNING id INTO v_ship_other_tenant_id;

  INSERT INTO public.global_shipment_items (shipment_id, name, ordered_quantity, received_quantity, landed_cost_bdt)
  VALUES (v_ship_other_tenant_id, 'Other Tenant Item', 5, 5, 100)
  RETURNING id INTO v_ship_other_tenant_item_id;

  INSERT INTO public.global_stocks (tenant_id, shipment_item_id, stock_type_id, quantity, is_usable, availability)
  VALUES (v_other_tenant, v_ship_other_tenant_item_id, v_sellable_type_id, 5, true, 'sellable')
  RETURNING id INTO v_ship_other_tenant_stock_id;

  -- 3. Shipment for AP bill v2 update/void tests
  INSERT INTO public.global_shipments (tenant_id, name, type, vendor_id, cargo_company_id, status)
  VALUES (v_tenant, 'pgTAP AP Bill v2 Ship', 'international', v_vendor_id, v_cargo_id, 'in_transit')
  RETURNING id INTO v_ship_ap_id;
  v_ship_ap_section_id := public.ensure_global_shipment_default_section(v_ship_ap_id);

  v_ship_ap_draft_bill_id := (public.create_shipment_ap_bill_v2(
    v_ship_ap_id,
    'material',
    jsonb_build_object(
      'currency_code', 'BDT',
      'meta', jsonb_build_object('section_id', v_ship_ap_section_id),
      'lines', jsonb_build_array(jsonb_build_object('cost_component', 'material', 'amount', 1000, 'description', 'Initial Purchase'))
    )
  ) ->> 'bill_id')::bigint;

  v_ship_ap_issued_bill_id := (public.create_shipment_ap_bill_v2(
    v_ship_ap_id,
    'freight',
    jsonb_build_object(
      'currency_code', 'BDT',
      'lines', jsonb_build_array(jsonb_build_object('cost_component', 'freight', 'amount', 500, 'description', 'Cargo Freight'))
    )
  ) ->> 'bill_id')::bigint;
  PERFORM public.rpc_issue_bill(v_tenant, v_ship_ap_issued_bill_id);

  -- 4. Shipment for weight balance tests
  INSERT INTO public.global_shipments (tenant_id, name, type, vendor_id, cargo_company_id, status, received_weight)
  VALUES (v_tenant, 'pgTAP Weight Balance Ship', 'international', v_vendor_id, v_cargo_id, 'in_transit', 0)
  RETURNING id INTO v_ship_weight_id;

  INSERT INTO public.global_shipment_items (shipment_id, name, ordered_quantity, product_weight, package_weight, purchase_price)
  VALUES (v_ship_weight_id, 'Weight Item A', 10, 400, 50, 100)
  RETURNING id INTO v_ship_weight_item1_id;

  INSERT INTO public.global_shipment_items (shipment_id, name, ordered_quantity, product_weight, package_weight, purchase_price)
  VALUES (v_ship_weight_id, 'Weight Item B', 5, 600, 100, 150)
  RETURNING id INTO v_ship_weight_item2_id;

  -- 5. Shipment for check_shipment_bill_references tests
  INSERT INTO public.global_shipments (tenant_id, name, type, vendor_id, cargo_company_id, status)
  VALUES (v_tenant, 'pgTAP Bill Ref Ship', 'international', v_vendor_id, v_cargo_id, 'received')
  RETURNING id INTO v_ship_ref_id;

  INSERT INTO public.global_shipment_items (shipment_id, name, ordered_quantity, received_quantity, landed_cost_bdt)
  VALUES (v_ship_ref_id, 'Ref Item 1', 10, 10, 100)
  RETURNING id INTO v_ship_ref_item_id;

  v_ref_bill_active_id := (public.rpc_create_bill(jsonb_build_object(
    'tenant_id', v_tenant,
    'kind', 'sales_invoice_wholesale',
    'currency_code', 'BDT',
    'from_profile_id', v_self,
    'to_profile_id', v_cust,
    'counterparty_profile_id', v_cust,
    'auto_issue', true,
    'invoice_no', 'INV-REF-ACTIVE-001',
    'lines', jsonb_build_array(jsonb_build_object(
      'item_kind', 'product',
      'description', 'Active Invoice Ref',
      'quantity', 2,
      'unit_price', 200,
      'line_total', 400,
      'shipment_item_id', v_ship_ref_item_id
    ))
  )) ->> 'bill_id')::bigint;
  SELECT invoice_no INTO v_ref_bill_active_inv FROM money_kernel.bills WHERE id = v_ref_bill_active_id;

  v_ref_bill_voided_id := (public.rpc_create_bill(jsonb_build_object(
    'tenant_id', v_tenant,
    'kind', 'sales_invoice_wholesale',
    'currency_code', 'BDT',
    'from_profile_id', v_self,
    'to_profile_id', v_cust,
    'counterparty_profile_id', v_cust,
    'auto_issue', true,
    'invoice_no', 'INV-REF-VOIDED-002',
    'lines', jsonb_build_array(jsonb_build_object(
      'item_kind', 'product',
      'description', 'Voided Invoice Ref',
      'quantity', 1,
      'unit_price', 200,
      'line_total', 200,
      'shipment_item_id', v_ship_ref_item_id
    ))
  )) ->> 'bill_id')::bigint;
  PERFORM public.rpc_void_bill(v_tenant, v_ref_bill_voided_id, 'pgTAP voided ref test', true);

  -- Other tenant progress flow (for cross-tenant mismatch test)
  INSERT INTO public.shipment_progress_flows (tenant_id, name, slug, is_active, is_default)
  VALUES (v_other_tenant, 'Other Tenant Flow', 'other-tenant-flow', true, true)
  RETURNING id INTO v_other_flow_id;

  PERFORM set_config('app.allow_landed_cost_stamp', '0', true);

  INSERT INTO _sl_ctx (
    tenant_id, other_tenant_id, tenant_profile_id, customer_profile_id,
    vendor_id, other_vendor_id, cargo_id, other_cargo_id, sellable_stock_type_id,
    ship_archive_id, ship_archive_item_id, ship_archive_stock_id, ship_archive_ap_bill_id, ship_archive_draft_ar_bill_id,
    ship_return_id, ship_return_item1_id, ship_return_item2_id, ship_return_stock1_id, ship_return_stock2_id,
    ship_other_same_tenant_id, ship_other_same_tenant_stock_id,
    ship_other_tenant_id, ship_other_tenant_stock_id,
    ship_ap_id, ship_ap_section_id, ship_ap_draft_bill_id, ship_ap_issued_bill_id,
    ship_weight_id, ship_weight_item1_id, ship_weight_item2_id,
    ship_ref_id, ship_ref_item_id, ship_ref_active_invoice_no, other_flow_id
  ) VALUES (
    v_tenant, v_other_tenant, v_self, v_cust,
    v_vendor_id, v_other_vendor_id, v_cargo_id, v_other_cargo_id, v_sellable_type_id,
    v_ship_archive_id, v_ship_archive_item_id, v_ship_archive_stock_id, v_ship_archive_ap_id, v_ship_archive_draft_ar_id,
    v_ship_return_id, v_ship_return_item1_id, v_ship_return_item2_id, v_ship_return_stock1_id, v_ship_return_stock2_id,
    v_ship_other_same_id, v_ship_other_same_stock_id,
    v_ship_other_tenant_id, v_ship_other_tenant_stock_id,
    v_ship_ap_id, v_ship_ap_section_id, v_ship_ap_draft_bill_id, v_ship_ap_issued_bill_id,
    v_ship_weight_id, v_ship_weight_item1_id, v_ship_weight_item2_id,
    v_ship_ref_id, v_ship_ref_item_id, v_ref_bill_active_inv, v_other_flow_id
  );
END;
$$;

-- ============================================================================
-- Section 1: create_shipment_draft (10 assertions)
-- ============================================================================
SELECT pg_temp.as_owner((SELECT tenant_id FROM _sl_ctx));

DO $$
DECLARE
  v_row public.global_shipments;
BEGIN
  v_row := public.create_shipment_draft(
    (SELECT tenant_id FROM _sl_ctx),
    '  pgTAP Draft Default  ',
    'international'::public.global_shipment_type,
    NULL,
    NULL
  );
  UPDATE _sl_ctx SET ship_draft_id = v_row.id;
END;
$$;

SELECT is(
  (SELECT status || '|' || name || '|' || is_archived::text FROM public.global_shipments WHERE id = (SELECT ship_draft_id FROM _sl_ctx)),
  'draft|pgTAP Draft Default|false',
  '1.1 create_shipment_draft creates trimmed draft shipment with default vendor/cargo'
);

SELECT ok(
  EXISTS (SELECT 1 FROM public.global_shipment_sections WHERE shipment_id = (SELECT ship_draft_id FROM _sl_ctx)),
  '1.2 create_shipment_draft ensures default shipment section'
);

SELECT ok(
  (public.create_shipment_draft(
    (SELECT tenant_id FROM _sl_ctx),
    'pgTAP Draft Explicit',
    'local'::public.global_shipment_type,
    (SELECT vendor_id FROM _sl_ctx),
    (SELECT cargo_id FROM _sl_ctx)
  )).vendor_id = (SELECT vendor_id FROM _sl_ctx),
  '1.3 create_shipment_draft accepts explicit tenant vendor and cargo company'
);

SELECT throws_ok(
  $$ SELECT public.create_shipment_draft(NULL, 'Bad', 'international'::public.global_shipment_type) $$,
  'p_tenant_id is required',
  '1.4 create_shipment_draft rejects NULL tenant_id'
);

SELECT throws_ok(
  $$ SELECT public.create_shipment_draft((SELECT tenant_id FROM _sl_ctx), '   ', 'international'::public.global_shipment_type) $$,
  'name is required',
  '1.5 create_shipment_draft rejects blank name'
);

SELECT throws_ok(
  $$ SELECT public.create_shipment_draft((SELECT tenant_id FROM _sl_ctx), 'Cross Vendor', 'international'::public.global_shipment_type, (SELECT other_vendor_id FROM _sl_ctx), NULL) $$,
  NULL,
  '1.6 create_shipment_draft rejects vendor from another tenant'
);

SELECT throws_ok(
  $$ SELECT public.create_shipment_draft((SELECT tenant_id FROM _sl_ctx), 'Cross Cargo', 'international'::public.global_shipment_type, NULL, (SELECT other_cargo_id FROM _sl_ctx)) $$,
  NULL,
  '1.7 create_shipment_draft rejects cargo company from another tenant'
);

RESET ROLE;
SELECT pg_temp.as_viewer((SELECT tenant_id FROM _sl_ctx));
SELECT throws_ok(
  $$ SELECT public.create_shipment_draft((SELECT tenant_id FROM _sl_ctx), 'Viewer Draft', 'international'::public.global_shipment_type) $$,
  'not allowed',
  '1.8 create_shipment_draft rejects unprivileged viewer'
);

RESET ROLE;
SELECT pg_temp.as_other_tenant((SELECT other_tenant_id FROM _sl_ctx));
SELECT throws_ok(
  $$ SELECT public.create_shipment_draft((SELECT tenant_id FROM _sl_ctx), 'Other Tenant Draft', 'international'::public.global_shipment_type) $$,
  'not allowed',
  '1.9 create_shipment_draft rejects cross-tenant user'
);

RESET ROLE;
SELECT pg_temp.as_anon();
SELECT throws_ok(
  $$ SELECT public.create_shipment_draft((SELECT tenant_id FROM _sl_ctx), 'Anon Draft', 'international'::public.global_shipment_type) $$,
  'not allowed',
  '1.10 create_shipment_draft rejects anon'
);

-- ============================================================================
-- Section 2: archive_shipment, unarchive_shipment, purge_archived_shipment (12 assertions)
-- ============================================================================
RESET ROLE;
SELECT pg_temp.as_owner((SELECT tenant_id FROM _sl_ctx));

SELECT throws_ok(
  $$ SELECT public.purge_archived_shipment((SELECT ship_archive_id FROM _sl_ctx)) $$,
  'shipment must be archived before it can be permanently deleted',
  '2.1 purge_archived_shipment rejects non-archived shipment'
);

SELECT is(
  (public.archive_shipment((SELECT ship_archive_id FROM _sl_ctx))).is_archived,
  true,
  '2.2 archive_shipment sets is_archived = true'
);

SELECT is(
  (SELECT is_archived FROM public.global_stocks WHERE id = (SELECT ship_archive_stock_id FROM _sl_ctx)),
  true,
  '2.3 archive_shipment cascades is_archived = true to linked global_stocks'
);

SELECT is(
  (public.unarchive_shipment((SELECT ship_archive_id FROM _sl_ctx))).is_archived,
  false,
  '2.4 unarchive_shipment sets is_archived = false'
);

SELECT is(
  (SELECT is_archived FROM public.global_stocks WHERE id = (SELECT ship_archive_stock_id FROM _sl_ctx)),
  false,
  '2.5 unarchive_shipment restores is_archived = false on linked global_stocks'
);

-- Cross-tenant / viewer / anon rejection on archive / unarchive / purge
RESET ROLE;
SELECT pg_temp.as_other_tenant((SELECT other_tenant_id FROM _sl_ctx));
SELECT throws_ok(
  $$ SELECT public.archive_shipment((SELECT ship_archive_id FROM _sl_ctx)) $$,
  'not allowed',
  '2.6 archive_shipment rejects cross-tenant user'
);

RESET ROLE;
SELECT pg_temp.as_viewer((SELECT tenant_id FROM _sl_ctx));
SELECT throws_ok(
  $$ SELECT public.unarchive_shipment((SELECT ship_archive_id FROM _sl_ctx)) $$,
  'not allowed',
  '2.7 unarchive_shipment rejects unprivileged viewer'
);

RESET ROLE;
SELECT pg_temp.as_anon();
SELECT throws_ok(
  $$ SELECT public.purge_archived_shipment((SELECT ship_archive_id FROM _sl_ctx)) $$,
  'not allowed',
  '2.8 purge_archived_shipment rejects anon'
);

-- Re-archive and purge as owner
RESET ROLE;
SELECT pg_temp.as_owner((SELECT tenant_id FROM _sl_ctx));
SELECT lives_ok(
  $$ SELECT public.archive_shipment((SELECT ship_archive_id FROM _sl_ctx)); SELECT public.purge_archived_shipment((SELECT ship_archive_id FROM _sl_ctx)); $$,
  '2.9 purge_archived_shipment succeeds on archived shipment with linked AP bill and draft AR line'
);

SELECT ok(
  NOT EXISTS (SELECT 1 FROM public.global_shipments WHERE id = (SELECT ship_archive_id FROM _sl_ctx)),
  '2.10 purge_archived_shipment deletes global_shipments row'
);

-- Switch to postgres momentarily to inspect money_kernel tables directly
RESET ROLE;
SELECT is(
  (SELECT status::text FROM money_kernel.bills WHERE id = (SELECT ship_archive_ap_bill_id FROM _sl_ctx)),
  'voided',
  '2.11 purge_archived_shipment voids linked shipment_cost_ap bill'
);

SELECT ok(
  (SELECT shipment_item_id IS NULL AND global_stock_id IS NULL
   FROM money_kernel.bill_lines
   WHERE bill_id = (SELECT ship_archive_draft_ar_bill_id FROM _sl_ctx)
   LIMIT 1),
  '2.12 purge_archived_shipment detaches draft bill_lines referencing shipment items/stocks'
);

-- ============================================================================
-- Section 3: return_shipment_to_vendor (9 assertions)
-- ============================================================================
SELECT pg_temp.as_owner((SELECT tenant_id FROM _sl_ctx));

SELECT throws_ok(
  $$ SELECT public.return_shipment_to_vendor((SELECT ship_draft_id FROM _sl_ctx), '[]'::jsonb, 'cash_refund') $$,
  'shipment must be received before return',
  '3.1 return_shipment_to_vendor rejects non-received shipment'
);

SELECT throws_ok(
  $$ SELECT public.return_shipment_to_vendor((SELECT ship_return_id FROM _sl_ctx), '[]'::jsonb, 'invalid_outcome') $$,
  'outcome must be cash_refund or store_credit',
  '3.2 return_shipment_to_vendor rejects invalid outcome'
);

-- BUG-HUNT: return_shipment_to_vendor calls public.record_ledger_transaction(p_parent_tenant_id => ...) which does not exist because the first parameter was renamed to p_tenant_id, crashing all cash_refund returns at runtime.
SELECT lives_ok(
  $$
    DO $body$
    DECLARE
      v_res jsonb;
      v_qty int;
    BEGIN
      v_res := public.return_shipment_to_vendor(
        (SELECT ship_return_id FROM _sl_ctx),
        jsonb_build_array(jsonb_build_object(
          'global_stock_id', (SELECT ship_return_stock1_id FROM _sl_ctx),
          'quantity', 3
        )),
        'cash_refund'
      );
      IF (v_res ->> 'amount_bdt')::numeric IS DISTINCT FROM 360 THEN
        RAISE EXCEPTION 'expected amount_bdt 360, got %', v_res ->> 'amount_bdt';
      END IF;
      SELECT quantity INTO v_qty FROM public.global_stocks WHERE id = (SELECT ship_return_stock1_id FROM _sl_ctx);
      IF v_qty IS DISTINCT FROM 7 THEN
        RAISE EXCEPTION 'expected remaining stock 7, got %', v_qty;
      END IF;
    END;
    $body$;
  $$,
  '3.3 [BUG-HUNT] return_shipment_to_vendor cash_refund computes amount_bdt=360, deducts stock 10->7, and posts ledger'
);

-- BUG-HUNT: return_shipment_to_vendor store_credit also calls record_ledger_transaction(p_parent_tenant_id => ...) which does not exist, crashing all store_credit returns at runtime.
SELECT lives_ok(
  $$
    DO $body$
    DECLARE
      v_res jsonb;
    BEGIN
      v_res := public.return_shipment_to_vendor(
        (SELECT ship_return_id FROM _sl_ctx),
        jsonb_build_array(jsonb_build_object(
          'shipment_item_id', (SELECT ship_return_item2_id FROM _sl_ctx),
          'quantity', 2
        )),
        'store_credit'
      );
      IF (v_res ->> 'amount_bdt')::numeric IS DISTINCT FROM 400 THEN
        RAISE EXCEPTION 'expected amount_bdt 400, got %', v_res ->> 'amount_bdt';
      END IF;
    END;
    $body$;
  $$,
  '3.4 [BUG-HUNT] return_shipment_to_vendor store_credit resolves stock via shipment_item_id and computes amount_bdt=400'
);

SELECT throws_ok(
  $$ SELECT public.return_shipment_to_vendor(
       (SELECT ship_return_id FROM _sl_ctx),
       jsonb_build_array(jsonb_build_object(
         'global_stock_id', (SELECT ship_other_tenant_stock_id FROM _sl_ctx),
         'quantity', 1
       )),
       'cash_refund'
     ) $$,
  NULL,
  '3.5 return_shipment_to_vendor rejects cross-tenant global_stock_id'
);

-- BUG-HUNT: return_shipment_to_vendor does not verify that a caller-supplied global_stock_id belongs to p_shipment_id (only tenant_id is checked in post_stock_movement), allowing a return on shipment A to deduct stock from sibling shipment B in the same tenant (currently masked by the record_ledger_transaction parameter bug after post_stock_movement succeeds).
SELECT throws_ok(
  $$ SELECT public.return_shipment_to_vendor(
       (SELECT ship_return_id FROM _sl_ctx),
       jsonb_build_array(jsonb_build_object(
         'global_stock_id', (SELECT ship_other_same_tenant_stock_id FROM _sl_ctx),
         'quantity', 1
       )),
       'cash_refund'
     ) $$,
  'P0001',
  NULL,
  '3.6 [BUG-HUNT] return_shipment_to_vendor rejects global_stock_id belonging to a different shipment in the same tenant'
);

RESET ROLE;
SELECT pg_temp.as_other_tenant((SELECT other_tenant_id FROM _sl_ctx));
SELECT throws_ok(
  $$ SELECT public.return_shipment_to_vendor((SELECT ship_return_id FROM _sl_ctx), '[]'::jsonb, 'cash_refund') $$,
  'not authorized',
  '3.7 return_shipment_to_vendor rejects cross-tenant user'
);

RESET ROLE;
SELECT pg_temp.as_anon();
SELECT throws_ok(
  $$ SELECT public.return_shipment_to_vendor((SELECT ship_return_id FROM _sl_ctx), '[]'::jsonb, 'cash_refund') $$,
  'not authorized',
  '3.8 return_shipment_to_vendor rejects anon'
);

-- ============================================================================
-- Section 4: update_shipment_ap_bill_v2 & void_shipment_ap_bill_v2 (11 assertions)
-- ============================================================================
RESET ROLE;
SELECT pg_temp.as_owner((SELECT tenant_id FROM _sl_ctx));

SELECT is(
  (public.update_shipment_ap_bill_v2(
    (SELECT ship_ap_id FROM _sl_ctx),
    (SELECT ship_ap_draft_bill_id FROM _sl_ctx),
    jsonb_build_object(
      'meta', jsonb_build_object('section_id', (SELECT ship_ap_section_id FROM _sl_ctx)),
      'lines', jsonb_build_array(
        jsonb_build_object('cost_component', 'material', 'amount', 1200, 'description', 'Updated Material'),
        jsonb_build_object('cost_component', 'packaging', 'amount', 300, 'description', 'Box Fee')
      )
    )
  ) -> 'cost_lines' -> 0 ->> 'amount')::numeric,
  1200::numeric,
  '4.1 update_shipment_ap_bill_v2 updates draft AP bill lines and returns cost_lines'
);

SELECT throws_ok(
  $$ SELECT public.update_shipment_ap_bill_v2(
       (SELECT ship_ap_id FROM _sl_ctx),
       (SELECT ship_ap_draft_bill_id FROM _sl_ctx),
       jsonb_build_object('lines', jsonb_build_array(jsonb_build_object('cost_component', 'material', 'amount', 0)))
     ) $$,
  'invalid_arguments: at least one positive amount line required',
  '4.2 update_shipment_ap_bill_v2 rejects non-positive lines'
);

SELECT throws_ok(
  $$ SELECT public.update_shipment_ap_bill_v2(
       (SELECT ship_ap_id FROM _sl_ctx),
       (SELECT ship_ap_issued_bill_id FROM _sl_ctx),
       jsonb_build_object('lines', jsonb_build_array(jsonb_build_object('cost_component', 'freight', 'amount', 600)))
     ) $$,
  'only draft bills can be edited',
  '4.3 update_shipment_ap_bill_v2 rejects editing an issued AP bill'
);

SELECT throws_ok(
  $$ SELECT public.update_shipment_ap_bill_v2(
       (SELECT ship_draft_id FROM _sl_ctx),
       (SELECT ship_ap_draft_bill_id FROM _sl_ctx),
       jsonb_build_object('lines', jsonb_build_array(jsonb_build_object('cost_component', 'material', 'amount', 500)))
     ) $$,
  NULL,
  '4.4 update_shipment_ap_bill_v2 rejects bill not linked to shipment'
);

-- Lock costs and verify update_shipment_ap_bill_v2 rejects
RESET ROLE;
SELECT set_config('app.allow_costs_lock', '1', true);
UPDATE public.global_shipments SET costs_locked = true WHERE id = (SELECT ship_ap_id FROM _sl_ctx);
SELECT set_config('app.allow_costs_lock', '0', true);
SELECT pg_temp.as_owner((SELECT tenant_id FROM _sl_ctx));

SELECT throws_ok(
  $$ SELECT public.update_shipment_ap_bill_v2(
       (SELECT ship_ap_id FROM _sl_ctx),
       (SELECT ship_ap_draft_bill_id FROM _sl_ctx),
       jsonb_build_object('lines', jsonb_build_array(jsonb_build_object('cost_component', 'material', 'amount', 900)))
     ) $$,
  'shipment costs are locked',
  '4.5 update_shipment_ap_bill_v2 rejects update when shipment costs are locked'
);

RESET ROLE;
SELECT set_config('app.allow_costs_lock', '1', true);
UPDATE public.global_shipments SET costs_locked = false WHERE id = (SELECT ship_ap_id FROM _sl_ctx);
SELECT set_config('app.allow_costs_lock', '0', true);
SELECT pg_temp.as_owner((SELECT tenant_id FROM _sl_ctx));

SELECT throws_ok(
  $$ SELECT public.void_shipment_ap_bill_v2((SELECT ship_ap_id FROM _sl_ctx), (SELECT ship_ap_issued_bill_id FROM _sl_ctx)) $$,
  'only draft bills can be permanently deleted',
  '4.6 void_shipment_ap_bill_v2 rejects deleting an issued AP bill'
);

RESET ROLE;
SELECT pg_temp.as_other_tenant((SELECT other_tenant_id FROM _sl_ctx));
SELECT throws_ok(
  $$ SELECT public.update_shipment_ap_bill_v2(
       (SELECT ship_ap_id FROM _sl_ctx),
       (SELECT ship_ap_draft_bill_id FROM _sl_ctx),
       jsonb_build_object('lines', jsonb_build_array(jsonb_build_object('cost_component', 'material', 'amount', 100)))
     ) $$,
  'P0001',
  NULL,
  '4.7 update_shipment_ap_bill_v2 rejects cross-tenant user'
);

RESET ROLE;
SELECT pg_temp.as_viewer((SELECT tenant_id FROM _sl_ctx));
SELECT throws_ok(
  $$ SELECT public.void_shipment_ap_bill_v2((SELECT ship_ap_id FROM _sl_ctx), (SELECT ship_ap_draft_bill_id FROM _sl_ctx)) $$,
  'Permission denied',
  '4.8 void_shipment_ap_bill_v2 rejects unprivileged viewer'
);

RESET ROLE;
SELECT pg_temp.as_anon();
SELECT throws_ok(
  $$ SELECT public.void_shipment_ap_bill_v2((SELECT ship_ap_id FROM _sl_ctx), (SELECT ship_ap_draft_bill_id FROM _sl_ctx)) $$,
  'workspace tenant required (x-selected-tenant-id header)',
  '4.9 void_shipment_ap_bill_v2 rejects anon'
);

RESET ROLE;
SELECT pg_temp.as_owner((SELECT tenant_id FROM _sl_ctx));
SELECT is(
  (public.void_shipment_ap_bill_v2((SELECT ship_ap_id FROM _sl_ctx), (SELECT ship_ap_draft_bill_id FROM _sl_ctx)) ->> 'status'),
  'deleted',
  '4.10 void_shipment_ap_bill_v2 permanently deletes draft AP bill'
);

RESET ROLE;
SELECT ok(
  NOT EXISTS (SELECT 1 FROM money_kernel.bills WHERE id = (SELECT ship_ap_draft_bill_id FROM _sl_ctx)),
  '4.11 void_shipment_ap_bill_v2 removes draft bill row from money_kernel.bills'
);

-- ============================================================================
-- Section 5: apply_global_shipment_weight_balance (9 assertions)
-- ============================================================================
SELECT pg_temp.as_owner((SELECT tenant_id FROM _sl_ctx));

SELECT throws_ok(
  $$ SELECT public.apply_global_shipment_weight_balance((SELECT ship_weight_id FROM _sl_ctx), '[]'::jsonb) $$,
  'At least one package weight adjustment is required.',
  '5.1 apply_global_shipment_weight_balance rejects empty adjustments array'
);

SELECT throws_ok(
  $$ SELECT public.apply_global_shipment_weight_balance(
       (SELECT ship_weight_id FROM _sl_ctx),
       jsonb_build_array(jsonb_build_object('item_id', (SELECT ship_weight_item1_id FROM _sl_ctx), 'package_weight', 80))
     ) $$,
  'Cargo Invoice Weight must be saved before applying weight balance.',
  '5.2 apply_global_shipment_weight_balance rejects when received_weight <= 0'
);

-- Set received_weight = 10.00 kg
RESET ROLE;
UPDATE public.global_shipments SET received_weight = 10.00 WHERE id = (SELECT ship_weight_id FROM _sl_ctx);
SELECT pg_temp.as_owner((SELECT tenant_id FROM _sl_ctx));

SELECT throws_ok(
  $$ SELECT public.apply_global_shipment_weight_balance(
       (SELECT ship_weight_id FROM _sl_ctx),
       jsonb_build_array(jsonb_build_object('item_id', (SELECT ship_ref_item_id FROM _sl_ctx), 'package_weight', 80))
     ) $$,
  'One or more adjustment rows do not belong to this shipment.',
  '5.3 apply_global_shipment_weight_balance rejects item_id from another shipment'
);

-- Happy path: item1 (10 * (400 + 100) = 5000g), item2 (5 * (600 + 200) = 4000g) => estimated_kg = 9.0, actual_kg = 10.0, delta_kg = 1.0
SELECT is(
  (public.apply_global_shipment_weight_balance(
    (SELECT ship_weight_id FROM _sl_ctx),
    jsonb_build_array(
      jsonb_build_object('item_id', (SELECT ship_weight_item1_id FROM _sl_ctx), 'package_weight', 100),
      jsonb_build_object('item_id', (SELECT ship_weight_item2_id FROM _sl_ctx), 'package_weight', 200)
    )
  ) ->> 'delta_kg')::numeric,
  1.0::numeric,
  '5.4 apply_global_shipment_weight_balance updates package weights and computes estimated_kg/actual_kg/delta_kg'
);

-- Locked costs check
RESET ROLE;
SELECT set_config('app.allow_costs_lock', '1', true);
UPDATE public.global_shipments SET costs_locked = true WHERE id = (SELECT ship_weight_id FROM _sl_ctx);
SELECT set_config('app.allow_costs_lock', '0', true);
SELECT pg_temp.as_owner((SELECT tenant_id FROM _sl_ctx));

SELECT throws_ok(
  $$ SELECT public.apply_global_shipment_weight_balance(
       (SELECT ship_weight_id FROM _sl_ctx),
       jsonb_build_array(jsonb_build_object('item_id', (SELECT ship_weight_item1_id FROM _sl_ctx), 'package_weight', 120))
     ) $$,
  'shipment costs are locked',
  '5.5 apply_global_shipment_weight_balance rejects when shipment costs are locked'
);

RESET ROLE;
SELECT set_config('app.allow_costs_lock', '1', true);
UPDATE public.global_shipments SET costs_locked = false WHERE id = (SELECT ship_weight_id FROM _sl_ctx);
SELECT set_config('app.allow_costs_lock', '0', true);
SELECT pg_temp.as_owner((SELECT tenant_id FROM _sl_ctx));

-- BUG-HUNT: apply_global_shipment_weight_balance and global_shipment_items lack a non-negative check on package_weight, allowing negative package_weight values to corrupt landed cost allocation.
SELECT throws_ok(
  $$ SELECT public.apply_global_shipment_weight_balance(
       (SELECT ship_weight_id FROM _sl_ctx),
       jsonb_build_array(jsonb_build_object('item_id', (SELECT ship_weight_item1_id FROM _sl_ctx), 'package_weight', -50))
     ) $$,
  NULL,
  '5.6 [BUG-HUNT] apply_global_shipment_weight_balance rejects negative package_weight'
);

-- BUG-HUNT: apply_global_shipment_weight_balance is SECURITY INVOKER with no explicit permission check; an unprivileged viewer who can SELECT global_shipments silently updates 0 rows under RLS and still invokes SECURITY DEFINER stamp_global_shipment_landed_costs without raising an error.
RESET ROLE;
SELECT pg_temp.as_viewer((SELECT tenant_id FROM _sl_ctx));
SELECT throws_ok(
  $$ SELECT public.apply_global_shipment_weight_balance(
       (SELECT ship_weight_id FROM _sl_ctx),
       jsonb_build_array(jsonb_build_object('item_id', (SELECT ship_weight_item1_id FROM _sl_ctx), 'package_weight', 150))
     ) $$,
  NULL,
  '5.7 [BUG-HUNT] apply_global_shipment_weight_balance rejects unprivileged viewer instead of silent no-op'
);

RESET ROLE;
SELECT pg_temp.as_other_tenant((SELECT other_tenant_id FROM _sl_ctx));
SELECT throws_ok(
  $$ SELECT public.apply_global_shipment_weight_balance(
       (SELECT ship_weight_id FROM _sl_ctx),
       jsonb_build_array(jsonb_build_object('item_id', (SELECT ship_weight_item1_id FROM _sl_ctx), 'package_weight', 150))
     ) $$,
  'Shipment not found.',
  '5.8 apply_global_shipment_weight_balance blocks cross-tenant user via RLS'
);

RESET ROLE;
SELECT pg_temp.as_anon();
SELECT throws_ok(
  $$ SELECT public.apply_global_shipment_weight_balance(
       (SELECT ship_weight_id FROM _sl_ctx),
       jsonb_build_array(jsonb_build_object('item_id', (SELECT ship_weight_item1_id FROM _sl_ctx), 'package_weight', 150))
     ) $$,
  'Shipment not found.',
  '5.9 apply_global_shipment_weight_balance blocks anon via RLS'
);

-- ============================================================================
-- Section 6: check_shipment_bill_references (4 assertions)
-- ============================================================================
RESET ROLE;
SELECT pg_temp.as_owner((SELECT tenant_id FROM _sl_ctx));

SELECT is(
  public.check_shipment_bill_references((SELECT ship_ref_id FROM _sl_ctx)),
  ARRAY[(SELECT ship_ref_active_invoice_no FROM _sl_ctx)]::text[],
  '6.1 check_shipment_bill_references returns non-voided invoice_no and excludes voided bills'
);

SELECT is(
  public.check_shipment_bill_references((SELECT ship_draft_id FROM _sl_ctx)),
  ARRAY[]::text[],
  '6.2 check_shipment_bill_references returns empty array when no bills reference shipment'
);

-- BUG-HUNT: check_shipment_bill_references is SECURITY DEFINER with GRANT EXECUTE to authenticated/anon and ZERO tenant authorization check, leaking invoice numbers cross-tenant.
RESET ROLE;
SELECT pg_temp.as_other_tenant((SELECT other_tenant_id FROM _sl_ctx));
SELECT throws_ok(
  $$ SELECT public.check_shipment_bill_references((SELECT ship_ref_id FROM _sl_ctx)) $$,
  NULL,
  '6.3 [BUG-HUNT] check_shipment_bill_references denies cross-tenant access'
);

-- BUG-HUNT: check_shipment_bill_references is SECURITY DEFINER with GRANT EXECUTE to anon and ZERO auth check, leaking invoice numbers to unauthenticated callers.
RESET ROLE;
SELECT pg_temp.as_anon();
SELECT throws_ok(
  $$ SELECT public.check_shipment_bill_references((SELECT ship_ref_id FROM _sl_ctx)) $$,
  NULL,
  '6.4 [BUG-HUNT] check_shipment_bill_references denies anon access'
);

-- ============================================================================
-- Section 7: Shipment Progress Flows, Stages, and Tags RPCs (16 assertions)
-- ============================================================================
RESET ROLE;
SELECT pg_temp.as_owner((SELECT tenant_id FROM _sl_ctx));

-- 7.1 ensure_shipment_progress_tags is idempotent and seeds 5 default tags
SELECT is(
  (SELECT count(*)::int FROM public.ensure_shipment_progress_tags((SELECT tenant_id FROM _sl_ctx))),
  5,
  '7.1 ensure_shipment_progress_tags seeds 5 default shipment_progress tags'
);

-- 7.2 Create, update, duplicate-guard, and reorder custom progress tags
DO $$
DECLARE
  v_t1 public.tags;
  v_t2 public.tags;
BEGIN
  v_t1 := public.create_shipment_progress_tag((SELECT tenant_id FROM _sl_ctx), 'Port Inspection', '#0ea5e9', NULL);
  v_t2 := public.create_shipment_progress_tag((SELECT tenant_id FROM _sl_ctx), 'Ready For Delivery', '#22c55e', NULL);
  PERFORM public.update_shipment_progress_tag(v_t1.id, 'Port Checked', '#3b82f6', NULL);
  PERFORM public.reorder_shipment_progress_tags((SELECT tenant_id FROM _sl_ctx), ARRAY[v_t2.id, v_t1.id]);
  UPDATE _sl_ctx SET custom_tag1_id = v_t1.id, custom_tag2_id = v_t2.id;
END;
$$;

SELECT is(
  (SELECT name || '|' || sort_order::text FROM public.tags WHERE id = (SELECT custom_tag1_id FROM _sl_ctx)),
  'Port Checked|2',
  '7.2 create/update/reorder_shipment_progress_tags updates name and sort_order'
);

SELECT throws_ok(
  $$ SELECT public.create_shipment_progress_tag((SELECT tenant_id FROM _sl_ctx), 'Port Checked', '#000000', NULL) $$,
  'a progress tag with this name already exists',
  '7.3 create_shipment_progress_tag rejects duplicate slug in same tenant'
);

-- BUG-HUNT: reorder_shipment_progress_tags lacks the empty/null array guard that reorder_shipment_progress_flow_stages has, raising 22004 (upper bound of FOR loop cannot be null) on empty array.
SELECT lives_ok(
  $$ SELECT public.reorder_shipment_progress_tags((SELECT tenant_id FROM _sl_ctx), ARRAY[]::bigint[]) $$,
  '7.4 [BUG-HUNT] reorder_shipment_progress_tags handles empty array gracefully'
);

-- 7.5 Create flows, stages, default switching, and reordering
DO $$
DECLARE
  v_f1 public.shipment_progress_flows;
  v_f2 public.shipment_progress_flows;
  v_fa public.shipment_progress_flows;
  v_s1 record;
  v_s2 record;
  v_sa record;
  v_f2s1 record;
BEGIN
  v_f1 := public.create_shipment_progress_flow((SELECT tenant_id FROM _sl_ctx), 'Air Express');
  v_f2 := public.create_shipment_progress_flow((SELECT tenant_id FROM _sl_ctx), 'Sea Freight');
  v_fa := public.create_shipment_progress_flow((SELECT tenant_id FROM _sl_ctx), 'Retired Flow');

  SELECT * INTO v_s1 FROM public.create_shipment_progress_flow_stage(v_f1.id, 'Air Origin', '#111111', NULL);
  SELECT * INTO v_s2 FROM public.create_shipment_progress_flow_stage(v_f1.id, 'Air Dest', '#222222', NULL);
  SELECT * INTO v_sa FROM public.create_shipment_progress_flow_stage(v_f1.id, 'Air Archived Stage', '#333333', NULL);
  SELECT * INTO v_f2s1 FROM public.create_shipment_progress_flow_stage(v_f2.id, 'Sea Port', '#444444', NULL);

  PERFORM public.reorder_shipment_progress_flow_stages(v_f1.id, ARRAY[v_s2.flow_stage_id, v_s1.flow_stage_id]);
  PERFORM public.update_shipment_progress_flow(v_f2.id, 'Sea Cargo');
  PERFORM public.set_default_shipment_progress_flow(v_f2.id);
  PERFORM public.archive_shipment_progress_flow(v_fa.id, true);
  PERFORM public.archive_shipment_progress_flow_stage(v_sa.flow_stage_id, true);

  UPDATE _sl_ctx SET
    flow1_id = v_f1.id,
    flow2_id = v_f2.id,
    flow_archived_id = v_fa.id,
    stage1_id = v_s1.flow_stage_id,
    stage1_tag_id = v_s1.tag_id,
    stage2_id = v_s2.flow_stage_id,
    stage2_tag_id = v_s2.tag_id,
    stage_archived_id = v_sa.flow_stage_id,
    stage_archived_tag_id = v_sa.tag_id,
    flow2_stage1_tag_id = v_f2s1.tag_id;
END;
$$;

SELECT is(
  (SELECT name || '|' || is_default::text FROM public.list_shipment_progress_flows((SELECT tenant_id FROM _sl_ctx), false) WHERE id = (SELECT flow2_id FROM _sl_ctx)),
  'Sea Cargo|true',
  '7.5 update_shipment_progress_flow, set_default_shipment_progress_flow, and list_shipment_progress_flows work together'
);

SELECT is(
  (SELECT array_agg(tag_id ORDER BY sort_order) FROM public.list_shipment_progress_flow_stages((SELECT flow1_id FROM _sl_ctx), false)),
  ARRAY[(SELECT stage2_tag_id FROM _sl_ctx), (SELECT stage1_tag_id FROM _sl_ctx)],
  '7.6 reorder_shipment_progress_flow_stages swaps order and list_shipment_progress_flow_stages excludes archived stages'
);

-- Assign flow1 & stage1 to ship_draft_id, verify archive guards while in use
SELECT lives_ok(
  $$
    SELECT public.set_shipment_progress_flow((SELECT ship_draft_id FROM _sl_ctx), (SELECT flow1_id FROM _sl_ctx));
    SELECT public.set_shipment_progress_stage((SELECT ship_draft_id FROM _sl_ctx), (SELECT stage1_tag_id FROM _sl_ctx));
  $$,
  '7.7 set_shipment_progress_flow and set_shipment_progress_stage assign valid flow and stage'
);

SELECT throws_ok(
  $$ SELECT public.archive_shipment_progress_flow((SELECT flow1_id FROM _sl_ctx), true) $$,
  'flow is in use by one or more shipments and cannot be archived',
  '7.8 archive_shipment_progress_flow blocks archiving flow currently assigned to a shipment'
);

SELECT throws_ok(
  $$ SELECT public.archive_shipment_progress_flow_stage((SELECT stage1_id FROM _sl_ctx), true) $$,
  'stage is in use by one or more shipments and cannot be archived',
  '7.9 archive_shipment_progress_flow_stage blocks archiving stage tag currently assigned to a shipment'
);

SELECT throws_ok(
  $$ SELECT public.set_shipment_progress_stage((SELECT ship_draft_id FROM _sl_ctx), (SELECT flow2_stage1_tag_id FROM _sl_ctx)) $$,
  'tag does not belong to shipment flow',
  '7.10 set_shipment_progress_stage rejects tag from a different flow'
);

-- BUG-HUNT: set_shipment_progress_stage does not check tags.is_active, allowing an archived stage tag to be assigned to a shipment.
SELECT throws_ok(
  $$ SELECT public.set_shipment_progress_stage((SELECT ship_draft_id FROM _sl_ctx), (SELECT stage_archived_tag_id FROM _sl_ctx)) $$,
  NULL,
  '7.11 [BUG-HUNT] set_shipment_progress_stage rejects archived stage tag'
);

-- BUG-HUNT: set_shipment_progress_flow does not check shipment_progress_flows.is_active, allowing an archived flow to be assigned to a shipment.
SELECT throws_ok(
  $$ SELECT public.set_shipment_progress_flow((SELECT ship_draft_id FROM _sl_ctx), (SELECT flow_archived_id FROM _sl_ctx)) $$,
  NULL,
  '7.12 [BUG-HUNT] set_shipment_progress_flow rejects archived flow'
);

-- Cross-tenant flow mismatch, flow switching resets tag, and clearing stage via set_global_shipment_progress_tag
SELECT throws_ok(
  $$ SELECT public.set_shipment_progress_flow((SELECT ship_draft_id FROM _sl_ctx), (SELECT other_flow_id FROM _sl_ctx)) $$,
  'flow tenant mismatch',
  '7.13 set_shipment_progress_flow rejects flow from another tenant'
);

-- Re-anchor shipment to flow1 + stage1 so 7.14 is isolated from BUG-HUNT 7.11/7.12 state mutations
SELECT public.set_shipment_progress_flow((SELECT ship_draft_id FROM _sl_ctx), (SELECT flow1_id FROM _sl_ctx));
SELECT public.set_shipment_progress_stage((SELECT ship_draft_id FROM _sl_ctx), (SELECT stage1_tag_id FROM _sl_ctx));
SELECT public.set_shipment_progress_flow((SELECT ship_draft_id FROM _sl_ctx), (SELECT flow2_id FROM _sl_ctx));

SELECT is(
  (SELECT progress_tag_id FROM public.global_shipments WHERE id = (SELECT ship_draft_id FROM _sl_ctx)),
  (SELECT flow2_stage1_tag_id FROM _sl_ctx),
  '7.14 set_shipment_progress_flow resets progress_tag_id to first active stage of new flow'
);

SELECT is(
  (public.set_global_shipment_progress_tag((SELECT ship_draft_id FROM _sl_ctx), NULL) ->> 'progress_tag'),
  NULL,
  '7.15 set_global_shipment_progress_tag(NULL) clears progress_tag_id'
);

-- Cross-tenant & anon rejection on progress flow/stage RPCs
RESET ROLE;
SELECT pg_temp.as_other_tenant((SELECT other_tenant_id FROM _sl_ctx));
SELECT throws_ok(
  $$ SELECT public.list_shipment_progress_flows((SELECT tenant_id FROM _sl_ctx), false) $$,
  'not authorized',
  '7.16 list_shipment_progress_flows rejects cross-tenant user'
);

RESET ROLE;
SELECT pg_temp.as_anon();
SELECT throws_ok(
  $$ SELECT public.ensure_shipment_progress_tags((SELECT tenant_id FROM _sl_ctx)) $$,
  'not authorized',
  '7.17 ensure_shipment_progress_tags rejects anon'
);

RESET ROLE;
SELECT * FROM finish();
ROLLBACK;
