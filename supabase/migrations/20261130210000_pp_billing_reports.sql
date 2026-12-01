-- Proxy Purchase Billing & Profit Report Snapshot Tables, RLS, Triggers, and RPCs

CREATE TABLE IF NOT EXISTS "public"."pp_report_snapshot_meta" (
    "tenant_id" bigint NOT NULL,
    "kpis" jsonb DEFAULT '{}'::jsonb NOT NULL,
    "refreshed_at" timestamp with time zone,
    "refreshed_by" uuid,
    "is_stale" boolean DEFAULT true NOT NULL,
    CONSTRAINT "pp_report_snapshot_meta_pkey" PRIMARY KEY ("tenant_id"),
    CONSTRAINT "pp_report_snapshot_meta_tenant_id_fkey" FOREIGN KEY ("tenant_id") REFERENCES "public"."tenants"("id") ON DELETE CASCADE
);

ALTER TABLE "public"."pp_report_snapshot_meta" OWNER TO "postgres";

CREATE TABLE IF NOT EXISTS "public"."pp_report_customer_snapshot" (
    "tenant_id" bigint NOT NULL,
    "pp_customer_group_id" bigint NOT NULL,
    "customer_name" text NOT NULL,
    "items_count" integer DEFAULT 0 NOT NULL,
    "items_source_cost" numeric(18,4) DEFAULT 0 NOT NULL,
    "items_billed_source" numeric(18,4) DEFAULT 0 NOT NULL,
    "items_billed_bdt" numeric(18,4) DEFAULT 0 NOT NULL,
    "store_charges_billed_source" numeric(18,4) DEFAULT 0 NOT NULL,
    "store_charges_billed_bdt" numeric(18,4) DEFAULT 0 NOT NULL,
    "cargo_billed_bdt" numeric(18,4) DEFAULT 0 NOT NULL,
    "total_billed_bdt" numeric(18,4) DEFAULT 0 NOT NULL,
    "paid_bdt" numeric(18,4) DEFAULT 0 NOT NULL,
    "due_bdt" numeric(18,4) DEFAULT 0 NOT NULL,
    "unbilled_store_charges_remaining" numeric(18,4) DEFAULT 0 NOT NULL,
    "bills_json" jsonb DEFAULT '[]'::jsonb NOT NULL,
    "bundles_json" jsonb DEFAULT '[]'::jsonb NOT NULL,
    "ap_breakdown_json" jsonb DEFAULT '[]'::jsonb NOT NULL,
    "refreshed_at" timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT "pp_report_customer_snapshot_pkey" PRIMARY KEY ("tenant_id", "pp_customer_group_id"),
    CONSTRAINT "pp_report_customer_snapshot_tenant_id_fkey" FOREIGN KEY ("tenant_id") REFERENCES "public"."tenants"("id") ON DELETE CASCADE,
    CONSTRAINT "pp_report_customer_snapshot_customer_fkey" FOREIGN KEY ("pp_customer_group_id") REFERENCES "public"."pp_people_group"("id") ON DELETE CASCADE
);

ALTER TABLE "public"."pp_report_customer_snapshot" OWNER TO "postgres";

CREATE TABLE IF NOT EXISTS "public"."pp_report_ap_bill_snapshot" (
    "tenant_id" bigint NOT NULL,
    "ap_bill_id" bigint NOT NULL,
    "pp_supplier_group_id" bigint,
    "supplier_name" text,
    "invoice_no" text,
    "store_host" text,
    "currency_code" text DEFAULT 'BDT' NOT NULL,
    "status" text NOT NULL,
    "invoice_date" date,
    "items_paid" numeric(18,4) DEFAULT 0 NOT NULL,
    "shipping_paid" numeric(18,4) DEFAULT 0 NOT NULL,
    "tax_paid" numeric(18,4) DEFAULT 0 NOT NULL,
    "other_paid" numeric(18,4) DEFAULT 0 NOT NULL,
    "total_extras_paid" numeric(18,4) DEFAULT 0 NOT NULL,
    "total_amount" numeric(18,4) DEFAULT 0 NOT NULL,
    "paid_amount" numeric(18,4) DEFAULT 0 NOT NULL,
    "due_amount" numeric(18,4) DEFAULT 0 NOT NULL,
    "lines_json" jsonb DEFAULT '[]'::jsonb NOT NULL,
    "total_extras_collected_ar" numeric(18,4) DEFAULT 0 NOT NULL,
    "net_extras_profit" numeric(18,4) DEFAULT 0 NOT NULL,
    "customer_status_json" jsonb DEFAULT '[]'::jsonb NOT NULL,
    "refreshed_at" timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT "pp_report_ap_bill_snapshot_pkey" PRIMARY KEY ("tenant_id", "ap_bill_id"),
    CONSTRAINT "pp_report_ap_bill_snapshot_tenant_id_fkey" FOREIGN KEY ("tenant_id") REFERENCES "public"."tenants"("id") ON DELETE CASCADE
);

ALTER TABLE "public"."pp_report_ap_bill_snapshot" OWNER TO "postgres";

CREATE INDEX IF NOT EXISTS "pp_report_ap_bill_snapshot_supplier_idx"
    ON "public"."pp_report_ap_bill_snapshot" ("tenant_id", "pp_supplier_group_id");

ALTER TABLE "public"."pp_report_snapshot_meta" ENABLE ROW LEVEL SECURITY;
ALTER TABLE "public"."pp_report_customer_snapshot" ENABLE ROW LEVEL SECURITY;
ALTER TABLE "public"."pp_report_ap_bill_snapshot" ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "pp_report_snapshot_meta_select" ON "public"."pp_report_snapshot_meta";
CREATE POLICY "pp_report_snapshot_meta_select" ON "public"."pp_report_snapshot_meta"
    FOR SELECT TO "authenticated"
    USING ("public"."has_active_tenant_membership"("tenant_id"));

DROP POLICY IF EXISTS "pp_report_customer_snapshot_select" ON "public"."pp_report_customer_snapshot";
CREATE POLICY "pp_report_customer_snapshot_select" ON "public"."pp_report_customer_snapshot"
    FOR SELECT TO "authenticated"
    USING ("public"."has_active_tenant_membership"("tenant_id"));

