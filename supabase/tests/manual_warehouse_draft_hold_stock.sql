-- pgTAP tests for manual_warehouse_sale draft stock holding & release:
-- 1. Creating a draft manual_warehouse_sale moves stock sellable -> held
-- 2. A concurrent/second draft cannot consume already-held stock (Insufficient stock)
-- 3. Updating a draft bill (reducing qty) releases excess held stock back to sellable
-- 4. Voiding a draft bill releases all held stock back to sellable
-- 5. Issuing a draft bill deducts from held stock; voiding the issued bill returns it to sellable
-- 6. Deleting a draft bill via delete_draft_bill_from_desk releases held stock back to sellable
-- 7. PBC draft bill (sales_invoice_wholesale + source_type = product_based_costing_file) holds & releases stock

BEGIN;

SELECT plan(7);

CREATE TEMP TABLE mw_hold_ctx (
  tenant_id        bigint,
  cust_profile_id  bigint,
  tprof_id         bigint,
  shipment_id      bigint,
  shipment_item_id bigint,
  sellable_stock_id bigint
);

DO $$
DECLARE
  v_ctx              jsonb;
  v_tenant_id        bigint;
  v_cust_profile_id  bigint;
  v_tprof_id         bigint;
  v_shipment_id      bigint;
  v_shipment_item_id bigint;
  v_outcome_id       bigint;
  v_sellable_id      bigint;
BEGIN
  v_ctx := public._test_money_kernel_bootstrap();
  v_tenant_id := (v_ctx ->> 'tenant_id')::bigint;
  v_cust_profile_id := (v_ctx ->> 'customer_profile_id')::bigint;
  v_tprof_id := (v_ctx ->> 'tenant_profile_id')::bigint;

  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant_id);

  INSERT INTO public.global_shipments (tenant_id, name, status)
  VALUES (v_tenant_id, 'MW Hold Test Shipment', 'received')
  RETURNING id INTO v_shipment_id;

  INSERT INTO public.global_shipment_items (
    shipment_id, name, ordered_quantity, received_quantity
  )
  VALUES (v_shipment_id, 'Test Serum 50ML', 10, 10)
  RETURNING id INTO v_shipment_item_id;

  INSERT INTO public.global_shipment_item_outcomes (
    tenant_id, shipment_item_id, quantity, kind, reason
  )
  VALUES (v_tenant_id, v_shipment_item_id, 10, 'sellable', 'general')
  RETURNING id INTO v_outcome_id;

  INSERT INTO public.global_stocks (
    tenant_id, shipment_item_id, outcome_id, quantity, availability, is_usable, is_archived
  )
  VALUES (v_tenant_id, v_shipment_item_id, v_outcome_id, 10, 'sellable', true, false)
  RETURNING id INTO v_sellable_id;

  INSERT INTO mw_hold_ctx VALUES (
    v_tenant_id, v_cust_profile_id, v_tprof_id, v_shipment_id, v_shipment_item_id, v_sellable_id
  );
END $$;

-- T1: Creating a draft manual_warehouse_sale moves qty 4 from sellable -> held
SELECT lives_ok($$
  DO $body$
  DECLARE
    c mw_hold_ctx%ROWTYPE;
    v_res jsonb;
    v_bill_id bigint;
    v_sellable_qty integer;
    v_held_qty integer;
    v_line_avail public.stock_availability;
  BEGIN
    SELECT * INTO c FROM mw_hold_ctx;

    v_res := public.rpc_create_bill(jsonb_build_object(
      'tenant_id', c.tenant_id,
      'kind', 'manual_warehouse_sale',
      'from_profile_id', c.cust_profile_id,
      'to_profile_id', c.tprof_id,
      'currency_code', 'BDT',
      'auto_issue', false,
      'lines', jsonb_build_array(
        jsonb_build_object(
          'item_kind', 'stock',
          'description', 'Test Serum 50ML',
          'quantity', 4,
          'unit_price', 1000,
          'shipment_item_id', c.shipment_item_id,
          'global_stock_id', c.sellable_stock_id,
          'shipment_id', c.shipment_id
        )
      )
    ));
    v_bill_id := (v_res ->> 'bill_id')::bigint;

    SELECT quantity INTO v_sellable_qty FROM public.global_stocks WHERE id = c.sellable_stock_id;
    SELECT coalesce(sum(quantity), 0) INTO v_held_qty
      FROM public.global_stocks
     WHERE shipment_item_id = c.shipment_item_id AND availability = 'held';
    SELECT gs.availability INTO v_line_avail
      FROM money_kernel.bill_lines bl
      JOIN public.global_stocks gs ON gs.id = bl.global_stock_id
     WHERE bl.bill_id = v_bill_id;

    IF v_sellable_qty <> 6 OR v_held_qty <> 4 OR v_line_avail <> 'held' THEN
      RAISE EXCEPTION 'Expected sellable=6, held=4, line_avail=held; got %, %, %', v_sellable_qty, v_held_qty, v_line_avail;
    END IF;
  END $body$;
$$, 'T1: draft manual_warehouse_sale holds stock (sellable -> held)');

