-- Per-shipment P&L snapshot table + refresh/get RPCs for Proxy Purchase Shipment Report

CREATE TABLE IF NOT EXISTS "public"."pp_report_shipment_snapshot" (
    "tenant_id" bigint NOT NULL,
    "shipment_id" bigint NOT NULL,
    "shipment_code" text NOT NULL,
    "shipment_name" text NOT NULL,
    "status" text NOT NULL,
    "cargo_partner_name" text,
    "source_currency" text DEFAULT 'GBP' NOT NULL,
    "settlement_fx_rate" numeric(18,6) DEFAULT 164 NOT NULL,
    "actual_weight_kg" numeric(12,3) DEFAULT 0 NOT NULL,
    "boxed_weight_kg" numeric(12,3) DEFAULT 0 NOT NULL,
    "billed_weight_kg" numeric(12,3) DEFAULT 0 NOT NULL,
    "total_units" numeric DEFAULT 0 NOT NULL,
    "local_received_units" numeric DEFAULT 0 NOT NULL,
    "billed_units" numeric DEFAULT 0 NOT NULL,
    "unbilled_units" numeric DEFAULT 0 NOT NULL,
    "loss_units" numeric DEFAULT 0 NOT NULL,
    "ar_items_bdt" numeric(18,4) DEFAULT 0 NOT NULL,
    "ar_extras_bdt" numeric(18,4) DEFAULT 0 NOT NULL,
    "ar_cargo_bdt" numeric(18,4) DEFAULT 0 NOT NULL,
    "total_revenue_bdt" numeric(18,4) DEFAULT 0 NOT NULL,
    "collected_bdt" numeric(18,4) DEFAULT 0 NOT NULL,
    "ap_items_bdt" numeric(18,4) DEFAULT 0 NOT NULL,
    "ap_extras_bdt" numeric(18,4) DEFAULT 0 NOT NULL,
    "ap_cargo_bdt" numeric(18,4) DEFAULT 0 NOT NULL,
    "total_cost_bdt" numeric(18,4) DEFAULT 0 NOT NULL,
    "loss_damage_cost_bdt" numeric(18,4) DEFAULT 0 NOT NULL,
    "net_profit_bdt" numeric(18,4) DEFAULT 0 NOT NULL,
    "margin_pct" numeric(10,4) DEFAULT 0 NOT NULL,
    "unbilled_potential_bdt" numeric(18,4) DEFAULT 0 NOT NULL,
    "lines_json" jsonb DEFAULT '[]'::jsonb NOT NULL,
    "bills_json" jsonb DEFAULT '[]'::jsonb NOT NULL,
    "is_stale" boolean DEFAULT true NOT NULL,
    "refreshed_at" timestamp with time zone,
    "refreshed_by" uuid,
    CONSTRAINT "pp_report_shipment_snapshot_pkey" PRIMARY KEY ("tenant_id", "shipment_id"),
    CONSTRAINT "pp_report_shipment_snapshot_tenant_fkey" FOREIGN KEY ("tenant_id") REFERENCES "public"."tenants"("id") ON DELETE CASCADE,
    CONSTRAINT "pp_report_shipment_snapshot_shipment_fkey" FOREIGN KEY ("shipment_id") REFERENCES "public"."pp_shipment"("id") ON DELETE CASCADE
);

ALTER TABLE "public"."pp_report_shipment_snapshot" OWNER TO "postgres";

ALTER TABLE "public"."pp_report_shipment_snapshot" ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "pp_report_shipment_snapshot_select" ON "public"."pp_report_shipment_snapshot";
CREATE POLICY "pp_report_shipment_snapshot_select" ON "public"."pp_report_shipment_snapshot"
    FOR SELECT TO "authenticated"
    USING ("public"."has_active_tenant_membership"("tenant_id"));

GRANT ALL ON TABLE "public"."pp_report_shipment_snapshot" TO "anon", "authenticated", "service_role";

-- Extend _pp_mark_report_snapshot_stale so existing triggers also mark shipment snapshots stale.
CREATE OR REPLACE FUNCTION "public"."_pp_mark_report_snapshot_stale"("p_tenant_id" bigint)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET "search_path" TO 'public', 'pg_temp'
AS $$
BEGIN
  UPDATE public.pp_report_snapshot_meta
  SET is_stale = true
  WHERE tenant_id = p_tenant_id;

  UPDATE public.pp_report_shipment_snapshot
  SET is_stale = true
  WHERE tenant_id = p_tenant_id;
END;
$$;

ALTER FUNCTION "public"."_pp_mark_report_snapshot_stale"(bigint) OWNER TO "postgres";

-- Additional staleness triggers on pp_purchase_batches and pp_bundle_boxes
DROP TRIGGER IF EXISTS "trg_pp_purchase_batches_mark_report_stale" ON "public"."pp_purchase_batches";
CREATE TRIGGER "trg_pp_purchase_batches_mark_report_stale"
  AFTER INSERT OR UPDATE OR DELETE ON "public"."pp_purchase_batches"
  FOR EACH ROW
  EXECUTE FUNCTION "public"."_pp_trg_mark_report_stale"();

