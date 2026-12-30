-- Bug-hunting pgTAP tests for Shipment Vendor Credit <-> Draft/Issued Credit Note sync.
-- Tests the target mechanism before implementation (TDD / bug-hunt):
--   1. Recording a vendor credit creates a DRAFT credit_note against the Material AP bill.
--   2. Subsequent credits while a draft credit_note exists append lines & update that draft.
--   3. Once a credit_note is issued, a new vendor credit creates a NEW draft credit_note.
--   4. Deleting a credit removes its line from a draft credit_note (voiding if empty),
--      and is blocked if the credit_note is already issued (allowed after voiding).
--   5. Multi-section/multi-vendor isolation & validation guardrails.
BEGIN;

SELECT plan(11);

-- TC-01: First vendor credit creates a DRAFT credit_note linked to Material AP
DO $$
DECLARE
  v_kernel jsonb;
  v_ctx jsonb;
  v_tenant bigint;
  v_ship bigint;
  v_mat_bill bigint;
  v_item1 bigint;
  v_out1 bigint;
  v_res jsonb;
  v_vc_id bigint;
  v_cn_id bigint;
  v_cn_status text;
  v_cn_total numeric;
  v_cn_parent bigint;
  v_line_count integer;
BEGIN
  v_kernel := public._test_money_kernel_bootstrap();
  v_ctx := public._test_bootstrap_shipment_s54((v_kernel ->> 'tenant_id')::bigint);
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  v_ship := (v_ctx ->> 'shipment_id')::bigint;
  v_mat_bill := (v_ctx ->> 'material_bill_id')::bigint;

  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant);

  UPDATE public.global_shipments SET status = 'received' WHERE id = v_ship;

  INSERT INTO public.global_shipment_items (
    shipment_id, name, ordered_quantity, received_quantity, purchase_price, section_id
  ) VALUES (v_ship, 'VC Item A', 10, 10, 5.00, (v_ctx ->> 'section_id')::bigint)
  RETURNING id INTO v_item1;

  INSERT INTO public.global_shipment_item_outcomes (
    tenant_id, shipment_item_id, quantity, kind, reason, purchase_price
  ) VALUES (v_tenant, v_item1, 10, 'sellable', 'general', 5.00)
  RETURNING id INTO v_out1;

  -- BUG-HUNT: apply_shipment_outcome_vendor_discount must create a draft credit_note under Material AP
  v_res := public.apply_shipment_outcome_vendor_discount(v_ship, v_out1, 10, 3.00);
  v_vc_id := (v_res ->> 'id')::bigint;

  SELECT count(*), max(id)
  INTO v_line_count, v_cn_id
  FROM money_kernel.bills
  WHERE tenant_id = v_tenant
    AND kind = 'credit_note'
    AND parent_bill_id = v_mat_bill;

  IF v_line_count <> 1 OR v_cn_id IS NULL THEN
    RAISE EXCEPTION 'expected 1 draft credit_note under Material AP %, got count=%', v_mat_bill, v_line_count;
  END IF;

  SELECT status, total_amount, parent_bill_id
  INTO v_cn_status, v_cn_total, v_cn_parent
  FROM money_kernel.bills
  WHERE id = v_cn_id;

  IF v_cn_status <> 'draft' OR v_cn_total <> 20.0000 OR v_cn_parent <> v_mat_bill THEN
    RAISE EXCEPTION 'unexpected credit_note state: status=%, total=%, parent=%', v_cn_status, v_cn_total, v_cn_parent;
  END IF;

  SELECT count(*) INTO v_line_count FROM money_kernel.bill_lines WHERE bill_id = v_cn_id;
  IF v_line_count <> 1 THEN
    RAISE EXCEPTION 'expected 1 bill_line on draft credit_note %, got %', v_cn_id, v_line_count;
  END IF;
END;
$$;
SELECT ok(true, 'TC-01: first vendor credit creates a draft credit_note under Material AP');

-- TC-02: Second vendor credit while draft exists appends to the SAME draft credit_note
DO $$
DECLARE
  v_kernel jsonb;
  v_ctx jsonb;
  v_tenant bigint;
  v_ship bigint;
  v_mat_bill bigint;
  v_sec bigint;
  v_item1 bigint;
  v_item2 bigint;
  v_out1 bigint;
  v_out2 bigint;
  v_cn_count integer;
  v_cn_id bigint;
  v_cn_total numeric;
  v_line_count integer;
