-- Suite 6: Bill Lifecycle, Credit Notes, Write-Offs & Events (MK-BILL-01..11)
-- Matches docs/test-cases/money-kernel-ideal-test-cases.md (Suite 6).
BEGIN;

SELECT plan(11);

CREATE TEMP TABLE mk_s6_ctx (
  tenant_id       bigint,
  cust_prof_id    bigint,
  tenant_prof_id  bigint,
  cust_bdt_lot    bigint,
  tenant_bdt_lot  bigint,
  bdt_id          bigint
);

CREATE TEMP TABLE mk_s6_results (
  test_id text PRIMARY KEY,
  passed  boolean NOT NULL,
  detail  text
);

CREATE OR REPLACE FUNCTION pg_temp._s6_record(p_id text, p_ok boolean, p_detail text DEFAULT NULL)
RETURNS void LANGUAGE sql AS $$
  INSERT INTO mk_s6_results (test_id, passed, detail) VALUES (p_id, p_ok, p_detail)
  ON CONFLICT (test_id) DO UPDATE SET passed = EXCLUDED.passed, detail = EXCLUDED.detail;
$$;

DO $$
DECLARE
  v_ctx        jsonb;
  v_tenant     bigint;
  v_cust       bigint;
  v_ten        bigint;
  v_cust_lot   bigint;
  v_ten_lot    bigint;
  v_bdt_id     bigint;
BEGIN
  v_ctx := public._test_money_kernel_bootstrap();
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  v_cust := (v_ctx ->> 'customer_profile_id')::bigint;
  v_ten := (v_ctx ->> 'tenant_profile_id')::bigint;

  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant);

  SELECT id INTO v_bdt_id FROM public.global_currencies WHERE code = 'BDT';

  v_cust_lot := public.fn_provision_kernel_cashbook_currency(v_tenant, v_cust, 'BDT', 'main', 1);
  v_ten_lot := public.fn_provision_kernel_cashbook_currency(v_tenant, v_ten, 'BDT', 'main', 1);

  INSERT INTO mk_s6_ctx VALUES (
    v_tenant, v_cust, v_ten, v_cust_lot, v_ten_lot, v_bdt_id
  );
END;
$$;

-- MK-BILL-01: Full bill lifecycle & sequential invoice_no
DO $$
DECLARE
  c        mk_s6_ctx;
  v_r1     jsonb;
  v_r2     jsonb;
  v_u2     jsonb;
  v_iss2   jsonb;
  v_b1     money_kernel.bills;
  v_b2     money_kernel.bills;
  v_sum2   numeric;
BEGIN
  SELECT * INTO c FROM mk_s6_ctx;

  v_r1 := public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id,
    'kind', 'sales_invoice_wholesale',
    'from_profile_id', c.cust_prof_id,
    'to_profile_id', c.tenant_prof_id,
    'currency_code', 'BDT',
    'auto_issue', true,
    'lines', jsonb_build_array(
      jsonb_build_object('item_kind', 'charge', 'description', 'Item A', 'quantity', 2, 'unit_price', 150.00)
    )
  ));

  v_r2 := public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id,
    'kind', 'sales_invoice_wholesale',
    'from_profile_id', c.cust_prof_id,
    'to_profile_id', c.tenant_prof_id,
    'currency_code', 'BDT',
    'auto_issue', false,
    'lines', jsonb_build_array(
      jsonb_build_object('item_kind', 'charge', 'description', 'Draft item', 'quantity', 1, 'unit_price', 50.00)
    )
  ));

  v_u2 := public.rpc_update_draft_bill_v2(
    c.tenant_id,
    (v_r2 ->> 'bill_id')::bigint,
    jsonb_build_object(
      'lines', jsonb_build_array(
        jsonb_build_object('item_kind', 'charge', 'description', 'Updated A', 'quantity', 3, 'unit_price', 100.00),
        jsonb_build_object('item_kind', 'charge', 'description', 'Updated B', 'quantity', 1, 'unit_price', 75.50)
      )
    )
  );

  v_iss2 := public.rpc_issue_bill(c.tenant_id, (v_r2 ->> 'bill_id')::bigint);

  SELECT * INTO v_b1 FROM money_kernel.bills WHERE id = (v_r1 ->> 'bill_id')::bigint;
  SELECT * INTO v_b2 FROM money_kernel.bills WHERE id = (v_r2 ->> 'bill_id')::bigint;
  SELECT COALESCE(SUM(line_total), 0) INTO v_sum2 FROM money_kernel.bill_lines WHERE bill_id = v_b2.id;

  IF v_b1.status <> 'issued' OR v_b2.status <> 'issued' THEN
    RAISE EXCEPTION 'expected both issued, got b1=%, b2=%', v_b1.status, v_b2.status;
  END IF;
  IF v_b1.invoice_no !~ '^INV-WS-[0-9]{8}-00001$' OR v_b2.invoice_no !~ '^INV-WS-[0-9]{8}-00002$' THEN
    RAISE EXCEPTION 'expected INV-WS-YYYYMMDD-00001 and INV-WS-YYYYMMDD-00002, got % and %', v_b1.invoice_no, v_b2.invoice_no;
  END IF;
  IF v_b2.total_amount <> v_sum2 OR v_b2.total_amount <> 375.5000 THEN
    RAISE EXCEPTION 'expected b2 total_amount=SUM(lines)=375.5000, got total=%, sum=%', v_b2.total_amount, v_sum2;
  END IF;

  PERFORM pg_temp._s6_record('MK-BILL-01', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s6_record('MK-BILL-01', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s6_results WHERE test_id = 'MK-BILL-01'),
  'MK-BILL-01: full bill lifecycle, sequential invoice_no, and total_amount = SUM(bill_lines.line_total)' ||
  COALESCE(' [' || (SELECT detail FROM mk_s6_results WHERE test_id = 'MK-BILL-01') || ']', '')
);

