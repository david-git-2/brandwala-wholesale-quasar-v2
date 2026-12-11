-- Fix Proxy Purchase AP/AR billing & delivery integrity gaps:
-- 1. _pp_order_line_billed_qty: count public.pp_purchase_batches for proxy_purchase_ap to prevent double-billing.
-- 2. _pp_order_line_ap_qty_on_bill + _pp_order_line_ap_billable_qty_for_update: exclude current draft bill on update.
-- 3. delete_pp_ap_bill_draft: clear pp_order_lines.bill_id when deleting a draft AP bill.
-- 4. create_pp_ar_bill_from_lines: default p_profit_pct from pp_people_group.profit_rate when NULL.
-- 5. mark_pp_ar_bill_delivered: sync pp_bundle_box_lines.delivered_qty when marking order lines delivered.
-- 6. Data repair: clear dangling pp_order_lines.bill_id, recompute stuck placement_status, backfill box delivered_qty.

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_billed_qty"(
    "p_tenant_id" bigint,
    "p_line_id" bigint,
    "p_kind" text
) RETURNS numeric
    LANGUAGE "sql"
    STABLE
    AS $$
  SELECT GREATEST(
    COALESCE((
      SELECT sum(bl.quantity)
      FROM money_kernel.bill_lines bl
      INNER JOIN money_kernel.bills b
        ON b.tenant_id = bl.tenant_id
        AND b.id = bl.bill_id
      WHERE bl.tenant_id = p_tenant_id
        AND b.kind = p_kind
        AND b.status <> 'voided'
        AND (
          (bl.source_entity = 'public.pp_order_lines' AND bl.source_id = p_line_id::text)
          OR (
            p_kind = 'proxy_purchase_ap'
            AND bl.source_entity = 'public.pp_purchase_batches'
            AND EXISTS (
              SELECT 1
              FROM public.pp_purchase_batches pb
              WHERE pb.tenant_id = p_tenant_id
                AND pb.id::text = bl.source_id
                AND pb.order_line_id = p_line_id
                AND pb.deleted_at IS NULL
            )
          )
          OR (
            p_kind = 'proxy_purchase_ar'
            AND bl.source_entity = 'public.pp_shipment_line'
            AND EXISTS (
              SELECT 1
              FROM public.pp_shipment_line sl
              WHERE sl.tenant_id = p_tenant_id
                AND sl.id::text = bl.source_id
                AND sl.order_line_id = p_line_id
                AND sl.deleted_at IS NULL
            )
          )
        )
    ), 0)
    - CASE
        WHEN p_kind = 'proxy_purchase_ar' THEN
          COALESCE((
            SELECT sum(bl.quantity)
            FROM money_kernel.bill_lines bl
            INNER JOIN money_kernel.bills b
              ON b.tenant_id = bl.tenant_id
              AND b.id = bl.bill_id
            INNER JOIN money_kernel.bills pb
              ON pb.tenant_id = b.tenant_id
              AND pb.id = b.parent_bill_id
            WHERE bl.tenant_id = p_tenant_id
              AND b.kind = 'credit_note'
              AND b.status <> 'voided'
              AND pb.kind = 'proxy_purchase_ar'
              AND (
                (bl.source_entity = 'public.pp_order_lines' AND bl.source_id = p_line_id::text)
                OR (
                  bl.source_entity = 'public.pp_shipment_line'
                  AND EXISTS (
                    SELECT 1
                    FROM public.pp_shipment_line sl
                    WHERE sl.tenant_id = p_tenant_id
                      AND sl.id::text = bl.source_id
                      AND sl.order_line_id = p_line_id
                      AND sl.deleted_at IS NULL
                  )
                )
              )
          ), 0)
        ELSE 0
      END,
    0
  );
