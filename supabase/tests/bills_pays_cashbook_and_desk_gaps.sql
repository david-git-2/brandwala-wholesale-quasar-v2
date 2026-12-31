BEGIN;
SELECT plan(39);

-- =========================================================================
-- Section 1: Legacy cashbook_point RPCs remain dropped (20261219233000)
-- =========================================================================
SELECT ok(
  to_regprocedure('public.transfer_cashbook_point(bigint,bigint,bigint,text,numeric,text)') IS NULL,
  'legacy transfer_cashbook_point RPC is dropped'
);
SELECT ok(
  to_regprocedure('public.delete_cashbook_point_for_staff(bigint,bigint)') IS NULL,
  'legacy delete_cashbook_point_for_staff RPC is dropped'
);
SELECT ok(
  to_regprocedure('public.sync_cashbook_point_pots_for_staff(bigint,bigint,text[])') IS NULL,
  'legacy sync_cashbook_point_pots_for_staff RPC is dropped'
);
SELECT ok(
  to_regprocedure('public.list_cashbook_point_pots_for_staff(bigint,bigint[])') IS NULL,
  'legacy list_cashbook_point_pots_for_staff RPC is dropped'
);

CREATE TEMP TABLE _bp_gaps_ctx (
  tenant_id bigint,
  other_tenant_id bigint,
  tenant_profile_id bigint,
  customer_profile_id bigint,
  vendor_profile_id bigint,
  point_id bigint,
  pot_id bigint,
  main_loc_id bigint,
  loc_hard_del_id bigint,
  loc_soft_del_id bigint,
  loc_open_bundle_id bigint,
  draft_bill_id bigint,
  draft_line1_id bigint,
  draft_line2_id bigint,
  ar_bill_id bigint,
  ap_bill_id bigint,
  draft_ship_ap_bill_id bigint,
  shipment_id bigint,
  brand_id bigint,
  term_id bigint,
  other_brand_term_id bigint
);

DO $$
DECLARE
  v_ctx jsonb;
  v_tenant bigint;
  v_other_tenant bigint;
  v_self bigint;
  v_cust bigint;
  v_vendor_id bigint;
  v_vendor bigint;
  v_point bigint;
  v_pot bigint;
  v_main_loc_id bigint;
  v_loc_hard_id bigint;
  v_loc_soft_id bigint;
  v_loc_open_id bigint;
  v_soft_bundle_id bigint;
  v_draft_bill_id bigint;
  v_line1_id bigint;
  v_line2_id bigint;
  v_ar_bill_id bigint;
  v_ap_bill_id bigint;
  v_draft_ship_ap_id bigint;
  v_shipment_id bigint;
  v_brand_id bigint;
  v_brand2_id bigint;
  v_term_id bigint;
  v_other_term_id bigint;
  v_cashbook_id bigint;
