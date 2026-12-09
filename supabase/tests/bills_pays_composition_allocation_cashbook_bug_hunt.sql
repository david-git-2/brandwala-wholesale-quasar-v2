-- Bug-hunting pgTAP suite for:
-- 1. Bill & Credit Note Composition & Vendor Credit Refund
--    (rpc_create_bill, rpc_update_draft_bill_v2, rpc_issue_bill, rpc_apply_document_settlement, post_vendor_credit_refund)
-- 2. Payment Allocation & Collection FX Math
--    (rpc_pay_bills multi-bill splitting, partial payments, rounding residue, multi-bundle debits)
-- 3. Profile Cashbook Movements & Bundle Lifecycle
--    (rpc_deposit, rpc_withdraw, rpc_close_cash_bundle, partial-error idempotency)
-- 4. Security & RLS (anon + cross-tenant isolation)

BEGIN;

SELECT plan(17);

CREATE TEMP TABLE bp_bh_ctx (
  tenant_a         bigint,
  tenant_b         bigint,
  cust_a           bigint,
  vendor_a         bigint,
  tenant_prof_a    bigint,
  cust_b           bigint,
  bdt_id           bigint,
  usd_id           bigint,
  loc_a_main       bigint,
  user_b_id        uuid
);

CREATE OR REPLACE FUNCTION pg_temp._bp_issue_bill(
  p_tenant_id bigint,
  p_kind      text,
  p_from_prof bigint,
  p_to_prof   bigint,
  p_ccy_code  text,
  p_amount    numeric,
  p_inv_no    text
) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE
  v_res jsonb;
BEGIN
  v_res := public.rpc_create_bill(jsonb_build_object(
    'tenant_id', p_tenant_id,
    'kind', p_kind,
    'from_profile_id', p_from_prof,
    'to_profile_id', p_to_prof,
    'currency_code', p_ccy_code,
    'auto_issue', true,
    'lines', jsonb_build_array(
      jsonb_build_object('item_kind', 'charge', 'description', p_inv_no, 'quantity', 1, 'unit_price', p_amount)
    )
  ));
  RETURN (v_res ->> 'bill_id')::bigint;
END;
$$;

-- Bootstrap tenants, profiles, currencies, and authenticated context
DO $$
DECLARE
  v_ctx         jsonb;
  v_tenant_a    bigint;
  v_tenant_b    bigint;
  v_cust_a      bigint;
  v_vendor_a    bigint;
  v_tprof_a     bigint;
  v_cust_b      bigint;
  v_bdt_id      bigint;
  v_usd_id      bigint;
  v_loc_a_main  bigint;
  v_bdt_bundle  bigint;
  v_user_b_id   uuid := gen_random_uuid();
BEGIN
  v_ctx := public._test_money_kernel_bootstrap();
  v_tenant_a := (v_ctx ->> 'tenant_id')::bigint;
  v_cust_a := (v_ctx ->> 'customer_profile_id')::bigint;
  v_tprof_a := (v_ctx ->> 'tenant_profile_id')::bigint;

  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant_a);

  SELECT id INTO v_bdt_id FROM public.global_currencies WHERE code = 'BDT';
  SELECT id INTO v_usd_id FROM public.global_currencies WHERE code = 'USD';

  INSERT INTO public.books_exchange_rates (tenant_id, base_currency_code, quote_currency_code, rate, rate_date)
  VALUES (v_tenant_a, 'BDT', 'USD', 120.000000, current_date)
  ON CONFLICT DO NOTHING;

  INSERT INTO public.profiles (tenant_id, name, profile_type, subject_id, is_active, cashbook_enabled)
  VALUES (v_tenant_a, 'BH Vendor A', 'vendor', 990101, true, false)
  RETURNING id INTO v_vendor_a;

  v_bdt_bundle := public.fn_provision_kernel_cashbook_currency(v_tenant_a, v_cust_a, 'BDT', 'main', 1);
  SELECT cash_location_id INTO v_loc_a_main FROM money_kernel.cash_bundles WHERE id = v_bdt_bundle;

  -- Second tenant + user for cross-tenant isolation tests
  INSERT INTO public.tenants (name, slug, base_currency_code)
  VALUES ('BH Tenant B', 'bh-tenant-b-' || floor(random() * 100000)::text, 'BDT')
  RETURNING id INTO v_tenant_b;

  INSERT INTO public.profiles (tenant_id, name, profile_type, subject_id, is_active, cashbook_enabled)
  VALUES (v_tenant_b, 'BH Cust B', 'customer', 990102, true, true)
  RETURNING id INTO v_cust_b;

  INSERT INTO auth.users (id, email, raw_user_meta_data, aud, role)
  VALUES (v_user_b_id, 'bh_user_b@example.com', '{}'::jsonb, 'authenticated', 'authenticated')
  ON CONFLICT DO NOTHING;

  INSERT INTO public.memberships (tenant_id, email, role, is_active)
  VALUES (v_tenant_b, 'bh_user_b@example.com', 'owner', true);

  INSERT INTO bp_bh_ctx VALUES (
    v_tenant_a, v_tenant_b, v_cust_a, v_vendor_a, v_tprof_a, v_cust_b, v_bdt_id, v_usd_id, v_loc_a_main, v_user_b_id
  );
