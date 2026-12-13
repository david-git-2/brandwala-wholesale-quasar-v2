-- Prod: flatten Brandwala (tenant 15 / slug bw) — delete unused child brand desks only.
-- Paste into Supabase Dashboard → SQL editor (role postgres). Not a migration. backend:prod does not run this.
-- Does NOT purge tenant 15 shops / stock / bills / products.
-- Do NOT call purge_tenant_operational_data(..., 'all_hierarchy').
--
-- 1) Run PART A (preview). Confirm children of 15.
-- 2) Run PART B (writes). One transaction: FK cleanup, delete children, wipe leftover child-owned rows.
-- 3) Run PART C (verify). shops/stocks/products on 15 should match PART A.

-- =============================================================================
-- PART A — preview (safe, no writes)
-- =============================================================================

SELECT id, slug, name, parent_id
FROM public.tenants
WHERE id = 15 OR parent_id = 15
ORDER BY parent_id NULLS FIRST, id;

SELECT
  c.relname AS table_name,
  (xpath('row/c/text()',
    query_to_xml(
      format(
        'SELECT count(*)::text AS c FROM %I.%I WHERE tenant_id IN (SELECT id FROM public.tenants WHERE parent_id = 15)',
        n.nspname, c.relname
      ),
      false, true, ''
    )
  ))[1]::text::int AS n
FROM pg_class c
JOIN pg_namespace n ON n.oid = c.relnamespace
JOIN pg_attribute a ON a.attrelid = c.oid AND a.attname = 'tenant_id' AND NOT a.attisdropped
WHERE n.nspname = 'public'
  AND c.relkind = 'r'
ORDER BY 2 DESC, 1;

SELECT 'shops_on_15' AS check, count(*)::int AS n FROM public.shops WHERE tenant_id = 15
UNION ALL SELECT 'stocks_on_15', count(*)::int FROM public.global_stocks WHERE tenant_id = 15
UNION ALL SELECT 'products_on_15', count(*)::int FROM public.products WHERE tenant_id = 15
UNION ALL SELECT 'children_of_15', count(*)::int FROM public.tenants WHERE parent_id = 15;

-- =============================================================================
-- PART B — apply (run after PART A looks right)
-- =============================================================================

BEGIN;

DO $$
DECLARE
  child_ids int[];
  r record;
  n bigint;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.tenants
    WHERE id = 15 AND parent_id IS NULL AND slug = 'bw'
  ) THEN
    RAISE EXCEPTION 'Expected prod parent tenant 15 (slug bw) not found; aborting';
  END IF;

  SELECT coalesce(array_agg(id), ARRAY[]::int[])
  INTO child_ids
  FROM public.tenants
  WHERE parent_id = 15;

  IF child_ids = ARRAY[]::int[] THEN
    RAISE NOTICE 'No children of 15; nothing to flatten';
    RETURN;
  END IF;

  IF 15 = ANY (child_ids) THEN
    RAISE EXCEPTION 'Refuse: 15 listed as a child';
  END IF;

  RAISE NOTICE 'Flattening children of 15: %', child_ids;

  UPDATE public.products
  SET inserted_by_tenant_id = NULL
  WHERE inserted_by_tenant_id = ANY (child_ids);

  UPDATE public.notifications
  SET operating_tenant_id = NULL
  WHERE operating_tenant_id = ANY (child_ids);

  UPDATE public.cashbook_entries
  SET operating_tenant_id = 15
  WHERE operating_tenant_id = ANY (child_ids)
    AND tenant_id = 15;

  UPDATE public.global_shipments
  SET assigned_child_tenant_id = NULL
  WHERE assigned_child_tenant_id = ANY (child_ids);

  UPDATE public.global_shipment_items
  SET source_child_tenant_id = NULL
  WHERE source_child_tenant_id = ANY (child_ids);

  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'global_return_items'
      AND column_name = 'source_child_tenant_id'
  ) THEN
    EXECUTE 'UPDATE public.global_return_items SET source_child_tenant_id = NULL WHERE source_child_tenant_id = ANY ($1)'
    USING child_ids;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    JOIN pg_attribute a ON a.attrelid = c.oid AND a.attname = 'issued_by_tenant_id' AND NOT a.attisdropped
    WHERE n.nspname = 'public' AND c.relname = 'bills' AND c.relkind = 'r'
  ) THEN
    EXECUTE 'UPDATE public.bills SET issued_by_tenant_id = NULL WHERE issued_by_tenant_id = ANY ($1)'
    USING child_ids;
  END IF;

  DELETE FROM public.profiles
  WHERE tenant_id = ANY (child_ids);

  SET LOCAL session_replication_role = replica;
  DELETE FROM public.tenants
  WHERE id = ANY (child_ids)
    AND parent_id = 15;

  FOR r IN
    SELECT n.nspname, c.relname
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    JOIN pg_attribute a ON a.attrelid = c.oid AND a.attname = 'tenant_id' AND NOT a.attisdropped
    WHERE n.nspname = 'public'
      AND c.relkind = 'r'
      AND c.relname <> 'tenants'
    ORDER BY c.relname
  LOOP
    EXECUTE format(
      'DELETE FROM %I.%I WHERE tenant_id = ANY ($1) AND tenant_id <> 15',
      r.nspname, r.relname
    )
    USING child_ids;
    GET DIAGNOSTICS n = ROW_COUNT;
    IF n > 0 THEN
      RAISE NOTICE 'deleted % rows from %.%', n, r.nspname, r.relname;
    END IF;
  END LOOP;

  SET LOCAL session_replication_role = origin;

  IF EXISTS (SELECT 1 FROM public.tenants WHERE parent_id = 15) THEN
    RAISE EXCEPTION 'Children of 15 still exist after delete';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.tenants WHERE id = 15 AND slug = 'bw') THEN
    RAISE EXCEPTION 'Parent 15 missing after delete';
  END IF;
END $$;

COMMIT;

-- =============================================================================
-- PART C — verify
-- =============================================================================

SELECT 'remaining_children_of_15' AS check, count(*)::int AS n
FROM public.tenants WHERE parent_id = 15
UNION ALL SELECT 'tenant_15', count(*)::int FROM public.tenants WHERE id = 15 AND slug = 'bw'
UNION ALL SELECT 'shops_on_15', count(*)::int FROM public.shops WHERE tenant_id = 15
UNION ALL SELECT 'stocks_on_15', count(*)::int FROM public.global_stocks WHERE tenant_id = 15
UNION ALL SELECT 'products_on_15', count(*)::int FROM public.products WHERE tenant_id = 15;