BEGIN
  v_ctx := public._test_money_kernel_bootstrap();
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  v_self := (v_ctx ->> 'tenant_profile_id')::bigint;
  v_cust := (v_ctx ->> 'customer_profile_id')::bigint;
  v_point := (v_ctx ->> 'cashbook_point_id')::bigint;
  v_pot := (v_ctx ->> 'cashbook_point_pot_id')::bigint;

  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant);

  -- Second tenant for isolation checks
  ALTER TABLE public.tenants DISABLE TRIGGER USER;
  INSERT INTO public.tenants (name, slug, is_active, parent_id)
  VALUES ('pgTAP BP Other', 'pgtap-bp-other-' || substr(md5(random()::text), 1, 8), true, NULL)
  RETURNING id INTO v_other_tenant;
  ALTER TABLE public.tenants ENABLE TRIGGER USER;

  -- Provision main location & cashbook for tenant
  PERFORM public.fn_provision_kernel_cashbook_currency(v_tenant, v_self, 'BDT', 'main', 1);
  SELECT cl.id, cl.cashbook_id INTO v_main_loc_id, v_cashbook_id
  FROM money_kernel.cash_locations cl
  JOIN money_kernel.cashbooks cb ON cb.id = cl.cashbook_id
  WHERE cl.tenant_id = v_tenant
    AND cb.profile_id = v_self
    AND lower(cl.location_code) = 'main'
  LIMIT 1;

  -- Location 1: no bundles (for update + hard delete)
  v_loc_hard_id := (public.rpc_create_cash_location(v_tenant, v_self, 'Vault A', 'vault_a', 'BDT') ->> 'id')::bigint;

  -- Location 2: only closed bundle (for soft delete)
  v_loc_soft_id := (public.rpc_create_cash_location(v_tenant, v_self, 'Vault Soft', 'vault_soft', 'BDT') ->> 'id')::bigint;
  INSERT INTO money_kernel.cash_bundles (tenant_id, cash_location_id, currency_code, amount, books_rate, closed_at)
  VALUES (v_tenant, v_loc_soft_id, 'BDT', 0, 1, now())
  RETURNING id INTO v_soft_bundle_id;

  -- Location 3: has open bundle (delete must reject)
  v_loc_open_id := (public.rpc_create_cash_location(v_tenant, v_self, 'Vault Open', 'vault_open', 'BDT') ->> 'id')::bigint;
  INSERT INTO money_kernel.cash_bundles (tenant_id, cash_location_id, currency_code, amount, books_rate, closed_at)
  VALUES (v_tenant, v_loc_open_id, 'BDT', 0, 1, NULL);

  -- Insert a cashbook_entries row for list_cashbook_ledger_for_staff
  INSERT INTO public.cashbook_entries (
    tenant_id, operating_tenant_id, entity_type, entity_id, type, amount, currency_code,
    exchange_rate, base_amount, balance_after, source_type, source_id,
    metadata, cashbook_point_id
  )
  VALUES (
    v_tenant, v_tenant, 'tenant', v_tenant, 'credit', 500, 'BDT',
    1, 500, 500, 'manual_topup', 'TOPUP-GAP-1',
    jsonb_build_object('note', 'pgtap ledger search needle'), v_main_loc_id
  );

  -- Draft AR bill with 2 lines for rpc_update_draft_bill_discounts (300 + 200 = 500)
  v_draft_bill_id := (public.rpc_create_bill(jsonb_build_object(
    'tenant_id', v_tenant,
    'kind', 'sales_invoice_wholesale',
    'currency_code', 'BDT',
    'from_profile_id', v_self,
    'to_profile_id', v_cust,
    'counterparty_profile_id', v_cust,
    'auto_issue', false,
    'invoice_date', '2026-05-01',
    'due_date', '2026-05-15',
    'meta', jsonb_build_object('subtotal_amount', 500),
    'lines', jsonb_build_array(
      jsonb_build_object('item_kind', 'product', 'description', 'Line 1', 'quantity', 3, 'unit_price', 100, 'line_total', 300),
      jsonb_build_object('item_kind', 'product', 'description', 'Line 2', 'quantity', 2, 'unit_price', 100, 'line_total', 200)
    )
  )) ->> 'bill_id')::bigint;

  SELECT id INTO v_line1_id FROM money_kernel.bill_lines WHERE bill_id = v_draft_bill_id ORDER BY id ASC LIMIT 1;
  SELECT id INTO v_line2_id FROM money_kernel.bill_lines WHERE bill_id = v_draft_bill_id ORDER BY id DESC LIMIT 1;

  -- Issued AR bill (due 1200) for dates/print/unpaid summary/write-offs
  v_ar_bill_id := public._test_issue_ar_bill(v_tenant, v_cust, 1200, 'AR-GAP-1');

  -- Vendor + Shipment + Issued/Draft Shipment AP bills
  INSERT INTO public.markets (code, name, is_active, is_system, region)
  VALUES ('BD', 'Bangladesh', true, false, 'Asia')
  ON CONFLICT (code) DO NOTHING;

  INSERT INTO public.vendors (tenant_id, name, code, market_code, is_default)
  VALUES (v_tenant, 'pgTAP Ship Vendor', 'PGTAPSV', 'BD', false)
  RETURNING id INTO v_vendor_id;

  v_vendor := public.upsert_profile_for_party(
    v_tenant, 'vendor'::public.profile_party_type, v_vendor_id,
    'pgTAP Ship Vendor', NULL, NULL, '+880', NULL, false, NULL, true, NULL
  );

  INSERT INTO public.global_shipments (tenant_id, name, status)
  VALUES (v_tenant, 'pgTAP Ship Gaps', 'in_transit')
  RETURNING id INTO v_shipment_id;

  v_ap_bill_id := (public.rpc_create_bill(jsonb_build_object(
    'tenant_id', v_tenant,
    'kind', 'shipment_cost_ap',
    'currency_code', 'BDT',
    'from_profile_id', v_self,
    'to_profile_id', v_vendor,
    'counterparty_profile_id', v_vendor,
    'auto_issue', true,
    'meta', jsonb_build_object('subtotal_amount', 700, 'shipment_id', v_shipment_id, 'ap_kind', 'freight'),
    'lines', jsonb_build_array(
      jsonb_build_object('item_kind', 'charge', 'description', 'Freight', 'quantity', 1, 'unit_price', 700, 'line_total', 700, 'shipment_id', v_shipment_id)
    )
  )) ->> 'bill_id')::bigint;

  v_draft_ship_ap_id := (public.rpc_create_bill(jsonb_build_object(
    'tenant_id', v_tenant,
    'kind', 'shipment_cost_ap',
    'currency_code', 'BDT',
    'from_profile_id', v_self,
    'to_profile_id', v_vendor,
    'counterparty_profile_id', v_vendor,
    'auto_issue', false,
    'meta', jsonb_build_object('subtotal_amount', 250, 'shipment_id', v_shipment_id, 'ap_kind', 'freight'),
    'lines', jsonb_build_array(
      jsonb_build_object('item_kind', 'charge', 'description', 'Draft Freight', 'quantity', 1, 'unit_price', 250, 'line_total', 250, 'shipment_id', v_shipment_id)
    )
  )) ->> 'bill_id')::bigint;

  -- Fund tenant till pot for shipment AP payouts
  PERFORM public.rpc_deposit(v_tenant, v_self, 2000.00, 'BDT', v_pot, '{}'::jsonb, 'bp-gaps-fund');
  PERFORM money_kernel.flush_deferred_pays();

  -- Invoice brands & terms for patch_bill_print_from_desk
  INSERT INTO public.invoice_brands (tenant_id, name, address)
  VALUES (v_tenant, 'Brand Alpha', 'Dhaka')
  RETURNING id INTO v_brand_id;

  INSERT INTO public.invoice_brands (tenant_id, name, address)
  VALUES (v_tenant, 'Brand Beta', 'Chattogram')
  RETURNING id INTO v_brand2_id;

  INSERT INTO public.bill_brand_terms (tenant_id, invoice_brand_id, title, body_html)
  VALUES (v_tenant, v_brand_id, 'Net 15', '<p>Pay within 15 days</p>')
  RETURNING id INTO v_term_id;

  INSERT INTO public.bill_brand_terms (tenant_id, invoice_brand_id, title, body_html)
  VALUES (v_tenant, v_brand2_id, 'Beta Term', '<p>Beta only</p>')
  RETURNING id INTO v_other_term_id;

  INSERT INTO _bp_gaps_ctx VALUES (
    v_tenant, v_other_tenant, v_self, v_cust, v_vendor,
    v_point, v_pot, v_main_loc_id, v_loc_hard_id, v_loc_soft_id, v_loc_open_id,
    v_draft_bill_id, v_line1_id, v_line2_id, v_ar_bill_id, v_ap_bill_id,
    v_draft_ship_ap_id, v_shipment_id, v_brand_id, v_term_id, v_other_term_id
  );