END;
$$;

-- ===========================================================================
-- AREA 1: Bill & Credit Note Composition & Vendor Credit Refund
-- ===========================================================================

-- 1. Happy path: rpc_create_bill -> rpc_update_draft_bill_v2 -> rpc_issue_bill
SELECT lives_ok($$
  DO $t$
  DECLARE
    v_c bp_bh_ctx;
    v_create jsonb;
    v_upd jsonb;
    v_iss jsonb;
    v_bill money_kernel.bills;
  BEGIN
    SELECT * INTO v_c FROM bp_bh_ctx;
    v_create := public.rpc_create_bill(jsonb_build_object(
      'tenant_id', v_c.tenant_a,
      'kind', 'sales_invoice_wholesale',
      'from_profile_id', v_c.cust_a,
      'to_profile_id', v_c.tenant_prof_a,
      'currency_code', 'BDT',
      'lines', jsonb_build_array(
        jsonb_build_object('item_kind', 'charge', 'description', 'Line 1', 'quantity', 2, 'unit_price', 50)
      )
    ));
    IF (v_create ->> 'status') <> 'draft' OR (v_create ->> 'total_amount')::numeric <> 100 THEN
      RAISE EXCEPTION 'unexpected draft create: %', v_create;
    END IF;

    v_upd := public.rpc_update_draft_bill_v2(
      v_c.tenant_a,
      (v_create ->> 'bill_id')::bigint,
      jsonb_build_object(
        'lines', jsonb_build_array(
          jsonb_build_object('item_kind', 'charge', 'description', 'Line 1b', 'quantity', 3, 'unit_price', 40),
          jsonb_build_object('item_kind', 'charge', 'description', 'Line 2', 'quantity', 1, 'unit_price', 30)
        )
      )
    );
    IF (v_upd ->> 'total_amount')::numeric <> 150 THEN
      RAISE EXCEPTION 'unexpected draft update total: %', v_upd;
    END IF;

    v_iss := public.rpc_issue_bill(v_c.tenant_a, (v_create ->> 'bill_id')::bigint);
    SELECT * INTO v_bill FROM money_kernel.bills WHERE id = (v_create ->> 'bill_id')::bigint;
    IF v_bill.status <> 'issued' OR v_bill.due_amount <> 150 THEN
      RAISE EXCEPTION 'unexpected issued bill: status=% due=%', v_bill.status, v_bill.due_amount;
    END IF;
  END $t$;
$$, 'T1: rpc_create_bill, rpc_update_draft_bill_v2, rpc_issue_bill happy path');

-- 2. BUG-HUNT: 5-decimal line_total rounding drift between bills.total_amount and SUM(bill_lines.line_total)
SELECT lives_ok($$
  DO $t$
  DECLARE
    v_c bp_bh_ctx;
    v_res jsonb;
    v_bill_id bigint;
    v_header_total numeric;
    v_lines_sum numeric;
  BEGIN
    SELECT * INTO v_c FROM bp_bh_ctx;
    -- BUG-HUNT: rpc_create_bill sums unrounded line_total while bill_lines stores numeric(18,4)
    v_res := public.rpc_create_bill(jsonb_build_object(
      'tenant_id', v_c.tenant_a,
      'kind', 'sales_invoice_wholesale',
      'from_profile_id', v_c.cust_a,
      'to_profile_id', v_c.tenant_prof_a,
      'currency_code', 'BDT',
      'lines', jsonb_build_array(
        jsonb_build_object('item_kind', 'charge', 'description', 'R1', 'quantity', 1, 'unit_price', 10.12344, 'line_total', 10.12344),
        jsonb_build_object('item_kind', 'charge', 'description', 'R2', 'quantity', 1, 'unit_price', 10.12344, 'line_total', 10.12344)
      )
    ));
    v_bill_id := (v_res ->> 'bill_id')::bigint;
    SELECT total_amount INTO v_header_total FROM money_kernel.bills WHERE id = v_bill_id;
    SELECT COALESCE(SUM(line_total), 0) INTO v_lines_sum FROM money_kernel.bill_lines WHERE bill_id = v_bill_id;
    IF v_header_total <> v_lines_sum THEN
      RAISE EXCEPTION 'BUG-HUNT rounding drift: header total % <> sum(lines) %', v_header_total, v_lines_sum;
    END IF;
  END $t$;
$$, 'T2 (BUG-HUNT): bills.total_amount must equal SUM(bill_lines.line_total) without 5-decimal rounding drift');