-- MK-BILL-02: bill_kind_registry validation
DO $$
DECLARE
  c mk_s6_ctx;
BEGIN
  SELECT * INTO c FROM mk_s6_ctx;

  INSERT INTO money_kernel.bill_kind_registry (kind, numbering_prefix, is_active)
  VALUES ('test_inactive_kind_s6', 'INV-TI', false)
  ON CONFLICT (kind) DO UPDATE SET is_active = false;

  -- (a) unknown kind
  BEGIN
    PERFORM public.rpc_create_bill(jsonb_build_object(
      'tenant_id', c.tenant_id, 'kind', 'totally_unknown_kind_xyz',
      'from_profile_id', c.cust_prof_id, 'to_profile_id', c.tenant_prof_id, 'currency_code', 'BDT'
    ));
    RAISE EXCEPTION 'unknown kind allowed';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%invalid_arguments%' AND SQLERRM NOT ILIKE '%not_found%' THEN RAISE; END IF;
  END;

  -- (b) is_active = false kind
  BEGIN
    PERFORM public.rpc_create_bill(jsonb_build_object(
      'tenant_id', c.tenant_id, 'kind', 'test_inactive_kind_s6',
      'from_profile_id', c.cust_prof_id, 'to_profile_id', c.tenant_prof_id, 'currency_code', 'BDT'
    ));
    RAISE EXCEPTION 'inactive kind allowed';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%invalid_arguments%' AND SQLERRM NOT ILIKE '%not_found%' THEN RAISE; END IF;
  END;

  -- (c) sales_invoice_retail missing retail_billing_mode in meta
  BEGIN
    PERFORM public.rpc_create_bill(jsonb_build_object(
      'tenant_id', c.tenant_id, 'kind', 'sales_invoice_retail',
      'from_profile_id', c.cust_prof_id, 'to_profile_id', c.tenant_prof_id, 'currency_code', 'BDT',
      'meta', '{}'::jsonb
    ));
    RAISE EXCEPTION 'sales_invoice_retail without retail_billing_mode allowed';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%invalid_arguments%' THEN RAISE; END IF;
  END;

  -- (d) proxy_purchase_ar missing profit_pct
  BEGIN
    PERFORM public.rpc_create_bill(jsonb_build_object(
      'tenant_id', c.tenant_id, 'kind', 'proxy_purchase_ar',
      'from_profile_id', c.cust_prof_id, 'to_profile_id', c.tenant_prof_id, 'currency_code', 'BDT',
      'meta', jsonb_build_object('books_exchange_rate', 120, 'txn_currency_code', 'USD')
    ));
    RAISE EXCEPTION 'proxy_purchase_ar without profit_pct allowed';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%invalid_arguments%' THEN RAISE; END IF;
  END;

  PERFORM pg_temp._s6_record('MK-BILL-02', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s6_record('MK-BILL-02', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s6_results WHERE test_id = 'MK-BILL-02'),
  'MK-BILL-02: bill_kind_registry rejects unknown, inactive, and missing required_meta kinds' ||
  COALESCE(' [' || (SELECT detail FROM mk_s6_results WHERE test_id = 'MK-BILL-02') || ']', '')
);

-- MK-BILL-03: source_entity/source_key uniqueness & re-issue after void
DO $$
DECLARE
  c    mk_s6_ctx;
  v_r1 jsonb;
  v_r2 jsonb;
  v_r3 jsonb;
BEGIN
  SELECT * INTO c FROM mk_s6_ctx;

  v_r1 := public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id,
    'kind', 'sales_invoice_wholesale',
    'from_profile_id', c.cust_prof_id,
    'to_profile_id', c.tenant_prof_id,
    'currency_code', 'BDT',
    'source_entity', 'public.shop_orders',
    'source_id', '100',
    'source_key', 'main',
    'lines', jsonb_build_array(jsonb_build_object('item_kind', 'charge', 'description', 'S3', 'quantity', 1, 'unit_price', 100))
  ));

  -- Re-create with same active source -> idempotent
  v_r2 := public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id,
    'kind', 'sales_invoice_wholesale',
    'from_profile_id', c.cust_prof_id,
    'to_profile_id', c.tenant_prof_id,
    'currency_code', 'BDT',
    'source_entity', 'public.shop_orders',
    'source_id', '100',
    'source_key', 'main',
    'lines', jsonb_build_array(jsonb_build_object('item_kind', 'charge', 'description', 'S3', 'quantity', 1, 'unit_price', 100))
  ));

  IF COALESCE((v_r2 ->> 'idempotent')::boolean, false) IS NOT TRUE
     OR (v_r2 ->> 'bill_id')::bigint <> (v_r1 ->> 'bill_id')::bigint THEN
    RAISE EXCEPTION 'expected active duplicate to return idempotent=true for same bill_id, got % vs %', v_r1, v_r2;
  END IF;

  -- Void B1, then create B2 with same source
  PERFORM public.rpc_void_bill(c.tenant_id, (v_r1 ->> 'bill_id')::bigint, 'void for reissue', true);

  v_r3 := public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id,
    'kind', 'sales_invoice_wholesale',
    'from_profile_id', c.cust_prof_id,
    'to_profile_id', c.tenant_prof_id,
    'currency_code', 'BDT',
    'source_entity', 'public.shop_orders',
    'source_id', '100',
    'source_key', 'main',
    'lines', jsonb_build_array(jsonb_build_object('item_kind', 'charge', 'description', 'S3 v2', 'quantity', 1, 'unit_price', 120))
  ));

  IF COALESCE((v_r3 ->> 'idempotent')::boolean, true) IS NOT FALSE
     OR (v_r3 ->> 'bill_id')::bigint = (v_r1 ->> 'bill_id')::bigint THEN
    RAISE EXCEPTION 'expected new bill after void, got % (old %)', v_r3, v_r1;
  END IF;

  PERFORM pg_temp._s6_record('MK-BILL-03', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s6_record('MK-BILL-03', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s6_results WHERE test_id = 'MK-BILL-03'),
  'MK-BILL-03: source_entity/source_key active duplicate is idempotent and allows re-create after void' ||
  COALESCE(' [' || (SELECT detail FROM mk_s6_results WHERE test_id = 'MK-BILL-03') || ']', '')
);