END $$;

-- =========================================================================
-- Section 2: rpc_update_cash_location & rpc_delete_cash_location
-- =========================================================================
SELECT is(
  (public.rpc_update_cash_location(
    (SELECT tenant_id FROM _bp_gaps_ctx),
    (SELECT loc_hard_del_id FROM _bp_gaps_ctx),
    'Vault Alpha Renamed',
    'usd'
  ) ->> 'default_currency_code'),
  'USD',
  'rpc_update_cash_location normalizes default_currency_code to uppercase and updates name'
);

SELECT throws_ok(
  format(
    'SELECT public.rpc_update_cash_location(%s, %s, ''   '', ''BDT'')',
    (SELECT tenant_id FROM _bp_gaps_ctx),
    (SELECT loc_hard_del_id FROM _bp_gaps_ctx)
  ),
  'P0001',
  'invalid_arguments: location name is required',
  'rpc_update_cash_location rejects blank name'
);

SELECT throws_ok(
  format(
    'SELECT public.rpc_update_cash_location(%s, %s, ''Bad Currency'', ''ZZZ'')',
    (SELECT tenant_id FROM _bp_gaps_ctx),
    (SELECT loc_hard_del_id FROM _bp_gaps_ctx)
  ),
  '23503',
  NULL,
  'rpc_update_cash_location rejects unknown currency code via FK constraint'
);