-- 3. BUG-HUNT: rpc_update_draft_bill_v2 on credit_note must not allow mutating currency/parties away from parent
SELECT throws_ok($$
  DO $t$
  DECLARE
    v_c bp_bh_ctx;
    v_parent_id bigint;
    v_cn_res jsonb;
  BEGIN
    SELECT * INTO v_c FROM bp_bh_ctx;
    v_parent_id := pg_temp._bp_issue_bill(v_c.tenant_a, 'sales_invoice_wholesale', v_c.cust_a, v_c.tenant_prof_a, 'BDT', 200, 'PAR-CN-UPD');
    v_cn_res := public.rpc_create_bill(jsonb_build_object(
      'tenant_id', v_c.tenant_a,
      'kind', 'credit_note',
      'parent_bill_id', v_parent_id,
      'meta', jsonb_build_object('reason', 'test'),
      'lines', jsonb_build_array(
        jsonb_build_object('item_kind', 'charge', 'description', 'CN draft', 'quantity', 1, 'unit_price', 50)
      )
    ));
    -- BUG-HUNT: rpc_update_draft_bill_v2 allows changing currency_code on draft credit_note away from parent
    PERFORM public.rpc_update_draft_bill_v2(
      v_c.tenant_a,
      (v_cn_res ->> 'bill_id')::bigint,
      jsonb_build_object('currency_code', 'USD')
    );
  END $t$;
$$, NULL, NULL, 'T3 (BUG-HUNT): rpc_update_draft_bill_v2 must reject changing credit_note currency_code away from parent');

-- 4. BUG-HUNT: credit_note total_amount exceeding parent bill total_amount
SELECT throws_ok($$
  DO $t$
  DECLARE
    v_c bp_bh_ctx;
    v_parent_id bigint;
  BEGIN
    SELECT * INTO v_c FROM bp_bh_ctx;
    v_parent_id := pg_temp._bp_issue_bill(v_c.tenant_a, 'sales_invoice_wholesale', v_c.cust_a, v_c.tenant_prof_a, 'BDT', 100, 'PAR-OVER-CN');
    -- BUG-HUNT: rpc_create_bill allows creating & auto-issuing a credit_note larger than parent_bill.total_amount
    PERFORM public.rpc_create_bill(jsonb_build_object(
      'tenant_id', v_c.tenant_a,
      'kind', 'credit_note',
      'parent_bill_id', v_parent_id,
      'auto_issue', true,
      'meta', jsonb_build_object('reason', 'test'),
      'lines', jsonb_build_array(
        jsonb_build_object('item_kind', 'charge', 'description', 'Over CN', 'quantity', 1, 'unit_price', 150)
      )
    ));
  END $t$;
$$, NULL, NULL, 'T4 (BUG-HUNT): credit_note must not exceed parent bill total_amount');

-- 5. Credit note over-application prevention in rpc_apply_document_settlement
SELECT lives_ok($$
  DO $t$
  DECLARE
    v_c bp_bh_ctx;
    v_inv1 bigint;
    v_inv2 bigint;
    v_cn_res jsonb;
    v_cn_id bigint;
    v_err text;
  BEGIN
    SELECT * INTO v_c FROM bp_bh_ctx;
    v_inv1 := pg_temp._bp_issue_bill(v_c.tenant_a, 'sales_invoice_wholesale', v_c.cust_a, v_c.tenant_prof_a, 'BDT', 100, 'INV-CN-1');
    v_inv2 := pg_temp._bp_issue_bill(v_c.tenant_a, 'sales_invoice_wholesale', v_c.cust_a, v_c.tenant_prof_a, 'BDT', 100, 'INV-CN-2');
    v_cn_res := public.rpc_create_bill(jsonb_build_object(
      'tenant_id', v_c.tenant_a,
      'kind', 'credit_note',
      'parent_bill_id', v_inv1,
      'auto_issue', true,
      'meta', jsonb_build_object('reason', 'test'),
      'lines', jsonb_build_array(
        jsonb_build_object('item_kind', 'charge', 'description', 'CN 80', 'quantity', 1, 'unit_price', 80)
      )
    ));
    v_cn_id := (v_cn_res ->> 'bill_id')::bigint;

    -- Apply 50 to inv1
    PERFORM public.rpc_apply_document_settlement(v_c.tenant_a, v_cn_id, v_inv1, 50);

    -- Attempt to apply 40 to inv2 (exceeds remaining 30 on CN) -> must fail
    BEGIN
      PERFORM public.rpc_apply_document_settlement(v_c.tenant_a, v_cn_id, v_inv2, 40);
      RAISE EXCEPTION 'expected over-application failure';
    EXCEPTION WHEN OTHERS THEN
      GET STACKED DIAGNOSTICS v_err = MESSAGE_TEXT;
      IF v_err NOT LIKE '%exceeds credit remaining%' THEN
        RAISE EXCEPTION 'unexpected error: %', v_err;
      END IF;
    END;

    -- Apply exact remaining 30 to inv2 -> succeeds and marks CN paid
    PERFORM public.rpc_apply_document_settlement(v_c.tenant_a, v_cn_id, v_inv2, 30);
    IF (SELECT status FROM money_kernel.bills WHERE id = v_cn_id) <> 'paid' THEN
      RAISE EXCEPTION 'expected CN status paid after full application';
    END IF;
  END $t$;
$$, 'T5: rpc_apply_document_settlement prevents credit note over-application');

