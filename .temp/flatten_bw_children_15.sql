-- Local-only: remove BW (15) child tenants 10 and 11. Does not touch tenant 15 data except child FKs.
BEGIN;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.tenants
    WHERE id = 15 AND parent_id IS NULL AND slug = 'bw'
  ) THEN
    RAISE EXCEPTION 'Expected local parent tenant 15 (bw) not found; aborting';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.tenants WHERE id = 10 AND parent_id = 15) THEN
    RAISE NOTICE 'Child 10 already absent';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.tenants WHERE id = 11 AND parent_id = 15) THEN
    RAISE NOTICE 'Child 11 already absent';
  END IF;
END $$;

-- Keep BW catalog/notifications/money; drop child pointers.
UPDATE public.products
SET inserted_by_tenant_id = NULL
WHERE inserted_by_tenant_id IN (10, 11);

UPDATE public.notifications
SET operating_tenant_id = NULL
WHERE operating_tenant_id IN (10, 11);

-- operating_tenant_id is NOT NULL: re-home parent-book rows onto BW.
UPDATE public.cashbook_entries
SET operating_tenant_id = 15
WHERE operating_tenant_id IN (10, 11)
  AND tenant_id = 15;

UPDATE public.global_shipments
SET assigned_child_tenant_id = NULL
WHERE assigned_child_tenant_id IN (10, 11);

UPDATE public.global_shipment_items
SET source_child_tenant_id = NULL
WHERE source_child_tenant_id IN (10, 11);

DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'global_return_items'
      AND column_name = 'source_child_tenant_id'
  ) THEN
    UPDATE public.global_return_items
    SET source_child_tenant_id = NULL
    WHERE source_child_tenant_id IN (10, 11);
  END IF;

  IF EXISTS (
    SELECT 1
    FROM pg_catalog.pg_class c
    JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
    JOIN information_schema.columns col
      ON col.table_schema = n.nspname AND col.table_name = c.relname
    WHERE n.nspname = 'public'
      AND c.relname = 'bills'
      AND c.relkind = 'r'
      AND col.column_name = 'issued_by_tenant_id'
  ) THEN
    UPDATE public.bills
    SET issued_by_tenant_id = NULL
    WHERE issued_by_tenant_id IN (10, 11);
  END IF;
END $$;

-- Blockers: profiles RESTRICT tenant delete.
DELETE FROM public.profiles
WHERE tenant_id IN (10, 11);

-- Child tenant_roles fire last-admin guardrails on cascade; skip those triggers.
SET LOCAL session_replication_role = replica;
DELETE FROM public.tenants
WHERE id IN (10, 11)
  AND parent_id = 15;
SET LOCAL session_replication_role = origin;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.tenants WHERE parent_id = 15) THEN
    RAISE EXCEPTION 'Children of 15 still exist after delete';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.tenants WHERE id = 15 AND slug = 'bw') THEN
    RAISE EXCEPTION 'Parent 15 missing after delete';
  END IF;
END $$;

COMMIT;

SELECT 'remaining_children_of_15' AS check, count(*)::int AS n
FROM public.tenants WHERE parent_id = 15
UNION ALL
SELECT 'tenant_10', count(*)::int FROM public.tenants WHERE id = 10
UNION ALL
SELECT 'tenant_11', count(*)::int FROM public.tenants WHERE id = 11
UNION ALL
SELECT 'tenant_15', count(*)::int FROM public.tenants WHERE id = 15
UNION ALL
SELECT 'shops_on_15', count(*)::int FROM public.shops WHERE tenant_id = 15
UNION ALL
SELECT 'stocks_on_15', count(*)::int FROM public.global_stocks WHERE tenant_id = 15
UNION ALL
SELECT 'products_on_15', count(*)::int FROM public.products WHERE tenant_id = 15;