-- T2: Second draft cannot claim more than the remaining 6 sellable units
SELECT throws_matching($$
  DO $body$
  DECLARE
    c mw_hold_ctx%ROWTYPE;
  BEGIN
    SELECT * INTO c FROM mw_hold_ctx;
    PERFORM public.rpc_create_bill(jsonb_build_object(
      'tenant_id', c.tenant_id,
      'kind', 'manual_warehouse_sale',
      'from_profile_id', c.cust_profile_id,
      'to_profile_id', c.tprof_id,
      'currency_code', 'BDT',
      'auto_issue', false,
      'lines', jsonb_build_array(
        jsonb_build_object(
          'item_kind', 'stock',
          'description', 'Test Serum 50ML',
          'quantity', 7,
          'unit_price', 1000,
          'shipment_item_id', c.shipment_item_id,
          'global_stock_id', c.sellable_stock_id,
          'shipment_id', c.shipment_id
        )
      )
    ));
  END $body$;
$$, 'Insufficient stock', 'T2: second draft cannot use already-held stock');

-- T3: Updating draft bill quantity from 4 -> 2 releases 2 back to sellable (sellable=8, held=2)
SELECT lives_ok($$
  DO $body$
  DECLARE
    c mw_hold_ctx%ROWTYPE;
    v_bill_id bigint;
    v_sellable_qty integer;
    v_held_qty integer;
  BEGIN
    SELECT * INTO c FROM mw_hold_ctx;
    SELECT id INTO v_bill_id FROM money_kernel.bills
     WHERE tenant_id = c.tenant_id AND kind = 'manual_warehouse_sale' AND status = 'draft'
     ORDER BY id DESC LIMIT 1;

    PERFORM public.rpc_update_draft_bill_v2(c.tenant_id, v_bill_id, jsonb_build_object(
      'lines', jsonb_build_array(
        jsonb_build_object(
          'item_kind', 'stock',
          'description', 'Test Serum 50ML',
          'quantity', 2,
          'unit_price', 1000,
          'shipment_item_id', c.shipment_item_id,
          'global_stock_id', c.sellable_stock_id,
          'shipment_id', c.shipment_id
        )
      )
    ));

    SELECT quantity INTO v_sellable_qty FROM public.global_stocks WHERE id = c.sellable_stock_id;
    SELECT coalesce(sum(quantity), 0) INTO v_held_qty
      FROM public.global_stocks
     WHERE shipment_item_id = c.shipment_item_id AND availability = 'held';

    IF v_sellable_qty <> 8 OR v_held_qty <> 2 THEN
      RAISE EXCEPTION 'Expected sellable=8, held=2; got %, %', v_sellable_qty, v_held_qty;
    END IF;
  END $body$;
$$, 'T3: updating draft bill releases excess held stock back to sellable');