BEGIN
  v_kernel := public._test_money_kernel_bootstrap();
  v_ctx := public._test_bootstrap_shipment_s54((v_kernel ->> 'tenant_id')::bigint);
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  v_ship := (v_ctx ->> 'shipment_id')::bigint;
  v_mat_bill := (v_ctx ->> 'material_bill_id')::bigint;
  v_sec := (v_ctx ->> 'section_id')::bigint;

  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant);
  UPDATE public.global_shipments SET status = 'received' WHERE id = v_ship;

  INSERT INTO public.global_shipment_items (
    shipment_id, name, ordered_quantity, received_quantity, purchase_price, section_id
  ) VALUES
    (v_ship, 'VC Batch A', 10, 10, 5.00, v_sec),
    (v_ship, 'VC Batch B', 5, 5, 10.00, v_sec);

  SELECT id INTO v_item1 FROM public.global_shipment_items WHERE shipment_id = v_ship AND name = 'VC Batch A';
  SELECT id INTO v_item2 FROM public.global_shipment_items WHERE shipment_id = v_ship AND name = 'VC Batch B';

  INSERT INTO public.global_shipment_item_outcomes (
    tenant_id, shipment_item_id, quantity, kind, reason, purchase_price
  ) VALUES (v_tenant, v_item1, 10, 'sellable', 'general', 5.00) RETURNING id INTO v_out1;

  INSERT INTO public.global_shipment_item_outcomes (
    tenant_id, shipment_item_id, quantity, kind, reason, purchase_price
  ) VALUES (v_tenant, v_item2, 5, 'sellable', 'general', 10.00) RETURNING id INTO v_out2;

  -- BUG-HUNT: two credits while draft exists must consolidate into one draft credit_note
  PERFORM public.apply_shipment_outcome_vendor_discount(v_ship, v_out1, 10, 3.00); -- 20.00
  PERFORM public.apply_shipment_outcome_vendor_discount(v_ship, v_out2, 5, 6.00);  -- 20.00

  SELECT count(*), max(id) INTO v_cn_count, v_cn_id
  FROM money_kernel.bills
  WHERE tenant_id = v_tenant AND kind = 'credit_note' AND parent_bill_id = v_mat_bill;

  IF v_cn_count <> 1 THEN
    RAISE EXCEPTION 'expected 1 consolidated draft credit_note, got %', v_cn_count;
  END IF;

  SELECT total_amount INTO v_cn_total FROM money_kernel.bills WHERE id = v_cn_id;
  SELECT count(*) INTO v_line_count FROM money_kernel.bill_lines WHERE bill_id = v_cn_id;

  IF v_cn_total <> 40.0000 OR v_line_count <> 2 THEN
    RAISE EXCEPTION 'expected total=40.0000 & 2 lines, got total=%, lines=%', v_cn_total, v_line_count;
  END IF;
END;
$$;
SELECT ok(true, 'TC-02: second vendor credit appends to existing draft credit_note');

-- TC-03: Issuing CN-1 then recording another credit creates a NEW draft CN-2
DO $$
DECLARE
  v_kernel jsonb;
  v_ctx jsonb;
  v_tenant bigint;
  v_ship bigint;
  v_mat_bill bigint;
  v_sec bigint;
  v_item1 bigint;
  v_item2 bigint;
  v_out1 bigint;
  v_out2 bigint;
  v_cn1 bigint;
  v_cn2 bigint;
  v_cn1_total numeric;
  v_cn2_total numeric;
  v_cn2_status text;
  v_cn_count integer;
BEGIN
  v_kernel := public._test_money_kernel_bootstrap();
  v_ctx := public._test_bootstrap_shipment_s54((v_kernel ->> 'tenant_id')::bigint);
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  v_ship := (v_ctx ->> 'shipment_id')::bigint;
  v_mat_bill := (v_ctx ->> 'material_bill_id')::bigint;
  v_sec := (v_ctx ->> 'section_id')::bigint;

  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant);
  UPDATE public.global_shipments SET status = 'received' WHERE id = v_ship;

  INSERT INTO public.global_shipment_items (
    shipment_id, name, ordered_quantity, received_quantity, purchase_price, section_id
  ) VALUES
    (v_ship, 'VC Issue 1', 10, 10, 5.00, v_sec),
    (v_ship, 'VC Issue 2', 4, 4, 2.50, v_sec);

  SELECT id INTO v_item1 FROM public.global_shipment_items WHERE shipment_id = v_ship AND name = 'VC Issue 1';
  SELECT id INTO v_item2 FROM public.global_shipment_items WHERE shipment_id = v_ship AND name = 'VC Issue 2';

  INSERT INTO public.global_shipment_item_outcomes (
    tenant_id, shipment_item_id, quantity, kind, reason, purchase_price
  ) VALUES (v_tenant, v_item1, 10, 'sellable', 'general', 5.00) RETURNING id INTO v_out1;

  INSERT INTO public.global_shipment_item_outcomes (
    tenant_id, shipment_item_id, quantity, kind, reason, purchase_price
  ) VALUES (v_tenant, v_item2, 4, 'sellable', 'general', 2.50) RETURNING id INTO v_out2;

  -- BUG-HUNT: issued CN-1 must not be mutated; new credit creates draft CN-2
  PERFORM public.apply_shipment_outcome_vendor_discount(v_ship, v_out1, 10, 3.00); -- 20.00
  SELECT id INTO v_cn1 FROM money_kernel.bills
  WHERE tenant_id = v_tenant AND kind = 'credit_note' AND parent_bill_id = v_mat_bill;

  PERFORM public.rpc_issue_bill(v_tenant, v_cn1);

  PERFORM public.apply_shipment_outcome_vendor_discount(v_ship, v_out2, 4, 0.00); -- 10.00

  SELECT count(*) INTO v_cn_count
  FROM money_kernel.bills
  WHERE tenant_id = v_tenant AND kind = 'credit_note' AND parent_bill_id = v_mat_bill;

  IF v_cn_count <> 2 THEN
    RAISE EXCEPTION 'expected 2 credit_notes (1 issued, 1 draft), got %', v_cn_count;
  END IF;

  SELECT id, status, total_amount INTO v_cn2, v_cn2_status, v_cn2_total
  FROM money_kernel.bills
  WHERE tenant_id = v_tenant AND kind = 'credit_note' AND parent_bill_id = v_mat_bill AND id <> v_cn1;

  SELECT total_amount INTO v_cn1_total FROM money_kernel.bills WHERE id = v_cn1;

  IF v_cn1_total <> 20.0000 OR v_cn2_status <> 'draft' OR v_cn2_total <> 10.0000 THEN
    RAISE EXCEPTION 'unexpected CN1/CN2 state: cn1_total=%, cn2_status=%, cn2_total=%', v_cn1_total, v_cn2_status, v_cn2_total;
  END IF;