SELECT throws_ok(
  format(
    'SELECT public.rpc_delete_cash_location(%s, %s)',
    (SELECT tenant_id FROM _bp_gaps_ctx),
    (SELECT main_loc_id FROM _bp_gaps_ctx)
  ),
  'P0001',
  'Cannot delete the Main location.',
  'rpc_delete_cash_location rejects deleting the main location'
);

SELECT throws_ok(
  format(
    'SELECT public.rpc_delete_cash_location(%s, %s)',
    (SELECT tenant_id FROM _bp_gaps_ctx),
    (SELECT loc_open_bundle_id FROM _bp_gaps_ctx)
  ),
  'P0001',
  'Remove all bundles before deleting this location.',
  'rpc_delete_cash_location rejects deleting a location with an open bundle'
);

SELECT is(
  (public.rpc_delete_cash_location(
    (SELECT tenant_id FROM _bp_gaps_ctx),
    (SELECT loc_hard_del_id FROM _bp_gaps_ctx)
  ) ->> 'deleted')::boolean,
  true,
  'rpc_delete_cash_location succeeds on location with no bundles'
);

SELECT is(
  (SELECT count(*) FROM money_kernel.cash_locations WHERE id = (SELECT loc_hard_del_id FROM _bp_gaps_ctx)),
  0::bigint,
  'rpc_delete_cash_location hard-deletes location when no bundles exist'
);

SELECT is(
  (public.rpc_delete_cash_location(
    (SELECT tenant_id FROM _bp_gaps_ctx),
    (SELECT loc_soft_del_id FROM _bp_gaps_ctx)
  ) ->> 'deleted')::boolean,
  true,
  'rpc_delete_cash_location succeeds on location with only closed bundles'
);

SELECT is(
  (SELECT is_active FROM money_kernel.cash_locations WHERE id = (SELECT loc_soft_del_id FROM _bp_gaps_ctx)),
  false,
  'rpc_delete_cash_location soft-deletes (is_active = false) when closed bundles exist'
);

-- =========================================================================
-- Section 3: list_cashbook_ledger_for_staff
-- =========================================================================
SELECT is(
  (SELECT count(*) FROM public.list_cashbook_ledger_for_staff(
    (SELECT tenant_id FROM _bp_gaps_ctx), 'tenant', (SELECT tenant_id FROM _bp_gaps_ctx), 'needle', NULL, 10, 0
  )),
  1::bigint,
  'list_cashbook_ledger_for_staff finds matching tenant ledger entry by metadata note search'
);

SELECT is(
  (SELECT count(*) FROM public.list_cashbook_ledger_for_staff(
    (SELECT other_tenant_id FROM _bp_gaps_ctx), 'tenant', (SELECT other_tenant_id FROM _bp_gaps_ctx), NULL, NULL, 10, 0
  )),
  0::bigint,
  'list_cashbook_ledger_for_staff returns empty set for unauthorized tenant'
);