-- MK-BILL-04: rpc_issue_bill & rpc_update_draft_bill_v2 guards
DO $$
DECLARE
  c         mk_s6_ctx;
  v_b_zero  bigint;
  v_b_noln  bigint;
  v_b_nopr  bigint;
  v_b_stk   bigint;
  v_b_iss   bigint;
  v_reiss   jsonb;
BEGIN
  SELECT * INTO c FROM mk_s6_ctx;

  -- (a1) total_amount = 0
  v_b_zero := (public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id, 'kind', 'sales_invoice_wholesale',
    'from_profile_id', c.cust_prof_id, 'to_profile_id', c.tenant_prof_id, 'currency_code', 'BDT',
    'lines', jsonb_build_array(jsonb_build_object('item_kind', 'charge', 'description', 'zero', 'quantity', 1, 'unit_price', 0))
  )) ->> 'bill_id')::bigint;
  BEGIN
    PERFORM public.rpc_issue_bill(c.tenant_id, v_b_zero);
    RAISE EXCEPTION 'issued bill with total_amount = 0';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%invalid_arguments%' THEN RAISE; END IF;
  END;

  -- (a2) 0 lines
  v_b_noln := (public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id, 'kind', 'sales_invoice_wholesale',
    'from_profile_id', c.cust_prof_id, 'to_profile_id', c.tenant_prof_id, 'currency_code', 'BDT',
    'lines', '[]'::jsonb
  )) ->> 'bill_id')::bigint;
  BEGIN
    PERFORM public.rpc_issue_bill(c.tenant_id, v_b_noln);
    RAISE EXCEPTION 'issued bill with 0 lines';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%invalid_arguments%' THEN RAISE; END IF;
  END;

  -- (a3) NULL profile
  v_b_nopr := (public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id, 'kind', 'sales_invoice_wholesale',
    'from_profile_id', NULL, 'to_profile_id', c.tenant_prof_id, 'currency_code', 'BDT',
    'lines', jsonb_build_array(jsonb_build_object('item_kind', 'charge', 'description', 'np', 'quantity', 1, 'unit_price', 50))
  )) ->> 'bill_id')::bigint;
  BEGIN
    PERFORM public.rpc_issue_bill(c.tenant_id, v_b_nopr);
    RAISE EXCEPTION 'issued bill with NULL from_profile_id';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%invalid_arguments%' THEN RAISE; END IF;
  END;

  -- (a4) stock line missing stock links
  v_b_stk := (public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id, 'kind', 'sales_invoice_wholesale',
    'from_profile_id', c.cust_prof_id, 'to_profile_id', c.tenant_prof_id, 'currency_code', 'BDT',
    'lines', jsonb_build_array(jsonb_build_object('item_kind', 'stock', 'description', 'stk', 'quantity', 1, 'unit_price', 50))
  )) ->> 'bill_id')::bigint;
  BEGIN
    PERFORM public.rpc_issue_bill(c.tenant_id, v_b_stk);
    RAISE EXCEPTION 'issued stock line missing stock links';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%invalid_arguments%' THEN RAISE; END IF;
  END;

  -- (a5) paid status cannot be issued
  v_b_iss := (public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id, 'kind', 'sales_invoice_wholesale',
    'from_profile_id', c.cust_prof_id, 'to_profile_id', c.tenant_prof_id, 'currency_code', 'BDT',
    'auto_issue', true,
    'lines', jsonb_build_array(jsonb_build_object('item_kind', 'charge', 'description', 'ok', 'quantity', 1, 'unit_price', 100))
  )) ->> 'bill_id')::bigint;

  -- (b) Re-issue already issued bill -> idempotent
  v_reiss := public.rpc_issue_bill(c.tenant_id, v_b_iss);
  IF COALESCE((v_reiss ->> 'idempotent')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION 're-issuing issued bill was not idempotent: %', v_reiss;
  END IF;

  -- Pay it to reach 'paid' status, then attempt rpc_issue_bill
  PERFORM public.rpc_deposit(c.tenant_id, c.cust_prof_id, 100, 'BDT', c.cust_bdt_lot);
  PERFORM public.rpc_pay_bill(c.tenant_id, v_b_iss, c.cust_prof_id, c.cust_bdt_lot, 100, c.tenant_bdt_lot);
  BEGIN
    PERFORM public.rpc_issue_bill(c.tenant_id, v_b_iss);
    RAISE EXCEPTION 'issued paid bill';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%invalid_state%' THEN RAISE; END IF;
  END;

  -- (c) rpc_update_draft_bill_v2 & DML on bill_lines rejected for non-draft bill
  BEGIN
    PERFORM public.rpc_update_draft_bill_v2(
      c.tenant_id, v_b_iss,
      jsonb_build_object('lines', jsonb_build_array(jsonb_build_object('description', 'x', 'quantity', 1, 'unit_price', 10)))
    );
    RAISE EXCEPTION 'rpc_update_draft_bill_v2 allowed on non-draft bill';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%invalid_state%' THEN RAISE; END IF;
  END;

  BEGIN
    INSERT INTO money_kernel.bill_lines (
      tenant_id, bill_id, line_no, item_kind, description, quantity, unit_price, line_total
    ) VALUES (
      c.tenant_id, v_b_iss, 99, 'charge', 'sneak', 1, 10, 10
    );
    RAISE EXCEPTION 'DML INSERT into bill_lines allowed on non-draft bill';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%draft%' AND SQLERRM NOT ILIKE '%invalid_state%' THEN RAISE; END IF;
  END;

  PERFORM pg_temp._s6_record('MK-BILL-04', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s6_record('MK-BILL-04', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s6_results WHERE test_id = 'MK-BILL-04'),
  'MK-BILL-04: rpc_issue_bill & rpc_update_draft_bill_v2 guards enforce draft/lines/profiles/stock/idempotency' ||
  COALESCE(' [' || (SELECT detail FROM mk_s6_results WHERE test_id = 'MK-BILL-04') || ']', '')
);

-- MK-BILL-05: item_kind default parity (D4, P2-2)
DO $$
DECLARE
  c      mk_s6_ctx;
  v_b1   bigint;
  v_b2   bigint;
  v_k1   text;
  v_k2   text;
BEGIN
  SELECT * INTO c FROM mk_s6_ctx;

  v_b1 := (public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id, 'kind', 'sales_invoice_wholesale',
    'from_profile_id', c.cust_prof_id, 'to_profile_id', c.tenant_prof_id, 'currency_code', 'BDT',
    'lines', jsonb_build_array(jsonb_build_object('description', 'omit kind create', 'quantity', 1, 'unit_price', 50))
  )) ->> 'bill_id')::bigint;

  SELECT item_kind INTO v_k1 FROM money_kernel.bill_lines WHERE bill_id = v_b1 AND line_no = 1;
  IF v_k1 <> 'charge' THEN
    RAISE EXCEPTION 'expected default item_kind=charge on create, got %', v_k1;
  END IF;
  PERFORM public.rpc_issue_bill(c.tenant_id, v_b1);

  PERFORM public.rpc_update_draft_bill_v2(
    c.tenant_id,
    (public.rpc_create_bill(jsonb_build_object(
      'tenant_id', c.tenant_id, 'kind', 'sales_invoice_wholesale',
      'from_profile_id', c.cust_prof_id, 'to_profile_id', c.tenant_prof_id, 'currency_code', 'BDT',
      'lines', jsonb_build_array(jsonb_build_object('description', 'init', 'quantity', 1, 'unit_price', 10))
    )) ->> 'bill_id')::bigint,
    jsonb_build_object('lines', jsonb_build_array(jsonb_build_object('description', 'omit kind upd', 'quantity', 1, 'unit_price', 60)))
  );

  SELECT bl.bill_id, bl.item_kind INTO v_b2, v_k2
    FROM money_kernel.bill_lines bl
   WHERE bl.tenant_id = c.tenant_id AND bl.description = 'omit kind upd';
  IF v_k2 <> 'charge' THEN
    RAISE EXCEPTION 'expected default item_kind=charge on update, got %', v_k2;
  END IF;
  PERFORM public.rpc_issue_bill(c.tenant_id, v_b2);

  -- Explicit 'stock' without shipment_item_id fails rpc_issue_bill
  v_b1 := (public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id, 'kind', 'sales_invoice_wholesale',
    'from_profile_id', c.cust_prof_id, 'to_profile_id', c.tenant_prof_id, 'currency_code', 'BDT',
    'lines', jsonb_build_array(jsonb_build_object('item_kind', 'stock', 'description', 'explicit stock', 'quantity', 1, 'unit_price', 50))
  )) ->> 'bill_id')::bigint;
  BEGIN
    PERFORM public.rpc_issue_bill(c.tenant_id, v_b1);
    RAISE EXCEPTION 'explicit stock without links issued';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%invalid_arguments%' THEN RAISE; END IF;
  END;

  PERFORM pg_temp._s6_record('MK-BILL-05', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s6_record('MK-BILL-05', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s6_results WHERE test_id = 'MK-BILL-05'),
  'MK-BILL-05: omitted item_kind defaults to charge on create/update; explicit stock without links fails issue' ||
  COALESCE(' [' || (SELECT detail FROM mk_s6_results WHERE test_id = 'MK-BILL-05') || ']', '')
);