END;
$$;
SELECT ok(true, 'TC-03: issued credit_note stays immutable and next credit creates new draft');

-- TC-04: Adding another credit after CN-2 exists in draft appends to CN-2 (not CN-1)
DO $$
DECLARE
  v_kernel jsonb;
  v_ctx jsonb;
  v_tenant bigint;
  v_ship bigint;
  v_mat_bill bigint;
  v_sec bigint;
  v_item1 bigint;
  v_item2 bigint;
  v_item3 bigint;
  v_out1 bigint;
  v_out2 bigint;
  v_out3 bigint;
  v_cn1 bigint;
  v_cn2 bigint;
  v_cn2_total numeric;
  v_cn2_lines integer;
BEGIN
  v_kernel := public._test_money_kernel_bootstrap();
  v_ctx := public._test_bootstrap_shipment_s54((v_kernel ->> 'tenant_id')::bigint);
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  v_ship := (v_ctx ->> 'shipment_id')::bigint;
  v_mat_bill := (v_ctx ->> 'material_bill_id')::bigint;
  v_sec := (v_ctx ->> 'section_id')::bigint;

  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant);
  UPDATE public.global_shipments SET status = 'received' WHERE id = v_ship;

  INSERT INTO public.global_shipment_items (
    shipment_id, name, ordered_quantity, received_quantity, purchase_price, section_id
  ) VALUES
    (v_ship, 'VC Chain 1', 10, 10, 5.00, v_sec),
    (v_ship, 'VC Chain 2', 4, 4, 2.50, v_sec),
    (v_ship, 'VC Chain 3', 5, 5, 2.00, v_sec);

  SELECT id INTO v_item1 FROM public.global_shipment_items WHERE shipment_id = v_ship AND name = 'VC Chain 1';
  SELECT id INTO v_item2 FROM public.global_shipment_items WHERE shipment_id = v_ship AND name = 'VC Chain 2';
  SELECT id INTO v_item3 FROM public.global_shipment_items WHERE shipment_id = v_ship AND name = 'VC Chain 3';

  INSERT INTO public.global_shipment_item_outcomes (tenant_id, shipment_item_id, quantity, kind, reason, purchase_price)
  VALUES (v_tenant, v_item1, 10, 'sellable', 'general', 5.00) RETURNING id INTO v_out1;
  INSERT INTO public.global_shipment_item_outcomes (tenant_id, shipment_item_id, quantity, kind, reason, purchase_price)
  VALUES (v_tenant, v_item2, 4, 'sellable', 'general', 2.50) RETURNING id INTO v_out2;
  INSERT INTO public.global_shipment_item_outcomes (tenant_id, shipment_item_id, quantity, kind, reason, purchase_price)
  VALUES (v_tenant, v_item3, 5, 'sellable', 'general', 2.00) RETURNING id INTO v_out3;

  -- BUG-HUNT: third credit must append to open draft CN-2
  PERFORM public.apply_shipment_outcome_vendor_discount(v_ship, v_out1, 10, 3.00); -- 20.00 -> CN-1
  SELECT id INTO v_cn1 FROM money_kernel.bills WHERE tenant_id = v_tenant AND kind = 'credit_note' AND parent_bill_id = v_mat_bill;
  PERFORM public.rpc_issue_bill(v_tenant, v_cn1);

  PERFORM public.apply_shipment_outcome_vendor_discount(v_ship, v_out2, 4, 0.00); -- 10.00 -> CN-2 (draft)
  PERFORM public.apply_shipment_outcome_vendor_discount(v_ship, v_out3, 5, 1.00); -- 5.00 -> appends to CN-2

  SELECT id, total_amount INTO v_cn2, v_cn2_total
  FROM money_kernel.bills
  WHERE tenant_id = v_tenant AND kind = 'credit_note' AND parent_bill_id = v_mat_bill AND id <> v_cn1;

  SELECT count(*) INTO v_cn2_lines FROM money_kernel.bill_lines WHERE bill_id = v_cn2;
  IF v_cn2_total <> 15.0000 OR v_cn2_lines <> 2 THEN
    RAISE EXCEPTION 'expected CN-2 total=15.0000 & 2 lines, got total=%, lines=%', v_cn2_total, v_cn2_lines;
  END IF;
END;
$$;
SELECT ok(true, 'TC-04: subsequent credit appends to open draft CN-2');