DROP TRIGGER IF EXISTS "trg_pp_bundle_boxes_mark_report_stale" ON "public"."pp_bundle_boxes";
CREATE TRIGGER "trg_pp_bundle_boxes_mark_report_stale"
  AFTER INSERT OR UPDATE OR DELETE ON "public"."pp_bundle_boxes"
  FOR EACH ROW
  EXECUTE FUNCTION "public"."_pp_trg_mark_report_stale"();

-- Core refresh for one shipment
CREATE OR REPLACE FUNCTION "public"."_refresh_pp_shipment_snapshot_core"(
  "p_tenant_id" bigint,
  "p_shipment_id" bigint,
  "p_only_if_stale" boolean DEFAULT false
)
RETURNS "public"."pp_report_shipment_snapshot"
LANGUAGE plpgsql
SECURITY DEFINER
SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
AS $$
DECLARE
  v_now                 timestamptz := now();
  v_uid                 uuid := auth.uid();
  v_existing            public.pp_report_shipment_snapshot%ROWTYPE;
  v_ship                public.pp_shipment%ROWTYPE;
  v_cargo_partner       text;
  v_source_ccy          text := 'GBP';
  v_settlement_fx       numeric(18,6) := 164;
  v_cargo_bill          money_kernel.bills%ROWTYPE;
  v_ap_cargo_bdt        numeric(18,4) := 0;
  v_boxed_weight_kg     numeric(12,3) := 0;
  v_billed_weight_kg    numeric(12,3) := 0;
  v_ar_cargo_bdt        numeric(18,4) := 0;
  v_ar_cargo_paid_bdt   numeric(18,4) := 0;
  v_total_units         numeric := 0;
  v_local_recv_units    numeric := 0;
  v_billed_units        numeric := 0;
  v_unbilled_units      numeric := 0;
  v_loss_units          numeric := 0;
  v_ap_items_bdt        numeric(18,4) := 0;
  v_ap_extras_bdt       numeric(18,4) := 0;
  v_ar_items_bdt        numeric(18,4) := 0;
  v_ar_extras_bdt       numeric(18,4) := 0;
  v_ar_items_paid_bdt   numeric(18,4) := 0;
  v_loss_dmg_cost_bdt   numeric(18,4) := 0;
  v_unbilled_pot_bdt    numeric(18,4) := 0;
  v_total_revenue_bdt   numeric(18,4) := 0;
  v_total_cost_bdt      numeric(18,4) := 0;
  v_collected_bdt       numeric(18,4) := 0;
  v_net_profit_bdt      numeric(18,4) := 0;
  v_margin_pct          numeric(10,4) := 0;
  v_lines_json          jsonb := '[]'::jsonb;
  v_bills_json          jsonb := '[]'::jsonb;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext('pp_shipment_snapshot:' || p_tenant_id::text || ':' || p_shipment_id::text));

  IF p_only_if_stale THEN
    SELECT * INTO v_existing
    FROM public.pp_report_shipment_snapshot s
    WHERE s.tenant_id = p_tenant_id
      AND s.shipment_id = p_shipment_id;

    IF FOUND AND NOT COALESCE(v_existing.is_stale, true) THEN
      RETURN v_existing;
    END IF;
  END IF;

  SELECT * INTO v_ship
  FROM public.pp_shipment s
  WHERE s.tenant_id = p_tenant_id
    AND s.id = p_shipment_id
    AND s.deleted_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Shipment % not found for tenant %', p_shipment_id, p_tenant_id USING ERRCODE = 'P0002';
  END IF;

  SELECT g.name INTO v_cargo_partner
  FROM public.pp_people_group g
  WHERE g.id = v_ship.pp_cargo_group_id
    AND g.tenant_id = p_tenant_id
    AND g.deleted_at IS NULL;

  -- Cargo AP bill & settlement FX
  IF v_ship.cargo_bill_id IS NOT NULL THEN
    SELECT * INTO v_cargo_bill
    FROM money_kernel.bills b
    WHERE b.id = v_ship.cargo_bill_id
      AND b.tenant_id = p_tenant_id
      AND b.status <> 'voided';
  END IF;

  -- Determine settlement FX rate: cargo bill -> paid AP/AR bills on shipment -> tenant latest -> 164
  SELECT COALESCE(
    NULLIF(v_cargo_bill.meta->>'books_exchange_rate', '')::numeric,
    (
      SELECT NULLIF(b.meta->>'books_exchange_rate', '')::numeric
      FROM money_kernel.bills b
      WHERE b.tenant_id = p_tenant_id
        AND b.kind IN ('proxy_purchase_ap', 'proxy_purchase_ar', 'proxy_purchase_cargo')
        AND b.status <> 'voided'
        AND NULLIF(b.meta->>'books_exchange_rate', '')::numeric > 0
      ORDER BY (b.status = 'paid') DESC, b.id DESC
      LIMIT 1
    ),
    164
  ) INTO v_settlement_fx;

  IF v_cargo_bill.id IS NOT NULL THEN
    v_ap_cargo_bdt := round(
      COALESCE(v_cargo_bill.total_amount, 0) * COALESCE(NULLIF(v_cargo_bill.meta->>'books_exchange_rate', '')::numeric, v_settlement_fx),
      2
    );
  END IF;

  -- Boxed weight from bundles linked to this shipment's order lines
  WITH ship_ol AS (
    SELECT DISTINCT sl.order_line_id
    FROM public.pp_shipment_line sl
    WHERE sl.tenant_id = p_tenant_id
      AND sl.shipment_id = p_shipment_id
      AND sl.deleted_at IS NULL
  ),
  linked_bundles AS (
    SELECT DISTINCT bx.bundle_id
    FROM public.pp_bundle_box_lines bxl
    JOIN public.pp_bundle_boxes bx ON bx.id = bxl.box_id AND bx.deleted_at IS NULL
    JOIN ship_ol ON ship_ol.order_line_id = bxl.order_line_id
    WHERE bxl.tenant_id = p_tenant_id
      AND bxl.deleted_at IS NULL
  )
  SELECT COALESCE(SUM(bx.weight_kg), 0)
  INTO v_boxed_weight_kg
  FROM public.pp_bundle_boxes bx
  JOIN linked_bundles lb ON lb.bundle_id = bx.bundle_id
  WHERE bx.tenant_id = p_tenant_id
    AND bx.deleted_at IS NULL;

  -- Per-line calculations (AP deduplicated by preferring non-draft over draft for same batch/order_line)
  WITH ship_lines AS (
    SELECT
      sl.id AS shipment_line_id,
      sl.order_line_id,
      sl.qty AS ship_qty,
      sl.cargo_received_qty,
      sl.local_received_qty,
      sl.local_damaged_qty,
      ol.pp_customer_group_id,
      cust.name AS customer_name,
      COALESCE(cust.profit_rate, 8) AS profit_rate,
      COALESCE(NULLIF(btrim(ol.product_name), ''), public._pp_order_line_url_host(ol.url), 'Item #' || ol.id::text) AS item_label,
      public._pp_order_line_url_host(ol.url) AS store_host,
      COALESCE(ol.placed_qty, ol.needed_qty, sl.qty) AS total_placed_qty,
      ol.unit_price,
      ol.currency_code,
      ol.local_lost_qty,
      (
        SELECT COALESCE(SUM(sl_all.qty), sl.qty)
        FROM public.pp_shipment_line sl_all
        WHERE sl_all.tenant_id = p_tenant_id
          AND sl_all.order_line_id = ol.id
          AND sl_all.deleted_at IS NULL
      ) AS total_shipped_across_all
    FROM public.pp_shipment_line sl
    JOIN public.pp_order_lines ol
      ON ol.id = sl.order_line_id
      AND ol.tenant_id = p_tenant_id
      AND ol.deleted_at IS NULL
    JOIN public.pp_people_group cust
      ON cust.id = ol.pp_customer_group_id
      AND cust.tenant_id = p_tenant_id
    WHERE sl.tenant_id = p_tenant_id
      AND sl.shipment_id = p_shipment_id
      AND sl.deleted_at IS NULL
  ),
  -- Deduplicated AP bill lines per order_line: prefer paid/issued over draft for same batch/order_line
  raw_ap_lines AS (
    SELECT
      b.id AS bill_id,
      b.status,
      b.currency_code,
      COALESCE(NULLIF(b.meta->>'books_exchange_rate', '')::numeric, v_settlement_fx) AS fx_rate,
      COALESCE(pb.order_line_id, CASE WHEN bl.source_entity = 'public.pp_order_lines' THEN bl.source_id::bigint END) AS order_line_id,
      bl.source_entity,
      bl.source_id,
      bl.quantity,
      bl.unit_price,
      bl.line_total,
      ROW_NUMBER() OVER (
        PARTITION BY bl.source_entity, bl.source_id
        ORDER BY (b.status = 'paid') DESC, (b.status <> 'draft') DESC, b.id DESC
      ) AS rn
    FROM money_kernel.bill_lines bl
    JOIN money_kernel.bills b ON b.id = bl.bill_id AND b.tenant_id = p_tenant_id
    LEFT JOIN public.pp_purchase_batches pb
      ON bl.source_entity = 'public.pp_purchase_batches'
      AND pb.id = bl.source_id::bigint
      AND pb.deleted_at IS NULL
    WHERE bl.tenant_id = p_tenant_id
      AND b.kind = 'proxy_purchase_ap'
      AND b.status <> 'voided'
      AND bl.source_entity IN ('public.pp_purchase_batches', 'public.pp_order_lines')
  ),
  ap_by_ol AS (
    SELECT
      r.order_line_id,
      SUM(r.line_total) AS ap_source_total,
      SUM(r.quantity) AS ap_qty,
      SUM(r.line_total * r.fx_rate) AS ap_bdt_total
    FROM raw_ap_lines r
    WHERE r.rn = 1
      AND r.order_line_id IS NOT NULL
    GROUP BY r.order_line_id
  ),
  ar_by_sl AS (
    SELECT
      sl.shipment_line_id,
      COALESCE(SUM(
        CASE
          WHEN bl.source_entity = 'public.pp_shipment_line' THEN bl.quantity
          WHEN bl.source_entity = 'public.pp_order_lines' THEN bl.quantity * (sl.ship_qty / GREATEST(sl.total_placed_qty, 1))
          ELSE 0
        END
      ), 0) AS ar_billed_qty,
      COALESCE(SUM(
        CASE
          WHEN bl.source_entity = 'public.pp_shipment_line' THEN bl.line_total
          WHEN bl.source_entity = 'public.pp_order_lines' THEN bl.line_total * (sl.ship_qty / GREATEST(sl.total_placed_qty, 1))
          ELSE 0
        END
      ), 0) AS ar_billed_bdt
    FROM ship_lines sl
    JOIN money_kernel.bill_lines bl
      ON bl.tenant_id = p_tenant_id
      AND (
        (bl.source_entity = 'public.pp_shipment_line' AND bl.source_id = sl.shipment_line_id::text)
        OR (bl.source_entity = 'public.pp_order_lines' AND bl.source_id = sl.order_line_id::text)
      )
    JOIN money_kernel.bills b
      ON b.id = bl.bill_id
      AND b.tenant_id = p_tenant_id
      AND b.kind = 'proxy_purchase_ar'
      AND b.status <> 'voided'
    GROUP BY sl.shipment_line_id
  ),
  line_calc AS (
    SELECT
      sl.shipment_line_id,
      sl.order_line_id,
      sl.customer_name,
      sl.item_label,
      sl.store_host,
      sl.ship_qty,
      sl.total_placed_qty,
      sl.local_received_qty,
      LEAST(
        sl.ship_qty,
        COALESCE(sl.local_damaged_qty, 0) + COALESCE(sl.local_lost_qty, 0) * (sl.ship_qty / GREATEST(sl.total_shipped_across_all, 1))
      ) AS dmg_lost_qty,
      COALESCE(ar.ar_billed_qty, 0) AS ar_billed_qty,
      GREATEST(0, COALESCE(sl.local_received_qty, 0) - COALESCE(ar.ar_billed_qty, 0)) AS unbilled_qty,
      round(
        CASE
          WHEN ap.ap_qty > 0 THEN ap.ap_bdt_total * (sl.ship_qty / GREATEST(ap.ap_qty, sl.total_placed_qty, 1))
          ELSE COALESCE(sl.unit_price, 0) * sl.ship_qty * v_settlement_fx
        END,
        2
      ) AS ap_cost_bdt,
      round(COALESCE(ar.ar_billed_bdt, 0), 2) AS ar_billed_bdt,
      round(
        GREATEST(0, COALESCE(sl.local_received_qty, 0) - COALESCE(ar.ar_billed_qty, 0))
        * COALESCE(sl.unit_price, 0)
        * (1 + sl.profit_rate / 100.0)
        * v_settlement_fx,
        2
      ) AS unbilled_potential_bdt
    FROM ship_lines sl
    LEFT JOIN ap_by_ol ap ON ap.order_line_id = sl.order_line_id
    LEFT JOIN ar_by_sl ar ON ar.shipment_line_id = sl.shipment_line_id
  ),
  line_with_loss AS (
    SELECT
      lc.*,
      round(
        CASE WHEN lc.ship_qty > 0 THEN (lc.ap_cost_bdt / lc.ship_qty) * lc.dmg_lost_qty ELSE 0 END,
        2
      ) AS loss_cost_bdt
    FROM line_calc lc
  )
  SELECT
    COALESCE(SUM(l.ship_qty), 0),
    COALESCE(SUM(l.local_received_qty), 0),
    COALESCE(SUM(l.ar_billed_qty), 0),
    COALESCE(SUM(l.unbilled_qty), 0),
    COALESCE(SUM(l.dmg_lost_qty), 0),
    COALESCE(SUM(l.ap_cost_bdt), 0),
    COALESCE(SUM(l.ar_billed_bdt), 0),
    COALESCE(SUM(l.loss_cost_bdt), 0),
    COALESCE(SUM(l.unbilled_potential_bdt), 0),
    COALESCE(
      jsonb_agg(
        jsonb_build_object(
          'id', l.shipment_line_id,
          'order_line_id', l.order_line_id,
          'customer', l.customer_name,
          'item', CASE WHEN l.store_host IS NOT NULL THEN l.item_label || ' (' || l.store_host || ')' ELSE l.item_label END,
          'qty_split', CASE WHEN l.ship_qty < l.total_placed_qty THEN l.ship_qty::text || ' / ' || l.total_placed_qty::text || ' (Split)' ELSE l.ship_qty::text || ' / ' || l.total_placed_qty::text END,
          'ship_qty', l.ship_qty,
          'received_qty', l.local_received_qty,
          'damaged_lost_qty', l.dmg_lost_qty,
          'ap_cost_bdt', l.ap_cost_bdt,
          'ar_billed_bdt', l.ar_billed_bdt,
          'net_bdt', round(l.ar_billed_bdt - l.ap_cost_bdt, 2)
        )
        ORDER BY l.customer_name ASC, l.shipment_line_id ASC
      ),
      '[]'::jsonb
    )
  INTO
    v_total_units,
    v_local_recv_units,
    v_billed_units,
    v_unbilled_units,
    v_loss_units,
    v_ap_items_bdt,
    v_ar_items_bdt,
    v_loss_dmg_cost_bdt,
    v_unbilled_pot_bdt,
    v_lines_json
  FROM line_with_loss l;

  -- Store Extras & Linked Bills (AP, AR, AP Cargo, AR Cargo)
  WITH ship_ol AS (
    SELECT sl.id AS shipment_line_id, sl.order_line_id, sl.qty AS ship_qty
    FROM public.pp_shipment_line sl
    WHERE sl.tenant_id = p_tenant_id
      AND sl.shipment_id = p_shipment_id
      AND sl.deleted_at IS NULL
  ),
  -- Deduplicated AP bills touching this shipment
  ap_bill_ship_share AS (
    SELECT
      r.bill_id,
      SUM(
        CASE
          WHEN r.order_line_id IN (SELECT order_line_id FROM ship_ol)
          THEN LEAST(r.quantity, COALESCE((SELECT SUM(so.ship_qty) FROM ship_ol so WHERE so.order_line_id = r.order_line_id), 0))
          ELSE 0
        END
      ) AS ship_item_qty,
      SUM(r.quantity) AS total_item_qty
    FROM (
      SELECT
        b.id AS bill_id,
        COALESCE(pb.order_line_id, CASE WHEN bl.source_entity = 'public.pp_order_lines' THEN bl.source_id::bigint END) AS order_line_id,
        bl.quantity,
        ROW_NUMBER() OVER (
          PARTITION BY bl.source_entity, bl.source_id
          ORDER BY (b.status = 'paid') DESC, (b.status <> 'draft') DESC, b.id DESC
        ) AS rn
      FROM money_kernel.bill_lines bl
      JOIN money_kernel.bills b ON b.id = bl.bill_id AND b.tenant_id = p_tenant_id
      LEFT JOIN public.pp_purchase_batches pb
        ON bl.source_entity = 'public.pp_purchase_batches'
        AND pb.id = bl.source_id::bigint
        AND pb.deleted_at IS NULL
      WHERE bl.tenant_id = p_tenant_id
        AND b.kind = 'proxy_purchase_ap'
        AND b.status <> 'voided'
        AND bl.source_entity IN ('public.pp_purchase_batches', 'public.pp_order_lines')
    ) r
    WHERE r.rn = 1
    GROUP BY r.bill_id
    HAVING SUM(
      CASE
        WHEN r.order_line_id IN (SELECT order_line_id FROM ship_ol) THEN 1
        ELSE 0
      END
    ) > 0
  ),
  ap_extras AS (
    SELECT
      COALESCE(SUM(
        bl.line_total
        * COALESCE(NULLIF(b.meta->>'books_exchange_rate', '')::numeric, v_settlement_fx)
        * (s.ship_item_qty / GREATEST(s.total_item_qty, 1))
      ), 0) AS extras_bdt
    FROM ap_bill_ship_share s
    JOIN money_kernel.bills b ON b.id = s.bill_id
    JOIN money_kernel.bill_lines bl ON bl.bill_id = b.id
    WHERE bl.source_entity IS NULL
       OR COALESCE(bl.meta->>'kind', '') IN ('store_shipping_fee', 'store_tax_fee', 'store_other_fee')
  ),
  ar_bills_linked AS (
    SELECT DISTINCT b.id AS bill_id
    FROM money_kernel.bills b
    JOIN money_kernel.bill_lines bl ON bl.bill_id = b.id
    WHERE b.tenant_id = p_tenant_id
      AND b.kind = 'proxy_purchase_ar'
      AND b.status <> 'voided'
      AND (
        (bl.source_entity = 'public.pp_shipment_line' AND bl.source_id IN (SELECT shipment_line_id::text FROM ship_ol))
        OR (bl.source_entity = 'public.pp_order_lines' AND bl.source_id IN (SELECT order_line_id::text FROM ship_ol))
      )
  ),
  ar_extras_paid AS (
    SELECT
      COALESCE(SUM(
        CASE WHEN bl.source_entity IS NULL THEN bl.line_total ELSE 0 END
      ), 0) AS extras_bdt,
      COALESCE((SELECT SUM(b.paid_amount) FROM money_kernel.bills b WHERE b.id IN (SELECT bill_id FROM ar_bills_linked)), 0) AS paid_bdt
    FROM ar_bills_linked l
    JOIN money_kernel.bill_lines bl ON bl.bill_id = l.bill_id
  ),
  -- AR Cargo bills linked directly or via bundle -> boxes -> order_lines -> shipment
  ar_cargo_bills AS (
    SELECT DISTINCT b.id AS bill_id
    FROM money_kernel.bills b
    LEFT JOIN money_kernel.bill_lines bl ON bl.bill_id = b.id
    LEFT JOIN money_kernel.bill_bundle_items bbi ON bbi.bill_id = b.id AND bbi.tenant_id = p_tenant_id
    LEFT JOIN public.pp_bundle_boxes bx ON bx.bundle_id = bbi.bundle_id AND bx.tenant_id = p_tenant_id AND bx.deleted_at IS NULL
    LEFT JOIN public.pp_bundle_box_lines bxl ON bxl.box_id = bx.id AND bxl.tenant_id = p_tenant_id AND bxl.deleted_at IS NULL
    WHERE b.tenant_id = p_tenant_id
      AND b.kind = 'proxy_purchase_ar_cargo'
      AND b.status <> 'voided'
      AND (
        b.meta->>'pp_shipment_id' = p_shipment_id::text
        OR bl.shipment_id = p_shipment_id
        OR bxl.order_line_id IN (SELECT order_line_id FROM ship_ol)
      )
  ),
  ar_cargo_agg AS (
    SELECT
      COALESCE(SUM(b.total_amount), 0) AS total_bdt,
      COALESCE(SUM(b.paid_amount), 0) AS paid_bdt,
      COALESCE(SUM(NULLIF(b.meta->>'weight_kg', '')::numeric), 0) AS billed_weight_kg
    FROM money_kernel.bills b
    JOIN ar_cargo_bills ac ON ac.bill_id = b.id
  ),
  all_linked_bills AS (
    SELECT b.id, b.kind, b.invoice_no, b.status, b.currency_code, b.total_amount, b.paid_amount, b.due_amount,
           COALESCE(NULLIF(b.meta->>'pp_store_host', ''), 'Supplier') AS counterparty,
           round(b.total_amount * COALESCE(NULLIF(b.meta->>'books_exchange_rate', '')::numeric, v_settlement_fx), 2) AS bdt_amount
    FROM ap_bill_ship_share s
    JOIN money_kernel.bills b ON b.id = s.bill_id
    UNION ALL
    SELECT b.id, b.kind, b.invoice_no, b.status, b.currency_code, b.total_amount, b.paid_amount, b.due_amount,
           COALESCE(v_cargo_partner, 'Cargo Partner') AS counterparty,
           round(b.total_amount * COALESCE(NULLIF(b.meta->>'books_exchange_rate', '')::numeric, v_settlement_fx), 2) AS bdt_amount
    FROM money_kernel.bills b
    WHERE b.id = v_cargo_bill.id
    UNION ALL
    SELECT b.id, b.kind, b.invoice_no, b.status, b.currency_code, b.total_amount, b.paid_amount, b.due_amount,
           COALESCE(g.name, NULLIF(b.meta->>'pp_store_host', ''), 'Customer') AS counterparty,
           round(b.total_amount, 2) AS bdt_amount
    FROM ar_bills_linked l
    JOIN money_kernel.bills b ON b.id = l.bill_id
    LEFT JOIN public.pp_people_group g ON g.id = NULLIF(b.meta->>'pp_customer_group_id', '')::bigint AND g.deleted_at IS NULL
    UNION ALL
    SELECT b.id, b.kind, b.invoice_no, b.status, b.currency_code, b.total_amount, b.paid_amount, b.due_amount,
           COALESCE(g.name, 'Customer') || COALESCE(' (' || (b.meta->>'weight_kg') || ' kg)', '') AS counterparty,
           round(b.total_amount, 2) AS bdt_amount
    FROM ar_cargo_bills ac
    JOIN money_kernel.bills b ON b.id = ac.bill_id
    LEFT JOIN public.pp_people_group g ON g.id = NULLIF(b.meta->>'pp_customer_group_id', '')::bigint AND g.deleted_at IS NULL
  )
  SELECT
    (SELECT round(extras_bdt, 2) FROM ap_extras),
    (SELECT round(extras_bdt, 2) FROM ar_extras_paid),
    (SELECT round(paid_bdt, 2) FROM ar_extras_paid),
    (SELECT round(total_bdt, 2) FROM ar_cargo_agg),
    (SELECT round(paid_bdt, 2) FROM ar_cargo_agg),
    (SELECT billed_weight_kg FROM ar_cargo_agg),
    COALESCE(
      (SELECT jsonb_agg(
        jsonb_build_object(
          'id', ab.id,
          'kind', ab.kind,
          'invoice_no', ab.invoice_no,
          'status', ab.status,
          'counterparty', ab.counterparty,
          'currency_code', ab.currency_code,
          'total_amount', ab.total_amount,
          'bdt_amount', ab.bdt_amount,
          'paid_amount', ab.paid_amount,
          'due_amount', ab.due_amount
        )
        ORDER BY ab.kind ASC, ab.id ASC
      ) FROM all_linked_bills ab),
      '[]'::jsonb
    )
  INTO
    v_ap_extras_bdt,
    v_ar_extras_bdt,
    v_ar_items_paid_bdt,
    v_ar_cargo_bdt,
    v_ar_cargo_paid_bdt,
    v_billed_weight_kg,
    v_bills_json;

  IF COALESCE(v_billed_weight_kg, 0) = 0 THEN
    v_billed_weight_kg := COALESCE(v_boxed_weight_kg, 0);
  END IF;

  v_total_revenue_bdt := round(COALESCE(v_ar_items_bdt, 0) + COALESCE(v_ar_extras_bdt, 0) + COALESCE(v_ar_cargo_bdt, 0), 2);
  v_total_cost_bdt := round(COALESCE(v_ap_items_bdt, 0) + COALESCE(v_ap_extras_bdt, 0) + COALESCE(v_ap_cargo_bdt, 0), 2);
  v_collected_bdt := round(COALESCE(v_ar_items_paid_bdt, 0) + COALESCE(v_ar_cargo_paid_bdt, 0), 2);
  v_net_profit_bdt := round(v_total_revenue_bdt - v_total_cost_bdt - COALESCE(v_loss_dmg_cost_bdt, 0), 2);
  v_margin_pct := CASE
    WHEN v_total_revenue_bdt > 0 THEN round((v_net_profit_bdt / v_total_revenue_bdt) * 100, 2)
    ELSE 0
  END;

  INSERT INTO public.pp_report_shipment_snapshot (
    tenant_id, shipment_id, shipment_code, shipment_name, status, cargo_partner_name,
    source_currency, settlement_fx_rate, actual_weight_kg, boxed_weight_kg, billed_weight_kg,
    total_units, local_received_units, billed_units, unbilled_units, loss_units,
    ar_items_bdt, ar_extras_bdt, ar_cargo_bdt, total_revenue_bdt, collected_bdt,
    ap_items_bdt, ap_extras_bdt, ap_cargo_bdt, total_cost_bdt, loss_damage_cost_bdt,
    net_profit_bdt, margin_pct, unbilled_potential_bdt,
    lines_json, bills_json, is_stale, refreshed_at, refreshed_by
  )
  VALUES (
    p_tenant_id, p_shipment_id, v_ship.shipment_code, v_ship.name, v_ship.status, v_cargo_partner,
    v_source_ccy, v_settlement_fx, COALESCE(v_ship.total_weight_kg, 0), COALESCE(v_boxed_weight_kg, 0), COALESCE(v_billed_weight_kg, 0),
    v_total_units, v_local_recv_units, v_billed_units, v_unbilled_units, v_loss_units,
    v_ar_items_bdt, v_ar_extras_bdt, v_ar_cargo_bdt, v_total_revenue_bdt, v_collected_bdt,
    v_ap_items_bdt, v_ap_extras_bdt, v_ap_cargo_bdt, v_total_cost_bdt, v_loss_dmg_cost_bdt,
    v_net_profit_bdt, v_margin_pct, v_unbilled_pot_bdt,
    v_lines_json, v_bills_json, false, v_now, v_uid
  )
  ON CONFLICT (tenant_id, shipment_id) DO UPDATE SET
    shipment_code = EXCLUDED.shipment_code,
    shipment_name = EXCLUDED.shipment_name,
    status = EXCLUDED.status,
    cargo_partner_name = EXCLUDED.cargo_partner_name,
    source_currency = EXCLUDED.source_currency,
    settlement_fx_rate = EXCLUDED.settlement_fx_rate,
    actual_weight_kg = EXCLUDED.actual_weight_kg,
    boxed_weight_kg = EXCLUDED.boxed_weight_kg,
    billed_weight_kg = EXCLUDED.billed_weight_kg,
    total_units = EXCLUDED.total_units,
    local_received_units = EXCLUDED.local_received_units,
    billed_units = EXCLUDED.billed_units,
    unbilled_units = EXCLUDED.unbilled_units,
    loss_units = EXCLUDED.loss_units,
    ar_items_bdt = EXCLUDED.ar_items_bdt,
    ar_extras_bdt = EXCLUDED.ar_extras_bdt,
    ar_cargo_bdt = EXCLUDED.ar_cargo_bdt,
    total_revenue_bdt = EXCLUDED.total_revenue_bdt,
    collected_bdt = EXCLUDED.collected_bdt,
    ap_items_bdt = EXCLUDED.ap_items_bdt,
    ap_extras_bdt = EXCLUDED.ap_extras_bdt,
    ap_cargo_bdt = EXCLUDED.ap_cargo_bdt,
    total_cost_bdt = EXCLUDED.total_cost_bdt,
    loss_damage_cost_bdt = EXCLUDED.loss_damage_cost_bdt,
    net_profit_bdt = EXCLUDED.net_profit_bdt,
    margin_pct = EXCLUDED.margin_pct,
    unbilled_potential_bdt = EXCLUDED.unbilled_potential_bdt,
    lines_json = EXCLUDED.lines_json,
    bills_json = EXCLUDED.bills_json,
    is_stale = false,
    refreshed_at = EXCLUDED.refreshed_at,
    refreshed_by = EXCLUDED.refreshed_by
  RETURNING * INTO v_existing;

  RETURN v_existing;
