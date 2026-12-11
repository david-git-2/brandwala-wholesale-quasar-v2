-- Phase 8: Customer Dashboard search, status filtering & keyset cursor pagination.
-- Covers: list_pp_purchase_requests_for_customer_page,
--         list_pp_order_lines_for_customer_page,
--         list_pp_ar_bills_for_customer_page.

BEGIN;

SELECT plan(14);

DO $$
DECLARE
  v_ctx jsonb;
  v_tenant_id bigint;
  v_cust_group_id bigint;
  v_cust_profile_id bigint;

  v_req1_id bigint;
  v_req2_id bigint;
  v_req3_id bigint;
  v_req4_id bigint;

  v_line1_id bigint;
  v_line2_id bigint;
  v_line3_id bigint;
  v_line4_id bigint;

  v_bill1_id bigint;
  v_bill2_id bigint;
  v_bill3_id bigint;

  v_page1 jsonb;
  v_page2 jsonb;
  v_filtered jsonb;
  v_cur_ts timestamptz;
  v_cur_id bigint;
  v_bill_cur bigint;
  v_all_ids bigint[];
BEGIN
  v_ctx := public._test_pp_bootstrap();
  v_tenant_id := (v_ctx ->> 'tenant_id')::bigint;
  v_cust_group_id := (v_ctx ->> 'customer_group_id')::bigint;

  SELECT profile_id INTO v_cust_profile_id
  FROM public.pp_people_group
  WHERE id = v_cust_group_id;

  -- Create 4 requests with distinct timestamps for deterministic cursor order
  PERFORM public._test_pp_auth_customer();

  v_req1_id := (public.create_pp_purchase_request_draft(v_tenant_id) ->> 'id')::bigint;
  v_line1_id := (public.add_pp_order_line(v_tenant_id, v_req1_id, 'https://zara.com/item-alpha', 1, 'Alpha') ->> 'id')::bigint;
  PERFORM public.post_pp_purchase_request(v_tenant_id, v_req1_id);

  v_req2_id := (public.create_pp_purchase_request_draft(v_tenant_id) ->> 'id')::bigint;
  v_line2_id := (public.add_pp_order_line(v_tenant_id, v_req2_id, 'https://hm.com/item-beta', 1, 'Beta') ->> 'id')::bigint;
  PERFORM public.post_pp_purchase_request(v_tenant_id, v_req2_id);

  v_req3_id := (public.create_pp_purchase_request_draft(v_tenant_id) ->> 'id')::bigint;
  v_line3_id := (public.add_pp_order_line(v_tenant_id, v_req3_id, 'https://uniqlo.com/item-gamma', 1, 'Gamma') ->> 'id')::bigint;
  PERFORM public.post_pp_purchase_request(v_tenant_id, v_req3_id);

  -- 4th request stays draft
  v_req4_id := (public.create_pp_purchase_request_draft(v_tenant_id) ->> 'id')::bigint;
  v_line4_id := (public.add_pp_order_line(v_tenant_id, v_req4_id, 'https://asos.com/item-delta', 1, 'Delta') ->> 'id')::bigint;

  RESET ROLE;
  -- Set distinct created_at & request_number, plus one processing line on req2
  UPDATE public.pp_purchase_requests SET created_at = now() - interval '4 hours', request_number = 'PPR-TEST-0001' WHERE id = v_req1_id;
  UPDATE public.pp_purchase_requests SET created_at = now() - interval '3 hours', request_number = 'PPR-TEST-0002' WHERE id = v_req2_id;
  UPDATE public.pp_purchase_requests SET created_at = now() - interval '2 hours', request_number = 'PPR-TEST-0003' WHERE id = v_req3_id;
  UPDATE public.pp_purchase_requests SET created_at = now() - interval '1 hour',  request_number = 'PPR-TEST-0004' WHERE id = v_req4_id;

  UPDATE public.pp_order_lines SET created_at = now() - interval '4 hours' WHERE id = v_line1_id;
  UPDATE public.pp_order_lines SET created_at = now() - interval '3 hours', status = 'processing' WHERE id = v_line2_id;
  UPDATE public.pp_order_lines SET created_at = now() - interval '2 hours', status = 'done' WHERE id = v_line3_id;
  UPDATE public.pp_order_lines SET created_at = now() - interval '1 hour' WHERE id = v_line4_id;

  -- Create 3 AR bills for this customer group
  INSERT INTO money_kernel.bills (
    tenant_id, kind, status, invoice_no, invoice_date, currency_code,
    total_amount, paid_amount, due_amount, counterparty_profile_id, meta
  ) VALUES
    (v_tenant_id, 'proxy_purchase_ar', 'draft', 'AR-CUST-001', current_date, 'GBP', 100, 0, 100, v_cust_profile_id, jsonb_build_object('pp_customer_group_id', v_cust_group_id, 'pp_store_host', 'zara.com', 'pp_origin_order_number', 'ORD-101')),
    (v_tenant_id, 'proxy_purchase_ar', 'issued', 'AR-CUST-002', current_date, 'GBP', 200, 0, 200, v_cust_profile_id, jsonb_build_object('pp_customer_group_id', v_cust_group_id, 'pp_store_host', 'hm.com', 'pp_origin_order_number', 'ORD-202')),
    (v_tenant_id, 'proxy_purchase_ar_cargo', 'paid', 'AR-CUST-003', current_date, 'BDT', 300, 300, 0, v_cust_profile_id, jsonb_build_object('pp_customer_group_id', v_cust_group_id, 'pp_store_host', 'cargo.local', 'pp_origin_order_number', 'ORD-303'));

  SELECT array_agg(id ORDER BY id ASC)
  INTO v_all_ids
  FROM money_kernel.bills
  WHERE tenant_id = v_tenant_id
    AND invoice_no IN ('AR-CUST-001', 'AR-CUST-002', 'AR-CUST-003');
  v_bill1_id := v_all_ids[1];
  v_bill2_id := v_all_ids[2];
  v_bill3_id := v_all_ids[3];

  -- Call RPCs as customer
  PERFORM public._test_pp_auth_customer();

  -- 1. Requests cursor pagination: limit=2 -> page 1 (req4, req3) + page 2 (req2, req1)
  v_page1 := public.list_pp_purchase_requests_for_customer_page(v_tenant_id, NULL, NULL, 2, NULL, NULL);
  v_cur_ts := (v_page1 -> 'meta' -> 'next_cursor' ->> 'created_at')::timestamptz;
  v_cur_id := (v_page1 -> 'meta' -> 'next_cursor' ->> 'id')::bigint;
  v_page2 := public.list_pp_purchase_requests_for_customer_page(v_tenant_id, NULL, NULL, 2, v_cur_ts, v_cur_id);

  CREATE TEMP TABLE pg_temp.metrics ON COMMIT DROP AS
  SELECT
    jsonb_array_length(v_page1 -> 'data') AS req_p1_len,
    (v_page1 -> 'meta' ->> 'has_more')::boolean AS req_p1_more,
    jsonb_array_length(v_page2 -> 'data') AS req_p2_len,
    (v_page2 -> 'meta' ->> 'has_more')::boolean AS req_p2_more,
    (
      SELECT count(DISTINCT (el ->> 'id')::bigint)
      FROM jsonb_array_elements((v_page1 -> 'data') || (v_page2 -> 'data')) el
    ) AS req_unique_total,
    (
      SELECT jsonb_array_length(public.list_pp_purchase_requests_for_customer_page(v_tenant_id, 'hm.com/item-beta', NULL, 25, NULL, NULL) -> 'data')
    ) AS req_search_url_len,
    (
      SELECT (public.list_pp_purchase_requests_for_customer_page(v_tenant_id, 'PPR-TEST-0003', NULL, 25, NULL, NULL) -> 'data' -> 0 ->> 'id')::bigint
    ) AS req_search_num_id,
    (
      SELECT jsonb_array_length(public.list_pp_purchase_requests_for_customer_page(v_tenant_id, NULL, 'processing', 25, NULL, NULL) -> 'data')
    ) AS req_status_proc_len;

  -- 2. Order lines cursor pagination + search + status
  v_page1 := public.list_pp_order_lines_for_customer_page(v_tenant_id, NULL, NULL, 2, NULL, NULL);
  v_cur_ts := (v_page1 -> 'meta' -> 'next_cursor' ->> 'created_at')::timestamptz;
  v_cur_id := (v_page1 -> 'meta' -> 'next_cursor' ->> 'id')::bigint;
  v_page2 := public.list_pp_order_lines_for_customer_page(v_tenant_id, NULL, NULL, 2, v_cur_ts, v_cur_id);

  CREATE TEMP TABLE pg_temp.line_metrics ON COMMIT DROP AS
  SELECT
    jsonb_array_length(v_page1 -> 'data') AS line_p1_len,
    (v_page1 -> 'meta' ->> 'has_more')::boolean AS line_p1_more,
    jsonb_array_length(v_page2 -> 'data') AS line_p2_len,
    (v_page2 -> 'meta' ->> 'has_more')::boolean AS line_p2_more,
    (
      SELECT count(DISTINCT (el ->> 'id')::bigint)
      FROM jsonb_array_elements((v_page1 -> 'data') || (v_page2 -> 'data')) el
    ) AS line_unique_total,
    (
      SELECT (public.list_pp_order_lines_for_customer_page(v_tenant_id, 'PPR-TEST-0001', NULL, 25, NULL, NULL) -> 'data' -> 0 ->> 'id')::bigint
    ) AS line_search_req_id,
    (
      SELECT jsonb_array_length(public.list_pp_order_lines_for_customer_page(v_tenant_id, NULL, 'done', 25, NULL, NULL) -> 'data')
    ) AS line_status_done_len;

  -- 3. AR bills cursor pagination + search + status
  v_page1 := public.list_pp_ar_bills_for_customer_page(v_tenant_id, NULL, NULL, 'all', 2, NULL);
  v_bill_cur := (v_page1 -> 'meta' ->> 'next_cursor')::bigint;
  v_page2 := public.list_pp_ar_bills_for_customer_page(v_tenant_id, NULL, NULL, 'all', 2, v_bill_cur);

  CREATE TEMP TABLE pg_temp.bill_metrics ON COMMIT DROP AS
  SELECT
    jsonb_array_length(v_page1 -> 'data') AS bill_p1_len,
    (v_page1 -> 'meta' ->> 'has_more')::boolean AS bill_p1_more,
    jsonb_array_length(v_page2 -> 'data') AS bill_p2_len,
    (v_page2 -> 'meta' ->> 'has_more')::boolean AS bill_p2_more,
    (
      SELECT count(DISTINCT (el ->> 'bill_id')::bigint)
      FROM jsonb_array_elements((v_page1 -> 'data') || (v_page2 -> 'data')) el
    ) AS bill_unique_total,
    (
      SELECT jsonb_array_length(public.list_pp_ar_bills_for_customer_page(v_tenant_id, 'ORD-202', NULL, 'all', 25, NULL) -> 'data')
    ) AS bill_search_ord_len,
    (
      SELECT jsonb_array_length(public.list_pp_ar_bills_for_customer_page(v_tenant_id, NULL, 'paid', 'all', 25, NULL) -> 'data')
    ) AS bill_status_paid_len;

  CREATE TEMP TABLE pg_temp.expected_ids ON COMMIT DROP AS
  SELECT v_req3_id AS req3_id, v_line1_id AS line1_id;