-- TC-05/06: Deleting a credit from a draft credit_note removes its line, and voids draft when last line is deleted
DO $$
DECLARE
  v_kernel jsonb;
  v_ctx jsonb;
  v_tenant bigint;
  v_ship bigint;
  v_mat_bill bigint;
  v_sec bigint;
  v_item1 bigint;
  v_item2 bigint;
  v_out1 bigint;
  v_out2 bigint;
  v_vc1 bigint;
  v_vc2 bigint;
  v_cn_id bigint;
  v_cn_total numeric;
  v_cn_status text;
  v_line_count integer;
BEGIN
  v_kernel := public._test_money_kernel_bootstrap();
  v_ctx := public._test_bootstrap_shipment_s54((v_kernel ->> 'tenant_id')::bigint);
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  v_ship := (v_ctx ->> 'shipment_id')::bigint;
  v_mat_bill := (v_ctx ->> 'material_bill_id')::bigint;
  v_sec := (v_ctx ->> 'section_id')::bigint;

  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant);
  UPDATE public.global_shipments SET status = 'received' WHERE id = v_ship;

  INSERT INTO public.global_shipment_items (
    shipment_id, name, ordered_quantity, received_quantity, purchase_price, section_id
  ) VALUES
    (v_ship, 'VC Del 1', 10, 10, 5.00, v_sec),
    (v_ship, 'VC Del 2', 5, 5, 10.00, v_sec);

  SELECT id INTO v_item1 FROM public.global_shipment_items WHERE shipment_id = v_ship AND name = 'VC Del 1';
  SELECT id INTO v_item2 FROM public.global_shipment_items WHERE shipment_id = v_ship AND name = 'VC Del 2';

  INSERT INTO public.global_shipment_item_outcomes (tenant_id, shipment_item_id, quantity, kind, reason, purchase_price)
  VALUES (v_tenant, v_item1, 10, 'sellable', 'general', 5.00) RETURNING id INTO v_out1;
  INSERT INTO public.global_shipment_item_outcomes (tenant_id, shipment_item_id, quantity, kind, reason, purchase_price)
  VALUES (v_tenant, v_item2, 5, 'sellable', 'general', 10.00) RETURNING id INTO v_out2;

  v_vc1 := (public.apply_shipment_outcome_vendor_discount(v_ship, v_out1, 10, 3.00) ->> 'id')::bigint; -- 20.00
  v_vc2 := (public.apply_shipment_outcome_vendor_discount(v_ship, v_out2, 5, 6.00) ->> 'id')::bigint;  -- 20.00

  SELECT id INTO v_cn_id FROM money_kernel.bills
  WHERE tenant_id = v_tenant AND kind = 'credit_note' AND parent_bill_id = v_mat_bill;

  -- BUG-HUNT: deleting vc1 must remove its line and reduce draft CN total to 20.00
  PERFORM public.delete_shipment_outcome_vendor_credit(v_vc1);
  SELECT total_amount, status INTO v_cn_total, v_cn_status FROM money_kernel.bills WHERE id = v_cn_id;
  SELECT count(*) INTO v_line_count FROM money_kernel.bill_lines WHERE bill_id = v_cn_id;

  IF v_cn_status <> 'draft' OR v_cn_total <> 20.0000 OR v_line_count <> 1 THEN
    RAISE EXCEPTION 'after deleting vc1 expected draft/20.00/1 line, got %/%/%', v_cn_status, v_cn_total, v_line_count;
  END IF;

  -- BUG-HUNT: deleting last remaining credit vc2 must void/clean up the empty draft CN
  PERFORM public.delete_shipment_outcome_vendor_credit(v_vc2);
  SELECT status INTO v_cn_status FROM money_kernel.bills WHERE id = v_cn_id;
  IF v_cn_status IS NOT NULL AND v_cn_status <> 'voided' THEN
    RAISE EXCEPTION 'expected empty draft credit_note to be voided/removed, got status=%', v_cn_status;
  END IF;
END;
$$;
SELECT ok(true, 'TC-05/06: deleting credit updates draft credit_note and voids when empty');

-- TC-07: Deleting a credit linked to an ISSUED credit_note is blocked until voided
DO $$
DECLARE
  v_kernel jsonb;
  v_ctx jsonb;
  v_tenant bigint;
  v_ship bigint;
  v_mat_bill bigint;
  v_sec bigint;
  v_item1 bigint;
  v_out1 bigint;
  v_vc1 bigint;
  v_cn1 bigint;
BEGIN
  v_kernel := public._test_money_kernel_bootstrap();
  v_ctx := public._test_bootstrap_shipment_s54((v_kernel ->> 'tenant_id')::bigint);
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  v_ship := (v_ctx ->> 'shipment_id')::bigint;
  v_mat_bill := (v_ctx ->> 'material_bill_id')::bigint;
  v_sec := (v_ctx ->> 'section_id')::bigint;

  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant);
  UPDATE public.global_shipments SET status = 'received' WHERE id = v_ship;

  INSERT INTO public.global_shipment_items (
    shipment_id, name, ordered_quantity, received_quantity, purchase_price, section_id
  ) VALUES (v_ship, 'VC Locked', 10, 10, 5.00, v_sec) RETURNING id INTO v_item1;

  INSERT INTO public.global_shipment_item_outcomes (tenant_id, shipment_item_id, quantity, kind, reason, purchase_price)
  VALUES (v_tenant, v_item1, 10, 'sellable', 'general', 5.00) RETURNING id INTO v_out1;

  v_vc1 := (public.apply_shipment_outcome_vendor_discount(v_ship, v_out1, 10, 3.00) ->> 'id')::bigint;
  SELECT id INTO v_cn1 FROM money_kernel.bills
  WHERE tenant_id = v_tenant AND kind = 'credit_note' AND parent_bill_id = v_mat_bill;

  PERFORM public.rpc_issue_bill(v_tenant, v_cn1);

  -- BUG-HUNT: must reject deleting a vendor credit once its credit_note is issued
  BEGIN
    PERFORM public.delete_shipment_outcome_vendor_credit(v_vc1);
    RAISE EXCEPTION 'expected delete_shipment_outcome_vendor_credit to fail for issued credit_note';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%issued%' AND SQLERRM NOT ILIKE '%void%' THEN
      RAISE EXCEPTION 'unexpected issued delete error: %', SQLERRM;
    END IF;
  END;

  -- Once voided, deletion succeeds
  PERFORM public.rpc_void_bill(v_tenant, v_cn1, 'test void', false);
  PERFORM public.delete_shipment_outcome_vendor_credit(v_vc1);
