-- Phase 7: Customer request file derived progress_status & line/qty summary edge cases.
-- Covers: draft, all-requested, all-processing, mixed (PPR-261202-0001 pattern),
-- mixed done+requested, done+cancelled, all-cancelled, soft-deleted lines,
-- soft-deleted requests, partial qty within a line, and security/tenant isolation.

BEGIN;

SELECT plan(10);

DO $$
DECLARE
  v_ctx jsonb;
  v_tenant_id bigint;
  v_cust_group_id bigint;
  v_supp_group_id bigint;

  v_other_tenant_id bigint;
  v_other_cust_group_id bigint;
  v_other_cust_user_id uuid := '00000000-0000-0000-0000-000000000701';

  v_req_draft_id bigint;
  v_req_all_req_id bigint;
  v_req_all_proc_id bigint;
  v_req_mixed_id bigint;
  v_req_done_req_id bigint;
  v_req_done_cancel_id bigint;
  v_req_all_cancel_id bigint;
  v_req_soft_del_lines_id bigint;
  v_req_deleted_id bigint;
  v_req_other_group_id bigint;

  v_line_id bigint;
  v_line_del_id bigint;
  v_rows jsonb;
  v_row jsonb;
BEGIN
  v_ctx := public._test_pp_bootstrap();
  v_tenant_id := (v_ctx ->> 'tenant_id')::bigint;
  v_cust_group_id := (v_ctx ->> 'customer_group_id')::bigint;
  v_supp_group_id := (v_ctx ->> 'supplier_group_id')::bigint;

  -- =========================================================================
  -- 1. Security: anon / wrong-tenant / other-customer-group isolation
  -- =========================================================================
  RESET ROLE;
  SET LOCAL role = 'anon';
  BEGIN
    PERFORM public.list_pp_purchase_requests_for_customer(v_tenant_id);
    RAISE EXCEPTION 'anon must not list customer purchase requests';
  EXCEPTION
    WHEN SQLSTATE '42501' THEN NULL;
    WHEN insufficient_privilege THEN NULL;
  END;

  -- Create a second tenant + customer group in the same DB to test cross-tenant & cross-group isolation
  RESET ROLE;
  INSERT INTO public.tenants (name, slug, is_active)
  VALUES ('Other Tenant PP07', 'other-pp07-' || nextval('public.tenants_id_seq'), true)
  RETURNING id INTO v_other_tenant_id;

  PERFORM public._test_pp_auth_staff();
  v_other_cust_group_id := ((public.create_pp_people_group(v_tenant_id, 'Other Customer Group', 'customer', 10)) ->> 'id')::bigint;

  -- Request belonging to a different customer group in the same tenant
  RESET ROLE;
  INSERT INTO public.pp_purchase_requests (tenant_id, people_group_id, status, request_number)
  VALUES (v_tenant_id, v_other_cust_group_id, 'requested', 'PPR-OTHER-0001')
  RETURNING id INTO v_req_other_group_id;

  PERFORM public._test_pp_auth_customer();

  -- Cross-tenant call must fail
  BEGIN
    PERFORM public.list_pp_purchase_requests_for_customer(v_other_tenant_id);
    RAISE EXCEPTION 'cross-tenant call must fail with 42501';
  EXCEPTION
    WHEN SQLSTATE '42501' THEN NULL;
  END;

  -- =========================================================================
  -- Fixture Setup (as authenticated customer + staff/postgres for line states)
  -- =========================================================================
  -- Req A: draft with 1 active line + 1 soft-deleted line
  v_req_draft_id := ((public.create_pp_purchase_request_draft(v_tenant_id)) ->> 'id')::bigint;
  PERFORM public.add_pp_order_line(v_tenant_id, v_req_draft_id, 'https://shop.example.com/draft-1', 2, 'Draft item');
  v_line_del_id := ((public.add_pp_order_line(v_tenant_id, v_req_draft_id, 'https://shop.example.com/draft-del', 1, 'Deleted draft item')) ->> 'id')::bigint;
  PERFORM public.delete_pp_order_line(v_tenant_id, v_req_draft_id, v_line_del_id);

  -- Req B: requested, all lines still requested
  v_req_all_req_id := ((public.create_pp_purchase_request_draft(v_tenant_id)) ->> 'id')::bigint;
  PERFORM public.add_pp_order_line(v_tenant_id, v_req_all_req_id, 'https://shop.example.com/req-1', 2, 'Req 1');
  PERFORM public.add_pp_order_line(v_tenant_id, v_req_all_req_id, 'https://shop.example.com/req-2', 3, 'Req 2');
  PERFORM public.post_pp_purchase_request(v_tenant_id, v_req_all_req_id);

  -- Req C: requested, all lines processing (order_placed)
  v_req_all_proc_id := ((public.create_pp_purchase_request_draft(v_tenant_id)) ->> 'id')::bigint;
  PERFORM public.add_pp_order_line(v_tenant_id, v_req_all_proc_id, 'https://shop.example.com/proc-1', 2, 'Proc 1');
  PERFORM public.add_pp_order_line(v_tenant_id, v_req_all_proc_id, 'https://shop.example.com/proc-2', 1, 'Proc 2');
  PERFORM public.post_pp_purchase_request(v_tenant_id, v_req_all_proc_id);

  -- Req D: mixed (1 requested + 1 processing w/ partial local_warehouse + 1 done/delivered)
  v_req_mixed_id := ((public.create_pp_purchase_request_draft(v_tenant_id)) ->> 'id')::bigint;
  PERFORM public.add_pp_order_line(v_tenant_id, v_req_mixed_id, 'https://shop.example.com/mix-1', 1, 'Mix requested');
  PERFORM public.add_pp_order_line(v_tenant_id, v_req_mixed_id, 'https://shop.example.com/mix-2', 3, 'Mix partial local wh');
  PERFORM public.add_pp_order_line(v_tenant_id, v_req_mixed_id, 'https://shop.example.com/mix-3', 2, 'Mix delivered');
  PERFORM public.post_pp_purchase_request(v_tenant_id, v_req_mixed_id);

  -- Req E: mixed done + requested (no processing lines)
  v_req_done_req_id := ((public.create_pp_purchase_request_draft(v_tenant_id)) ->> 'id')::bigint;
  PERFORM public.add_pp_order_line(v_tenant_id, v_req_done_req_id, 'https://shop.example.com/dr-1', 1, 'Done item');
  PERFORM public.add_pp_order_line(v_tenant_id, v_req_done_req_id, 'https://shop.example.com/dr-2', 1, 'Still requested');
  PERFORM public.post_pp_purchase_request(v_tenant_id, v_req_done_req_id);

  -- Req F: done + cancelled (all non-cancelled lines are done)
  v_req_done_cancel_id := ((public.create_pp_purchase_request_draft(v_tenant_id)) ->> 'id')::bigint;
  PERFORM public.add_pp_order_line(v_tenant_id, v_req_done_cancel_id, 'https://shop.example.com/dc-1', 2, 'Done item');
  PERFORM public.add_pp_order_line(v_tenant_id, v_req_done_cancel_id, 'https://shop.example.com/dc-2', 1, 'Cancelled item');
  PERFORM public.post_pp_purchase_request(v_tenant_id, v_req_done_cancel_id);

  -- Req G: all lines cancelled
  v_req_all_cancel_id := ((public.create_pp_purchase_request_draft(v_tenant_id)) ->> 'id')::bigint;
  PERFORM public.add_pp_order_line(v_tenant_id, v_req_all_cancel_id, 'https://shop.example.com/ac-1', 2, 'Cancelled 1');
  PERFORM public.add_pp_order_line(v_tenant_id, v_req_all_cancel_id, 'https://shop.example.com/ac-2', 1, 'Cancelled 2');
  PERFORM public.post_pp_purchase_request(v_tenant_id, v_req_all_cancel_id);

  -- Req H: done + soft-deleted requested line (soft-deleted line must NOT keep file in processing)
  v_req_soft_del_lines_id := ((public.create_pp_purchase_request_draft(v_tenant_id)) ->> 'id')::bigint;
  PERFORM public.add_pp_order_line(v_tenant_id, v_req_soft_del_lines_id, 'https://shop.example.com/sd-1', 1, 'Done item');
  PERFORM public.add_pp_order_line(v_tenant_id, v_req_soft_del_lines_id, 'https://shop.example.com/sd-2', 4, 'Soft deleted requested');
  PERFORM public.post_pp_purchase_request(v_tenant_id, v_req_soft_del_lines_id);

  -- Req I: soft-deleted request (must not appear in customer list)
  v_req_deleted_id := ((public.create_pp_purchase_request_draft(v_tenant_id)) ->> 'id')::bigint;

  -- Advance line states directly as postgres (simulating staff/supplier workflow)
  RESET ROLE;
  UPDATE public.pp_order_lines
  SET status = 'processing', placement_status = 'order_placed', placed_qty = needed_qty, cart_qty = needed_qty
  WHERE purchase_request_id = v_req_all_proc_id;

  -- Req D lines
  UPDATE public.pp_order_lines
  SET status = 'processing', placement_status = 'local_warehouse', placed_qty = 3, cart_qty = 3, local_warehouse_qty = 2
  WHERE purchase_request_id = v_req_mixed_id AND description = 'Mix partial local wh';

  UPDATE public.pp_order_lines
  SET status = 'done', placement_status = 'delivered', placed_qty = 2, cart_qty = 2, local_warehouse_qty = 2, delivered_qty = 2
  WHERE purchase_request_id = v_req_mixed_id AND description = 'Mix delivered';

  -- Req E lines
  UPDATE public.pp_order_lines
  SET status = 'done', placement_status = 'delivered', placed_qty = 1, cart_qty = 1, local_warehouse_qty = 1, delivered_qty = 1
  WHERE purchase_request_id = v_req_done_req_id AND description = 'Done item';

  -- Req F lines
  UPDATE public.pp_order_lines
  SET status = 'done', placement_status = 'delivered', placed_qty = 2, cart_qty = 2, local_warehouse_qty = 2, delivered_qty = 2
  WHERE purchase_request_id = v_req_done_cancel_id AND description = 'Done item';

  UPDATE public.pp_order_lines
  SET status = 'cancelled', placement_status = 'cancelled', cancelled_qty = 1
  WHERE purchase_request_id = v_req_done_cancel_id AND description = 'Cancelled item';

  -- Req G lines
  UPDATE public.pp_order_lines
  SET status = 'cancelled', placement_status = 'cancelled', cancelled_qty = needed_qty
  WHERE purchase_request_id = v_req_all_cancel_id;

  -- Req H lines
  UPDATE public.pp_order_lines
  SET status = 'done', placement_status = 'delivered', placed_qty = 1, cart_qty = 1, local_warehouse_qty = 1, delivered_qty = 1
  WHERE purchase_request_id = v_req_soft_del_lines_id AND description = 'Done item';

  UPDATE public.pp_order_lines
  SET deleted_at = now()
  WHERE purchase_request_id = v_req_soft_del_lines_id AND description = 'Soft deleted requested';

  -- Req I soft-deleted
  UPDATE public.pp_purchase_requests
  SET deleted_at = now()
  WHERE id = v_req_deleted_id;

  -- Call RPC as customer
  PERFORM public._test_pp_auth_customer();
  v_rows := public.list_pp_purchase_requests_for_customer(v_tenant_id);

  -- Store rows in temp table for clean pgTAP assertions
  CREATE TEMP TABLE pg_temp.req_results ON COMMIT DROP AS
  SELECT
    (el ->> 'id')::bigint AS id,
    el ->> 'status' AS status,
    el ->> 'progress_status' AS progress_status,
    (el ->> 'line_count')::bigint AS line_count,
    (el -> 'line_summary' ->> 'requested')::bigint AS requested_count,
    (el -> 'line_summary' ->> 'processing')::bigint AS processing_count,
    (el -> 'line_summary' ->> 'done')::bigint AS done_count,
    (el -> 'line_summary' ->> 'cancelled')::bigint AS cancelled_count,
    (el -> 'qty_summary' ->> 'needed')::numeric AS needed_qty,
    (el -> 'qty_summary' ->> 'placed')::numeric AS placed_qty,
    (el -> 'qty_summary' ->> 'local_warehouse')::numeric AS local_warehouse_qty,
    (el -> 'qty_summary' ->> 'delivered')::numeric AS delivered_qty,
    (el -> 'qty_summary' ->> 'cancelled')::numeric AS cancelled_qty
  FROM jsonb_array_elements(v_rows) AS el;

  -- Save IDs for pgTAP assertions outside DO block
  CREATE TEMP TABLE pg_temp.req_ids ON COMMIT DROP AS
  SELECT
    v_req_draft_id AS draft_id,
    v_req_all_req_id AS all_req_id,
    v_req_all_proc_id AS all_proc_id,
    v_req_mixed_id AS mixed_id,
    v_req_done_req_id AS done_req_id,
    v_req_done_cancel_id AS done_cancel_id,
    v_req_all_cancel_id AS all_cancel_id,
    v_req_soft_del_lines_id AS soft_del_lines_id,
    v_req_deleted_id AS deleted_id,
    v_req_other_group_id AS other_group_id;