DROP POLICY IF EXISTS "pp_report_ap_bill_snapshot_select" ON "public"."pp_report_ap_bill_snapshot";
CREATE POLICY "pp_report_ap_bill_snapshot_select" ON "public"."pp_report_ap_bill_snapshot"
    FOR SELECT TO "authenticated"
    USING ("public"."has_active_tenant_membership"("tenant_id"));

GRANT ALL ON TABLE "public"."pp_report_snapshot_meta" TO "anon", "authenticated", "service_role";
GRANT ALL ON TABLE "public"."pp_report_customer_snapshot" TO "anon", "authenticated", "service_role";
GRANT ALL ON TABLE "public"."pp_report_ap_bill_snapshot" TO "anon", "authenticated", "service_role";

CREATE OR REPLACE FUNCTION "public"."_pp_mark_report_snapshot_stale"("p_tenant_id" bigint)
RETURNS void
LANGUAGE sql
SECURITY DEFINER
SET "search_path" TO 'public', 'pg_temp'
AS $$
  UPDATE public.pp_report_snapshot_meta
  SET is_stale = true
  WHERE tenant_id = p_tenant_id;
$$;

ALTER FUNCTION "public"."_pp_mark_report_snapshot_stale"(bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_trg_mark_report_stale_from_bills"()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
AS $$
DECLARE
  v_kind text;
  v_tenant_id bigint;
BEGIN
  v_kind := COALESCE(NEW.kind, OLD.kind);
  v_tenant_id := COALESCE(NEW.tenant_id, OLD.tenant_id);
  IF v_kind LIKE 'proxy_purchase%' AND v_tenant_id IS NOT NULL THEN
    PERFORM public._pp_mark_report_snapshot_stale(v_tenant_id);
  END IF;
  RETURN COALESCE(NEW, OLD);
END;
$$;

ALTER FUNCTION "public"."_pp_trg_mark_report_stale_from_bills"() OWNER TO "postgres";

DROP TRIGGER IF EXISTS "trg_pp_bills_mark_report_stale" ON "money_kernel"."bills";
CREATE TRIGGER "trg_pp_bills_mark_report_stale"
  AFTER INSERT OR UPDATE OR DELETE ON "money_kernel"."bills"
  FOR EACH ROW
  EXECUTE FUNCTION "public"."_pp_trg_mark_report_stale_from_bills"();

CREATE OR REPLACE FUNCTION "public"."_pp_trg_mark_report_stale_from_bundles"()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
AS $$
DECLARE
  v_tenant_id bigint;
BEGIN
  v_tenant_id := COALESCE(NEW.tenant_id, OLD.tenant_id);
  IF v_tenant_id IS NOT NULL THEN
    PERFORM public._pp_mark_report_snapshot_stale(v_tenant_id);
  END IF;
  RETURN COALESCE(NEW, OLD);
END;
$$;

ALTER FUNCTION "public"."_pp_trg_mark_report_stale_from_bundles"() OWNER TO "postgres";

DROP TRIGGER IF EXISTS "trg_pp_bill_bundles_mark_report_stale" ON "money_kernel"."bill_bundles";
CREATE TRIGGER "trg_pp_bill_bundles_mark_report_stale"
  AFTER INSERT OR UPDATE OR DELETE ON "money_kernel"."bill_bundles"
  FOR EACH ROW
  EXECUTE FUNCTION "public"."_pp_trg_mark_report_stale_from_bundles"();

CREATE OR REPLACE FUNCTION "public"."refresh_pp_billing_snapshots"("p_tenant_id" bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
AS $$
DECLARE
  v_now           timestamptz := now();
  v_uid           uuid := auth.uid();
  v_ap_rows       integer := 0;
  v_cust_rows     integer := 0;
  v_kpis          jsonb;
  v_paid_by_ccy   jsonb;
  v_cust_totals   record;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  PERFORM pg_advisory_xact_lock(hashtext('pp_report_snapshot:' || p_tenant_id::text));

  -- 1. Recompute AP Bill Snapshots
  DELETE FROM public.pp_report_ap_bill_snapshot s
  WHERE s.tenant_id = p_tenant_id
    AND NOT EXISTS (
      SELECT 1
      FROM money_kernel.bills b
      WHERE b.tenant_id = p_tenant_id
        AND b.id = s.ap_bill_id
        AND b.kind = 'proxy_purchase_ap'
        AND b.status <> 'voided'
    );

  WITH ap_bills AS (
    SELECT
      b.id AS ap_bill_id,
      COALESCE(NULLIF(b.meta->>'pp_supplier_group_id', '')::bigint, sg.id) AS pp_supplier_group_id,
      sg2.name AS supplier_name,
      b.invoice_no,
      COALESCE(NULLIF(b.meta->>'pp_store_host', ''), 'unknown') AS store_host,
      b.currency_code,
      b.status,
      b.invoice_date,
      b.total_amount,
      b.paid_amount,
      b.due_amount
    FROM money_kernel.bills b
    LEFT JOIN public.pp_people_group sg
      ON sg.tenant_id = b.tenant_id
      AND sg.type = 'supplier'
      AND sg.deleted_at IS NULL
      AND sg.profile_id = b.counterparty_profile_id
    LEFT JOIN public.pp_people_group sg2
      ON sg2.tenant_id = b.tenant_id
      AND sg2.id = COALESCE(NULLIF(b.meta->>'pp_supplier_group_id', '')::bigint, sg.id)
      AND sg2.deleted_at IS NULL
    WHERE b.tenant_id = p_tenant_id
      AND b.kind = 'proxy_purchase_ap'
      AND b.status <> 'voided'
  ),
  ap_line_agg AS (
    SELECT
      bl.bill_id,
      COALESCE(SUM(bl.line_total) FILTER (WHERE COALESCE(bl.meta->>'kind', '') NOT IN ('store_shipping_fee', 'store_tax_fee', 'store_other_fee')), 0) AS items_paid,
      COALESCE(SUM(bl.line_total) FILTER (WHERE bl.meta->>'kind' = 'store_shipping_fee'), 0) AS shipping_paid,
      COALESCE(SUM(bl.line_total) FILTER (WHERE bl.meta->>'kind' = 'store_tax_fee'), 0) AS tax_paid,
      COALESCE(SUM(bl.line_total) FILTER (WHERE bl.meta->>'kind' = 'store_other_fee'), 0) AS other_paid,
      COALESCE(
        jsonb_agg(
          jsonb_build_object(
            'line_id', bl.id,
            'description', bl.description,
            'qty', bl.quantity,
            'unit_price', bl.unit_price,
            'line_total', bl.line_total,
            'kind', COALESCE(bl.meta->>'kind', 'item')
          )
          ORDER BY bl.line_no ASC, bl.id ASC
        ),
        '[]'::jsonb
      ) AS lines_json
    FROM money_kernel.bill_lines bl
    INNER JOIN ap_bills ab ON ab.ap_bill_id = bl.bill_id
    WHERE bl.tenant_id = p_tenant_id
    GROUP BY bl.bill_id
  ),
  ar_alloc_by_ap AS (
    SELECT
      (alloc->>'ap_bill_id')::bigint AS ap_bill_id,
      COALESCE(NULLIF(arb.meta->>'pp_customer_group_id', '')::bigint, cg.id) AS pp_customer_group_id,
      COALESCE(SUM((alloc->>'amount')::numeric) FILTER (WHERE arbl.meta->>'kind' = 'store_shipping_fee'), 0) AS billed_shipping,
      COALESCE(SUM((alloc->>'amount')::numeric) FILTER (WHERE arbl.meta->>'kind' = 'store_tax_fee'), 0) AS billed_tax,
      COALESCE(SUM((alloc->>'amount')::numeric) FILTER (WHERE arbl.meta->>'kind' = 'store_other_fee'), 0) AS billed_other,
      COALESCE(SUM((alloc->>'amount')::numeric), 0) AS billed_total
    FROM money_kernel.bills arb
    INNER JOIN money_kernel.bill_lines arbl
      ON arbl.tenant_id = arb.tenant_id
      AND arbl.bill_id = arb.id
    CROSS JOIN LATERAL jsonb_array_elements(COALESCE(arbl.meta->'ap_bill_allocations', '[]'::jsonb)) AS alloc
    LEFT JOIN public.pp_people_group cg
      ON cg.tenant_id = arb.tenant_id
      AND cg.type = 'customer'
      AND cg.deleted_at IS NULL
      AND cg.profile_id = arb.counterparty_profile_id
    WHERE arb.tenant_id = p_tenant_id
      AND arb.kind = 'proxy_purchase_ar'
      AND arb.status <> 'voided'
      AND arbl.meta->>'kind' IN ('store_shipping_fee', 'store_tax_fee', 'store_other_fee')
      AND NULLIF(alloc->>'ap_bill_id', '') IS NOT NULL
    GROUP BY (alloc->>'ap_bill_id')::bigint, COALESCE(NULLIF(arb.meta->>'pp_customer_group_id', '')::bigint, cg.id)
  ),
  ar_alloc_totals AS (
    SELECT
      ap_bill_id,
      COALESCE(SUM(billed_total), 0) AS total_extras_collected_ar
    FROM ar_alloc_by_ap
    GROUP BY ap_bill_id
  ),
  ap_cust_lines AS (
    SELECT
      bl.bill_id AS ap_bill_id,
      ol.pp_customer_group_id,
      COALESCE(cg.name, 'Customer #' || ol.pp_customer_group_id::text) AS customer_name,
      COUNT(DISTINCT ol.id)::int AS items_count,
      COALESCE(SUM(bl.line_total), 0) AS items_source_cost
    FROM money_kernel.bill_lines bl
    INNER JOIN ap_bills ab ON ab.ap_bill_id = bl.bill_id
    INNER JOIN public.pp_order_lines ol
      ON ol.tenant_id = bl.tenant_id
      AND ol.id::text = bl.source_id
      AND ol.deleted_at IS NULL
    LEFT JOIN public.pp_people_group cg
      ON cg.tenant_id = ol.tenant_id
      AND cg.id = ol.pp_customer_group_id
      AND cg.deleted_at IS NULL
    WHERE bl.tenant_id = p_tenant_id
      AND bl.source_entity = 'public.pp_order_lines'
      AND ol.pp_customer_group_id IS NOT NULL
    GROUP BY bl.bill_id, ol.pp_customer_group_id, cg.name
  ),
  ap_cust_counts AS (
    SELECT ap_bill_id, GREATEST(COUNT(*)::int, 1) AS customer_count
    FROM ap_cust_lines
    GROUP BY ap_bill_id
  ),
  ap_cust_status AS (
    SELECT
      acl.ap_bill_id,
      COALESCE(
        jsonb_agg(
          jsonb_build_object(
            'pp_customer_group_id', acl.pp_customer_group_id,
            'customer_name', acl.customer_name,
            'items_count', acl.items_count,
            'items_source_cost', acl.items_source_cost,
            'expected_extras_share', round((COALESCE(la.shipping_paid, 0) + COALESCE(la.tax_paid, 0) + COALESCE(la.other_paid, 0)) / acc.customer_count, 2),
            'billed_shipping', COALESCE(aa.billed_shipping, 0),
            'billed_tax', COALESCE(aa.billed_tax, 0),
            'billed_other', COALESCE(aa.billed_other, 0),
            'billed_total', COALESCE(aa.billed_total, 0),
            'remaining_extras', GREATEST(
              0,
              round((COALESCE(la.shipping_paid, 0) + COALESCE(la.tax_paid, 0) + COALESCE(la.other_paid, 0)) / acc.customer_count, 2) - COALESCE(aa.billed_total, 0)
            )
          )
          ORDER BY acl.customer_name ASC
        ),
        '[]'::jsonb
      ) AS customer_status_json
    FROM ap_cust_lines acl
    INNER JOIN ap_cust_counts acc ON acc.ap_bill_id = acl.ap_bill_id
    LEFT JOIN ap_line_agg la ON la.bill_id = acl.ap_bill_id
    LEFT JOIN ar_alloc_by_ap aa
      ON aa.ap_bill_id = acl.ap_bill_id
      AND aa.pp_customer_group_id = acl.pp_customer_group_id
    GROUP BY acl.ap_bill_id
  )
  INSERT INTO public.pp_report_ap_bill_snapshot (
    tenant_id,
    ap_bill_id,
    pp_supplier_group_id,
    supplier_name,
    invoice_no,
    store_host,
    currency_code,
    status,
    invoice_date,
    items_paid,
    shipping_paid,
    tax_paid,
    other_paid,
    total_extras_paid,
    total_amount,
    paid_amount,
    due_amount,
    lines_json,
    total_extras_collected_ar,
    net_extras_profit,
    customer_status_json,
    refreshed_at
  )
  SELECT
    p_tenant_id,
    ab.ap_bill_id,
    ab.pp_supplier_group_id,
    ab.supplier_name,
    ab.invoice_no,
    ab.store_host,
    ab.currency_code,
    ab.status,
    ab.invoice_date,
    COALESCE(la.items_paid, 0),
    COALESCE(la.shipping_paid, 0),
    COALESCE(la.tax_paid, 0),
    COALESCE(la.other_paid, 0),
    COALESCE(la.shipping_paid, 0) + COALESCE(la.tax_paid, 0) + COALESCE(la.other_paid, 0),
    ab.total_amount,
    ab.paid_amount,
    ab.due_amount,
    COALESCE(la.lines_json, '[]'::jsonb),
    COALESCE(at.total_extras_collected_ar, 0),
    COALESCE(at.total_extras_collected_ar, 0) - (COALESCE(la.shipping_paid, 0) + COALESCE(la.tax_paid, 0) + COALESCE(la.other_paid, 0)),
    COALESCE(acs.customer_status_json, '[]'::jsonb),
    v_now
  FROM ap_bills ab
  LEFT JOIN ap_line_agg la ON la.bill_id = ab.ap_bill_id
  LEFT JOIN ar_alloc_totals at ON at.ap_bill_id = ab.ap_bill_id
  LEFT JOIN ap_cust_status acs ON acs.ap_bill_id = ab.ap_bill_id
  ON CONFLICT (tenant_id, ap_bill_id) DO UPDATE SET
    pp_supplier_group_id      = EXCLUDED.pp_supplier_group_id,
    supplier_name             = EXCLUDED.supplier_name,
    invoice_no                = EXCLUDED.invoice_no,
    store_host                = EXCLUDED.store_host,
    currency_code             = EXCLUDED.currency_code,
    status                    = EXCLUDED.status,
    invoice_date              = EXCLUDED.invoice_date,
    items_paid                = EXCLUDED.items_paid,
    shipping_paid             = EXCLUDED.shipping_paid,
    tax_paid                  = EXCLUDED.tax_paid,
    other_paid                = EXCLUDED.other_paid,
    total_extras_paid         = EXCLUDED.total_extras_paid,
    total_amount              = EXCLUDED.total_amount,
    paid_amount               = EXCLUDED.paid_amount,
    due_amount                = EXCLUDED.due_amount,
    lines_json                = EXCLUDED.lines_json,
    total_extras_collected_ar = EXCLUDED.total_extras_collected_ar,
    net_extras_profit         = EXCLUDED.net_extras_profit,
    customer_status_json      = EXCLUDED.customer_status_json,
    refreshed_at              = EXCLUDED.refreshed_at;

  GET DIAGNOSTICS v_ap_rows = ROW_COUNT;

  -- 2. Recompute Customer Snapshots
  WITH target_customers AS (
    SELECT DISTINCT cg.id AS pp_customer_group_id, cg.name AS customer_name, cg.profile_id
    FROM public.pp_people_group cg
    WHERE cg.tenant_id = p_tenant_id
      AND cg.type = 'customer'
      AND cg.deleted_at IS NULL
      AND (
        EXISTS (
          SELECT 1 FROM public.pp_order_lines ol
          WHERE ol.tenant_id = p_tenant_id
            AND ol.pp_customer_group_id = cg.id
            AND ol.deleted_at IS NULL
        )
        OR EXISTS (
          SELECT 1 FROM money_kernel.bills b
          WHERE b.tenant_id = p_tenant_id
            AND b.kind IN ('proxy_purchase_ar', 'proxy_purchase_ar_cargo')
            AND b.status <> 'voided'
            AND (
              NULLIF(b.meta->>'pp_customer_group_id', '')::bigint = cg.id
              OR (NULLIF(b.meta->>'pp_customer_group_id', '') IS NULL AND b.counterparty_profile_id = cg.profile_id)
            )
        )
      )
  )
  DELETE FROM public.pp_report_customer_snapshot cs
  WHERE cs.tenant_id = p_tenant_id
    AND NOT EXISTS (
      SELECT 1 FROM target_customers tc
      WHERE tc.pp_customer_group_id = cs.pp_customer_group_id
    );

  WITH target_customers AS (
    SELECT DISTINCT cg.id AS pp_customer_group_id, cg.name AS customer_name, cg.profile_id
    FROM public.pp_people_group cg
    WHERE cg.tenant_id = p_tenant_id
      AND cg.type = 'customer'
      AND cg.deleted_at IS NULL
      AND (
        EXISTS (
          SELECT 1 FROM public.pp_order_lines ol
          WHERE ol.tenant_id = p_tenant_id
            AND ol.pp_customer_group_id = cg.id
            AND ol.deleted_at IS NULL
        )
        OR EXISTS (
          SELECT 1 FROM money_kernel.bills b
          WHERE b.tenant_id = p_tenant_id
            AND b.kind IN ('proxy_purchase_ar', 'proxy_purchase_ar_cargo')
            AND b.status <> 'voided'
            AND (
              NULLIF(b.meta->>'pp_customer_group_id', '')::bigint = cg.id
              OR (NULLIF(b.meta->>'pp_customer_group_id', '') IS NULL AND b.counterparty_profile_id = cg.profile_id)
            )
        )
      )
  ),
  order_line_stats AS (
    SELECT
      ol.pp_customer_group_id,
      COUNT(ol.id)::int AS items_count,
      COALESCE(SUM(COALESCE(ol.web_purchase_price, ol.unit_price, 0) * COALESCE(ol.placed_qty, ol.needed_qty, 0)), 0) AS items_source_cost
    FROM public.pp_order_lines ol
    WHERE ol.tenant_id = p_tenant_id
      AND ol.deleted_at IS NULL
      AND ol.pp_customer_group_id IS NOT NULL
    GROUP BY ol.pp_customer_group_id
  ),
  ar_bills AS (
    SELECT
      b.id AS bill_id,
      COALESCE(NULLIF(b.meta->>'pp_customer_group_id', '')::bigint, tc.pp_customer_group_id) AS pp_customer_group_id,
      b.kind,
      b.status,
      b.invoice_no,
      b.invoice_date,
      b.currency_code,
      b.total_amount,
      b.paid_amount,
      b.due_amount,
      b.note,
      b.meta->>'txn_currency_code' AS txn_currency_code,
      NULLIF(b.meta->>'books_exchange_rate', '')::numeric AS books_exchange_rate
    FROM money_kernel.bills b
    INNER JOIN target_customers tc
      ON NULLIF(b.meta->>'pp_customer_group_id', '')::bigint = tc.pp_customer_group_id
      OR (NULLIF(b.meta->>'pp_customer_group_id', '') IS NULL AND b.counterparty_profile_id = tc.profile_id)
    WHERE b.tenant_id = p_tenant_id
      AND b.kind IN ('proxy_purchase_ar', 'proxy_purchase_ar_cargo')
      AND b.status <> 'voided'
  ),
  ar_line_stats AS (
    SELECT
      ab.pp_customer_group_id,
      COALESCE(SUM(COALESCE(NULLIF(bl.meta->>'billed_unit_source', '')::numeric, 0) * bl.quantity) FILTER (
        WHERE ab.kind = 'proxy_purchase_ar'
          AND COALESCE(bl.meta->>'kind', '') NOT IN ('store_shipping_fee', 'store_tax_fee', 'store_other_fee')
      ), 0) AS items_billed_source,
      COALESCE(SUM(bl.line_total) FILTER (
        WHERE ab.kind = 'proxy_purchase_ar'
          AND COALESCE(bl.meta->>'kind', '') NOT IN ('store_shipping_fee', 'store_tax_fee', 'store_other_fee')
      ), 0) AS items_billed_bdt,
      COALESCE(SUM(COALESCE(NULLIF(bl.meta->>'source_amount', '')::numeric, 0)) FILTER (
        WHERE ab.kind = 'proxy_purchase_ar'
          AND bl.meta->>'kind' IN ('store_shipping_fee', 'store_tax_fee', 'store_other_fee')
      ), 0) AS store_charges_billed_source,
      COALESCE(SUM(bl.line_total) FILTER (
        WHERE ab.kind = 'proxy_purchase_ar'
          AND bl.meta->>'kind' IN ('store_shipping_fee', 'store_tax_fee', 'store_other_fee')
      ), 0) AS store_charges_billed_bdt
    FROM money_kernel.bill_lines bl
    INNER JOIN ar_bills ab ON ab.bill_id = bl.bill_id
    WHERE bl.tenant_id = p_tenant_id
    GROUP BY ab.pp_customer_group_id
  ),
  ar_bill_totals AS (
    SELECT
      pp_customer_group_id,
      COALESCE(SUM(total_amount) FILTER (WHERE kind = 'proxy_purchase_ar_cargo'), 0) AS cargo_billed_bdt,
      COALESCE(SUM(total_amount), 0) AS total_billed_bdt,
      COALESCE(SUM(paid_amount), 0) AS paid_bdt,
      COALESCE(SUM(due_amount), 0) AS due_bdt
    FROM ar_bills
    GROUP BY pp_customer_group_id
  ),
  ar_bill_lines_safe AS (
    SELECT
      bl.bill_id,
      COALESCE(
        jsonb_agg(
          jsonb_build_object(
            'line_id', bl.id,
            'description', bl.description,
            'qty', bl.quantity,
            'unit_price', bl.unit_price,
            'line_total', bl.line_total,
            'kind', COALESCE(bl.meta->>'kind', CASE WHEN ab.kind = 'proxy_purchase_ar_cargo' THEN 'cargo' ELSE 'item' END)
          )
          ORDER BY bl.line_no ASC, bl.id ASC
        ),
        '[]'::jsonb
      ) AS lines
    FROM money_kernel.bill_lines bl
    INNER JOIN ar_bills ab ON ab.bill_id = bl.bill_id
    WHERE bl.tenant_id = p_tenant_id
      AND ab.status <> 'draft'
    GROUP BY bl.bill_id
  ),
  customer_bills_json AS (
    SELECT
      ab.pp_customer_group_id,
      COALESCE(
        jsonb_agg(
          jsonb_build_object(
            'bill_id', ab.bill_id,
            'kind', ab.kind,
            'status', ab.status,
            'invoice_no', ab.invoice_no,
            'invoice_date', ab.invoice_date,
            'currency_code', ab.currency_code,
            'total_amount', ab.total_amount,
            'paid_amount', ab.paid_amount,
            'due_amount', ab.due_amount,
            'note', ab.note,
            'txn_currency_code', ab.txn_currency_code,
            'books_exchange_rate', ab.books_exchange_rate,
            'lines', COALESCE(bls.lines, '[]'::jsonb)
          )
          ORDER BY ab.bill_id DESC
        ),
        '[]'::jsonb
      ) AS bills_json
    FROM ar_bills ab
    LEFT JOIN ar_bill_lines_safe bls ON bls.bill_id = ab.bill_id
    WHERE ab.status <> 'draft'
    GROUP BY ab.pp_customer_group_id
  ),
  customer_bundles_json AS (
    SELECT
      tc.pp_customer_group_id,
      COALESCE(
        jsonb_agg(
          jsonb_build_object(
            'bundle_id', bb.id,
            'bundle_no', bb.bundle_no,
            'title', bb.title,
            'status', bb.status,
            'currency_code', bb.currency_code,
            'created_at', bb.created_at,
            'total_amount', COALESCE(agg.total_amount, 0),
            'paid_amount', COALESCE(agg.paid_amount, 0),
            'due_amount', COALESCE(agg.due_amount, 0),
            'bill_ids', COALESCE(agg.bill_ids, '[]'::jsonb)
          )
          ORDER BY bb.id DESC
        ),
        '[]'::jsonb
      ) AS bundles_json
    FROM target_customers tc
    INNER JOIN money_kernel.bill_bundles bb
      ON bb.tenant_id = p_tenant_id
      AND bb.status <> 'voided'
      AND bb.counterparty_profile_id = tc.profile_id
    LEFT JOIN LATERAL (
      SELECT
        COALESCE(SUM(b.total_amount), 0) AS total_amount,
        COALESCE(SUM(b.paid_amount), 0) AS paid_amount,
        COALESCE(SUM(b.due_amount), 0) AS due_amount,
        COALESCE(jsonb_agg(b.id ORDER BY b.id DESC), '[]'::jsonb) AS bill_ids
      FROM money_kernel.bill_bundle_items bi
      INNER JOIN money_kernel.bills b
        ON b.tenant_id = bi.tenant_id
        AND b.id = bi.bill_id
        AND b.status NOT IN ('voided', 'draft')
      WHERE bi.tenant_id = bb.tenant_id
        AND bi.bundle_id = bb.id
    ) agg ON true
    GROUP BY tc.pp_customer_group_id
  ),
  customer_ap_breakdown AS (
    SELECT
      (cs_elem->>'pp_customer_group_id')::bigint AS pp_customer_group_id,
      COALESCE(SUM((cs_elem->>'remaining_extras')::numeric), 0) AS unbilled_store_charges_remaining,
      COALESCE(
        jsonb_agg(
          jsonb_build_object(
            'ap_bill_id', aps.ap_bill_id,
            'invoice_no', aps.invoice_no,
            'store_host', aps.store_host,
            'currency_code', aps.currency_code,
            'items_count', (cs_elem->>'items_count')::int,
            'items_source_cost', (cs_elem->>'items_source_cost')::numeric,
            'expected_extras_share', (cs_elem->>'expected_extras_share')::numeric,
            'billed_extras', (cs_elem->>'billed_total')::numeric,
            'remaining_extras', (cs_elem->>'remaining_extras')::numeric
          )
          ORDER BY aps.ap_bill_id DESC
        ),
        '[]'::jsonb
      ) AS ap_breakdown_json
    FROM public.pp_report_ap_bill_snapshot aps
    CROSS JOIN LATERAL jsonb_array_elements(aps.customer_status_json) AS cs_elem
    WHERE aps.tenant_id = p_tenant_id
      AND NULLIF(cs_elem->>'pp_customer_group_id', '') IS NOT NULL
    GROUP BY (cs_elem->>'pp_customer_group_id')::bigint
  )
  INSERT INTO public.pp_report_customer_snapshot (
    tenant_id,
    pp_customer_group_id,
    customer_name,
    items_count,
    items_source_cost,
    items_billed_source,
    items_billed_bdt,
    store_charges_billed_source,
    store_charges_billed_bdt,
    cargo_billed_bdt,
    total_billed_bdt,
    paid_bdt,
    due_bdt,
    unbilled_store_charges_remaining,
    bills_json,
    bundles_json,
    ap_breakdown_json,
    refreshed_at
  )
  SELECT
    p_tenant_id,
    tc.pp_customer_group_id,
    tc.customer_name,
    COALESCE(ols.items_count, 0),
    COALESCE(ols.items_source_cost, 0),
    COALESCE(als.items_billed_source, 0),
    COALESCE(als.items_billed_bdt, 0),
    COALESCE(als.store_charges_billed_source, 0),
    COALESCE(als.store_charges_billed_bdt, 0),
    COALESCE(abt.cargo_billed_bdt, 0),
    COALESCE(abt.total_billed_bdt, 0),
    COALESCE(abt.paid_bdt, 0),
    COALESCE(abt.due_bdt, 0),
    COALESCE(cab.unbilled_store_charges_remaining, 0),
    COALESCE(cbj.bills_json, '[]'::jsonb),
    COALESCE(cbnj.bundles_json, '[]'::jsonb),
    COALESCE(cab.ap_breakdown_json, '[]'::jsonb),
    v_now
  FROM target_customers tc
  LEFT JOIN order_line_stats ols ON ols.pp_customer_group_id = tc.pp_customer_group_id
  LEFT JOIN ar_line_stats als ON als.pp_customer_group_id = tc.pp_customer_group_id
  LEFT JOIN ar_bill_totals abt ON abt.pp_customer_group_id = tc.pp_customer_group_id
  LEFT JOIN customer_bills_json cbj ON cbj.pp_customer_group_id = tc.pp_customer_group_id
  LEFT JOIN customer_bundles_json cbnj ON cbnj.pp_customer_group_id = tc.pp_customer_group_id
  LEFT JOIN customer_ap_breakdown cab ON cab.pp_customer_group_id = tc.pp_customer_group_id
  ON CONFLICT (tenant_id, pp_customer_group_id) DO UPDATE SET
    customer_name                    = EXCLUDED.customer_name,
    items_count                      = EXCLUDED.items_count,
    items_source_cost                = EXCLUDED.items_source_cost,
    items_billed_source              = EXCLUDED.items_billed_source,
    items_billed_bdt                 = EXCLUDED.items_billed_bdt,
    store_charges_billed_source      = EXCLUDED.store_charges_billed_source,
    store_charges_billed_bdt         = EXCLUDED.store_charges_billed_bdt,
    cargo_billed_bdt                 = EXCLUDED.cargo_billed_bdt,
    total_billed_bdt                 = EXCLUDED.total_billed_bdt,
    paid_bdt                         = EXCLUDED.paid_bdt,
    due_bdt                          = EXCLUDED.due_bdt,
    unbilled_store_charges_remaining = EXCLUDED.unbilled_store_charges_remaining,
    bills_json                       = EXCLUDED.bills_json,
    bundles_json                     = EXCLUDED.bundles_json,
    ap_breakdown_json                = EXCLUDED.ap_breakdown_json,
    refreshed_at                     = EXCLUDED.refreshed_at;

  GET DIAGNOSTICS v_cust_rows = ROW_COUNT;

  -- 3. Compute Top-Level KPIs & Stamp Meta
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'currency_code', q.currency_code,
        'bill_count', q.bill_count,
        'items_paid', q.items_paid,
        'extras_paid', q.extras_paid,
        'extras_collected_ar', q.extras_collected_ar,
        'net_extras_profit', q.net_extras_profit,
        'total_amount', q.total_amount,
        'paid_amount', q.paid_amount,
        'due_amount', q.due_amount
      )
      ORDER BY q.currency_code ASC
    ),
    '[]'::jsonb
  )
  INTO v_paid_by_ccy
  FROM (
    SELECT
      currency_code,
      COUNT(*)::int AS bill_count,
      COALESCE(SUM(items_paid), 0) AS items_paid,
      COALESCE(SUM(total_extras_paid), 0) AS extras_paid,
      COALESCE(SUM(total_extras_collected_ar), 0) AS extras_collected_ar,
      COALESCE(SUM(net_extras_profit), 0) AS net_extras_profit,
      COALESCE(SUM(total_amount), 0) AS total_amount,
      COALESCE(SUM(paid_amount), 0) AS paid_amount,
      COALESCE(SUM(due_amount), 0) AS due_amount
    FROM public.pp_report_ap_bill_snapshot
    WHERE tenant_id = p_tenant_id
    GROUP BY currency_code
  ) q;

  SELECT
    COALESCE(SUM(items_billed_bdt), 0) AS items_billed_bdt,
    COALESCE(SUM(store_charges_billed_bdt), 0) AS store_charges_billed_bdt,
    COALESCE(SUM(cargo_billed_bdt), 0) AS cargo_billed_bdt,
    COALESCE(SUM(total_billed_bdt), 0) AS total_billed_bdt,
    COALESCE(SUM(paid_bdt), 0) AS total_paid_bdt,
    COALESCE(SUM(due_bdt), 0) AS total_due_bdt,
    COALESCE(SUM(unbilled_store_charges_remaining), 0) AS total_unbilled_store_charges
  INTO v_cust_totals
  FROM public.pp_report_customer_snapshot
  WHERE tenant_id = p_tenant_id;

  v_kpis := jsonb_build_object(
    'paid_to_stores_by_currency', v_paid_by_ccy,
    'items_billed_bdt', COALESCE(v_cust_totals.items_billed_bdt, 0),
    'store_charges_billed_bdt', COALESCE(v_cust_totals.store_charges_billed_bdt, 0),
    'cargo_billed_bdt', COALESCE(v_cust_totals.cargo_billed_bdt, 0),
    'total_billed_bdt', COALESCE(v_cust_totals.total_billed_bdt, 0),
    'total_paid_bdt', COALESCE(v_cust_totals.total_paid_bdt, 0),
    'total_due_bdt', COALESCE(v_cust_totals.total_due_bdt, 0),
    'total_unbilled_store_charges', COALESCE(v_cust_totals.total_unbilled_store_charges, 0),
    'ap_bill_count', v_ap_rows,
    'customer_count', v_cust_rows
  );

  INSERT INTO public.pp_report_snapshot_meta (
    tenant_id, kpis, refreshed_at, refreshed_by, is_stale
  )
  VALUES (
    p_tenant_id, v_kpis, v_now, v_uid, false
  )
  ON CONFLICT (tenant_id) DO UPDATE SET
    kpis         = EXCLUDED.kpis,
    refreshed_at = EXCLUDED.refreshed_at,
    refreshed_by = EXCLUDED.refreshed_by,
    is_stale     = false;

  RETURN jsonb_build_object(
    'refreshed_at', v_now,
    'refreshed_by', v_uid,
    'customer_rows', v_cust_rows,
    'ap_bill_rows', v_ap_rows
  );