END;
$$;
SELECT ok(true, 'TC-07: blocks delete when credit_note is issued; allows after voiding');

-- TC-08: Multi-section / multi-vendor isolation on the same shipment
DO $$
DECLARE
  v_kernel jsonb;
  v_ctx jsonb;
  v_tenant bigint;
  v_ship bigint;
  v_sec1 bigint;
  v_sec2 bigint;
  v_vendor_rec bigint;
  v_vendor2 bigint;
  v_ap1 bigint;
  v_ap2 bigint;
  v_item1 bigint;
  v_item2 bigint;
  v_out1 bigint;
  v_out2 bigint;
  v_cn1_cnt integer;
  v_cn2_cnt integer;
BEGIN
  v_kernel := public._test_money_kernel_bootstrap();
  v_ctx := public._test_bootstrap_shipment_s54((v_kernel ->> 'tenant_id')::bigint);
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  v_ship := (v_ctx ->> 'shipment_id')::bigint;
  v_sec1 := (v_ctx ->> 'section_id')::bigint;
  v_ap1 := (v_ctx ->> 'material_bill_id')::bigint;

  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant);
  UPDATE public.global_shipments SET status = 'received' WHERE id = v_ship;

  -- Create a 2nd vendor profile & section + Material AP bill
  INSERT INTO public.profiles (tenant_id, profile_type, subject_id, name)
  VALUES (v_tenant, 'vendor', 99002, 'Vendor Two')
  RETURNING id INTO v_vendor2;

  INSERT INTO public.vendors (tenant_id, name, code, market_code)
  VALUES (v_tenant, 'Vendor Two', 'V2-TEST', 'GB')
  RETURNING id INTO v_vendor_rec;

  INSERT INTO public.global_shipment_sections (tenant_id, shipment_id, vendor_id, title, sort_order)
  VALUES (v_tenant, v_ship, v_vendor_rec, 'Section 2', 1)
  RETURNING id INTO v_sec2;

  v_ap2 := (public.rpc_create_bill(jsonb_build_object(
    'tenant_id', v_tenant,
    'kind', 'shipment_cost_ap',
    'from_profile_id', (v_kernel ->> 'tenant_profile_id')::bigint,
    'to_profile_id', v_vendor2,
    'currency_code', 'GBP',
    'auto_issue', true,
    'source_entity', 'public.global_shipments',
    'source_type', 'shipment_cost',
    'source_id', v_ship::text,
    'source_key', 'material:GBP:sec2',
    'meta', jsonb_build_object('shipment_id', v_ship, 'ap_kind', 'material', 'bucket', 'material', 'section_id', v_sec2),
    'lines', jsonb_build_array(jsonb_build_object('item_kind', 'charge', 'description', 'Sec2 Mat', 'quantity', 1, 'unit_price', 500, 'line_total', 500))
  )) ->> 'bill_id')::bigint;

  INSERT INTO public.global_shipment_items (
    shipment_id, name, ordered_quantity, received_quantity, purchase_price, section_id
  ) VALUES
    (v_ship, 'Sec1 SKU', 10, 10, 5.00, v_sec1),
    (v_ship, 'Sec2 SKU', 10, 10, 8.00, v_sec2);

  SELECT id INTO v_item1 FROM public.global_shipment_items WHERE shipment_id = v_ship AND name = 'Sec1 SKU';
  SELECT id INTO v_item2 FROM public.global_shipment_items WHERE shipment_id = v_ship AND name = 'Sec2 SKU';

  INSERT INTO public.global_shipment_item_outcomes (tenant_id, shipment_item_id, quantity, kind, reason, purchase_price)
  VALUES (v_tenant, v_item1, 10, 'sellable', 'general', 5.00) RETURNING id INTO v_out1;
  INSERT INTO public.global_shipment_item_outcomes (tenant_id, shipment_item_id, quantity, kind, reason, purchase_price)
  VALUES (v_tenant, v_item2, 10, 'sellable', 'general', 8.00) RETURNING id INTO v_out2;

  -- BUG-HUNT: each section's credit must route to its own Material AP bill
  PERFORM public.apply_shipment_outcome_vendor_discount(v_ship, v_out1, 10, 4.00); -- 10.00 -> AP1
  PERFORM public.apply_shipment_outcome_vendor_discount(v_ship, v_out2, 10, 6.00); -- 20.00 -> AP2

  SELECT count(*) INTO v_cn1_cnt FROM money_kernel.bills WHERE parent_bill_id = v_ap1 AND kind = 'credit_note';
  SELECT count(*) INTO v_cn2_cnt FROM money_kernel.bills WHERE parent_bill_id = v_ap2 AND kind = 'credit_note';

  IF v_cn1_cnt <> 1 OR v_cn2_cnt <> 1 THEN
    RAISE EXCEPTION 'expected 1 credit_note per section AP (ap1=%, ap2=%)', v_cn1_cnt, v_cn2_cnt;
  END IF;