END;
$$;

-- 1. Isolation: deleted request & other customer group's request are excluded
SELECT is(
  (SELECT count(*)::int FROM pg_temp.req_results r, pg_temp.req_ids i WHERE r.id IN (i.deleted_id, i.other_group_id)),
  0,
  'soft-deleted requests and other customer group requests are excluded'
);

-- 2. Draft request keeps status=draft and progress_status=draft, ignores soft-deleted draft line
SELECT is(
  (SELECT jsonb_build_object('status', r.status, 'progress_status', r.progress_status, 'line_count', r.line_count, 'needed', r.needed_qty)
   FROM pg_temp.req_results r, pg_temp.req_ids i WHERE r.id = i.draft_id),
  '{"status": "draft", "progress_status": "draft", "line_count": 1, "needed": 2}'::jsonb,
  'draft request has progress_status=draft and excludes soft-deleted lines'
);

-- 3. All lines requested -> progress_status=requested
SELECT is(
  (SELECT jsonb_build_object('status', r.status, 'progress_status', r.progress_status, 'requested', r.requested_count, 'needed', r.needed_qty)
   FROM pg_temp.req_results r, pg_temp.req_ids i WHERE r.id = i.all_req_id),
  '{"status": "requested", "progress_status": "requested", "requested": 2, "needed": 5}'::jsonb,
  'all-requested lines yield progress_status=requested'
);