-- =========================================================================
-- Section 4: rpc_update_draft_bill_discounts
-- =========================================================================
-- Line 1: 300 - 50 = 250; Line 2: 200; subtotal = 450; bill discount = 25 -> total/due = 425
SELECT is(
  (public.rpc_update_draft_bill_discounts(
    (SELECT tenant_id FROM _bp_gaps_ctx),
    (SELECT draft_bill_id FROM _bp_gaps_ctx),
    25,
    jsonb_build_array(
      jsonb_build_object('line_id', (SELECT draft_line1_id FROM _bp_gaps_ctx), 'line_discount_amount', 50)
    )
  ) ->> 'total_amount')::numeric,
  425::numeric,
  'rpc_update_draft_bill_discounts applies line + bill discounts and recomputes total_amount'
);

SELECT is(
  (SELECT due_amount FROM money_kernel.bills WHERE id = (SELECT draft_bill_id FROM _bp_gaps_ctx)),
  425::numeric,
  'rpc_update_draft_bill_discounts updates due_amount on draft bill'
);

SELECT throws_ok(
  format(
    'SELECT public.rpc_update_draft_bill_discounts(%s, %s, 10, ''{"not":"an_array"}''::jsonb)',
    (SELECT tenant_id FROM _bp_gaps_ctx),
    (SELECT draft_bill_id FROM _bp_gaps_ctx)
  ),
  'P0001',
  'invalid_arguments: p_line_discounts must be a jsonb array',
  'rpc_update_draft_bill_discounts rejects non-array p_line_discounts'
);

SELECT throws_ok(
  format(
    'SELECT public.rpc_update_draft_bill_discounts(%s, %s, 10, NULL)',
    (SELECT tenant_id FROM _bp_gaps_ctx),
    (SELECT ar_bill_id FROM _bp_gaps_ctx)
  ),
  'P0001',
  NULL,
  'rpc_update_draft_bill_discounts rejects issued (non-draft) bill'
);

-- =========================================================================
-- Section 5: patch_bill_dates_from_desk
-- =========================================================================
SELECT is(
  (public.patch_bill_dates_from_desk(
    (SELECT tenant_id FROM _bp_gaps_ctx),
    (SELECT draft_bill_id FROM _bp_gaps_ctx),
    DATE '2026-05-03',
    DATE '2026-05-30',
    false
  )).due_date,
  DATE '2026-05-15',
  'patch_bill_dates_from_desk preserves due_date when p_touch_due_date = false'
);

SELECT is(
  (public.patch_bill_dates_from_desk(
    (SELECT tenant_id FROM _bp_gaps_ctx),
    (SELECT draft_bill_id FROM _bp_gaps_ctx),
    DATE '2026-05-04',
    NULL,
    true
  )).due_date,
  NULL::date,
  'patch_bill_dates_from_desk clears due_date when p_touch_due_date = true and p_due_date IS NULL'
);

SELECT throws_ok(
  format(
    'SELECT public.patch_bill_dates_from_desk(%s, %s, NULL)',
    (SELECT tenant_id FROM _bp_gaps_ctx),
    (SELECT draft_bill_id FROM _bp_gaps_ctx)
  ),
  'P0001',
  'invoice_date is required',
  'patch_bill_dates_from_desk rejects null invoice_date'
);

-- =========================================================================
-- Section 6: patch_bill_print_from_desk
-- =========================================================================
SELECT lives_ok(
  format(
    'SELECT public.patch_bill_print_from_desk(%s, %s, %s, ARRAY[%s]::bigint[])',
    (SELECT tenant_id FROM _bp_gaps_ctx),
    (SELECT ar_bill_id FROM _bp_gaps_ctx),
    (SELECT brand_id FROM _bp_gaps_ctx),
    (SELECT term_id FROM _bp_gaps_ctx)
  ),
  'patch_bill_print_from_desk sets invoice brand and valid brand terms'
);

SELECT is(
  ((SELECT meta -> 'print' ->> 'invoice_brand_id' FROM money_kernel.bills WHERE id = (SELECT ar_bill_id FROM _bp_gaps_ctx)))::bigint,
  (SELECT brand_id FROM _bp_gaps_ctx),
  'patch_bill_print_from_desk persists invoice_brand_id in bill meta.print'
);

