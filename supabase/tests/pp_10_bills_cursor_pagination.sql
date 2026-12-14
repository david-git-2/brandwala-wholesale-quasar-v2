-- Cursor-paginated list RPCs for Store AP Bills & Customer AR Bills:
--   list_pp_store_ap_order_groups_page
--   list_pp_ar_bundles_page
--   list_pp_ar_store_order_groups_page
-- Includes corner cases: exact page-size boundary, whitespace normalization,
-- soft-deleted lines, voided bills/bundles, bill-only AR groups, 1-by-1 full
-- cursor traversal, empty/null inputs, and tenant membership/anon rejection.

BEGIN;

SELECT plan(20);

DO $$
DECLARE
  v_ctx jsonb;
  v_tenant_id bigint;
  v_cust_group_id bigint;
  v_cust_profile_id bigint;

  v_req_id bigint;
  v_l1 bigint;
  v_l2 bigint;
  v_l3 bigint;
  v_l4 bigint;
  v_l_del bigint;
  v_l_ws bigint;

  v_ap_bill_id bigint;
  v_ap_void_bill_id bigint;
  v_ar_bill_id bigint;
  v_ar_bill_only_id bigint;
  v_ar_void_bill_id bigint;

  v_ap_p1 jsonb;
  v_ap_p2 jsonb;
  v_ap_exact jsonb;
  v_ap_empty jsonb;
  v_ap_cur text;

  v_bnd_p1 jsonb;
  v_bnd_p2 jsonb;
  v_bnd_cur bigint;

  v_ar_p1 jsonb;
  v_ar_p2 jsonb;
  v_ar_cur_host text;
  v_ar_cur_order text;
  v_ar_walk jsonb := '[]'::jsonb;
  v_ar_step jsonb;
  v_walk_guard int := 0;

  v_unauth_rejected boolean := false;
  v_ar_unauth_rejected boolean := false;