-- BUG-HUNT: 4. All lines processing (order_placed) -> must yield progress_status=processing, NOT requested
SELECT is(
  (SELECT jsonb_build_object('status', r.status, 'progress_status', r.progress_status, 'processing', r.processing_count, 'placed', r.placed_qty)
   FROM pg_temp.req_results r, pg_temp.req_ids i WHERE r.id = i.all_proc_id),
  '{"status": "requested", "progress_status": "processing", "processing": 2, "placed": 3}'::jsonb,
  'BUG-HUNT: all-processing lines yield progress_status=processing while preserving status=requested'
);

-- BUG-HUNT: 5. Mixed lines (1 requested + 1 partial local_warehouse + 1 delivered) -> progress_status=processing & accurate summaries
SELECT is(
  (SELECT jsonb_build_object(
     'progress_status', r.progress_status,
     'requested', r.requested_count,
     'processing', r.processing_count,
     'done', r.done_count,
     'needed', r.needed_qty,
     'placed', r.placed_qty,
     'local_warehouse', r.local_warehouse_qty,
     'delivered', r.delivered_qty
   )
   FROM pg_temp.req_results r, pg_temp.req_ids i WHERE r.id = i.mixed_id),
  '{"progress_status": "processing", "requested": 1, "processing": 1, "done": 1, "needed": 6, "placed": 5, "local_warehouse": 4, "delivered": 2}'::jsonb,
  'BUG-HUNT: mixed request file exposes processing status and accurate line/qty summaries (including partial local_warehouse_qty)'
);

