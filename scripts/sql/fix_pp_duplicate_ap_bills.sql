-- =============================================================================
-- Prod Data Fix: Clean up duplicate Proxy Purchase Store AP draft bills & lines
-- =============================================================================
-- Fixes historical duplicate AP billing in prod (tenant_id = 15):
--   1. Deletes fully-duplicated DRAFT AP bills whose batches are already on a
--      paid/issued AP bill (e.g. Nike drafts #15 & #16 duplicating paid #17).
--   2. Removes duplicated batch lines from partially-duplicated DRAFT AP bills
--      when the same purchase batch is already on a paid/issued AP bill
--      (e.g. H&M Batch #49 / 18.00 GBP on Draft #23, already paid on Bill #8),
--      keeping non-duplicate lines (e.g. 3.67 GBP store_tax_fee), re-totaling
--      the draft bill, and pointing pp_order_lines.bill_id to the paid bill.
--   3. Marks PP report snapshots stale for affected tenants.
--
-- Safe & idempotent:
--   - Only modifies `status = 'draft'` proxy_purchase_ap bills (never mutates
--     issued/partial/paid bills or cash/settlement ledgers).
--   - Re-running after cleanup is a no-op.
--   - Run inside a transaction; change ROLLBACK -> COMMIT after reviewing output.
-- =============================================================================

BEGIN;

-- ---------------------------------------------------------------------------
-- 0. PRE-CHECK: Duplicate AP batch lines before fix
-- ---------------------------------------------------------------------------
SELECT
  bl.tenant_id,
  bl.source_entity,
  bl.source_id AS batch_id,
  count(*) AS bill_line_cnt,
  array_agg(b.id || ':' || b.invoice_no || ':' || b.status || ':' || bl.line_total ORDER BY b.id) AS bills
FROM money_kernel.bill_lines bl
JOIN money_kernel.bills b ON b.id = bl.bill_id AND b.tenant_id = bl.tenant_id
WHERE b.kind = 'proxy_purchase_ap'
  AND b.status <> 'voided'
  AND bl.source_entity IN ('public.pp_purchase_batches', 'pp_purchase_batches')
GROUP BY bl.tenant_id, bl.source_entity, bl.source_id
HAVING count(*) > 1
ORDER BY bl.tenant_id, bl.source_id::bigint;

-- ---------------------------------------------------------------------------
-- 1. Delete fully-duplicated DRAFT AP bills (every line already on paid/issued)
-- ---------------------------------------------------------------------------
DO $$
DECLARE
  v_bill record;
  v_deleted_bills bigint[] := ARRAY[]::bigint[];
BEGIN
  PERFORM money_kernel.fn_kernel_settlement_delete_allowed();

  FOR v_bill IN
    SELECT b.id, b.tenant_id, b.invoice_no, b.total_amount
    FROM money_kernel.bills b
    WHERE b.kind = 'proxy_purchase_ap'
      AND b.status = 'draft'
      -- Has at least one line
      AND EXISTS (
        SELECT 1 FROM money_kernel.bill_lines bl
        WHERE bl.tenant_id = b.tenant_id AND bl.bill_id = b.id
      )
      -- Has NO non-duplicate lines (no fees/extras and no unbilled batches)
      AND NOT EXISTS (
        SELECT 1
        FROM money_kernel.bill_lines bl
        WHERE bl.tenant_id = b.tenant_id
          AND bl.bill_id = b.id
          AND NOT (
            bl.source_entity IN ('public.pp_purchase_batches', 'pp_purchase_batches')
            AND EXISTS (
              SELECT 1
              FROM money_kernel.bill_lines bl2
              JOIN money_kernel.bills b2
                ON b2.id = bl2.bill_id AND b2.tenant_id = bl2.tenant_id
              WHERE bl2.tenant_id = bl.tenant_id
                AND b2.kind = 'proxy_purchase_ap'
                AND b2.status NOT IN ('draft', 'voided')
                AND bl2.source_entity IN ('public.pp_purchase_batches', 'pp_purchase_batches')
                AND bl2.source_id = bl.source_id
            )
          )
      )
    ORDER BY b.id
  LOOP
    UPDATE public.pp_order_lines l
    SET bill_id = NULL,
        updated_at = now()
    WHERE l.tenant_id = v_bill.tenant_id
      AND l.bill_id = v_bill.id;

    DELETE FROM public.pp_report_ap_bill_snapshot s
    WHERE s.tenant_id = v_bill.tenant_id
      AND s.ap_bill_id = v_bill.id;

    DELETE FROM money_kernel.bill_lines
    WHERE tenant_id = v_bill.tenant_id
      AND bill_id = v_bill.id;

    DELETE FROM money_kernel.bills
    WHERE tenant_id = v_bill.tenant_id
      AND id = v_bill.id;

    v_deleted_bills := array_append(v_deleted_bills, v_bill.id);
    RAISE NOTICE 'Deleted fully-duplicated draft AP bill #% (%) total=%',
      v_bill.id, v_bill.invoice_no, v_bill.total_amount;
  END LOOP;

  IF cardinality(v_deleted_bills) = 0 THEN
    RAISE NOTICE 'Step 1: No fully-duplicated draft AP bills found.';
  END IF;
END $$;

-- ---------------------------------------------------------------------------
-- 2. Remove duplicated batch lines from remaining DRAFT AP bills & re-total
-- ---------------------------------------------------------------------------
DO $$
DECLARE
  v_dup record;
  v_bill_id bigint;
  v_tenant_id bigint;
  v_new_total numeric;
  v_touched_bills bigint[] := ARRAY[]::bigint[];
  v_touched_tenants bigint[] := ARRAY[]::bigint[];
BEGIN
  PERFORM money_kernel.fn_kernel_settlement_delete_allowed();

  FOR v_dup IN
    SELECT
      bl.id AS bill_line_id,
      bl.tenant_id,
      bl.bill_id AS draft_bill_id,
      b.invoice_no AS draft_invoice_no,
      bl.source_id::bigint AS batch_id,
      bl.line_total,
      pb.order_line_id,
      (
        SELECT b2.id
        FROM money_kernel.bill_lines bl2
        JOIN money_kernel.bills b2
          ON b2.id = bl2.bill_id AND b2.tenant_id = bl2.tenant_id
        WHERE bl2.tenant_id = bl.tenant_id
          AND b2.kind = 'proxy_purchase_ap'
          AND b2.status NOT IN ('draft', 'voided')
          AND bl2.source_entity IN ('public.pp_purchase_batches', 'pp_purchase_batches')
          AND bl2.source_id = bl.source_id
        ORDER BY (b2.status = 'paid') DESC, b2.id DESC
        LIMIT 1
      ) AS paid_bill_id
    FROM money_kernel.bill_lines bl
    JOIN money_kernel.bills b
      ON b.id = bl.bill_id AND b.tenant_id = bl.tenant_id
    LEFT JOIN public.pp_purchase_batches pb
      ON pb.id = bl.source_id::bigint AND pb.tenant_id = bl.tenant_id
    WHERE b.kind = 'proxy_purchase_ap'
      AND b.status = 'draft'
      AND bl.source_entity IN ('public.pp_purchase_batches', 'pp_purchase_batches')
      AND EXISTS (
        SELECT 1
        FROM money_kernel.bill_lines bl2
        JOIN money_kernel.bills b2
          ON b2.id = bl2.bill_id AND b2.tenant_id = bl2.tenant_id
        WHERE bl2.tenant_id = bl.tenant_id
          AND b2.kind = 'proxy_purchase_ap'
          AND b2.status NOT IN ('draft', 'voided')
          AND bl2.source_entity IN ('public.pp_purchase_batches', 'pp_purchase_batches')
          AND bl2.source_id = bl.source_id
      )
    ORDER BY bl.bill_id, bl.id
  LOOP
    DELETE FROM money_kernel.bill_lines
    WHERE tenant_id = v_dup.tenant_id
      AND id = v_dup.bill_line_id;

    -- Point pp_order_lines.bill_id to the paid/issued bill that actually holds this batch
    IF v_dup.order_line_id IS NOT NULL AND v_dup.paid_bill_id IS NOT NULL THEN
      UPDATE public.pp_order_lines l
      SET bill_id = v_dup.paid_bill_id,
          updated_at = now()
      WHERE l.tenant_id = v_dup.tenant_id
        AND l.id = v_dup.order_line_id
        AND l.bill_id = v_dup.draft_bill_id;
    END IF;

    IF NOT (v_dup.draft_bill_id = ANY(v_touched_bills)) THEN
      v_touched_bills := array_append(v_touched_bills, v_dup.draft_bill_id);
    END IF;
    IF NOT (v_dup.tenant_id = ANY(v_touched_tenants)) THEN
      v_touched_tenants := array_append(v_touched_tenants, v_dup.tenant_id);
    END IF;

    RAISE NOTICE 'Removed duplicate batch #% (line_total=%) from draft AP bill #% (%), already covered by bill #%',
      v_dup.batch_id, v_dup.line_total, v_dup.draft_bill_id, v_dup.draft_invoice_no, v_dup.paid_bill_id;
  END LOOP;

  -- Re-total each touched draft bill (or delete if no lines remain)
  FOREACH v_bill_id IN ARRAY v_touched_bills LOOP
    SELECT b.tenant_id INTO v_tenant_id
    FROM money_kernel.bills b
    WHERE b.id = v_bill_id;

    SELECT COALESCE(SUM(bl.line_total), 0) INTO v_new_total
    FROM money_kernel.bill_lines bl
    WHERE bl.tenant_id = v_tenant_id
      AND bl.bill_id = v_bill_id;

    IF NOT EXISTS (
      SELECT 1 FROM money_kernel.bill_lines bl
      WHERE bl.tenant_id = v_tenant_id AND bl.bill_id = v_bill_id
    ) THEN
      DELETE FROM money_kernel.bills WHERE tenant_id = v_tenant_id AND id = v_bill_id;
      RAISE NOTICE 'Deleted now-empty draft AP bill #%', v_bill_id;
    ELSE
      UPDATE money_kernel.bills b
      SET total_amount = v_new_total,
          due_amount = GREATEST(v_new_total - b.paid_amount - b.written_off_amount, 0),
          updated_at = now()
      WHERE b.tenant_id = v_tenant_id
        AND b.id = v_bill_id;
      RAISE NOTICE 'Re-totaled draft AP bill #% to %', v_bill_id, v_new_total;
    END IF;
  END LOOP;

  -- Mark PP snapshots stale for touched tenants
  FOREACH v_tenant_id IN ARRAY v_touched_tenants LOOP
    PERFORM public._pp_mark_report_snapshot_stale(v_tenant_id);
  END LOOP;

  IF cardinality(v_touched_bills) = 0 THEN
    RAISE NOTICE 'Step 2: No duplicate batch lines found on draft AP bills.';
  END IF;
END $$;

-- ---------------------------------------------------------------------------
-- 3. POST-CHECK: Verify zero duplicate AP batch lines remain
-- ---------------------------------------------------------------------------
SELECT
  bl.tenant_id,
  bl.source_entity,
  bl.source_id AS batch_id,
  count(*) AS bill_line_cnt
FROM money_kernel.bill_lines bl
JOIN money_kernel.bills b ON b.id = bl.bill_id AND b.tenant_id = bl.tenant_id
WHERE b.kind = 'proxy_purchase_ap'
  AND b.status <> 'voided'
  AND bl.source_entity IN ('public.pp_purchase_batches', 'pp_purchase_batches')
GROUP BY bl.tenant_id, bl.source_entity, bl.source_id
HAVING count(*) > 1;

-- Show updated state of Bill #23 and remaining draft AP bills
SELECT b.id, b.invoice_no, b.status, b.total_amount, b.due_amount,
       b.meta->>'pp_store_host' AS store_host,
       b.meta->>'pp_origin_order_number' AS ord_no,
       (SELECT count(*) FROM money_kernel.bill_lines bl WHERE bl.bill_id = b.id) AS line_cnt
FROM money_kernel.bills b
WHERE b.kind = 'proxy_purchase_ap' AND b.status = 'draft'
ORDER BY b.id;

-- Change ROLLBACK to COMMIT when running for real in production:
ROLLBACK;