END;
$$;

ALTER FUNCTION "public"."refresh_pp_billing_snapshots"(bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."get_pp_billing_reconciliation_report"("p_tenant_id" bigint)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET "search_path" TO 'public', 'pg_temp'
AS $$
DECLARE
  v_meta         public.pp_report_snapshot_meta%ROWTYPE;
  v_by_customer  jsonb;
  v_by_ap_bill   jsonb;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  SELECT * INTO v_meta
  FROM public.pp_report_snapshot_meta m
  WHERE m.tenant_id = p_tenant_id;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'pp_customer_group_id', c.pp_customer_group_id,
        'customer_name', c.customer_name,
        'items_count', c.items_count,
        'items_source_cost', c.items_source_cost,
        'items_billed_source', c.items_billed_source,
        'items_billed_bdt', c.items_billed_bdt,
        'store_charges_billed_source', c.store_charges_billed_source,
        'store_charges_billed_bdt', c.store_charges_billed_bdt,
        'cargo_billed_bdt', c.cargo_billed_bdt,
        'total_billed_bdt', c.total_billed_bdt,
        'paid_bdt', c.paid_bdt,
        'due_bdt', c.due_bdt,
        'unbilled_store_charges_remaining', c.unbilled_store_charges_remaining,
        'ap_breakdown_json', c.ap_breakdown_json
      )
      ORDER BY c.due_bdt DESC, c.total_billed_bdt DESC, c.customer_name ASC
    ),
    '[]'::jsonb
  )
  INTO v_by_customer
  FROM public.pp_report_customer_snapshot c
  WHERE c.tenant_id = p_tenant_id;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'ap_bill_id', a.ap_bill_id,
        'pp_supplier_group_id', a.pp_supplier_group_id,
        'supplier_name', a.supplier_name,
        'invoice_no', a.invoice_no,
        'store_host', a.store_host,
        'currency_code', a.currency_code,
        'status', a.status,
        'invoice_date', a.invoice_date,
        'items_paid', a.items_paid,
        'shipping_paid', a.shipping_paid,
        'tax_paid', a.tax_paid,
        'other_paid', a.other_paid,
        'total_extras_paid', a.total_extras_paid,
        'total_amount', a.total_amount,
        'paid_amount', a.paid_amount,
        'due_amount', a.due_amount,
        'total_extras_collected_ar', a.total_extras_collected_ar,
        'net_extras_profit', a.net_extras_profit,
        'customer_status_json', a.customer_status_json
      )
      ORDER BY a.invoice_date DESC NULLS LAST, a.ap_bill_id DESC
    ),
    '[]'::jsonb
  )
  INTO v_by_ap_bill
  FROM public.pp_report_ap_bill_snapshot a
  WHERE a.tenant_id = p_tenant_id;

  RETURN jsonb_build_object(
    'meta', jsonb_build_object(
      'refreshed_at', v_meta.refreshed_at,
      'refreshed_by', v_meta.refreshed_by,
      'is_stale', COALESCE(v_meta.is_stale, true)
    ),
    'kpis', COALESCE(v_meta.kpis, '{}'::jsonb),
    'by_customer', v_by_customer,
    'by_ap_bill', v_by_ap_bill
  );