-- BUG-HUNT: 6. Mixed done + requested (no processing lines) -> must yield progress_status=processing
SELECT is(
  (SELECT r.progress_status FROM pg_temp.req_results r, pg_temp.req_ids i WHERE r.id = i.done_req_id),
  'processing',
  'BUG-HUNT: mixed done + requested lines yield progress_status=processing'
);

-- BUG-HUNT: 7. Done + cancelled (no remaining requested/processing) -> progress_status=done
SELECT is(
  (SELECT jsonb_build_object('progress_status', r.progress_status, 'done', r.done_count, 'cancelled', r.cancelled_count, 'delivered', r.delivered_qty, 'cancelled_qty', r.cancelled_qty)
   FROM pg_temp.req_results r, pg_temp.req_ids i WHERE r.id = i.done_cancel_id),
  '{"progress_status": "done", "done": 1, "cancelled": 1, "delivered": 2, "cancelled_qty": 1}'::jsonb,
  'BUG-HUNT: all non-cancelled lines done yields progress_status=done'
);

-- BUG-HUNT: 8. All lines cancelled -> progress_status=cancelled
SELECT is(
  (SELECT jsonb_build_object('progress_status', r.progress_status, 'cancelled', r.cancelled_count, 'cancelled_qty', r.cancelled_qty)
   FROM pg_temp.req_results r, pg_temp.req_ids i WHERE r.id = i.all_cancel_id),
  '{"progress_status": "cancelled", "cancelled": 2, "cancelled_qty": 3}'::jsonb,
  'BUG-HUNT: all cancelled lines yield progress_status=cancelled'
);

-- BUG-HUNT: 9. Soft-deleted requested line must not hold file back from done
SELECT is(
  (SELECT jsonb_build_object('progress_status', r.progress_status, 'line_count', r.line_count, 'needed', r.needed_qty)
   FROM pg_temp.req_results r, pg_temp.req_ids i WHERE r.id = i.soft_del_lines_id),
  '{"progress_status": "done", "line_count": 1, "needed": 1}'::jsonb,
  'BUG-HUNT: soft-deleted lines are excluded from progress_status and qty sums'
);

-- 10. Original status column remains 'requested' for posted requests so staff filters stay intact
SELECT is(
  (SELECT count(*)::int FROM pg_temp.req_results r, pg_temp.req_ids i
   WHERE r.id IN (i.all_req_id, i.all_proc_id, i.mixed_id, i.done_req_id, i.done_cancel_id, i.all_cancel_id, i.soft_del_lines_id)
     AND r.status = 'requested'),
  7,
  'pp_purchase_requests.status remains requested for posted files'
);

SELECT * FROM finish();

ROLLBACK;