-- 6. BUG-HUNT: rpc_apply_document_settlement records face amount as allocated_books_amount on FX bills
SELECT lives_ok($$
  DO $t$
  DECLARE
    v_c bp_bh_ctx;
    v_inv_usd bigint;
    v_cn_res jsonb;
    v_cn_id bigint;
    v_settle jsonb;
    v_books_amt numeric;
  BEGIN
    SELECT * INTO v_c FROM bp_bh_ctx;
    v_inv_usd := pg_temp._bp_issue_bill(v_c.tenant_a, 'sales_invoice_wholesale', v_c.cust_a, v_c.tenant_prof_a, 'USD', 50, 'INV-USD-CN');
    v_cn_res := public.rpc_create_bill(jsonb_build_object(
      'tenant_id', v_c.tenant_a,
      'kind', 'credit_note',
      'parent_bill_id', v_inv_usd,
      'auto_issue', true,
      'meta', jsonb_build_object('reason', 'test'),
      'lines', jsonb_build_array(
        jsonb_build_object('item_kind', 'charge', 'description', 'USD CN', 'quantity', 1, 'unit_price', 10)
      )
    ));
    v_cn_id := (v_cn_res ->> 'bill_id')::bigint;

    v_settle := public.rpc_apply_document_settlement(v_c.tenant_a, v_cn_id, v_inv_usd, 10);
    SELECT allocated_books_amount INTO v_books_amt
      FROM money_kernel.bill_settlements WHERE id = (v_settle ->> 'settlement_id')::bigint;

    -- BUG-HUNT: rpc_apply_document_settlement hardcodes allocated_books_amount = v_amt (10) instead of 10 * 120 = 1200
    IF v_books_amt <> 1200 THEN
      RAISE EXCEPTION 'BUG-HUNT FX books_amount: expected 1200.0000 for 10 USD @ 120, got %', v_books_amt;
    END IF;
  END $t$;
$$, 'T6 (BUG-HUNT): rpc_apply_document_settlement computes allocated_books_amount using FX rate on non-BDT bills');

-- 7. BUG-HUNT: post_vendor_credit_refund FX allocated_books_amount when refunding USD AP credit note into BDT cashbook
SELECT lives_ok($$
  DO $t$
  DECLARE
    v_c bp_bh_ctx;
    v_ap_bill bigint;
    v_cn_res jsonb;
    v_cn_id bigint;
    v_refund jsonb;
    v_alloc_books numeric;
    v_pay_books numeric;
    v_tprof_bdt_bundle bigint;
    v_tprof_loc_id bigint;
  BEGIN
    SELECT * INTO v_c FROM bp_bh_ctx;
    v_tprof_bdt_bundle := public.fn_provision_kernel_cashbook_currency(v_c.tenant_a, v_c.tenant_prof_a, 'BDT', 'main', 1);
    SELECT cash_location_id INTO v_tprof_loc_id FROM money_kernel.cash_bundles WHERE id = v_tprof_bdt_bundle;
    -- Create AP USD bill (from_profile_id = tenant_prof_a, to_profile_id = vendor_a) + public.bills mirror
    v_ap_bill := (public.rpc_create_bill(jsonb_build_object(
      'tenant_id', v_c.tenant_a,
      'kind', 'shipment_cost_ap',
      'from_profile_id', v_c.tenant_prof_a,
      'to_profile_id', v_c.vendor_a,
      'currency_code', 'USD',
      'auto_issue', true,
      'meta', jsonb_build_object('ap_kind', 'freight', 'shipment_id', 1, 'books_exchange_rate', 120),
      'lines', jsonb_build_array(
        jsonb_build_object('item_kind', 'charge', 'description', 'AP-USD-1', 'quantity', 1, 'unit_price', 50)
      )
    )) ->> 'bill_id')::bigint;

    v_cn_res := public.rpc_create_bill(jsonb_build_object(
      'tenant_id', v_c.tenant_a,
      'kind', 'credit_note',
      'parent_bill_id', v_ap_bill,
      'auto_issue', true,
      'meta', jsonb_build_object('reason', 'test'),
      'lines', jsonb_build_array(
        jsonb_build_object('item_kind', 'charge', 'description', 'AP USD CN', 'quantity', 1, 'unit_price', 10)
      )
    ));
    v_cn_id := (v_cn_res ->> 'bill_id')::bigint;

    -- public.bills is a view over money_kernel.bills; shipment_cost_ap exposes invoice_type = 'ap'

    -- Refund 10 USD (= 1200 BDT) into BDT cashbook location
    v_refund := public.post_vendor_credit_refund(
      p_credit_note_id := v_cn_id,
      p_amount := 1200,
      p_cashbook_point_id := NULL,
      p_received_on := current_date,
      p_note := 'FX vendor refund',
      p_settlement_currency_code := 'BDT',
      p_foreign_amount := NULL,
      p_exchange_rate := 120,
      p_source_currency_code := 'BDT',
      p_transaction_rate := 1,
      p_cashbook_point_pot_id := NULL,
      p_cash_location_id := v_tprof_loc_id
    );

    SELECT allocated_books_amount INTO v_alloc_books
      FROM money_kernel.bill_settlements WHERE id = (v_refund ->> 'settlement_id')::bigint;
    SELECT books_amount INTO v_pay_books
      FROM money_kernel.pays WHERE id = (v_refund ->> 'pays_id')::bigint;

    -- BUG-HUNT: 23_vendor_credit_refund.sql sets v_books_rate := 1.0 when v_source_currency = 'BDT', causing v_alloc_books = 10 instead of 1200
    IF v_alloc_books <> v_pay_books OR v_alloc_books <> 1200 THEN
      RAISE EXCEPTION 'BUG-HUNT vendor refund books mismatch: alloc_books=% pay_books=% (expected 1200)', v_alloc_books, v_pay_books;
    END IF;
  END $t$;
$$, 'T7 (BUG-HUNT): post_vendor_credit_refund allocated_books_amount matches books_amount on USD->BDT refund');