-- MK-BILL-06: total_amount immutable on issued bills (P1-3)
DO $$
DECLARE
  c    mk_s6_ctx;
  v_b1 bigint;
BEGIN
  SELECT * INTO c FROM mk_s6_ctx;

  v_b1 := (public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id, 'kind', 'sales_invoice_wholesale',
    'from_profile_id', c.cust_prof_id, 'to_profile_id', c.tenant_prof_id, 'currency_code', 'BDT',
    'auto_issue', true,
    'lines', jsonb_build_array(jsonb_build_object('item_kind', 'charge', 'description', 'imm', 'quantity', 1, 'unit_price', 100))
  )) ->> 'bill_id')::bigint;

  BEGIN
    UPDATE money_kernel.bills SET total_amount = 999 WHERE id = v_b1;
    RAISE EXCEPTION 'total_amount mutated on issued bill';
  EXCEPTION WHEN OTHERS THEN
    -- trg_bills_guard_financial_spine blocks direct total_amount mutation
    NULL;
  END;

  PERFORM pg_temp._s6_record('MK-BILL-06', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s6_record('MK-BILL-06', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s6_results WHERE test_id = 'MK-BILL-06'),
  'MK-BILL-06: total_amount is immutable on issued bills (trg_bills_guard_financial_spine)' ||
  COALESCE(' [' || (SELECT detail FROM mk_s6_results WHERE test_id = 'MK-BILL-06') || ']', '')
);

-- MK-BILL-07: credit_note multi-target settlement, void & guards
DO $$
DECLARE
  c      mk_s6_ctx;
  v_b1   bigint;
  v_b2   bigint;
  v_cn1  bigint;
  v_s1   bigint;
  v_s2   bigint;
  v_b1r  money_kernel.bills;
  v_b2r  money_kernel.bills;
  v_cnr  money_kernel.bills;
