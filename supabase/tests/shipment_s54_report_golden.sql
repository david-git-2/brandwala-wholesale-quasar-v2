-- Golden shipment report (bootstrap S54) — cost buckets, ap bdt_amount, warehouse value on landed+paid batch
BEGIN;

SELECT plan(6);

DO $$
DECLARE
  v_kernel jsonb;
  v_ctx jsonb;
  v_tenant bigint;
  v_shipment bigint;
  v_detail jsonb;
  v_wh numeric;
  v_mat_bdt numeric;
  v_fre_bdt numeric;
  v_total_cost numeric;
BEGIN
  v_kernel := public._test_money_kernel_bootstrap();
  v_ctx := public._test_bootstrap_shipment_s54((v_kernel ->> 'tenant_id')::bigint);
  v_ctx := v_ctx || jsonb_build_object('tenant_profile_id', v_kernel ->> 'tenant_profile_id');
  v_ctx := public._test_shipment_s54_fund_and_pay(v_ctx);

  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  v_shipment := (v_ctx ->> 'shipment_id')::bigint;

  PERFORM public._test_enable_tenant_module(v_tenant, 'reporting_treasury');
  PERFORM public._test_pgtap_auth();

  v_detail := public.get_tenant_shipment_report_detail(v_tenant, v_shipment);

  v_wh := (v_detail -> 'qty_summary' ->> 'warehouse_value_bdt')::numeric;
  IF coalesce(v_wh, -1) <> 0 THEN
    RAISE EXCEPTION 'warehouse_value_bdt expected 0 got %', v_wh;
  END IF;

  SELECT (elem ->> 'bdt_amount')::numeric INTO v_mat_bdt
  FROM jsonb_array_elements(v_detail -> 'ap_bills') elem
  WHERE elem ->> 'ap_kind' = 'material'
  LIMIT 1;

  SELECT (elem ->> 'bdt_amount')::numeric INTO v_fre_bdt
  FROM jsonb_array_elements(v_detail -> 'ap_bills') elem
  WHERE elem ->> 'ap_kind' = 'freight'
  LIMIT 1;

  IF round(coalesce(v_mat_bdt, 0), 2) <> 788760::numeric THEN
    RAISE EXCEPTION 'ap material bdt_amount expected 788760 got %', v_mat_bdt;
  END IF;
  IF round(coalesce(v_fre_bdt, 0), 2) <> 340429.48::numeric THEN
    RAISE EXCEPTION 'ap freight bdt_amount expected 340429.48 got %', v_fre_bdt;
  END IF;

  v_total_cost := (v_detail -> 'profit_matrix' ->> 'total_cost_bdt')::numeric;
  IF abs(coalesce(v_total_cost, 0) - 1129189.48) > 0.5 THEN
    RAISE EXCEPTION 'profit_matrix.total_cost_bdt expected ~1129189.48 got %', v_total_cost;
  END IF;

  IF (v_detail -> 'qty_summary' ->> 'should_arrive')::int <> 1500 THEN
    RAISE EXCEPTION 'should_arrive expected 1500';
  END IF;
END;
$$;

SELECT pass('report detail warehouse value zero after stamp');
SELECT pass('report ap bdt_amount material/freight golden');
SELECT pass('report profit_matrix total_cost golden');
SELECT pass('report qty should_arrive 1500');
SELECT pass('report golden s54 pgtap block');

-- Test 6: get_tenant_shipment_report_detail includes written_off sales bills (net of written_off_amount)
DO $$
DECLARE
  v_kernel jsonb;
  v_ctx jsonb;
  v_tenant bigint;
  v_shipment bigint;
  v_cust_id bigint;
  v_gsi_id bigint;
  v_gs_id bigint;
  v_bill_res jsonb;
  v_bill_id bigint;
  v_detail jsonb;
  v_total_sell numeric;
  v_bill_count integer;
BEGIN
  v_kernel := public._test_money_kernel_bootstrap();
  v_ctx := public._test_bootstrap_shipment_s54((v_kernel ->> 'tenant_id')::bigint);
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  v_shipment := (v_ctx ->> 'shipment_id')::bigint;

  PERFORM public._test_enable_tenant_module(v_tenant, 'reporting_treasury');
  PERFORM public._test_pgtap_auth();

  SELECT gsi.id, gs.id INTO v_gsi_id, v_gs_id
  FROM public.global_shipment_items gsi
  LEFT JOIN public.global_stocks gs ON gs.shipment_item_id = gsi.id
  WHERE gsi.shipment_id = v_shipment
  ORDER BY gsi.id, gs.id
  LIMIT 1;

  IF v_gs_id IS NULL THEN
    INSERT INTO public.global_stocks (tenant_id, shipment_item_id, quantity, is_usable, availability)
    VALUES (v_tenant, v_gsi_id, 10, true, 'sellable'::public.stock_availability)
    RETURNING id INTO v_gs_id;
  END IF;

  SELECT id INTO v_cust_id
  FROM public.profiles
  WHERE tenant_id = v_tenant
    AND profile_type = 'customer'::public.profile_party_type
  LIMIT 1;

  IF v_cust_id IS NULL THEN
    INSERT INTO public.profiles (tenant_id, name, profile_type, subject_id)
    VALUES (v_tenant, 'S54 Writeoff Customer', 'customer'::public.profile_party_type, 999999)
    RETURNING id INTO v_cust_id;
  END IF;

  v_bill_res := public.rpc_create_bill(jsonb_build_object(
    'tenant_id', v_tenant,
    'kind', 'sales_invoice_wholesale',
    'currency_code', 'BDT',
    'from_profile_id', v_cust_id,
    'to_profile_id', (v_kernel ->> 'tenant_profile_id')::bigint,
    'counterparty_profile_id', v_cust_id,
    'source_entity', 'public.global_shipments',
    'source_type', 'manual',
    'source_id', v_shipment::text,
    'source_key', 's54-written-off-' || v_shipment,
    'auto_issue', true,
    'lines', jsonb_build_array(
      jsonb_build_object(
        'item_kind', 'stock',
        'description', 'S54 Test Item',
        'quantity', 10,
        'unit_price', 100,
        'line_total', 1000,
        'shipment_item_id', v_gsi_id,
        'global_stock_id', v_gs_id
      )
    )
  ));
  v_bill_id := (v_bill_res ->> 'bill_id')::bigint;

  UPDATE money_kernel.bills
  SET
    status = 'written_off',
    paid_amount = 930,
    written_off_amount = 70,
    due_amount = 0
  WHERE id = v_bill_id;

  v_detail := public.get_tenant_shipment_report_detail(v_tenant, v_shipment);
  v_total_sell := (v_detail -> 'profit_matrix' ->> 'total_sell_bdt')::numeric;
  v_bill_count := jsonb_array_length(coalesce(v_detail -> 'customer_bills', '[]'::jsonb));

  IF v_bill_count <> 1 OR round(coalesce(v_total_sell, 0), 2) <> 930.00 THEN
    RAISE EXCEPTION 'Expected 1 written_off bill with net sell 930.00, got count=%, total_sell=%',
      v_bill_count, v_total_sell;
  END IF;
END;
$$;
SELECT pass('report detail includes written_off sales bills net of written_off_amount');

SELECT * FROM finish();
ROLLBACK;