BEGIN
  v_ctx := public._test_pp_bootstrap();
  v_tenant_id := (v_ctx ->> 'tenant_id')::bigint;
  PERFORM public._test_set_workspace_tenant(v_tenant_id);
  v_cust_group_id := (v_ctx ->> 'customer_group_id')::bigint;

  SELECT profile_id INTO v_cust_profile_id
  FROM public.pp_people_group
  WHERE id = v_cust_group_id;

  IF v_cust_profile_id IS NULL THEN
    INSERT INTO money_kernel.profiles (tenant_id, name, kind)
    VALUES (v_tenant_id, 'Test Customer Profile', 'customer')
    RETURNING id INTO v_cust_profile_id;

    UPDATE public.pp_people_group
    SET profile_id = v_cust_profile_id
    WHERE id = v_cust_group_id;
  END IF;

  -- Create a purchase request with lines on zara.com / hm.com, including whitespace & soft-delete corners
  PERFORM public._test_pp_auth_customer();
  v_req_id := (public.create_pp_purchase_request_draft(v_tenant_id) ->> 'id')::bigint;
  v_l1 := (public.add_pp_order_line(v_tenant_id, v_req_id, 'https://zara.com/p1', 1, 'Item 1') ->> 'id')::bigint;
  v_l2 := (public.add_pp_order_line(v_tenant_id, v_req_id, 'https://zara.com/p2', 1, 'Item 2') ->> 'id')::bigint;
  v_l3 := (public.add_pp_order_line(v_tenant_id, v_req_id, 'https://zara.com/p3', 1, 'Item 3') ->> 'id')::bigint;
  v_l4 := (public.add_pp_order_line(v_tenant_id, v_req_id, 'https://hm.com/p4', 1, 'Item 4') ->> 'id')::bigint;
  v_l_ws := (public.add_pp_order_line(v_tenant_id, v_req_id, 'https://www.zara.com/p5', 1, 'Item 5 WS') ->> 'id')::bigint;
  v_l_del := (public.add_pp_order_line(v_tenant_id, v_req_id, 'https://zara.com/deleted', 1, 'Deleted Item') ->> 'id')::bigint;
  PERFORM public.post_pp_purchase_request(v_tenant_id, v_req_id);

  RESET ROLE;
  -- Whitespace-padded '  ORD-B  ' must merge into 'ORD-B' rather than creating a duplicate group
  UPDATE public.pp_order_lines SET origin_order_number = 'ORD-B' WHERE id = v_l1;
  UPDATE public.pp_order_lines SET origin_order_number = '  ORD-B  ' WHERE id = v_l_ws;
  UPDATE public.pp_order_lines SET origin_order_number = 'ORD-A' WHERE id = v_l2;
  UPDATE public.pp_order_lines SET origin_order_number = NULL WHERE id = v_l3;
  UPDATE public.pp_order_lines SET origin_order_number = 'ORD-C' WHERE id = v_l4;
  -- Soft-deleted line with its own order number must be excluded completely
  UPDATE public.pp_order_lines SET origin_order_number = 'ORD-DELETED', deleted_at = now() WHERE id = v_l_del;

  -- Active AP bill on zara.com ORD-B + voided AP bill on zara.com ORD-A (voided must NOT attach)
  INSERT INTO money_kernel.bills (
    tenant_id, kind, status, invoice_no, invoice_date, currency_code,
    total_amount, paid_amount, due_amount, meta
  ) VALUES
    (
      v_tenant_id, 'proxy_purchase_ap', 'draft', 'AP-ZARA-B', current_date, 'GBP',
      50, 0, 50, jsonb_build_object('pp_store_host', 'zara.com', 'pp_origin_order_number', 'ORD-B')
    ),
    (
      v_tenant_id, 'proxy_purchase_ap', 'voided', 'AP-ZARA-A-VOID', current_date, 'GBP',
      99, 0, 99, jsonb_build_object('pp_store_host', 'zara.com', 'pp_origin_order_number', 'ORD-A')
    );

  -- Active AR bill on zara.com ORD-A, bill-only AR group on asos.com ORD-BILL-ONLY, and voided AR bill on nike.com ORD-VOID
  INSERT INTO money_kernel.bills (
    tenant_id, kind, status, invoice_no, invoice_date, currency_code,
    total_amount, paid_amount, due_amount, counterparty_profile_id, meta
  ) VALUES
    (
      v_tenant_id, 'proxy_purchase_ar', 'draft', 'AR-ZARA-A', current_date, 'BDT',
      500, 0, 500, v_cust_profile_id,
      jsonb_build_object('pp_customer_group_id', v_cust_group_id, 'pp_store_host', 'zara.com', 'pp_origin_order_number', 'ORD-A')
    ),
    (
      v_tenant_id, 'proxy_purchase_ar', 'issued', 'AR-ASOS-ONLY', current_date, 'BDT',
      250, 0, 250, v_cust_profile_id,
      jsonb_build_object('pp_customer_group_id', v_cust_group_id, 'pp_store_host', 'asos.com', 'pp_origin_order_number', 'ORD-BILL-ONLY')
    ),
    (
      v_tenant_id, 'proxy_purchase_ar', 'voided', 'AR-NIKE-VOID', current_date, 'BDT',
      100, 0, 100, v_cust_profile_id,
      jsonb_build_object('pp_customer_group_id', v_cust_group_id, 'pp_store_host', 'nike.com', 'pp_origin_order_number', 'ORD-VOID')
    );

  -- Create 3 active AR bundles + 1 voided bundle (voided must be excluded)
  PERFORM public._test_pp_auth_staff();
  PERFORM public.rpc_create_bill_bundle(v_tenant_id, 'proxy_purchase_ar', 'Bundle 1', v_cust_profile_id, 'BDT', NULL, NULL, '{}'::jsonb);
  PERFORM public.rpc_create_bill_bundle(v_tenant_id, 'proxy_purchase_ar', 'Bundle 2', v_cust_profile_id, 'BDT', NULL, NULL, '{}'::jsonb);
  PERFORM public.rpc_create_bill_bundle(v_tenant_id, 'proxy_purchase_ar', 'Bundle 3', v_cust_profile_id, 'BDT', NULL, NULL, '{}'::jsonb);
  RESET ROLE;
  INSERT INTO money_kernel.bill_bundles (
    tenant_id, bundle_no, bundle_kind, title, status, counterparty_profile_id, currency_code
  ) VALUES (
    v_tenant_id, 'BND-VOID-1', 'proxy_purchase_ar', 'Voided Bundle', 'voided', v_cust_profile_id, 'BDT'
  );

  PERFORM public._test_pp_auth_staff();

  -- 1. Store AP order groups for zara.com (case-insensitive 'ZARA.COM'):
  --    3 groups: ORD-B (2 lines merged), ORD-A (no voided bill), __UNASSIGNED__
  v_ap_p1 := public.list_pp_store_ap_order_groups_page(v_tenant_id, 'ZARA.COM', 2, NULL);
  v_ap_cur := v_ap_p1 -> 'meta' ->> 'next_cursor';
  v_ap_p2 := public.list_pp_store_ap_order_groups_page(v_tenant_id, 'ZARA.COM', 2, v_ap_cur);
  -- Exact boundary: limit=3 for 3 groups -> has_more must be false, next_cursor NULL
  v_ap_exact := public.list_pp_store_ap_order_groups_page(v_tenant_id, 'zara.com', 3, NULL);
  -- Empty / null store host -> empty result, has_more false
  v_ap_empty := public.list_pp_store_ap_order_groups_page(v_tenant_id, '   ', 25, NULL);

  -- 2. Customer AR bundles (3 active bundles, voided excluded), limit=2
  v_bnd_p1 := public.list_pp_ar_bundles_page(v_tenant_id, 'proxy_purchase_ar', v_cust_profile_id, NULL, 2, NULL);
  v_bnd_cur := (v_bnd_p1 -> 'meta' ->> 'next_cursor')::bigint;
  v_bnd_p2 := public.list_pp_ar_bundles_page(v_tenant_id, 'proxy_purchase_ar', v_cust_profile_id, NULL, 2, v_bnd_cur);

  -- 3. Customer AR store order groups: 1-by-1 full cursor walk (limit=1) across
  --    asos.com::ORD-BILL-ONLY, hm.com::ORD-C, zara.com::ORD-A, zara.com::ORD-B, zara.com::NO_ORDER
  v_ar_cur_host := NULL;
  v_ar_cur_order := NULL;
  LOOP
    v_walk_guard := v_walk_guard + 1;
    EXIT WHEN v_walk_guard > 10;
    v_ar_step := public.list_pp_ar_store_order_groups_page(v_tenant_id, v_cust_group_id, 1, v_ar_cur_host, v_ar_cur_order);
    v_ar_walk := v_ar_walk || (v_ar_step -> 'data');
    EXIT WHEN NOT COALESCE((v_ar_step -> 'meta' ->> 'has_more')::boolean, false);
    v_ar_cur_host := v_ar_step -> 'meta' -> 'next_cursor' ->> 'store_host';
    v_ar_cur_order := v_ar_step -> 'meta' -> 'next_cursor' ->> 'order_no';
  END LOOP;

  -- 4. Anon / non-member caller rejection (clear JWT claims + switch to anon role)
  RESET ROLE;
  PERFORM set_config('request.jwt.claims', '{}', true);
  SET LOCAL ROLE anon;
  BEGIN
    PERFORM public.list_pp_store_ap_order_groups_page(v_tenant_id, 'zara.com', 25, NULL);
  EXCEPTION WHEN SQLSTATE '42501' THEN
    v_unauth_rejected := true;
  END;
  BEGIN
    PERFORM public.list_pp_ar_store_order_groups_page(v_tenant_id, v_cust_group_id, 25, NULL, NULL);
  EXCEPTION WHEN SQLSTATE '42501' THEN
    v_ar_unauth_rejected := true;
  END;
  RESET ROLE;

  CREATE TEMP TABLE pg_temp.bill_page_metrics ON COMMIT DROP AS
  SELECT
    jsonb_array_length(v_ap_p1 -> 'data') AS ap_p1_len,
    (v_ap_p1 -> 'meta' ->> 'has_more')::boolean AS ap_p1_more,
    jsonb_array_length(v_ap_p2 -> 'data') AS ap_p2_len,
    (v_ap_p2 -> 'meta' ->> 'has_more')::boolean AS ap_p2_more,
    (
      SELECT count(DISTINCT (el ->> 'order_key'))
      FROM jsonb_array_elements((v_ap_p1 -> 'data') || (v_ap_p2 -> 'data')) el
    ) AS ap_unique_total,
    (v_ap_p1 -> 'data' -> 0 -> 'bill' ->> 'invoice_no') AS ap_first_bill_inv,
    jsonb_array_length(v_ap_p1 -> 'data' -> 0 -> 'lines') AS ap_ord_b_line_count,
    (v_ap_p1 -> 'data' -> 1 ->> 'bill') IS NULL AS ap_ord_a_void_bill_excluded,
    (v_ap_exact -> 'meta' ->> 'has_more')::boolean AS ap_exact_more,
    (v_ap_exact -> 'meta' ->> 'next_cursor') IS NULL AS ap_exact_cursor_null,
    jsonb_array_length(v_ap_empty -> 'data') AS ap_empty_len,
    (v_bnd_p1 -> 'meta' ->> 'has_more')::boolean AS bnd_p1_more,
    (
      SELECT count(DISTINCT (el ->> 'id')::bigint)
      FROM jsonb_array_elements((v_bnd_p1 -> 'data') || (v_bnd_p2 -> 'data')) el
    ) AS bnd_unique_total,
    jsonb_array_length(v_ar_walk) AS ar_walk_len,
    (
      SELECT count(DISTINCT (el ->> 'key'))
      FROM jsonb_array_elements(v_ar_walk) el
    ) AS ar_unique_total,
    (v_ar_walk -> 0 ->> 'key') AS ar_first_key,
    (v_ar_walk -> 4 ->> 'order_no') AS ar_last_order_no,
    EXISTS (
      SELECT 1 FROM jsonb_array_elements(v_ar_walk) el WHERE (el ->> 'store_host') = 'nike.com'
    ) AS ar_void_store_present,
    v_unauth_rejected AS unauth_ap_rejected,
    v_ar_unauth_rejected AS unauth_ar_rejected;