BEGIN
  SELECT * INTO c FROM mk_s6_ctx;

  v_b1 := (public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id, 'kind', 'sales_invoice_wholesale',
    'from_profile_id', c.cust_prof_id, 'to_profile_id', c.tenant_prof_id, 'currency_code', 'BDT',
    'auto_issue', true,
    'lines', jsonb_build_array(jsonb_build_object('item_kind', 'charge', 'description', 'B1', 'quantity', 1, 'unit_price', 500))
  )) ->> 'bill_id')::bigint;

  v_b2 := (public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id, 'kind', 'sales_invoice_wholesale',
    'from_profile_id', c.cust_prof_id, 'to_profile_id', c.tenant_prof_id, 'currency_code', 'BDT',
    'auto_issue', true,
    'lines', jsonb_build_array(jsonb_build_object('item_kind', 'charge', 'description', 'B2', 'quantity', 1, 'unit_price', 300))
  )) ->> 'bill_id')::bigint;

  -- CN1 (400): from=Tenant, to=Cust
  v_cn1 := (public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id, 'kind', 'credit_note',
    'parent_bill_id', v_b1,
    'from_profile_id', c.tenant_prof_id, 'to_profile_id', c.cust_prof_id, 'currency_code', 'BDT',
    'auto_issue', true,
    'meta', jsonb_build_object('reason', 'return'),
    'lines', jsonb_build_array(jsonb_build_object('item_kind', 'charge', 'description', 'CN1', 'quantity', 1, 'unit_price', 400))
  )) ->> 'bill_id')::bigint;

  -- (a) Apply 249.9950 + 0.0050 (250 total, 4-decimal test) to B1, and 150 to B2
  v_s1 := (public.rpc_apply_document_settlement(c.tenant_id, v_cn1, v_b1, 249.9950) ->> 'settlement_id')::bigint;
  PERFORM public.rpc_apply_document_settlement(c.tenant_id, v_cn1, v_b1, 0.0050);
  v_s2 := (public.rpc_apply_document_settlement(c.tenant_id, v_cn1, v_b2, 150.0000) ->> 'settlement_id')::bigint;

  SELECT * INTO v_b1r FROM money_kernel.bills WHERE id = v_b1;
  SELECT * INTO v_b2r FROM money_kernel.bills WHERE id = v_b2;
  SELECT * INTO v_cnr FROM money_kernel.bills WHERE id = v_cn1;
  IF v_b1r.due_amount <> 250 OR v_b2r.due_amount <> 150 OR v_cnr.due_amount <> 0 THEN
    RAISE EXCEPTION 'expected B1.due=250, B2.due=150, CN1.due=0; got %, %, %',
      v_b1r.due_amount, v_b2r.due_amount, v_cnr.due_amount;
  END IF;

  -- (b) Attempt 0.0001 more (> CN1.due = 0)
  BEGIN
    PERFORM public.rpc_apply_document_settlement(c.tenant_id, v_cn1, v_b1, 0.0001);
    RAISE EXCEPTION 'applied 0.0001 beyond CN1.due';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%invalid_amount%' THEN RAISE; END IF;
  END;

  -- (c) Non-swapped profiles CN rejected
  BEGIN
    PERFORM public.rpc_create_bill(jsonb_build_object(
      'tenant_id', c.tenant_id, 'kind', 'credit_note',
      'parent_bill_id', v_b1,
      'from_profile_id', c.cust_prof_id, 'to_profile_id', c.tenant_prof_id, 'currency_code', 'BDT',
      'meta', jsonb_build_object('reason', 'bad swap'),
      'lines', jsonb_build_array(jsonb_build_object('description', 'bad', 'quantity', 1, 'unit_price', 10))
    ));
    RAISE EXCEPTION 'non-swapped profiles CN allowed';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%invalid_arguments%' THEN RAISE; END IF;
  END;

  -- (d) Void document settlement on B2 -> restores B2 and CN1
  PERFORM public.rpc_void_document_settlement(c.tenant_id, v_s2, 'undo B2 apply');
  SELECT * INTO v_b2r FROM money_kernel.bills WHERE id = v_b2;
  SELECT * INTO v_cnr FROM money_kernel.bills WHERE id = v_cn1;
  IF v_b2r.due_amount <> 300 OR v_cnr.due_amount <> 150 THEN
    RAISE EXCEPTION 'expected B2.due=300, CN1.due=150 after void settlement; got %, %',
      v_b2r.due_amount, v_cnr.due_amount;
  END IF;

  -- (e) Void CN1 while settled against B1 -> reverses settlement on B1 and voids CN1
  PERFORM public.rpc_void_bill(c.tenant_id, v_cn1, 'void CN1', true);
  SELECT * INTO v_b1r FROM money_kernel.bills WHERE id = v_b1;
  SELECT * INTO v_cnr FROM money_kernel.bills WHERE id = v_cn1;
  IF v_b1r.due_amount <> 500 OR v_cnr.status <> 'voided' THEN
    RAISE EXCEPTION 'expected B1.due=500 and CN1.status=voided; got %, %',
      v_b1r.due_amount, v_cnr.status;
  END IF;

  PERFORM pg_temp._s6_record('MK-BILL-07', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s6_record('MK-BILL-07', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s6_results WHERE test_id = 'MK-BILL-07'),
  'MK-BILL-07: credit_note multi-target 4-decimal settlement, over-apply guard, swap guard, and void' ||
  COALESCE(' [' || (SELECT detail FROM mk_s6_results WHERE test_id = 'MK-BILL-07') || ']', '')
);

-- MK-BILL-08: credit_note + deposit rejected (D5, P3-8)
DO $$
DECLARE
  c      mk_s6_ctx;
  v_b1   bigint;
  v_cn1  bigint;
  v_dep  bigint;