END;
$$;

ALTER FUNCTION "public"."_refresh_pp_shipment_snapshot_core"(bigint, bigint, boolean) OWNER TO "postgres";
REVOKE ALL ON FUNCTION "public"."_refresh_pp_shipment_snapshot_core"(bigint, bigint, boolean) FROM "authenticated";
GRANT EXECUTE ON FUNCTION "public"."_refresh_pp_shipment_snapshot_core"(bigint, bigint, boolean) TO "service_role";

-- Public RPC: reads snapshot if fresh, refreshes automatically if stale/missing (or p_force_refresh = true)
CREATE OR REPLACE FUNCTION "public"."get_pp_shipment_pnl_report"(
  "p_tenant_id" bigint,
  "p_shipment_id" bigint,
  "p_force_refresh" boolean DEFAULT false
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
AS $$
DECLARE
  v_snap public.pp_report_shipment_snapshot%ROWTYPE;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  v_snap := public._refresh_pp_shipment_snapshot_core(p_tenant_id, p_shipment_id, NOT COALESCE(p_force_refresh, false));

  RETURN to_jsonb(v_snap);
END;
$$;

ALTER FUNCTION "public"."get_pp_shipment_pnl_report"(bigint, bigint, boolean) OWNER TO "postgres";
GRANT EXECUTE ON FUNCTION "public"."get_pp_shipment_pnl_report"(bigint, bigint, boolean) TO "authenticated", "service_role";

-- Also allow create_pp_ar_cargo_bill to optionally stamp pp_shipment_id
DROP FUNCTION IF EXISTS "public"."create_pp_ar_cargo_bill"(bigint, bigint, numeric, numeric, "text", numeric, "text", "date", bigint);
CREATE OR REPLACE FUNCTION "public"."create_pp_ar_cargo_bill"(
    "p_tenant_id" bigint,
    "p_customer_group_id" bigint,
    "p_weight_kg" numeric,
    "p_cargo_rate_per_kg" numeric,
    "p_txn_currency_code" "text",
    "p_books_exchange_rate" numeric,
    "p_note" "text" DEFAULT NULL::"text",
    "p_invoice_date" "date" DEFAULT NULL::"date",
    "p_bundle_id" bigint DEFAULT NULL::bigint,
    "p_shipment_id" bigint DEFAULT NULL::bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_from_profile  bigint;
  v_to_profile    bigint;
  v_txn_ccy       text;
  v_weight        numeric;
  v_rate_per_kg   numeric;
  v_fx_rate       numeric;
  v_bdt_total     numeric;
  v_note          text;
  v_desc          text;
  v_meta          jsonb;
  v_payload       jsonb;
  v_result        jsonb;
  v_bill_id       bigint;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  v_weight := coalesce(p_weight_kg, 0);
  IF v_weight <= 0 THEN
    RAISE EXCEPTION 'invalid_arguments: weight_kg must be positive';
  END IF;

  v_rate_per_kg := coalesce(p_cargo_rate_per_kg, 0);
  IF v_rate_per_kg <= 0 THEN
    RAISE EXCEPTION 'invalid_arguments: cargo_rate_per_kg must be positive';
  END IF;

  v_txn_ccy := upper(btrim(coalesce(p_txn_currency_code, 'BDT')));
  IF NOT EXISTS (SELECT 1 FROM public.global_currencies c WHERE c.code = v_txn_ccy) THEN
    RAISE EXCEPTION 'invalid_arguments: currency % not in global_currencies', v_txn_ccy;
  END IF;

  v_fx_rate := CASE
    WHEN v_txn_ccy = 'BDT' THEN 1
    ELSE coalesce(p_books_exchange_rate, 0)
  END;
  IF v_fx_rate <= 0 THEN
    RAISE EXCEPTION 'invalid_arguments: books_exchange_rate must be positive';
  END IF;

  SELECT g.profile_id INTO v_from_profile
  FROM public.pp_people_group g
  WHERE g.id = p_customer_group_id
    AND g.tenant_id = p_tenant_id
    AND g.type = 'customer'
    AND g.deleted_at IS NULL;

  IF v_from_profile IS NULL THEN
    RAISE EXCEPTION 'invalid_state: customer group % has no profile', p_customer_group_id;
  END IF;

  v_to_profile := public._kernel_tenant_mirror_profile_id(p_tenant_id);
  IF v_to_profile IS NULL THEN
    RAISE EXCEPTION 'invalid_state: tenant self profile missing';
  END IF;

  v_bdt_total := round(v_weight * v_rate_per_kg * v_fx_rate, 2);
  v_note := nullif(btrim(coalesce(p_note, '')), '');
  v_desc := format(
    'AR Cargo (%s kg @ %s %s/kg × %s)',
    round(v_weight, 4),
    round(v_rate_per_kg, 4),
    v_txn_ccy,
    round(v_fx_rate, 4)
  );

  v_meta := jsonb_build_object(
    'pp_customer_group_id', p_customer_group_id,
    'weight_kg', v_weight,
    'cargo_rate_per_kg', v_rate_per_kg,
    'txn_currency_code', v_txn_ccy,
    'books_exchange_rate', v_fx_rate
  );
  IF p_shipment_id IS NOT NULL THEN
    v_meta := v_meta || jsonb_build_object('pp_shipment_id', p_shipment_id);
  END IF;

  v_payload := jsonb_build_object(
    'tenant_id', p_tenant_id,
    'kind', 'proxy_purchase_ar_cargo',
    'currency_code', 'BDT',
    'invoice_date', COALESCE(p_invoice_date, CURRENT_DATE),
    'from_profile_id', v_from_profile,
    'to_profile_id', v_to_profile,
    'counterparty_profile_id', v_from_profile,
    'source_type', 'proxy_purchase',
    'note', v_note,
    'meta', v_meta,
    'lines', jsonb_build_array(
      jsonb_build_object(
        'item_kind', 'charge',
        'shipment_id', p_shipment_id,
        'description', v_desc,
        'quantity', v_weight,
        'unit_price', round(v_rate_per_kg * v_fx_rate, 4),
        'line_total', v_bdt_total,
        'meta', jsonb_build_object(
          'weight_kg', v_weight,
          'cargo_rate_per_kg', v_rate_per_kg,
          'txn_currency_code', v_txn_ccy,
          'books_exchange_rate', v_fx_rate
        )
      )
    )
  );

  v_result := public.rpc_create_bill(v_payload);
  v_bill_id := nullif(v_result->>'bill_id', '')::bigint;

  IF v_bill_id IS NULL THEN
    RAISE EXCEPTION 'create_bill_failed: missing bill_id';
  END IF;

  IF p_bundle_id IS NOT NULL THEN
    PERFORM public.rpc_add_bills_to_bundle(p_tenant_id, p_bundle_id, ARRAY[v_bill_id]);
  END IF;

  RETURN v_result || jsonb_build_object(
    'pp_customer_group_id', p_customer_group_id,
    'pp_shipment_id', p_shipment_id,
    'weight_kg', v_weight,
    'cargo_rate_per_kg', v_rate_per_kg,
    'txn_currency_code', v_txn_ccy,
    'books_exchange_rate', v_fx_rate,
    'total_amount', v_bdt_total
  );
END;
$$;