END;
$$;

SELECT is((SELECT ap_p1_len FROM pg_temp.bill_page_metrics), 2, 'Store AP page 1 returns 2 order groups');
SELECT is((SELECT ap_p1_more FROM pg_temp.bill_page_metrics), true, 'Store AP page 1 has_more=true');
SELECT is((SELECT ap_p2_len FROM pg_temp.bill_page_metrics), 1, 'Store AP page 2 returns remaining 1 order group');
SELECT is((SELECT ap_p2_more FROM pg_temp.bill_page_metrics), false, 'Store AP page 2 has_more=false');
SELECT is((SELECT ap_unique_total FROM pg_temp.bill_page_metrics), 3::bigint, 'Store AP pagination has 3 unique groups (soft-deleted excluded)');
SELECT is((SELECT ap_first_bill_inv FROM pg_temp.bill_page_metrics), 'AP-ZARA-B', 'Store AP group attaches matching AP bill');
SELECT is((SELECT ap_ord_b_line_count FROM pg_temp.bill_page_metrics), 2, 'Store AP merges whitespace-padded origin_order_number into same group');
SELECT is((SELECT ap_ord_a_void_bill_excluded FROM pg_temp.bill_page_metrics), true, 'Store AP excludes voided AP bills');
SELECT is((SELECT ap_exact_more FROM pg_temp.bill_page_metrics), false, 'Store AP exact page-size boundary has_more=false');
SELECT is((SELECT ap_exact_cursor_null FROM pg_temp.bill_page_metrics), true, 'Store AP exact page-size boundary next_cursor is NULL');
SELECT is((SELECT ap_empty_len FROM pg_temp.bill_page_metrics), 0, 'Store AP blank store_host returns empty array');