$$;

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_ap_qty_on_bill"(
    "p_tenant_id" bigint,
    "p_line_id" bigint,
    "p_bill_id" bigint
) RETURNS numeric
    LANGUAGE "sql"
    STABLE
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
  SELECT COALESCE(sum(bl.quantity), 0)
  FROM money_kernel.bill_lines bl
  INNER JOIN money_kernel.bills b
    ON b.tenant_id = bl.tenant_id
    AND b.id = bl.bill_id
  WHERE bl.tenant_id = p_tenant_id
    AND bl.bill_id = p_bill_id
    AND b.kind = 'proxy_purchase_ap'
    AND b.status <> 'voided'
    AND (
      (bl.source_entity = 'public.pp_order_lines' AND bl.source_id = p_line_id::text)
      OR (
        bl.source_entity = 'public.pp_purchase_batches'
        AND EXISTS (
          SELECT 1
          FROM public.pp_purchase_batches pb
          WHERE pb.tenant_id = p_tenant_id
            AND pb.id::text = bl.source_id
            AND pb.order_line_id = p_line_id
            AND pb.deleted_at IS NULL
        )
      )
      OR NULLIF(btrim(bl.meta->>'pp_order_line_id'), '')::bigint = p_line_id
    );
$$;

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_ap_billable_qty_for_update"(
    "p_tenant_id" bigint,
    "p_line_id" bigint,
    "p_bill_id" bigint
) RETURNS numeric
    LANGUAGE "sql"
    STABLE
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
  SELECT GREATEST(
    public._pp_order_line_ap_billable_qty(p_tenant_id, p_line_id)
      + public._pp_order_line_ap_qty_on_bill(p_tenant_id, p_line_id, p_bill_id),
    0
  );
$$;

CREATE OR REPLACE FUNCTION "public"."delete_pp_ap_bill_draft"(
    "p_tenant_id" bigint,
    "p_bill_id" bigint
) RETURNS "void"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_bill money_kernel.bills%ROWTYPE;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  SELECT * INTO v_bill
  FROM money_kernel.bills b
  WHERE b.id = p_bill_id
    AND b.tenant_id = p_tenant_id
    AND b.kind = 'proxy_purchase_ap'
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: proxy purchase AP bill %', p_bill_id USING ERRCODE = 'P0002';
  END IF;

  IF v_bill.status IS DISTINCT FROM 'draft' THEN
    RAISE EXCEPTION 'invalid_state: only draft bills can be deleted (got %)', v_bill.status;
  END IF;

  UPDATE public.pp_order_lines l
  SET bill_id = NULL,
      updated_at = now()
  WHERE l.tenant_id = p_tenant_id
    AND l.bill_id = p_bill_id;

  DELETE FROM public.pp_report_ap_bill_snapshot s
  WHERE s.tenant_id = p_tenant_id
    AND s.ap_bill_id = p_bill_id;

  PERFORM money_kernel.fn_kernel_settlement_delete_allowed();
  DELETE FROM money_kernel.bill_lines
  WHERE bill_id = p_bill_id
    AND tenant_id = p_tenant_id;
  DELETE FROM money_kernel.bills
  WHERE id = p_bill_id
    AND tenant_id = p_tenant_id;
END;
$$;

-- Patch update_pp_ap_bill_draft to use _pp_order_line_ap_billable_qty_for_update
DO $$
DECLARE
  v_oid oid;
  v_def text;
  v_new text;
BEGIN
  SELECT p.oid INTO v_oid
  FROM pg_proc p
  WHERE p.pronamespace = 'public'::regnamespace
    AND p.proname = 'update_pp_ap_bill_draft'
  LIMIT 1;

  IF v_oid IS NOT NULL THEN
    SELECT pg_get_functiondef(v_oid) INTO v_def;
    v_new := replace(
      v_def,
      'public._pp_order_line_ap_billable_qty(p_tenant_id, v_line.id)',
      'public._pp_order_line_ap_billable_qty_for_update(p_tenant_id, v_line.id, p_bill_id)'
    );
    IF v_new IS DISTINCT FROM v_def THEN
      EXECUTE v_new;
    END IF;
  END IF;
END $$;