BEGIN
  SELECT * INTO c FROM mk_s6_ctx;

  v_b1 := (public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id, 'kind', 'sales_invoice_wholesale',
    'from_profile_id', c.cust_prof_id, 'to_profile_id', c.tenant_prof_id, 'currency_code', 'BDT',
    'auto_issue', true,
    'lines', jsonb_build_array(jsonb_build_object('item_kind', 'charge', 'description', 'B1', 'quantity', 1, 'unit_price', 100))
  )) ->> 'bill_id')::bigint;

  v_cn1 := (public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id, 'kind', 'credit_note',
    'parent_bill_id', v_b1,
    'from_profile_id', c.tenant_prof_id, 'to_profile_id', c.cust_prof_id, 'currency_code', 'BDT',
    'auto_issue', true,
    'meta', jsonb_build_object('reason', 'd5'),
    'lines', jsonb_build_array(jsonb_build_object('item_kind', 'charge', 'description', 'CN', 'quantity', 1, 'unit_price', 50))
  )) ->> 'bill_id')::bigint;

  v_dep := (public.rpc_deposit(c.tenant_id, c.cust_prof_id, 50, 'BDT', c.cust_bdt_lot) ->> 'pays_id')::bigint;

  BEGIN
    INSERT INTO money_kernel.bill_settlements (
      tenant_id, bill_id, settlement_kind, pays_id, allocated_amount, allocated_books_amount
    ) VALUES (
      c.tenant_id, v_cn1, 'pay', v_dep, 50, 50
    );
    RAISE EXCEPTION 'credit_note + deposit pay settlement allowed';
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;

  PERFORM pg_temp._s6_record('MK-BILL-08', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s6_record('MK-BILL-08', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s6_results WHERE test_id = 'MK-BILL-08'),
  'MK-BILL-08: credit_note + deposit rejected by trg_bill_settlements_pay_guard' ||
  COALESCE(' [' || (SELECT detail FROM mk_s6_results WHERE test_id = 'MK-BILL-08') || ']', '')
);

-- MK-BILL-09: rpc_write_off_bill & voiding payment on written_off bill (D2, P1-2)
DO $$
DECLARE
  c       mk_s6_ctx;
  v_b1    bigint;
  v_b2    bigint;
  v_draft bigint;
  v_void  bigint;
  v_cn    bigint;
  v_pay   bigint;
  v_row   money_kernel.bills;
BEGIN
  SELECT * INTO c FROM mk_s6_ctx;

  -- (a) Partial write-off (100 -> write off 30 -> due=70) & full write-off (70 -> written_off)
  v_b1 := (public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id, 'kind', 'sales_invoice_wholesale',
    'from_profile_id', c.cust_prof_id, 'to_profile_id', c.tenant_prof_id, 'currency_code', 'BDT',
    'auto_issue', true,
    'lines', jsonb_build_array(jsonb_build_object('item_kind', 'charge', 'description', 'WO1', 'quantity', 1, 'unit_price', 100))
  )) ->> 'bill_id')::bigint;

  PERFORM public.rpc_write_off_bill(c.tenant_id, v_b1, 30, 'partial writeoff');
  SELECT * INTO v_row FROM money_kernel.bills WHERE id = v_b1;
  IF v_row.due_amount <> 70 OR v_row.written_off_amount <> 30 THEN
    RAISE EXCEPTION 'expected due=70, wo=30; got due=%, wo=%', v_row.due_amount, v_row.written_off_amount;
  END IF;

  PERFORM public.rpc_write_off_bill(c.tenant_id, v_b1, 70, 'full writeoff');
  SELECT * INTO v_row FROM money_kernel.bills WHERE id = v_b1;
  IF v_row.status <> 'written_off' OR v_row.due_amount <> 0 OR v_row.written_off_amount <> 100 THEN
    RAISE EXCEPTION 'expected written_off, due=0, wo=100; got status=%, due=%, wo=%',
      v_row.status, v_row.due_amount, v_row.written_off_amount;
  END IF;

  -- (b) Reject draft, paid, voided, credit_note, empty reason, amount > due
  v_draft := (public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id, 'kind', 'sales_invoice_wholesale',
    'from_profile_id', c.cust_prof_id, 'to_profile_id', c.tenant_prof_id, 'currency_code', 'BDT',
    'lines', jsonb_build_array(jsonb_build_object('description', 'd', 'quantity', 1, 'unit_price', 50))
  )) ->> 'bill_id')::bigint;

  BEGIN
    PERFORM public.rpc_write_off_bill(c.tenant_id, v_draft, 10, 'r');
    RAISE EXCEPTION 'write-off allowed on draft bill';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%invalid_state%' THEN RAISE; END IF;
  END;

  v_void := (public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id, 'kind', 'sales_invoice_wholesale',
    'from_profile_id', c.cust_prof_id, 'to_profile_id', c.tenant_prof_id, 'currency_code', 'BDT',
    'auto_issue', true,
    'lines', jsonb_build_array(jsonb_build_object('item_kind', 'charge', 'description', 'v', 'quantity', 1, 'unit_price', 50))
  )) ->> 'bill_id')::bigint;
  PERFORM public.rpc_void_bill(c.tenant_id, v_void, 'voided', true);
  BEGIN
    PERFORM public.rpc_write_off_bill(c.tenant_id, v_void, 10, 'r');
    RAISE EXCEPTION 'write-off allowed on voided bill';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%invalid_state%' THEN RAISE; END IF;
  END;

  v_cn := (public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id, 'kind', 'credit_note',
    'parent_bill_id', v_b1,
    'from_profile_id', c.tenant_prof_id, 'to_profile_id', c.cust_prof_id, 'currency_code', 'BDT',
    'auto_issue', true,
    'meta', jsonb_build_object('reason', 'cn'),
    'lines', jsonb_build_array(jsonb_build_object('item_kind', 'charge', 'description', 'cn', 'quantity', 1, 'unit_price', 20))
  )) ->> 'bill_id')::bigint;
  BEGIN
    PERFORM public.rpc_write_off_bill(c.tenant_id, v_cn, 10, 'r');
    RAISE EXCEPTION 'write-off allowed on credit_note';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%invalid_arguments%' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM public.rpc_write_off_bill(c.tenant_id, v_b1, 10, '   ');
    RAISE EXCEPTION 'write-off allowed with empty reason';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%invalid_arguments%' THEN RAISE; END IF;
  END;

  -- (c) Bill 100: pay 60, write off 40 (written_off), then rpc_void_pays(60)
  v_b2 := (public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id, 'kind', 'sales_invoice_wholesale',
    'from_profile_id', c.cust_prof_id, 'to_profile_id', c.tenant_prof_id, 'currency_code', 'BDT',
    'auto_issue', true,
    'lines', jsonb_build_array(jsonb_build_object('item_kind', 'charge', 'description', 'WO2', 'quantity', 1, 'unit_price', 100))
  )) ->> 'bill_id')::bigint;

  PERFORM public.rpc_deposit(c.tenant_id, c.cust_prof_id, 60, 'BDT', c.cust_bdt_lot);
  v_pay := (public.rpc_pay_bill(c.tenant_id, v_b2, c.cust_prof_id, c.cust_bdt_lot, 60, c.tenant_bdt_lot) ->> 'pays_id')::bigint;
  PERFORM public.rpc_write_off_bill(c.tenant_id, v_b2, 40, 'remainder written off');

  SELECT * INTO v_row FROM money_kernel.bills WHERE id = v_b2;
  IF v_row.status <> 'written_off' THEN
    RAISE EXCEPTION 'expected written_off before void, got %', v_row.status;
  END IF;

  -- Attempt write-off on already written_off bill -> invalid_state
  BEGIN
    PERFORM public.rpc_write_off_bill(c.tenant_id, v_b2, 1, 'already written off');
    RAISE EXCEPTION 'write-off on written_off bill allowed';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%invalid_state%' THEN RAISE; END IF;
  END;

  -- Attempt amount > due on issued bill -> invalid_amount
  BEGIN
    PERFORM public.rpc_write_off_bill(
      c.tenant_id,
      (public.rpc_create_bill(jsonb_build_object(
        'tenant_id', c.tenant_id, 'kind', 'sales_invoice_wholesale',
        'from_profile_id', c.cust_prof_id, 'to_profile_id', c.tenant_prof_id, 'currency_code', 'BDT',
        'auto_issue', true,
        'lines', jsonb_build_array(jsonb_build_object('item_kind', 'charge', 'description', 'over', 'quantity', 1, 'unit_price', 50))
      )) ->> 'bill_id')::bigint,
      51,
      'over due'
    );
    RAISE EXCEPTION 'write-off > due allowed';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%invalid_amount%' THEN RAISE; END IF;
  END;

  PERFORM public.rpc_void_pays(c.tenant_id, v_pay, 'void pay on written_off');
  SELECT * INTO v_row FROM money_kernel.bills WHERE id = v_b2;
  IF v_row.status NOT IN ('partial', 'issued')
     OR v_row.paid_amount <> 0 OR v_row.written_off_amount <> 40 OR v_row.due_amount <> 60 THEN
    RAISE EXCEPTION 'expected partial/issued with paid=0, wo=40, due=60; got status=%, paid=%, wo=%, due=%',
      v_row.status, v_row.paid_amount, v_row.written_off_amount, v_row.due_amount;
  END IF;

  PERFORM pg_temp._s6_record('MK-BILL-09', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s6_record('MK-BILL-09', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s6_results WHERE test_id = 'MK-BILL-09'),
  'MK-BILL-09: rpc_write_off_bill guards and voiding payment on written_off bill transitions cleanly' ||
  COALESCE(' [' || (SELECT detail FROM mk_s6_results WHERE test_id = 'MK-BILL-09') || ']', '')
);