SELECT throws_ok(
  format(
    'SELECT public.patch_bill_print_from_desk(%s, %s, NULL, ARRAY[%s]::bigint[])',
    (SELECT tenant_id FROM _bp_gaps_ctx),
    (SELECT ar_bill_id FROM _bp_gaps_ctx),
    (SELECT term_id FROM _bp_gaps_ctx)
  ),
  'P0001',
  'Select a brand before terms',
  'patch_bill_print_from_desk rejects term_ids without an invoice_brand_id'
);

SELECT throws_ok(
  format(
    'SELECT public.patch_bill_print_from_desk(%s, %s, %s, ARRAY[%s]::bigint[])',
    (SELECT tenant_id FROM _bp_gaps_ctx),
    (SELECT ar_bill_id FROM _bp_gaps_ctx),
    (SELECT brand_id FROM _bp_gaps_ctx),
    (SELECT other_brand_term_id FROM _bp_gaps_ctx)
  ),
  'P0001',
  'One or more terms do not belong to the selected brand',
  'patch_bill_print_from_desk rejects term belonging to a different brand'
);

-- =========================================================================
-- Section 7: rpc_unpaid_bills_dashboard_summary
-- =========================================================================
SELECT is(
  (public.rpc_unpaid_bills_dashboard_summary((SELECT tenant_id FROM _bp_gaps_ctx)) -> 'ar' ->> 'total_due')::numeric,
  1200::numeric,
  'rpc_unpaid_bills_dashboard_summary reports exact AR unpaid total (excluding draft bills)'
);

SELECT is(
  (public.rpc_unpaid_bills_dashboard_summary((SELECT tenant_id FROM _bp_gaps_ctx)) -> 'ap' ->> 'total_due')::numeric,
  700::numeric,
  'rpc_unpaid_bills_dashboard_summary reports exact AP unpaid total (excluding draft bills)'
);

SELECT throws_ok(
  format('SELECT public.rpc_unpaid_bills_dashboard_summary(%s)', (SELECT other_tenant_id FROM _bp_gaps_ctx)),
  'P0001',
  'access denied',
  'rpc_unpaid_bills_dashboard_summary rejects unauthorized tenant'
);

-- =========================================================================
-- Section 8: post_shipment_ap_money_out & post_shipment_ap_money_out_snapshot
-- =========================================================================
SELECT throws_ok(
  format(
    'SELECT public.post_shipment_ap_money_out(ARRAY[]::bigint[], %s, %s, current_date, 100)',
    (SELECT tenant_id FROM _bp_gaps_ctx),
    (SELECT vendor_profile_id FROM _bp_gaps_ctx)
  ),
  'P0001',
  'shipment_ids is required',
  'post_shipment_ap_money_out rejects empty shipment_ids'
);

SELECT throws_ok(
  format(
    'SELECT public.post_shipment_ap_money_out(ARRAY[999999999]::bigint[], %s, %s, current_date, 100)',
    (SELECT tenant_id FROM _bp_gaps_ctx),
    (SELECT vendor_profile_id FROM _bp_gaps_ctx)
  ),
  'P0001',
  'Shipment 999999999 not found',
  'post_shipment_ap_money_out rejects nonexistent shipment id'
);

SELECT throws_ok(
  format(
    'SELECT public.post_shipment_ap_money_out_snapshot(ARRAY[]::bigint[], %s, %s, current_date, %s)',
    (SELECT tenant_id FROM _bp_gaps_ctx),
    (SELECT tenant_profile_id FROM _bp_gaps_ctx),
    (SELECT point_id FROM _bp_gaps_ctx)
  ),
  'P0001',
  'shipment_ids is required',
  'post_shipment_ap_money_out_snapshot rejects empty shipment_ids'
);