-- T4: Voiding draft bill releases all held stock back to sellable (sellable=10, held=0)
SELECT lives_ok($$
  DO $body$
  DECLARE
    c mw_hold_ctx%ROWTYPE;
    v_bill_id bigint;
    v_sellable_qty integer;
    v_held_qty integer;
  BEGIN
    SELECT * INTO c FROM mw_hold_ctx;
    SELECT id INTO v_bill_id FROM money_kernel.bills
     WHERE tenant_id = c.tenant_id AND kind = 'manual_warehouse_sale' AND status = 'draft'
     ORDER BY id DESC LIMIT 1;

    PERFORM public.rpc_void_bill(c.tenant_id, v_bill_id, 'cancelled draft', false);

    SELECT quantity INTO v_sellable_qty FROM public.global_stocks WHERE id = c.sellable_stock_id;
    SELECT coalesce(sum(quantity), 0) INTO v_held_qty
      FROM public.global_stocks
     WHERE shipment_item_id = c.shipment_item_id AND availability = 'held';

    IF v_sellable_qty <> 10 OR v_held_qty <> 0 THEN
      RAISE EXCEPTION 'Expected sellable=10, held=0; got %, %', v_sellable_qty, v_held_qty;
    END IF;
  END $body$;
$$, 'T4: voiding draft bill releases all held stock to sellable');

-- T5: Create draft (holds 3) -> Issue (deducts 3 from held) -> Void issued (returns 3 to sellable)
SELECT lives_ok($$
  DO $body$
  DECLARE
    c mw_hold_ctx%ROWTYPE;
    v_res jsonb;
    v_bill_id bigint;
    v_sellable_qty integer;
    v_held_qty integer;
  BEGIN
    SELECT * INTO c FROM mw_hold_ctx;

    v_res := public.rpc_create_bill(jsonb_build_object(
      'tenant_id', c.tenant_id,
      'kind', 'manual_warehouse_sale',
      'from_profile_id', c.cust_profile_id,
      'to_profile_id', c.tprof_id,
      'currency_code', 'BDT',
      'auto_issue', false,
      'lines', jsonb_build_array(
        jsonb_build_object(
          'item_kind', 'stock',
          'description', 'Test Serum 50ML',
          'quantity', 3,
          'unit_price', 1000,
          'shipment_item_id', c.shipment_item_id,
          'global_stock_id', c.sellable_stock_id,
          'shipment_id', c.shipment_id
        )
      )
    ));
    v_bill_id := (v_res ->> 'bill_id')::bigint;

    PERFORM public.rpc_issue_bill(c.tenant_id, v_bill_id);

    SELECT quantity INTO v_sellable_qty FROM public.global_stocks WHERE id = c.sellable_stock_id;
    SELECT coalesce(sum(quantity), 0) INTO v_held_qty
      FROM public.global_stocks
     WHERE shipment_item_id = c.shipment_item_id AND availability = 'held';

    IF v_sellable_qty <> 7 OR v_held_qty <> 0 THEN
      RAISE EXCEPTION 'After issue expected sellable=7, held=0; got %, %', v_sellable_qty, v_held_qty;
    END IF;

    PERFORM public.rpc_void_bill(c.tenant_id, v_bill_id, 'void issued', false);

    SELECT quantity INTO v_sellable_qty FROM public.global_stocks WHERE id = c.sellable_stock_id;
    SELECT coalesce(sum(quantity), 0) INTO v_held_qty
      FROM public.global_stocks
     WHERE shipment_item_id = c.shipment_item_id AND availability = 'held';

    IF v_sellable_qty <> 10 OR v_held_qty <> 0 THEN
      RAISE EXCEPTION 'After void expected sellable=10, held=0; got %, %', v_sellable_qty, v_held_qty;
    END IF;
  END $body$;
$$, 'T5: issue deducts from held stock and voiding issued bill returns stock to sellable');