END;
$$;

ALTER FUNCTION "public"."get_pp_billing_reconciliation_report"(bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."get_pp_customer_billing_summary"("p_tenant_id" bigint)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET "search_path" TO 'public', 'pg_temp'
AS $$
DECLARE
  v_customer_group_id bigint;
  v_refreshed_at      timestamptz;
  v_row               public.pp_report_customer_snapshot%ROWTYPE;
BEGIN
  SELECT r.people_group_id INTO v_customer_group_id
  FROM public._pp_resolve_proxy_customer_member(p_tenant_id) r;

  IF v_customer_group_id IS NULL THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  SELECT m.refreshed_at INTO v_refreshed_at
  FROM public.pp_report_snapshot_meta m
  WHERE m.tenant_id = p_tenant_id;

  SELECT * INTO v_row
  FROM public.pp_report_customer_snapshot c
  WHERE c.tenant_id = p_tenant_id
    AND c.pp_customer_group_id = v_customer_group_id;

  RETURN jsonb_build_object(
    'refreshed_at', COALESCE(v_row.refreshed_at, v_refreshed_at),
    'summary', jsonb_build_object(
      'customer_name', v_row.customer_name,
      'items_count', COALESCE(v_row.items_count, 0),
      'items_billed_source', COALESCE(v_row.items_billed_source, 0),
      'items_billed_bdt', COALESCE(v_row.items_billed_bdt, 0),
      'store_charges_billed_source', COALESCE(v_row.store_charges_billed_source, 0),
      'store_charges_billed_bdt', COALESCE(v_row.store_charges_billed_bdt, 0),
      'cargo_billed_bdt', COALESCE(v_row.cargo_billed_bdt, 0),
      'total_billed_bdt', COALESCE(v_row.total_billed_bdt, 0),
      'paid_bdt', COALESCE(v_row.paid_bdt, 0),
      'due_bdt', COALESCE(v_row.due_bdt, 0)
    ),
    'bills', COALESCE(v_row.bills_json, '[]'::jsonb),
    'bundles', COALESCE(v_row.bundles_json, '[]'::jsonb)
  );
END;
$$;

ALTER FUNCTION "public"."get_pp_customer_billing_summary"(bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."get_pp_supplier_billing_summary"("p_tenant_id" bigint)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET "search_path" TO 'public', 'pg_temp'
AS $$
DECLARE
  v_supplier_group_id bigint;
  v_refreshed_at      timestamptz;
  v_summary           jsonb;
  v_ap_bills          jsonb;
  v_by_store          jsonb;
BEGIN
  SELECT r.people_group_id INTO v_supplier_group_id
  FROM public._pp_resolve_proxy_supplier_member(p_tenant_id) r;

  IF v_supplier_group_id IS NULL THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  SELECT m.refreshed_at INTO v_refreshed_at
  FROM public.pp_report_snapshot_meta m
  WHERE m.tenant_id = p_tenant_id;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'currency_code', q.currency_code,
        'bill_count', q.bill_count,
        'items_paid', q.items_paid,
        'store_extras_paid', q.store_extras_paid,
        'total_amount', q.total_amount,
        'paid_amount', q.paid_amount,
        'due_amount', q.due_amount
      )
      ORDER BY q.currency_code ASC
    ),
    '[]'::jsonb
  )
  INTO v_summary
  FROM (
    SELECT
      a.currency_code,
      COUNT(*)::int AS bill_count,
      COALESCE(SUM(a.items_paid), 0) AS items_paid,
      COALESCE(SUM(a.total_extras_paid), 0) AS store_extras_paid,
      COALESCE(SUM(a.total_amount), 0) AS total_amount,
      COALESCE(SUM(a.paid_amount), 0) AS paid_amount,
      COALESCE(SUM(a.due_amount), 0) AS due_amount
    FROM public.pp_report_ap_bill_snapshot a
    WHERE a.tenant_id = p_tenant_id
      AND a.pp_supplier_group_id = v_supplier_group_id
    GROUP BY a.currency_code
  ) q;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'ap_bill_id', a.ap_bill_id,
        'invoice_no', a.invoice_no,
        'store_host', a.store_host,
        'currency_code', a.currency_code,
        'status', a.status,
        'invoice_date', a.invoice_date,
        'items_paid', a.items_paid,
        'shipping_paid', a.shipping_paid,
        'tax_paid', a.tax_paid,
        'other_paid', a.other_paid,
        'total_extras_paid', a.total_extras_paid,
        'total_amount', a.total_amount,
        'paid_amount', a.paid_amount,
        'due_amount', a.due_amount,
        'lines', a.lines_json
      )
      ORDER BY a.invoice_date DESC NULLS LAST, a.ap_bill_id DESC
    ),
    '[]'::jsonb
  )
  INTO v_ap_bills
  FROM public.pp_report_ap_bill_snapshot a
  WHERE a.tenant_id = p_tenant_id
    AND a.pp_supplier_group_id = v_supplier_group_id;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'store_host', q.store_host,
        'currency_code', q.currency_code,
        'bill_count', q.bill_count,
        'items_paid', q.items_paid,
        'store_extras_paid', q.store_extras_paid,
        'total_amount', q.total_amount,
        'paid_amount', q.paid_amount,
        'due_amount', q.due_amount
      )
      ORDER BY q.total_amount DESC, q.store_host ASC
    ),
    '[]'::jsonb
  )
  INTO v_by_store
  FROM (
    SELECT
      COALESCE(a.store_host, 'unknown') AS store_host,
      a.currency_code,
      COUNT(*)::int AS bill_count,
      COALESCE(SUM(a.items_paid), 0) AS items_paid,
      COALESCE(SUM(a.total_extras_paid), 0) AS store_extras_paid,
      COALESCE(SUM(a.total_amount), 0) AS total_amount,
      COALESCE(SUM(a.paid_amount), 0) AS paid_amount,
      COALESCE(SUM(a.due_amount), 0) AS due_amount
    FROM public.pp_report_ap_bill_snapshot a
    WHERE a.tenant_id = p_tenant_id
      AND a.pp_supplier_group_id = v_supplier_group_id
    GROUP BY COALESCE(a.store_host, 'unknown'), a.currency_code
  ) q;

  RETURN jsonb_build_object(
    'refreshed_at', v_refreshed_at,
    'summary', v_summary,
    'ap_bills', v_ap_bills,
    'by_store', v_by_store
  );
END;
$$;

ALTER FUNCTION "public"."get_pp_supplier_billing_summary"(bigint) OWNER TO "postgres";

GRANT ALL ON FUNCTION "public"."_pp_mark_report_snapshot_stale"(bigint) TO "anon", "authenticated", "service_role";
GRANT ALL ON FUNCTION "public"."refresh_pp_billing_snapshots"(bigint) TO "anon", "authenticated", "service_role";
GRANT ALL ON FUNCTION "public"."get_pp_billing_reconciliation_report"(bigint) TO "anon", "authenticated", "service_role";
GRANT ALL ON FUNCTION "public"."get_pp_customer_billing_summary"(bigint) TO "anon", "authenticated", "service_role";
GRANT ALL ON FUNCTION "public"."get_pp_supplier_billing_summary"(bigint) TO "anon", "authenticated", "service_role";