END;
$$;

SELECT is((SELECT req_p1_len FROM pg_temp.metrics), 2, 'Requests page 1 returns 2 items');
SELECT is((SELECT req_p1_more FROM pg_temp.metrics), true, 'Requests page 1 has_more=true');
SELECT is((SELECT req_p2_len FROM pg_temp.metrics), 2, 'Requests page 2 returns remaining 2 items');
SELECT is((SELECT req_p2_more FROM pg_temp.metrics), false, 'Requests page 2 has_more=false');
SELECT is((SELECT req_unique_total FROM pg_temp.metrics), 4::bigint, 'Requests pagination has 4 unique items with no duplicates/missing');
SELECT is((SELECT req_search_url_len FROM pg_temp.metrics), 1, 'Requests search matches product link');
SELECT is((SELECT req_search_num_id FROM pg_temp.metrics), (SELECT req3_id FROM pg_temp.expected_ids), 'Requests search matches request number');
SELECT is((SELECT req_status_proc_len FROM pg_temp.metrics), 1, 'Requests status filter matches progress_status=processing');

SELECT is((SELECT line_p1_len FROM pg_temp.line_metrics), 2, 'Order lines page 1 returns 2 items');
SELECT is((SELECT line_unique_total FROM pg_temp.line_metrics), 4::bigint, 'Order lines pagination has 4 unique items');
SELECT is((SELECT line_search_req_id FROM pg_temp.line_metrics), (SELECT line1_id FROM pg_temp.expected_ids), 'Order lines search matches request number');
SELECT is((SELECT line_status_done_len FROM pg_temp.line_metrics), 1, 'Order lines status filter matches done');

SELECT is((SELECT bill_unique_total FROM pg_temp.bill_metrics), 3::bigint, 'AR bills pagination has 3 unique items');
SELECT is((SELECT bill_status_paid_len FROM pg_temp.bill_metrics), 1, 'AR bills status filter matches paid');

SELECT * FROM finish();

ROLLBACK;