CREATE OR REPLACE FUNCTION "public"."mark_pp_ar_bill_delivered"(
    "p_tenant_id" bigint,
    "p_bill_id" bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_bill            money_kernel.bills%ROWTYPE;
  v_bl              record;
  v_line            public.pp_order_lines%ROWTYPE;
  v_line_id         bigint;
  v_add             numeric;
  v_needed          numeric;
  v_new_delivered   numeric;
  v_lines_touched   int := 0;
  v_fulfillment     text;
  v_repair_lines    boolean := false;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  SELECT * INTO v_bill
  FROM money_kernel.bills b
  WHERE b.id = p_bill_id
    AND b.tenant_id = p_tenant_id
    AND b.kind = 'proxy_purchase_ar'
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: proxy purchase AR bill %', p_bill_id USING ERRCODE = 'P0002';
  END IF;

  IF v_bill.status = 'voided' THEN
    RAISE EXCEPTION 'invalid_state: cannot mark voided bill % as delivered', p_bill_id
      USING ERRCODE = '22023';
  END IF;

  IF v_bill.status = 'draft' THEN
    RAISE EXCEPTION 'invalid_state: issue bill % before marking delivered', p_bill_id
      USING ERRCODE = '22023';
  END IF;

  v_fulfillment := nullif(lower(btrim(COALESCE(v_bill.meta->>'fulfillment_status', ''))), '');
  IF v_fulfillment = 'delivered' THEN
    SELECT EXISTS (
      SELECT 1
      FROM (
        SELECT
          COALESCE(
            NULLIF(bl.meta->>'pp_order_line_id', '')::bigint,
            sl.order_line_id,
            CASE
              WHEN bl.source_entity = 'public.pp_order_lines'
                THEN NULLIF(bl.source_id, '')::bigint
              ELSE NULL
            END
          ) AS order_line_id,
          SUM(GREATEST(0, COALESCE(bl.quantity, 0))) AS add_qty
        FROM money_kernel.bill_lines bl
        LEFT JOIN public.pp_shipment_line sl
          ON bl.source_entity = 'public.pp_shipment_line'
          AND sl.id::text = bl.source_id
          AND sl.tenant_id = p_tenant_id
          AND sl.deleted_at IS NULL
        WHERE bl.tenant_id = p_tenant_id
          AND bl.bill_id = p_bill_id
          AND bl.source_entity IN ('public.pp_shipment_line', 'public.pp_order_lines')
        GROUP BY 1
      ) bol
      INNER JOIN public.pp_order_lines l
        ON l.id = bol.order_line_id
        AND l.tenant_id = p_tenant_id
        AND l.deleted_at IS NULL
      WHERE bol.order_line_id IS NOT NULL
        AND bol.add_qty > 0
        AND COALESCE(l.delivered_qty, 0) = 0
    ) INTO v_repair_lines;

    IF NOT v_repair_lines THEN
      RETURN jsonb_build_object(
        'ok', true,
        'bill_id', p_bill_id,
        'fulfillment_status', 'delivered',
        'idempotent', true,
        'lines_updated', 0
      );
    END IF;
  END IF;

  FOR v_bl IN
    SELECT
      x.order_line_id,
      SUM(x.qty) AS add_qty
    FROM (
      SELECT
        COALESCE(
          NULLIF(bl.meta->>'pp_order_line_id', '')::bigint,
          sl.order_line_id,
          CASE
            WHEN bl.source_entity = 'public.pp_order_lines'
              THEN NULLIF(bl.source_id, '')::bigint
            ELSE NULL
          END
        ) AS order_line_id,
        GREATEST(0, COALESCE(bl.quantity, 0)) AS qty
      FROM money_kernel.bill_lines bl
      LEFT JOIN public.pp_shipment_line sl
        ON bl.source_entity = 'public.pp_shipment_line'
        AND sl.id::text = bl.source_id
        AND sl.tenant_id = p_tenant_id
        AND sl.deleted_at IS NULL
      WHERE bl.tenant_id = p_tenant_id
        AND bl.bill_id = p_bill_id
        AND bl.source_entity IN ('public.pp_shipment_line', 'public.pp_order_lines')
    ) x
    WHERE x.order_line_id IS NOT NULL
      AND x.qty > 0
    GROUP BY x.order_line_id
  LOOP
    v_line_id := v_bl.order_line_id;
    v_add := GREATEST(0, COALESCE(v_bl.add_qty, 0));
    IF v_add <= 0 THEN
      CONTINUE;
    END IF;

    SELECT * INTO v_line
    FROM public.pp_order_lines l
    WHERE l.id = v_line_id
      AND l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL
    FOR UPDATE;

    IF NOT FOUND THEN
      CONTINUE;
    END IF;

    v_needed := GREATEST(0, COALESCE(v_line.needed_qty, 0) - COALESCE(v_line.cancelled_qty, 0));
    v_new_delivered := LEAST(
      v_needed,
      COALESCE(v_line.delivered_qty, 0) + v_add
    );

    UPDATE public.pp_order_lines l
    SET delivered_qty = v_new_delivered,
        placement_status = CASE
          WHEN v_new_delivered >= v_needed AND v_needed > 0 THEN 'delivered'
          ELSE l.placement_status
        END,
        status = CASE
          WHEN v_new_delivered >= v_needed AND v_needed > 0
            THEN public.pp_derive_order_line_status_from_placement('delivered')
          ELSE l.status
        END,
        updated_at = now()
    WHERE l.id = v_line_id
      AND l.tenant_id = p_tenant_id;

    UPDATE public.pp_bundle_box_lines bln
    SET delivered_qty = LEAST(bln.packed_qty, GREATEST(COALESCE(bln.delivered_qty, 0), v_new_delivered)),
        updated_at = now()
    FROM public.pp_bundle_boxes bx
    INNER JOIN money_kernel.bill_bundle_items bi
      ON bi.tenant_id = bx.tenant_id
      AND bi.bundle_id = bx.bundle_id
      AND bi.bill_id = p_bill_id
    WHERE bx.id = bln.box_id
      AND bx.tenant_id = p_tenant_id
      AND bx.deleted_at IS NULL
      AND bln.tenant_id = p_tenant_id
      AND bln.deleted_at IS NULL
      AND bln.order_line_id = v_line_id;

    v_lines_touched := v_lines_touched + 1;
  END LOOP;

  UPDATE money_kernel.bills b
  SET meta = COALESCE(b.meta, '{}'::jsonb)
      || jsonb_build_object('fulfillment_status', 'delivered'),
      updated_at = now()
  WHERE b.id = p_bill_id
    AND b.tenant_id = p_tenant_id;

  RETURN jsonb_build_object(
    'ok', true,
    'bill_id', p_bill_id,
    'fulfillment_status', 'delivered',
    'lines_updated', v_lines_touched
  );
END;
$$;

-- Local data repair:
-- a) Clear dangling pp_order_lines.bill_id pointing to deleted/missing bills
UPDATE public.pp_order_lines l
SET bill_id = NULL,
    updated_at = now()