SELECT throws_ok(
  format(
    'SELECT public.post_shipment_ap_money_out_snapshot(ARRAY[%s]::bigint[], %s, %s, current_date, %s, NULL, NULL, ''[{"payment_method_code":"BANK","amount":100}]''::jsonb, ''[{"bill_id":%s,"amount":100}]''::jsonb)',
    (SELECT shipment_id FROM _bp_gaps_ctx),
    (SELECT tenant_id FROM _bp_gaps_ctx),
    (SELECT tenant_profile_id FROM _bp_gaps_ctx),
    (SELECT point_id FROM _bp_gaps_ctx),
    (SELECT draft_ship_ap_bill_id FROM _bp_gaps_ctx)
  ),
  'P0001',
  NULL,
  'post_shipment_ap_money_out_snapshot rejects draft shipment AP bill allocation'
);

SELECT lives_ok(
  format(
    'SELECT public.post_shipment_ap_money_out_snapshot(ARRAY[%s]::bigint[], %s, %s, current_date, %s, ''Ship AP snap'', NULL, ''[{"payment_method_code":"BANK","amount":300}]''::jsonb, ''[{"bill_id":%s,"amount":300}]''::jsonb, ''BDT'', NULL, NULL, ''BDT'', 1, %s, ''ship-ap-snap-1'')',
    (SELECT shipment_id FROM _bp_gaps_ctx),
    (SELECT tenant_id FROM _bp_gaps_ctx),
    (SELECT tenant_profile_id FROM _bp_gaps_ctx),
    (SELECT point_id FROM _bp_gaps_ctx),
    (SELECT ap_bill_id FROM _bp_gaps_ctx),
    (SELECT pot_id FROM _bp_gaps_ctx)
  ),
  'post_shipment_ap_money_out_snapshot pays issued shipment_cost_ap bill'
);

SELECT is(
  (SELECT due_amount FROM money_kernel.bills WHERE id = (SELECT ap_bill_id FROM _bp_gaps_ctx)),
  400::numeric,
  'post_shipment_ap_money_out_snapshot reduces shipment_cost_ap bill due_amount from 700 to 400'
);

-- =========================================================================
-- Section 9: invoice_write_offs table constraints & RLS
-- =========================================================================
SELECT throws_ok(
  format(
    'INSERT INTO public.invoice_write_offs (tenant_id, invoice_id, amount, reason) VALUES (%s, %s, 0, ''bad_debt'')',
    (SELECT tenant_id FROM _bp_gaps_ctx),
    (SELECT ar_bill_id FROM _bp_gaps_ctx)
  ),
  '23514',
  NULL,
  'invoice_write_offs rejects non-positive amount via CHECK constraint'
);

SELECT throws_ok(
  format(
    'INSERT INTO public.invoice_write_offs (tenant_id, invoice_id, amount, reason) VALUES (%s, %s, 50, ''invalid_reason'')',
    (SELECT tenant_id FROM _bp_gaps_ctx),
    (SELECT ar_bill_id FROM _bp_gaps_ctx)
  ),
  '23514',
  NULL,
  'invoice_write_offs rejects invalid reason via CHECK constraint'
);

INSERT INTO public.invoice_write_offs (tenant_id, invoice_id, amount, reason, note)
VALUES (
  (SELECT tenant_id FROM _bp_gaps_ctx),
  (SELECT ar_bill_id FROM _bp_gaps_ctx),
  50,
  'currency_rounding',
  'pgtap valid write-off'
);

-- Cross-tenant RLS check on invoice_write_offs
GRANT SELECT ON _bp_gaps_ctx TO authenticated;
SET LOCAL ROLE authenticated;
SELECT is(
  (SELECT count(*) FROM public.invoice_write_offs WHERE tenant_id = (SELECT tenant_id FROM _bp_gaps_ctx)),
  1::bigint,
  'invoice_write_offs RLS allows authenticated tenant member to SELECT own tenant row'
);

SELECT throws_ok(
  format(
    'INSERT INTO public.invoice_write_offs (tenant_id, invoice_id, amount, reason) VALUES (%s, %s, 10, ''bad_debt'')',
    (SELECT other_tenant_id FROM _bp_gaps_ctx),
    (SELECT ar_bill_id FROM _bp_gaps_ctx)
  ),
  '42501',
  NULL,
  'invoice_write_offs RLS blocks authenticated INSERT into another tenant'
);
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