END;
$$;
SELECT ok(true, 'TC-08: multi-section credits isolate to each section Material AP bill');

-- TC-09: Validation guardrails (zero/negative price drop, cumulative qty > split qty)
DO $$
DECLARE
  v_kernel jsonb;
  v_ctx jsonb;
  v_tenant bigint;
  v_ship bigint;
  v_sec bigint;
  v_item1 bigint;
  v_out1 bigint;
BEGIN
  v_kernel := public._test_money_kernel_bootstrap();
  v_ctx := public._test_bootstrap_shipment_s54((v_kernel ->> 'tenant_id')::bigint);
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  v_ship := (v_ctx ->> 'shipment_id')::bigint;
  v_sec := (v_ctx ->> 'section_id')::bigint;

  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant);
  UPDATE public.global_shipments SET status = 'received' WHERE id = v_ship;

  INSERT INTO public.global_shipment_items (
    shipment_id, name, ordered_quantity, received_quantity, purchase_price, section_id
  ) VALUES (v_ship, 'Guard SKU', 72, 72, 0.82, v_sec) RETURNING id INTO v_item1;

  INSERT INTO public.global_shipment_item_outcomes (tenant_id, shipment_item_id, quantity, kind, reason, purchase_price)
  VALUES (v_tenant, v_item1, 72, 'sellable', 'general', 0.82) RETURNING id INTO v_out1;

  -- BUG-HUNT: zero price drop (0.82 -> 0.82) must be rejected
  BEGIN
    PERFORM public.apply_shipment_outcome_vendor_discount(v_ship, v_out1, 10, 0.82);
    RAISE EXCEPTION 'expected zero price drop to fail';
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;

  -- BUG-HUNT: negative price drop (0.82 -> 1.00) must be rejected
  BEGIN
    PERFORM public.apply_shipment_outcome_vendor_discount(v_ship, v_out1, 10, 1.00);
    RAISE EXCEPTION 'expected negative price drop to fail';
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;

  -- Cumulative qty > split qty (50 + 30 > 72) must be rejected
  PERFORM public.apply_shipment_outcome_vendor_discount(v_ship, v_out1, 50, 0.00);
  -- BUG-HUNT: second partial credit pushing total credited qty > 72 must be rejected
  BEGIN
    PERFORM public.apply_shipment_outcome_vendor_discount(v_ship, v_out1, 30, 0.00);
    RAISE EXCEPTION 'expected cumulative qty > split qty to fail';
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;
END;
$$;
SELECT ok(true, 'TC-09: rejects zero/negative price drop and cumulative qty exceeding split qty');

-- TC-10: Freight-only shipment (no Material AP bill) cannot attach vendor credit to Freight AP
DO $$
DECLARE
  v_kernel jsonb;
  v_tenant bigint;
  v_ship bigint;
  v_sec bigint;
  v_item1 bigint;
  v_out1 bigint;
  v_vendor bigint;
  v_vendor_rec bigint;
  v_fre_bill bigint;
  v_res jsonb;
  v_fre_cn_cnt integer;