-- T6: Create draft (holds 5) -> delete_draft_bill_from_desk -> releases all 5 back to sellable
SELECT lives_ok($$
  DO $body$
  DECLARE
    c mw_hold_ctx%ROWTYPE;
    v_res jsonb;
    v_bill_id bigint;
    v_sellable_qty integer;
    v_held_qty integer;
  BEGIN
    SELECT * INTO c FROM mw_hold_ctx;

    v_res := public.rpc_create_bill(jsonb_build_object(
      'tenant_id', c.tenant_id,
      'kind', 'manual_warehouse_sale',
      'from_profile_id', c.cust_profile_id,
      'to_profile_id', c.tprof_id,
      'currency_code', 'BDT',
      'auto_issue', false,
      'lines', jsonb_build_array(
        jsonb_build_object(
          'item_kind', 'stock',
          'description', 'Test Serum 50ML',
          'quantity', 5,
          'unit_price', 1000,
          'shipment_item_id', c.shipment_item_id,
          'global_stock_id', c.sellable_stock_id,
          'shipment_id', c.shipment_id
        )
      )
    ));
    v_bill_id := (v_res ->> 'bill_id')::bigint;

    SELECT quantity INTO v_sellable_qty FROM public.global_stocks WHERE id = c.sellable_stock_id;
    SELECT coalesce(sum(quantity), 0) INTO v_held_qty
      FROM public.global_stocks
     WHERE shipment_item_id = c.shipment_item_id AND availability = 'held';

    IF v_sellable_qty <> 5 OR v_held_qty <> 5 THEN
      RAISE EXCEPTION 'After draft create expected sellable=5, held=5; got %, %', v_sellable_qty, v_held_qty;
    END IF;

    PERFORM public.delete_draft_bill_from_desk(v_bill_id);

    SELECT quantity INTO v_sellable_qty FROM public.global_stocks WHERE id = c.sellable_stock_id;
    SELECT coalesce(sum(quantity), 0) INTO v_held_qty
      FROM public.global_stocks
     WHERE shipment_item_id = c.shipment_item_id AND availability = 'held';

    IF v_sellable_qty <> 10 OR v_held_qty <> 0 THEN
      RAISE EXCEPTION 'After delete_draft_bill_from_desk expected sellable=10, held=0; got %, %', v_sellable_qty, v_held_qty;
    END IF;
  END $body$;
$$, 'T6: deleting draft bill via delete_draft_bill_from_desk releases held stock to sellable');

-- T7: PBC draft bill (sales_invoice_wholesale + product_based_costing_file) holds stock on update and releases on delete
SELECT lives_ok($$
  DO $body$
  DECLARE
    c mw_hold_ctx%ROWTYPE;
    v_res jsonb;
    v_bill_id bigint;
    v_sellable_qty integer;
    v_held_qty integer;
  BEGIN
    SELECT * INTO c FROM mw_hold_ctx;

    v_res := public.rpc_create_bill(jsonb_build_object(
      'tenant_id', c.tenant_id,
      'kind', 'sales_invoice_wholesale',
      'source_entity', 'public.product_based_costing_files',
      'source_type', 'product_based_costing_file',
      'source_id', '999',
      'from_profile_id', c.cust_profile_id,
      'to_profile_id', c.tprof_id,
      'currency_code', 'BDT',
      'auto_issue', false,
      'lines', '[]'::jsonb
    ));
    v_bill_id := (v_res ->> 'bill_id')::bigint;

    PERFORM public.rpc_update_draft_bill_v2(c.tenant_id, v_bill_id, jsonb_build_object(
      'lines', jsonb_build_array(
        jsonb_build_object(
          'item_kind', 'stock',
          'description', 'Test Serum 50ML',
          'quantity', 6,
          'unit_price', 1000,
          'shipment_item_id', c.shipment_item_id,
          'global_stock_id', c.sellable_stock_id,
          'shipment_id', c.shipment_id
        )
      )
    ));

    SELECT quantity INTO v_sellable_qty FROM public.global_stocks WHERE id = c.sellable_stock_id;
    SELECT coalesce(sum(quantity), 0) INTO v_held_qty
      FROM public.global_stocks
     WHERE shipment_item_id = c.shipment_item_id AND availability = 'held';

    IF v_sellable_qty <> 4 OR v_held_qty <> 6 THEN
      RAISE EXCEPTION 'After PBC draft update expected sellable=4, held=6; got %, %', v_sellable_qty, v_held_qty;
    END IF;

    PERFORM public.delete_draft_bill_from_desk(v_bill_id);

    SELECT quantity INTO v_sellable_qty FROM public.global_stocks WHERE id = c.sellable_stock_id;
    SELECT coalesce(sum(quantity), 0) INTO v_held_qty
      FROM public.global_stocks
     WHERE shipment_item_id = c.shipment_item_id AND availability = 'held';

    IF v_sellable_qty <> 10 OR v_held_qty <> 0 THEN
      RAISE EXCEPTION 'After PBC draft delete expected sellable=10, held=0; got %, %', v_sellable_qty, v_held_qty;
    END IF;
  END $body$;
$$, 'T7: PBC draft bill holds stock (sellable -> held) and releases on delete');

SELECT * FROM finish();

ROLLBACK;