-- 8. post_vendor_credit_refund rejects over-refund and non-AP credit notes
SELECT throws_ok($$
  DO $t$
  DECLARE
    v_c bp_bh_ctx;
    v_ar_bill bigint;
    v_cn_res jsonb;
    v_cn_id bigint;
  BEGIN
    SELECT * INTO v_c FROM bp_bh_ctx;
    v_ar_bill := pg_temp._bp_issue_bill(v_c.tenant_a, 'sales_invoice_wholesale', v_c.cust_a, v_c.tenant_prof_a, 'BDT', 100, 'AR-NO-VREF');
    v_cn_res := public.rpc_create_bill(jsonb_build_object(
      'tenant_id', v_c.tenant_a,
      'kind', 'credit_note',
      'parent_bill_id', v_ar_bill,
      'auto_issue', true,
      'meta', jsonb_build_object('reason', 'test'),
      'lines', jsonb_build_array(
        jsonb_build_object('item_kind', 'charge', 'description', 'AR CN', 'quantity', 1, 'unit_price', 20)
      )
    ));
    v_cn_id := (v_cn_res ->> 'bill_id')::bigint;

    PERFORM public.post_vendor_credit_refund(
      p_credit_note_id := v_cn_id,
      p_amount := 10,
      p_cash_location_id := v_c.loc_a_main
    );
  END $t$;
$$, NULL, NULL, 'T8: post_vendor_credit_refund rejects AR credit notes');

-- ===========================================================================
-- AREA 2: Payment Allocation & Collection FX Math (rpc_pay_bills)
-- ===========================================================================

-- 9. Multi-bill splitting + FX rounding residue absorption (zero drift)
SELECT lives_ok($$
  DO $t$
  DECLARE
    v_c bp_bh_ctx;
    v_usd_bundle bigint;
    v_b1 bigint;
    v_b2 bigint;
    v_b3 bigint;
    v_pay jsonb;
    v_pays_id bigint;
    v_sum_books numeric;
    v_pay_books numeric;
  BEGIN
    SELECT * INTO v_c FROM bp_bh_ctx;
    v_usd_bundle := public.fn_provision_kernel_cashbook_currency(v_c.tenant_a, v_c.cust_a, 'USD', 'main', 120.000000);
    PERFORM public.rpc_deposit(v_c.tenant_a, v_c.cust_a, 100.0000, 'USD', v_usd_bundle, '{}'::jsonb, 'bh-t9-dep', 120.000000);

    v_b1 := pg_temp._bp_issue_bill(v_c.tenant_a, 'sales_invoice_wholesale', v_c.cust_a, v_c.tenant_prof_a, 'USD', 33.3333, 'SPLIT-1');
    v_b2 := pg_temp._bp_issue_bill(v_c.tenant_a, 'sales_invoice_wholesale', v_c.cust_a, v_c.tenant_prof_a, 'USD', 33.3333, 'SPLIT-2');
    v_b3 := pg_temp._bp_issue_bill(v_c.tenant_a, 'sales_invoice_wholesale', v_c.cust_a, v_c.tenant_prof_a, 'USD', 33.3334, 'SPLIT-3');

    v_pay := public.rpc_pay_bills(
      v_c.tenant_a,
      v_c.cust_a,
      v_usd_bundle,
      100.0000,
      jsonb_build_array(
        jsonb_build_object('bill_id', v_b1, 'amount', 33.3333),
        jsonb_build_object('bill_id', v_b2, 'amount', 33.3333),
        jsonb_build_object('bill_id', v_b3, 'amount', 33.3334)
      )
    );
    v_pays_id := (v_pay ->> 'pays_id')::bigint;

    SELECT books_amount INTO v_pay_books FROM money_kernel.pays WHERE id = v_pays_id;
    SELECT COALESCE(SUM(allocated_books_amount), 0) INTO v_sum_books
      FROM money_kernel.bill_settlements WHERE pays_id = v_pays_id;

    IF v_pay_books <> 12000.0000 OR v_sum_books <> v_pay_books THEN
      RAISE EXCEPTION 'FX split rounding drift: pay_books=% sum_alloc_books=%', v_pay_books, v_sum_books;
    END IF;
    IF EXISTS (
      SELECT 1 FROM money_kernel.bills WHERE id IN (v_b1, v_b2, v_b3) AND status <> 'paid'
    ) THEN
      RAISE EXCEPTION 'expected all 3 split bills to be paid';
    END IF;
  END $t$;
$$, 'T9: rpc_pay_bills multi-bill split absorbs FX rounding residue with zero drift');