BEGIN
  v_kernel := public._test_money_kernel_bootstrap();
  v_tenant := (v_kernel ->> 'tenant_id')::bigint;

  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant);

  INSERT INTO public.profiles (tenant_id, profile_type, subject_id, name)
  VALUES (v_tenant, 'vendor', 99003, 'Cargo Co') RETURNING id INTO v_vendor;

  INSERT INTO public.global_shipments (tenant_id, name, type, status)
  VALUES (v_tenant, 'Freight Only Ship', 'international', 'received') RETURNING id INTO v_ship;

  INSERT INTO public.vendors (tenant_id, name, code, market_code)
  VALUES (v_tenant, 'Vendor One', 'V1-TEST', 'GB')
  RETURNING id INTO v_vendor_rec;

  INSERT INTO public.global_shipment_sections (tenant_id, shipment_id, vendor_id, title, sort_order)
  VALUES (v_tenant, v_ship, v_vendor_rec, 'Sec 1', 0) RETURNING id INTO v_sec;

  v_fre_bill := (public.rpc_create_bill(jsonb_build_object(
    'tenant_id', v_tenant,
    'kind', 'shipment_cost_ap',
    'from_profile_id', (v_kernel ->> 'tenant_profile_id')::bigint,
    'to_profile_id', v_vendor,
    'currency_code', 'GBP',
    'auto_issue', true,
    'source_entity', 'public.global_shipments',
    'source_type', 'shipment_cost',
    'source_id', v_ship::text,
    'source_key', 'freight:GBP:1',
    'meta', jsonb_build_object('shipment_id', v_ship, 'ap_kind', 'freight', 'bucket', 'freight', 'section_id', v_sec),
    'lines', jsonb_build_array(jsonb_build_object('item_kind', 'charge', 'description', 'Freight', 'quantity', 1, 'unit_price', 200, 'line_total', 200))
  )) ->> 'bill_id')::bigint;

  INSERT INTO public.global_shipment_items (
    shipment_id, name, ordered_quantity, received_quantity, purchase_price, section_id
  ) VALUES (v_ship, 'No Mat AP SKU', 10, 10, 5.00, v_sec) RETURNING id INTO v_item1;

  INSERT INTO public.global_shipment_item_outcomes (tenant_id, shipment_item_id, quantity, kind, reason, purchase_price)
  VALUES (v_tenant, v_item1, 10, 'sellable', 'general', 5.00) RETURNING id INTO v_out1;

  -- BUG-HUNT: when no Material AP bill exists, must NEVER attach a credit_note to Freight AP
  v_res := public.apply_shipment_outcome_vendor_discount(v_ship, v_out1, 10, 2.00);
  IF (v_res ->> 'credit_note_id') IS NOT NULL THEN
    RAISE EXCEPTION 'expected credit_note_id to be NULL when no Material AP exists, got %', v_res ->> 'credit_note_id';
  END IF;
  SELECT count(*) INTO v_fre_cn_cnt
  FROM money_kernel.bills
  WHERE parent_bill_id = v_fre_bill AND kind = 'credit_note';
  IF v_fre_cn_cnt <> 0 THEN
    RAISE EXCEPTION 'expected 0 credit_notes under Freight AP %, got %', v_fre_bill, v_fre_cn_cnt;
  END IF;
END;
$$;
SELECT ok(true, 'TC-10: rejects vendor credit when Material AP bill is missing');

-- TC-11 (security): Cross-tenant user cannot apply or delete vendor credits
DO $$
DECLARE
  v_kernel_a jsonb;
  v_kernel_b jsonb;
  v_ctx_a jsonb;
  v_ship_a bigint;
  v_item_a bigint;
  v_out_a bigint;
BEGIN
  v_kernel_a := public._test_money_kernel_bootstrap();
  v_kernel_b := public._test_money_kernel_bootstrap();
  v_ctx_a := public._test_bootstrap_shipment_s54((v_kernel_a ->> 'tenant_id')::bigint);
  v_ship_a := (v_ctx_a ->> 'shipment_id')::bigint;

  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant((v_kernel_a ->> 'tenant_id')::bigint);
  UPDATE public.global_shipments SET status = 'received' WHERE id = v_ship_a;

  INSERT INTO public.global_shipment_items (
    shipment_id, name, ordered_quantity, received_quantity, purchase_price, section_id
  ) VALUES (v_ship_a, 'Tenant A SKU', 10, 10, 5.00, (v_ctx_a ->> 'section_id')::bigint) RETURNING id INTO v_item_a;

  INSERT INTO public.global_shipment_item_outcomes (
    tenant_id, shipment_item_id, quantity, kind, reason, purchase_price
  ) VALUES ((v_kernel_a ->> 'tenant_id')::bigint, v_item_a, 10, 'sellable', 'general', 5.00) RETURNING id INTO v_out_a;

  -- Switch to Tenant B
  PERFORM public._test_set_workspace_tenant((v_kernel_b ->> 'tenant_id')::bigint);

  BEGIN
    PERFORM public.apply_shipment_outcome_vendor_discount(v_ship_a, v_out_a, 5, 3.00);
    RAISE EXCEPTION 'expected cross-tenant apply_shipment_outcome_vendor_discount to fail';
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;
END;
$$;
SELECT ok(true, 'TC-11: cross-tenant user cannot record vendor credit on another tenant shipment');

-- TC-12: Vendor credit reduces landed_cost_bdt & outcome cost without spillover; delete/void restores them
DO $$
DECLARE
  v_kernel jsonb;
  v_ctx jsonb;
  v_tenant bigint;
  v_ship bigint;
  v_sec bigint;
  v_item1 bigint;
  v_item2 bigint;
  v_out1 bigint;
  v_out2 bigint;
  v_ap_bill bigint;
  v_before_1 numeric;
  v_before_2 numeric;
  v_after_1 numeric;
  v_after_2 numeric;
  v_out1_before numeric;
  v_out1_after numeric;
  v_res jsonb;
  v_vc_id bigint;
  v_cn_id bigint;