SELECT is((SELECT bnd_p1_more FROM pg_temp.bill_page_metrics), true, 'AR bundles page 1 has_more=true');
SELECT is((SELECT bnd_unique_total FROM pg_temp.bill_page_metrics), 3::bigint, 'AR bundles pagination has 3 unique active bundles (voided excluded)');

SELECT is((SELECT ar_walk_len FROM pg_temp.bill_page_metrics), 5, 'AR 1-by-1 cursor walk visits all 5 groups');
SELECT is((SELECT ar_unique_total FROM pg_temp.bill_page_metrics), 5::bigint, 'AR 1-by-1 cursor walk has 5 unique groups with no duplicates');
SELECT is((SELECT ar_first_key FROM pg_temp.bill_page_metrics), 'asos.com::ORD-BILL-ONLY', 'AR includes bill-only groups in sorted store_host order');
SELECT is((SELECT ar_last_order_no FROM pg_temp.bill_page_metrics), 'NO_ORDER', 'AR store order groups places NO_ORDER last');
SELECT is((SELECT ar_void_store_present FROM pg_temp.bill_page_metrics), false, 'AR excludes voided-bill-only groups');

SELECT is((SELECT unauth_ap_rejected FROM pg_temp.bill_page_metrics), true, 'Store AP page RPC rejects anon caller');
SELECT is((SELECT unauth_ar_rejected FROM pg_temp.bill_page_metrics), true, 'AR store order groups page RPC rejects anon caller');

SELECT * FROM finish();

ROLLBACK;