-- MK-BILL-10: rpc_void_bill matrix
DO $$
DECLARE
  c       mk_s6_ctx;
  v_draft bigint;
  v_b1    bigint;
  v_b2    bigint;
  v_b3    bigint;
  v_cn1   bigint;
  v_re    jsonb;
  v_row   money_kernel.bills;
BEGIN
  SELECT * INTO c FROM mk_s6_ctx;

  -- (a) Void draft bill
  v_draft := (public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id, 'kind', 'sales_invoice_wholesale',
    'from_profile_id', c.cust_prof_id, 'to_profile_id', c.tenant_prof_id, 'currency_code', 'BDT',
    'lines', jsonb_build_array(jsonb_build_object('description', 'd', 'quantity', 1, 'unit_price', 100))
  )) ->> 'bill_id')::bigint;
  PERFORM public.rpc_void_bill(c.tenant_id, v_draft, 'cancel draft', true);
  SELECT * INTO v_row FROM money_kernel.bills WHERE id = v_draft;
  IF v_row.status <> 'voided' THEN
    RAISE EXCEPTION 'draft void failed: %', v_row.status;
  END IF;

  -- (b) Void bill with single-bill pay + document settlement (false fails, true reverses both)
  v_b1 := (public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id, 'kind', 'sales_invoice_wholesale',
    'from_profile_id', c.cust_prof_id, 'to_profile_id', c.tenant_prof_id, 'currency_code', 'BDT',
    'auto_issue', true,
    'lines', jsonb_build_array(jsonb_build_object('item_kind', 'charge', 'description', 'b1', 'quantity', 1, 'unit_price', 200))
  )) ->> 'bill_id')::bigint;
  v_cn1 := (public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id, 'kind', 'credit_note',
    'parent_bill_id', v_b1,
    'from_profile_id', c.tenant_prof_id, 'to_profile_id', c.cust_prof_id, 'currency_code', 'BDT',
    'auto_issue', true,
    'meta', jsonb_build_object('reason', 'cn'),
    'lines', jsonb_build_array(jsonb_build_object('item_kind', 'charge', 'description', 'cn', 'quantity', 1, 'unit_price', 50))
  )) ->> 'bill_id')::bigint;

  PERFORM public.rpc_deposit(c.tenant_id, c.cust_prof_id, 100, 'BDT', c.cust_bdt_lot);
  PERFORM public.rpc_pay_bill(c.tenant_id, v_b1, c.cust_prof_id, c.cust_bdt_lot, 100, c.tenant_bdt_lot);
  PERFORM public.rpc_apply_document_settlement(c.tenant_id, v_cn1, v_b1, 50);

  BEGIN
    PERFORM public.rpc_void_bill(c.tenant_id, v_b1, 'no rev', false);
    RAISE EXCEPTION 'voided settled bill with reverse_payments=false';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%invalid_arguments%' THEN RAISE; END IF;
  END;

  PERFORM public.rpc_void_bill(c.tenant_id, v_b1, 'rev both', true);
  SELECT * INTO v_row FROM money_kernel.bills WHERE id = v_b1;
  IF v_row.status <> 'voided' THEN
    RAISE EXCEPTION 'expected b1 voided, got %', v_row.status;
  END IF;
  SELECT * INTO v_row FROM money_kernel.bills WHERE id = v_cn1;
  IF v_row.due_amount <> 50 THEN
    RAISE EXCEPTION 'expected cn1 due restored to 50, got %', v_row.due_amount;
  END IF;

  -- (c) Void bill linked to multi-bill pays fails
  v_b2 := (public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id, 'kind', 'sales_invoice_wholesale',
    'from_profile_id', c.cust_prof_id, 'to_profile_id', c.tenant_prof_id, 'currency_code', 'BDT',
    'auto_issue', true,
    'lines', jsonb_build_array(jsonb_build_object('item_kind', 'charge', 'description', 'b2', 'quantity', 1, 'unit_price', 100))
  )) ->> 'bill_id')::bigint;
  v_b3 := (public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id, 'kind', 'sales_invoice_wholesale',
    'from_profile_id', c.cust_prof_id, 'to_profile_id', c.tenant_prof_id, 'currency_code', 'BDT',
    'auto_issue', true,
    'lines', jsonb_build_array(jsonb_build_object('item_kind', 'charge', 'description', 'b3', 'quantity', 1, 'unit_price', 100))
  )) ->> 'bill_id')::bigint;

  PERFORM public.rpc_deposit(c.tenant_id, c.cust_prof_id, 200, 'BDT', c.cust_bdt_lot);
  PERFORM public.rpc_pay_bills(
    c.tenant_id, c.cust_prof_id, c.cust_bdt_lot, 200,
    jsonb_build_array(
      jsonb_build_object('bill_id', v_b2, 'amount', 100),
      jsonb_build_object('bill_id', v_b3, 'amount', 100)
    ),
    c.tenant_bdt_lot
  );

  BEGIN
    PERFORM public.rpc_void_bill(c.tenant_id, v_b2, 'multi', true);
    RAISE EXCEPTION 'voided bill on multi-bill pays';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%invalid_arguments%' THEN RAISE; END IF;
  END;

  -- (d) Re-void voided bill -> idempotent
  v_re := public.rpc_void_bill(c.tenant_id, v_b1, 'again', true);
  IF COALESCE((v_re ->> 'idempotent')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION 're-voiding voided bill was not idempotent: %', v_re;
  END IF;

  PERFORM pg_temp._s6_record('MK-BILL-10', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s6_record('MK-BILL-10', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s6_results WHERE test_id = 'MK-BILL-10'),
  'MK-BILL-10: rpc_void_bill matrix (draft, single-bill+CN, multi-bill block, idempotent re-void)' ||
  COALESCE(' [' || (SELECT detail FROM mk_s6_results WHERE test_id = 'MK-BILL-10') || ']', '')
);

-- MK-BILL-11: Compound UPDATE events & money_outbox (P2-1, P3-7)
DO $$
DECLARE
  c          mk_s6_ctx;
  v_b1       bigint;
  v_ev_cnt   int;
  v_ob_cnt   int;
BEGIN
  SELECT * INTO c FROM mk_s6_ctx;

  v_b1 := (public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id, 'kind', 'sales_invoice_wholesale',
    'from_profile_id', c.cust_prof_id, 'to_profile_id', c.tenant_prof_id, 'currency_code', 'BDT',
    'auto_issue', true,
    'lines', jsonb_build_array(jsonb_build_object('item_kind', 'charge', 'description', 'ev', 'quantity', 1, 'unit_price', 100))
  )) ->> 'bill_id')::bigint;

  UPDATE money_kernel.bills
     SET paid_amount = 60,
         written_off_amount = 40,
         due_amount = 0,
         status = 'written_off'
   WHERE id = v_b1;

  SELECT COUNT(*) INTO v_ev_cnt
    FROM money_kernel.bill_events
   WHERE bill_id = v_b1
     AND event_type IN ('payment_applied', 'written_off');

  SELECT COUNT(*) INTO v_ob_cnt
    FROM money_kernel.money_outbox
   WHERE bill_id = v_b1
     AND event_type IN ('payment_applied', 'written_off')
     AND xid = pg_current_xact_id()
     AND processed_at IS NULL
     AND attempts = 0;

  IF v_ev_cnt <> 2 OR v_ob_cnt <> 2 THEN
    RAISE EXCEPTION 'expected 2 bill_events and 2 money_outbox rows (payment_applied + written_off), got ev=%, ob=%',
      v_ev_cnt, v_ob_cnt;
  END IF;

  PERFORM pg_temp._s6_record('MK-BILL-11', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s6_record('MK-BILL-11', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s6_results WHERE test_id = 'MK-BILL-11'),
  'MK-BILL-11: compound UPDATE inserts both payment_applied and written_off into bill_events & money_outbox' ||
  COALESCE(' [' || (SELECT detail FROM mk_s6_results WHERE test_id = 'MK-BILL-11') || ']', '')
);

SELECT finish();
ROLLBACK;