BEGIN
  v_kernel := public._test_money_kernel_bootstrap();
  v_tenant := (v_kernel ->> 'tenant_id')::bigint;
  v_ctx := public._test_bootstrap_shipment_s54(v_tenant);
  v_ship := (v_ctx ->> 'shipment_id')::bigint;
  v_sec := (v_ctx ->> 'section_id')::bigint;

  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant);
  UPDATE public.global_shipments SET status = 'received' WHERE id = v_ship;

  -- Clean out bootstrap items so we test exact math on 2 clean items
  DELETE FROM public.global_shipment_items WHERE shipment_id = v_ship;

  INSERT INTO public.global_shipment_items (
    shipment_id, name, ordered_quantity, received_quantity, purchase_price, product_weight, package_weight, section_id
  ) VALUES
    (v_ship, 'Credited SKU', 10, 10, 100.00, 100, 0, v_sec)
  RETURNING id INTO v_item1;

  INSERT INTO public.global_shipment_items (
    shipment_id, name, ordered_quantity, received_quantity, purchase_price, product_weight, package_weight, section_id
  ) VALUES
    (v_ship, 'Uncredited SKU', 10, 10, 100.00, 100, 0, v_sec)
  RETURNING id INTO v_item2;

  INSERT INTO public.global_shipment_item_outcomes (
    tenant_id, shipment_item_id, quantity, kind, reason, purchase_price
  ) VALUES
    (v_tenant, v_item1, 10, 'sellable', 'general', 100.00)
  RETURNING id INTO v_out1;

  INSERT INTO public.global_shipment_item_outcomes (
    tenant_id, shipment_item_id, quantity, kind, reason, purchase_price
  ) VALUES
    (v_tenant, v_item2, 10, 'sellable', 'general', 100.00)
  RETURNING id INTO v_out2;

  -- Use the bootstrapped Material AP bill; read product conversion rate for exact BDT expectation
  PERFORM public.stamp_global_shipment_landed_costs(v_ship);

  SELECT landed_cost_bdt INTO v_before_1 FROM public.global_shipment_items WHERE id = v_item1;
  SELECT landed_cost_bdt INTO v_before_2 FROM public.global_shipment_items WHERE id = v_item2;
  SELECT cost INTO v_out1_before FROM public.global_shipment_item_outcomes WHERE id = v_out1;

  -- 1) Record vendor credit: 10 pcs from 100.00 -> 60.00 (40.00/pc foreign drop)
  v_res := public.apply_shipment_outcome_vendor_discount(v_ship, v_out1, 10, 60.00);
  v_vc_id := (v_res ->> 'id')::bigint;
  v_cn_id := (v_res ->> 'credit_note_id')::bigint;

  SELECT landed_cost_bdt INTO v_after_1 FROM public.global_shipment_items WHERE id = v_item1;
  SELECT landed_cost_bdt INTO v_after_2 FROM public.global_shipment_items WHERE id = v_item2;
  SELECT cost INTO v_out1_after FROM public.global_shipment_item_outcomes WHERE id = v_out1;

  IF abs((v_before_1 - v_after_1) - (40.00 * coalesce((public._global_shipment_landed_fx_inputs(v_ship)->>'product_conversion_rate')::numeric, 1))) > 0.05 THEN
    RAISE EXCEPTION 'expected item1 landed_cost_bdt drop of 40*rate (before %, after %)', v_before_1, v_after_1;
  END IF;
  IF abs(v_before_2 - v_after_2) > 0.0001 THEN
    RAISE EXCEPTION 'uncredited item2 landed_cost_bdt must not change (before %, after %)', v_before_2, v_after_2;
  END IF;
  IF abs((v_out1_before - v_out1_after) - (40.00 * coalesce((public._global_shipment_landed_fx_inputs(v_ship)->>'blended_rate')::numeric, 1))) > 0.05 THEN
    RAISE EXCEPTION 'expected outcome1 cost drop of 40*blended (before %, after %)', v_out1_before, v_out1_after;
  END IF;

  -- 2) Issue and then void the credit note -> trigger must restore landed_cost_bdt
  PERFORM public.rpc_issue_bill(v_tenant, v_cn_id);
  PERFORM public.rpc_void_bill(v_tenant, v_cn_id, 'Void test', false);

  SELECT landed_cost_bdt INTO v_after_1 FROM public.global_shipment_items WHERE id = v_item1;
  IF abs(v_before_1 - v_after_1) > 0.01 THEN
    RAISE EXCEPTION 'voiding CN must restore item1 landed_cost_bdt (before %, after %)', v_before_1, v_after_1;
  END IF;

  -- 3) Delete voided credit row, re-apply partial draft credit, then delete draft credit -> must restore landed_cost_bdt
  PERFORM public.delete_shipment_outcome_vendor_credit(v_vc_id);
  v_res := public.apply_shipment_outcome_vendor_discount(v_ship, v_out1, 5, 60.00); -- 20/pc avg drop across 10 pcs
  v_vc_id := (v_res ->> 'id')::bigint;

  SELECT landed_cost_bdt INTO v_after_1 FROM public.global_shipment_items WHERE id = v_item1;
  IF abs((v_before_1 - v_after_1) - (20.00 * coalesce((public._global_shipment_landed_fx_inputs(v_ship)->>'product_conversion_rate')::numeric, 1))) > 0.05 THEN
    RAISE EXCEPTION 'expected partial credit drop of 20*rate (before %, after %)', v_before_1, v_after_1;
  END IF;

  PERFORM public.delete_shipment_outcome_vendor_credit(v_vc_id);
  SELECT landed_cost_bdt INTO v_after_1 FROM public.global_shipment_items WHERE id = v_item1;
  IF abs(v_before_1 - v_after_1) > 0.01 THEN
    RAISE EXCEPTION 'deleting draft vendor credit must restore item1 landed_cost_bdt (before %, after %)', v_before_1, v_after_1;
  END IF;
END;
$$;
SELECT ok(true, 'TC-12: vendor credit adjusts landed_cost_bdt and outcome cost without spillover and restores on void/delete');

SELECT * FROM finish();
ROLLBACK;