-- 10. Partial payment leaves unallocated excess on pays & sets bill status to partial
SELECT lives_ok($$
  DO $t$
  DECLARE
    v_c bp_bh_ctx;
    v_bdt_bundle bigint;
    v_b1 bigint;
    v_pay jsonb;
    v_bill money_kernel.bills;
  BEGIN
    SELECT * INTO v_c FROM bp_bh_ctx;
    v_bdt_bundle := public.fn_provision_kernel_cashbook_currency(v_c.tenant_a, v_c.cust_a, 'BDT', 'main', 1);
    PERFORM public.rpc_deposit(v_c.tenant_a, v_c.cust_a, 200, 'BDT', v_bdt_bundle);
    v_b1 := pg_temp._bp_issue_bill(v_c.tenant_a, 'sales_invoice_wholesale', v_c.cust_a, v_c.tenant_prof_a, 'BDT', 100, 'PART-1');

    v_pay := public.rpc_pay_bills(
      v_c.tenant_a,
      v_c.cust_a,
      v_bdt_bundle,
      100,
      jsonb_build_array(jsonb_build_object('bill_id', v_b1, 'amount', 60))
    );
    SELECT * INTO v_bill FROM money_kernel.bills WHERE id = v_b1;
    IF v_bill.status <> 'partial' OR v_bill.paid_amount <> 60 OR v_bill.due_amount <> 40 THEN
      RAISE EXCEPTION 'unexpected partial bill state: status=% paid=% due=%', v_bill.status, v_bill.paid_amount, v_bill.due_amount;
    END IF;
  END $t$;
$$, 'T10: rpc_pay_bills partial allocation updates bill to partial and allows unallocated payment excess');

-- 11. Over-allocation & duplicate bill_id guards
SELECT throws_ok($$
  DO $t$
  DECLARE
    v_c bp_bh_ctx;
    v_bdt_bundle bigint;
    v_b1 bigint;
  BEGIN
    SELECT * INTO v_c FROM bp_bh_ctx;
    v_bdt_bundle := public.fn_provision_kernel_cashbook_currency(v_c.tenant_a, v_c.cust_a, 'BDT', 'main', 1);
    PERFORM public.rpc_deposit(v_c.tenant_a, v_c.cust_a, 200, 'BDT', v_bdt_bundle);
    v_b1 := pg_temp._bp_issue_bill(v_c.tenant_a, 'sales_invoice_wholesale', v_c.cust_a, v_c.tenant_prof_a, 'BDT', 100, 'DUP-1');

    PERFORM public.rpc_pay_bills(
      v_c.tenant_a,
      v_c.cust_a,
      v_bdt_bundle,
      100,
      jsonb_build_array(
        jsonb_build_object('bill_id', v_b1, 'amount', 40),
        jsonb_build_object('bill_id', v_b1, 'amount', 40)
      )
    );
  END $t$;
$$, NULL, NULL, 'T11: rpc_pay_bills rejects duplicate bill_id in p_allocations');

-- 12. BUG-HUNT: rpc_pay_bills idempotent retry with multi-bundle p_bundle_debits across different books_rates
SELECT lives_ok($$
  DO $t$
  DECLARE
    v_c bp_bh_ctx;
    v_lot1 bigint;
    v_lot2 bigint;
    v_b1 bigint;
    v_debits jsonb;
    v_allocs jsonb;
    v_r1 jsonb;
    v_r2 jsonb;
  BEGIN
    SELECT * INTO v_c FROM bp_bh_ctx;
    v_lot1 := money_kernel.fn_open_cash_bundle(v_c.tenant_a, v_c.loc_a_main, 'USD', 120.000000, NULL);
    v_lot2 := money_kernel.fn_open_cash_bundle(v_c.tenant_a, v_c.loc_a_main, 'USD', 124.000000, NULL);
    PERFORM public.rpc_deposit(v_c.tenant_a, v_c.cust_a, 50, 'USD', v_lot1);
    PERFORM public.rpc_deposit(v_c.tenant_a, v_c.cust_a, 50, 'USD', v_lot2);

    v_b1 := pg_temp._bp_issue_bill(v_c.tenant_a, 'sales_invoice_wholesale', v_c.cust_a, v_c.tenant_prof_a, 'USD', 100, 'MULTILOT-IDEM');
    v_debits := jsonb_build_array(
      jsonb_build_object('cash_bundle_id', v_lot1, 'amount', 50),
      jsonb_build_object('cash_bundle_id', v_lot2, 'amount', 50)
    );
    v_allocs := jsonb_build_array(jsonb_build_object('bill_id', v_b1, 'amount', 100));

    v_r1 := public.rpc_pay_bills(
      v_c.tenant_a, v_c.cust_a, v_lot1, 100, v_allocs, NULL, v_debits, '{}'::jsonb, 'bh-multilot-idem-1'
    );
    -- BUG-HUNT: retry checks v_pays.books_amount (12200) <> round(100 * v_lot1.books_rate (120)) -> 12000 -> false idempotency_conflict!
    v_r2 := public.rpc_pay_bills(
      v_c.tenant_a, v_c.cust_a, v_lot1, 100, v_allocs, NULL, v_debits, '{}'::jsonb, 'bh-multilot-idem-1'
    );
    IF (v_r2 ->> 'idempotent')::boolean IS NOT TRUE OR (v_r2 ->> 'pays_id') <> (v_r1 ->> 'pays_id') THEN
      RAISE EXCEPTION 'expected idempotent retry, got %', v_r2;
    END IF;
  END $t$;
$$, 'T12 (BUG-HUNT): rpc_pay_bills idempotent retry succeeds with multi-bundle p_bundle_debits across different books_rates');