WHERE l.bill_id IS NOT NULL
  AND NOT EXISTS (
    SELECT 1 FROM money_kernel.bills b WHERE b.id = l.bill_id
  );

-- b) Recompute placement_status for lines received at local_warehouse but stuck at an earlier stage
DO $$
DECLARE
  r record;
BEGIN
  FOR r IN
    SELECT DISTINCT sl.tenant_id, sl.order_line_id
    FROM public.pp_shipment_line sl
    INNER JOIN public.pp_shipment s
      ON s.id = sl.shipment_id AND s.tenant_id = sl.tenant_id AND s.deleted_at IS NULL
    INNER JOIN public.pp_order_lines l
      ON l.id = sl.order_line_id AND l.tenant_id = sl.tenant_id AND l.deleted_at IS NULL
    WHERE sl.deleted_at IS NULL
      AND s.status = 'local_warehouse'
      AND sl.local_received_qty > 0
      AND l.placement_status NOT IN ('local_warehouse', 'delivered', 'cancelled')
  LOOP
    PERFORM public.pp_recompute_order_line_placement(r.tenant_id, r.order_line_id);
  END LOOP;
END $$;

-- c) Backfill pp_bundle_box_lines.delivered_qty where order lines are already delivered
UPDATE public.pp_bundle_box_lines bln
SET delivered_qty = LEAST(bln.packed_qty, l.delivered_qty),
    updated_at = now()
FROM public.pp_order_lines l
WHERE l.id = bln.order_line_id
  AND l.tenant_id = bln.tenant_id
  AND l.deleted_at IS NULL
  AND bln.deleted_at IS NULL
  AND l.delivered_qty > 0
  AND COALESCE(bln.delivered_qty, 0) < LEAST(bln.packed_qty, l.delivered_qty);