-- ===========================================================================
-- AREA 3: Profile Cashbook Movements & Bundle Lifecycle
-- ===========================================================================

-- 13. Bundle creation on rpc_deposit (p_pot_id = NULL) & subsequent deposit into same bundle
SELECT lives_ok($$
  DO $t$
  DECLARE
    v_c bp_bh_ctx;
    v_d1 jsonb;
    v_d2 jsonb;
    v_bundle_id bigint;
    v_opened_pay bigint;
    v_bal numeric;
  BEGIN
    SELECT * INTO v_c FROM bp_bh_ctx;
    v_d1 := public.rpc_deposit(v_c.tenant_a, v_c.cust_a, 500, 'BDT', NULL, '{}'::jsonb, 'bh-dep-new-1');
    v_bundle_id := (v_d1 ->> 'cash_bundle_id')::bigint;
    SELECT opened_pay_id, amount INTO v_opened_pay, v_bal FROM money_kernel.cash_bundles WHERE id = v_bundle_id;
    IF v_opened_pay <> (v_d1 ->> 'pays_id')::bigint OR v_bal <> 500 THEN
      RAISE EXCEPTION 'unexpected new bundle state: opened_pay=% bal=%', v_opened_pay, v_bal;
    END IF;

    v_d2 := public.rpc_deposit(v_c.tenant_a, v_c.cust_a, 300, 'BDT', v_bundle_id, '{}'::jsonb, 'bh-dep-add-2');
    IF (v_d2 ->> 'balance_after')::numeric <> 800 THEN
      RAISE EXCEPTION 'expected balance_after=800, got %', v_d2;
    END IF;
  END $t$;
$$, 'T13: rpc_deposit creates bundle when p_pot_id is NULL and credits existing bundle when provided');

-- 14. Multi-leg deposit partial-error idempotency & parameter conflict guard
SELECT lives_ok($$
  DO $t$
  DECLARE
    v_c bp_bh_ctx;
    v_d1 jsonb;
    v_d1_retry jsonb;
    v_bundle_id bigint;
    v_err text;
  BEGIN
    SELECT * INTO v_c FROM bp_bh_ctx;
    v_d1 := public.rpc_deposit(v_c.tenant_a, v_c.cust_a, 250, 'BDT', NULL, '{}'::jsonb, 'bh-leg1-key');
    v_bundle_id := (v_d1 ->> 'cash_bundle_id')::bigint;

    -- Simulate leg 2 failing (e.g. amount <= 0)
    BEGIN
      PERFORM public.rpc_deposit(v_c.tenant_a, v_c.cust_a, 0, 'BDT', v_bundle_id, '{}'::jsonb, 'bh-leg2-key');
      RAISE EXCEPTION 'expected leg 2 failure';
    EXCEPTION WHEN OTHERS THEN
      NULL;
    END;

    -- Retry leg 1 with same key -> idempotent, no double credit
    v_d1_retry := public.rpc_deposit(v_c.tenant_a, v_c.cust_a, 250, 'BDT', NULL, '{}'::jsonb, 'bh-leg1-key');
    IF (v_d1_retry ->> 'idempotent')::boolean IS NOT TRUE OR (v_d1_retry ->> 'balance_after')::numeric <> 250 THEN
      RAISE EXCEPTION 'expected idempotent leg 1 retry with balance 250, got %', v_d1_retry;
    END IF;

    -- Retry leg 1 key with changed amount -> idempotency_conflict
    BEGIN
      PERFORM public.rpc_deposit(v_c.tenant_a, v_c.cust_a, 300, 'BDT', NULL, '{}'::jsonb, 'bh-leg1-key');
      RAISE EXCEPTION 'expected idempotency_conflict';
    EXCEPTION WHEN OTHERS THEN
      GET STACKED DIAGNOSTICS v_err = MESSAGE_TEXT;
      IF v_err NOT LIKE '%idempotency_conflict%' THEN
        RAISE EXCEPTION 'unexpected error: %', v_err;
      END IF;
    END;
  END $t$;
$$, 'T14: multi-leg deposit partial failure preserves leg 1 idempotency and rejects mismatched retry');

-- 15. rpc_withdraw overdraft guard & rpc_close_cash_bundle lifecycle
SELECT lives_ok($$
  DO $t$
  DECLARE
    v_c bp_bh_ctx;
    v_d jsonb;
    v_bundle_id bigint;
    v_close jsonb;
    v_err text;
  BEGIN
    SELECT * INTO v_c FROM bp_bh_ctx;
    v_d := public.rpc_deposit(v_c.tenant_a, v_c.cust_a, 400, 'BDT', NULL);
    v_bundle_id := (v_d ->> 'cash_bundle_id')::bigint;

    -- Overdraft attempt
    BEGIN
      PERFORM public.rpc_withdraw(v_c.tenant_a, v_c.cust_a, 401, 'BDT', v_bundle_id);
      RAISE EXCEPTION 'expected insufficient_balance';
    EXCEPTION WHEN OTHERS THEN
      GET STACKED DIAGNOSTICS v_err = MESSAGE_TEXT;
      IF v_err NOT LIKE '%insufficient_balance%' THEN
        RAISE EXCEPTION 'unexpected overdraft error: %', v_err;
      END IF;
    END;

    -- Close bundle withdraws remaining 400 and seals bundle
    v_close := public.rpc_close_cash_bundle(v_c.tenant_a, v_c.cust_a, v_bundle_id);
    IF (SELECT amount FROM money_kernel.cash_bundles WHERE id = v_bundle_id) <> 0
       OR (SELECT closed_at FROM money_kernel.cash_bundles WHERE id = v_bundle_id) IS NULL THEN
      RAISE EXCEPTION 'bundle not closed cleanly: %', v_close;
    END IF;

    -- Subsequent deposit into closed bundle must fail
    BEGIN
      PERFORM public.rpc_deposit(v_c.tenant_a, v_c.cust_a, 10, 'BDT', v_bundle_id);
      RAISE EXCEPTION 'expected closed bundle rejection';
    EXCEPTION WHEN OTHERS THEN
      GET STACKED DIAGNOSTICS v_err = MESSAGE_TEXT;
      IF v_err NOT LIKE '%closed%' THEN
        RAISE EXCEPTION 'unexpected closed bundle error: %', v_err;
      END IF;
    END;
  END $t$;
$$, 'T15: rpc_withdraw blocks overdraft and rpc_close_cash_bundle seals bundle against further deposits');

-- ===========================================================================
-- AREA 4: Security & RLS (anon + cross-tenant isolation)
-- ===========================================================================

-- 16. anon role cannot invoke write RPCs
SELECT throws_ok($$
  DO $t$
  DECLARE
    v_c bp_bh_ctx;
  BEGIN
    SELECT * INTO v_c FROM bp_bh_ctx;
    PERFORM set_config('role', 'anon', true);
    PERFORM set_config('request.jwt.claim.sub', '', true);
    PERFORM set_config('request.jwt.claim.role', 'anon', true);
    PERFORM set_config('request.jwt.claims', '{"role":"anon"}', true);
    PERFORM public.rpc_deposit(v_c.tenant_a, v_c.cust_a, 100, 'BDT', NULL);
  END $t$;
$$, NULL, NULL, 'T16: anon role is denied access to rpc_deposit');

-- 17. Cross-tenant authenticated user (Tenant B admin) cannot mutate Tenant A
SELECT throws_ok($$
  DO $t$
  DECLARE
    v_c bp_bh_ctx;
  BEGIN
    SELECT * INTO v_c FROM bp_bh_ctx;
    PERFORM set_config('role', 'authenticated', true);
    PERFORM set_config('request.jwt.claim.sub', v_c.user_b_id::text, true);
    PERFORM set_config('request.jwt.claim.role', 'authenticated', true);
    PERFORM set_config('request.jwt.claim.tenant_id', v_c.tenant_b::text, true);
    PERFORM set_config(
      'request.jwt.claims',
      jsonb_build_object(
        'sub', v_c.user_b_id::text,
        'role', 'authenticated',
        'email', 'bh_user_b@example.com',
        'tenant_id', v_c.tenant_b
      )::text,
      true
    );
    PERFORM public.rpc_create_bill(jsonb_build_object(
      'tenant_id', v_c.tenant_a,
      'kind', 'sales_invoice_wholesale',
      'from_profile_id', v_c.cust_a,
      'to_profile_id', v_c.tenant_prof_a,
      'currency_code', 'BDT',
      'lines', jsonb_build_array(
        jsonb_build_object('item_kind', 'charge', 'description', 'X-tenant', 'quantity', 1, 'unit_price', 10)
      )
    ));
  END $t$;
$$, NULL, NULL, 'T17: cross-tenant user (Tenant B) is denied rpc_create_bill on Tenant A');

SELECT * FROM finish();

ROLLBACK;
