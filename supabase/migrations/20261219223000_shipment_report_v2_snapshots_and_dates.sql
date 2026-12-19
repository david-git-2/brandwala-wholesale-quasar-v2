-- Shipment Report v2: milestone dates on global_shipments + global_shipment_report_snapshots cache + RPCs

-- 1. Add flight_boarded_date & closed_at to global_shipments (received_date already exists)
ALTER TABLE public.global_shipments
  ADD COLUMN IF NOT EXISTS flight_boarded_date date,
  ADD COLUMN IF NOT EXISTS closed_at timestamptz;

CREATE OR REPLACE FUNCTION public._trg_global_shipments_sync_closed_at()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public'
AS $$
BEGIN
  IF NEW.is_closed IS TRUE AND COALESCE(OLD.is_closed, false) IS FALSE THEN
    NEW.closed_at := COALESCE(NEW.closed_at, now());
  ELSIF NEW.is_closed IS FALSE AND COALESCE(OLD.is_closed, false) IS TRUE THEN
    NEW.closed_at := NULL;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_global_shipments_sync_closed_at ON public.global_shipments;
CREATE TRIGGER trg_global_shipments_sync_closed_at
  BEFORE UPDATE OF is_closed ON public.global_shipments
  FOR EACH ROW
  EXECUTE FUNCTION public._trg_global_shipments_sync_closed_at();

-- 2. Summary-only snapshot table (~400 bytes/row, zero bulky line items)
CREATE TABLE IF NOT EXISTS public.global_shipment_report_snapshots (
  shipment_id            bigint PRIMARY KEY REFERENCES public.global_shipments(id) ON DELETE CASCADE,
  tenant_id              bigint NOT NULL REFERENCES public.tenants(id) ON DELETE CASCADE,

  -- Quantities
  should_arrive          integer NOT NULL DEFAULT 0,
  arrived_qty            integer NOT NULL DEFAULT 0,
  sold_qty               integer NOT NULL DEFAULT 0,
  warehouse_remaining    integer NOT NULL DEFAULT 0,
  warehouse_stalled      integer NOT NULL DEFAULT 0,
  lost_qty               integer NOT NULL DEFAULT 0,
  warehouse_value_bdt    numeric(18,4) NOT NULL DEFAULT 0,

  -- Costs, Credits & Sales (BDT)
  goods_cost_bdt         numeric(18,4) NOT NULL DEFAULT 0,
  freight_cost_bdt       numeric(18,4) NOT NULL DEFAULT 0,
  gross_cost_bdt         numeric(18,4) NOT NULL DEFAULT 0,
  vendor_credit_bdt      numeric(18,4) NOT NULL DEFAULT 0,
  vendor_credit_count    integer NOT NULL DEFAULT 0,
  net_cost_bdt           numeric(18,4) NOT NULL DEFAULT 0,
  total_sell_bdt         numeric(18,4) NOT NULL DEFAULT 0,
  unpaid_total_bdt       numeric(18,4) NOT NULL DEFAULT 0,
  sold_cogs_bdt          numeric(18,4) NOT NULL DEFAULT 0,
  net_cash_profit_bdt    numeric(18,4) NOT NULL DEFAULT 0,

  -- FX & Foreign Amounts
  foreign_currency       text,
  goods_foreign_amount   numeric(18,4) DEFAULT 0,
  freight_foreign_amount numeric(18,4) DEFAULT 0,
  product_fx_rate        numeric(14,6),
  freight_fx_rate        numeric(14,6),
  blended_fx_rate        numeric(14,6),
  cargo_foreign_per_kg   numeric(14,6),
  cost_by_currency       jsonb NOT NULL DEFAULT '[]'::jsonb,

  -- Cache Control
  last_computed_at       timestamptz NOT NULL DEFAULT now(),
  is_stale               boolean NOT NULL DEFAULT false,
  computed_by            uuid
);

CREATE INDEX IF NOT EXISTS global_shipment_report_snapshots_tenant_idx
  ON public.global_shipment_report_snapshots (tenant_id, shipment_id);

ALTER TABLE public.global_shipment_report_snapshots ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS global_shipment_report_snapshots_select ON public.global_shipment_report_snapshots;
CREATE POLICY global_shipment_report_snapshots_select
  ON public.global_shipment_report_snapshots
  FOR SELECT
  TO authenticated
  USING (
    public.membership_has_module_action(tenant_id, 'reporting_treasury', 'view')
    OR public.membership_has_module_action(tenant_id, 'global_shipment', 'view')
  );

-- 3. Recalculate snapshot RPC (called on first miss or manual Recalculate button)
CREATE OR REPLACE FUNCTION public.recalculate_shipment_report_snapshot(
  p_tenant_id bigint,
  p_shipment_id bigint
)
RETURNS public.global_shipment_report_snapshots
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path TO 'public', 'money_kernel'
AS $$
DECLARE
  v_books_id bigint;
  v_detail jsonb;
  v_qty jsonb;
  v_pm jsonb;
  v_fx jsonb;
  v_goods_bucket jsonb;
  v_freight_bucket jsonb;
  v_sold_cogs numeric(18,4) := 0;
  v_row public.global_shipment_report_snapshots;
BEGIN
  IF p_tenant_id IS NULL OR p_shipment_id IS NULL THEN
    RAISE EXCEPTION 'tenant_id and shipment_id are required';
  END IF;

  SELECT coalesce(t.parent_id, t.id)
  INTO v_books_id
  FROM public.tenants t
  WHERE t.id = p_tenant_id;

  IF v_books_id IS NULL THEN
    RAISE EXCEPTION 'Tenant not found';
  END IF;

  IF NOT (
    public.membership_has_module_action(p_tenant_id, 'reporting_treasury', 'view')
    OR public.membership_has_module_action(v_books_id, 'reporting_treasury', 'view')
    OR public.membership_has_module_action(p_tenant_id, 'global_shipment', 'view')
    OR public.membership_has_module_action(v_books_id, 'global_shipment', 'view')
  ) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;

  v_detail := public.get_tenant_shipment_report_detail(p_tenant_id, p_shipment_id);
  v_qty := coalesce(v_detail->'qty_summary', '{}'::jsonb);
  v_pm := coalesce(v_detail->'profit_matrix', '{}'::jsonb);
  v_fx := coalesce(v_detail->'exchange_rates', '{}'::jsonb);

  SELECT elem INTO v_goods_bucket
  FROM jsonb_array_elements(coalesce(v_detail->'cost_buckets', '[]'::jsonb)) elem
  WHERE elem->>'ap_kind' = 'material'
  LIMIT 1;

  SELECT elem INTO v_freight_bucket
  FROM jsonb_array_elements(coalesce(v_detail->'cost_buckets', '[]'::jsonb)) elem
  WHERE elem->>'ap_kind' = 'freight'
  LIMIT 1;

  SELECT coalesce(sum((item->>'cogs')::numeric), 0)
  INTO v_sold_cogs
  FROM jsonb_array_elements(coalesce(v_detail->'pnl'->'items', '[]'::jsonb)) item;

  INSERT INTO public.global_shipment_report_snapshots (
    shipment_id,
    tenant_id,
    should_arrive,
    arrived_qty,
    sold_qty,
    warehouse_remaining,
    warehouse_stalled,
    lost_qty,
    warehouse_value_bdt,
    goods_cost_bdt,
    freight_cost_bdt,
    gross_cost_bdt,
    vendor_credit_bdt,
    vendor_credit_count,
    net_cost_bdt,
    total_sell_bdt,
    unpaid_total_bdt,
    sold_cogs_bdt,
    net_cash_profit_bdt,
    foreign_currency,
    goods_foreign_amount,
    freight_foreign_amount,
    product_fx_rate,
    freight_fx_rate,
    blended_fx_rate,
    cargo_foreign_per_kg,
    cost_by_currency,
    last_computed_at,
    is_stale,
    computed_by
  )
  VALUES (
    p_shipment_id,
    v_books_id,
    coalesce((v_qty->>'should_arrive')::integer, 0),
    coalesce((v_qty->>'arrived')::integer, 0),
    coalesce((v_qty->>'sold')::integer, 0),
    coalesce((v_qty->>'warehouse_remaining')::integer, 0),
    coalesce((v_qty->>'warehouse_stalled')::integer, 0),
    coalesce((v_qty->>'loss_at_shipment')::integer, 0),
    coalesce((v_qty->>'warehouse_value_bdt')::numeric, 0),
    coalesce((v_goods_bucket->>'bdt_amount')::numeric, 0),
    coalesce((v_freight_bucket->>'bdt_amount')::numeric, 0),
    coalesce((v_pm->>'total_cost_bdt')::numeric, 0),
    coalesce((v_pm->>'vendor_credit_bdt')::numeric, 0),
    coalesce((v_pm->>'vendor_credit_count')::integer, 0),
    coalesce((v_pm->>'net_cost_bdt')::numeric, 0),
    coalesce((v_pm->>'total_sell_bdt')::numeric, 0),
    coalesce((v_pm->>'unpaid_total_bdt')::numeric, 0),
    v_sold_cogs,
    coalesce((v_pm->>'net_profit_loss_bdt')::numeric, 0),
    coalesce(v_goods_bucket->>'foreign_currency', v_freight_bucket->>'foreign_currency'),
    coalesce((v_goods_bucket->>'foreign_amount')::numeric, 0),
    coalesce((v_freight_bucket->>'foreign_amount')::numeric, 0),
    (v_fx->>'product_rate')::numeric,
    (v_fx->>'freight_rate')::numeric,
    (v_fx->>'blended_rate')::numeric,
    (v_fx->>'cargo_foreign_per_kg')::numeric,
    coalesce(v_pm->'total_cost_by_currency', '[]'::jsonb),
    now(),
    false,
    auth.uid()
  )
  ON CONFLICT (shipment_id) DO UPDATE SET
    tenant_id = EXCLUDED.tenant_id,
    should_arrive = EXCLUDED.should_arrive,
    arrived_qty = EXCLUDED.arrived_qty,
    sold_qty = EXCLUDED.sold_qty,
    warehouse_remaining = EXCLUDED.warehouse_remaining,
    warehouse_stalled = EXCLUDED.warehouse_stalled,
    lost_qty = EXCLUDED.lost_qty,
    warehouse_value_bdt = EXCLUDED.warehouse_value_bdt,
    goods_cost_bdt = EXCLUDED.goods_cost_bdt,
    freight_cost_bdt = EXCLUDED.freight_cost_bdt,
    gross_cost_bdt = EXCLUDED.gross_cost_bdt,
    vendor_credit_bdt = EXCLUDED.vendor_credit_bdt,
    vendor_credit_count = EXCLUDED.vendor_credit_count,
    net_cost_bdt = EXCLUDED.net_cost_bdt,
    total_sell_bdt = EXCLUDED.total_sell_bdt,
    unpaid_total_bdt = EXCLUDED.unpaid_total_bdt,
    sold_cogs_bdt = EXCLUDED.sold_cogs_bdt,
    net_cash_profit_bdt = EXCLUDED.net_cash_profit_bdt,
    foreign_currency = EXCLUDED.foreign_currency,
    goods_foreign_amount = EXCLUDED.goods_foreign_amount,
    freight_foreign_amount = EXCLUDED.freight_foreign_amount,
    product_fx_rate = EXCLUDED.product_fx_rate,
    freight_fx_rate = EXCLUDED.freight_fx_rate,
    blended_fx_rate = EXCLUDED.blended_fx_rate,
    cargo_foreign_per_kg = EXCLUDED.cargo_foreign_per_kg,
    cost_by_currency = EXCLUDED.cost_by_currency,
    last_computed_at = EXCLUDED.last_computed_at,
    is_stale = false,
    computed_by = EXCLUDED.computed_by
  RETURNING * INTO v_row;

  RETURN v_row;
END;
$$;

-- 4. Fast summary reader (serves from global_shipment_report_snapshots unless missing or p_force_refresh = true)
CREATE OR REPLACE FUNCTION public.get_shipment_report_summary(
  p_tenant_id bigint,
  p_shipment_id bigint,
  p_force_refresh boolean DEFAULT false
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path TO 'public', 'money_kernel'
AS $$
DECLARE
  v_books_id bigint;
  v_header jsonb;
  v_snap public.global_shipment_report_snapshots;
BEGIN
  IF p_tenant_id IS NULL OR p_shipment_id IS NULL THEN
    RAISE EXCEPTION 'tenant_id and shipment_id are required';
  END IF;

  SELECT coalesce(t.parent_id, t.id)
  INTO v_books_id
  FROM public.tenants t
  WHERE t.id = p_tenant_id;

  IF v_books_id IS NULL THEN
    RAISE EXCEPTION 'Tenant not found';
  END IF;

  IF NOT (
    public.membership_has_module_action(p_tenant_id, 'reporting_treasury', 'view')
    OR public.membership_has_module_action(v_books_id, 'reporting_treasury', 'view')
    OR public.membership_has_module_action(p_tenant_id, 'global_shipment', 'view')
    OR public.membership_has_module_action(v_books_id, 'global_shipment', 'view')
  ) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;

  SELECT jsonb_build_object(
    'shipment_id', s.id,
    'shipment_no', 'SHP-' || lpad(s.id::text, 4, '0'),
    'shipment_name', s.name,
    'type', s.type,
    'status', s.status,
    'vendor_id', s.vendor_id,
    'vendor_name', v.name,
    'flight_boarded_date', s.flight_boarded_date,
    'received_date', s.received_date,
    'closed_at', s.closed_at,
    'is_closed', s.is_closed,
    'created_at', s.created_at,
    'updated_at', s.updated_at,
    'transit_days', CASE
      WHEN s.flight_boarded_date IS NOT NULL AND s.received_date IS NOT NULL
        THEN (s.received_date - s.flight_boarded_date)
      ELSE NULL
    END,
    'days_on_floor', CASE
      WHEN s.received_date IS NOT NULL
        THEN (coalesce(s.closed_at::date, CURRENT_DATE) - s.received_date)
      ELSE NULL
    END
  )
  INTO v_header
  FROM public.global_shipments s
  LEFT JOIN public.vendors v ON v.id = s.vendor_id
  WHERE s.id = p_shipment_id
    AND s.tenant_id = v_books_id;

  IF v_header IS NULL THEN
    RAISE EXCEPTION 'shipment not found';
  END IF;

  SELECT *
  INTO v_snap
  FROM public.global_shipment_report_snapshots
  WHERE shipment_id = p_shipment_id
    AND tenant_id = v_books_id;

  IF v_snap.shipment_id IS NULL OR p_force_refresh IS TRUE THEN
    v_snap := public.recalculate_shipment_report_snapshot(p_tenant_id, p_shipment_id);
  END IF;

  RETURN jsonb_build_object(
    'header', v_header,
    'snapshot', to_jsonb(v_snap)
  );
END;
$$;

-- 5. Dates tab update RPC (updates shipment milestone dates + linked bill invoice_dates)
CREATE OR REPLACE FUNCTION public.update_shipment_report_dates(
  p_tenant_id bigint,
  p_shipment_id bigint,
  p_flight_boarded_date date DEFAULT NULL,
  p_received_date date DEFAULT NULL,
  p_closed_at timestamptz DEFAULT NULL,
  p_bill_dates jsonb DEFAULT '[]'::jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path TO 'public', 'money_kernel'
AS $$
DECLARE
  v_books_id bigint;
  v_item jsonb;
  v_bill_id bigint;
  v_inv_date date;
BEGIN
  IF p_tenant_id IS NULL OR p_shipment_id IS NULL THEN
    RAISE EXCEPTION 'tenant_id and shipment_id are required';
  END IF;

  SELECT coalesce(t.parent_id, t.id)
  INTO v_books_id
  FROM public.tenants t
  WHERE t.id = p_tenant_id;

  IF v_books_id IS NULL THEN
    RAISE EXCEPTION 'Tenant not found';
  END IF;

  IF NOT (
    public.membership_has_module_action(p_tenant_id, 'global_shipment', 'update')
    OR public.membership_has_module_action(v_books_id, 'global_shipment', 'update')
    OR public.membership_has_module_action(p_tenant_id, 'reporting_treasury', 'update')
    OR public.membership_has_module_action(v_books_id, 'reporting_treasury', 'update')
  ) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;

  IF p_flight_boarded_date IS NOT NULL
     AND p_received_date IS NOT NULL
     AND p_received_date < p_flight_boarded_date THEN
    RAISE EXCEPTION 'received_date cannot be earlier than flight_boarded_date';
  END IF;

  UPDATE public.global_shipments
  SET
    flight_boarded_date = p_flight_boarded_date,
    received_date = p_received_date,
    closed_at = p_closed_at
  WHERE id = p_shipment_id
    AND tenant_id = v_books_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'shipment not found';
  END IF;

  FOR v_item IN
    SELECT value FROM jsonb_array_elements(coalesce(p_bill_dates, '[]'::jsonb))
  LOOP
    v_bill_id := (v_item->>'bill_id')::bigint;
    v_inv_date := (v_item->>'invoice_date')::date;
    IF v_bill_id IS NOT NULL AND v_inv_date IS NOT NULL THEN
      UPDATE money_kernel.bills
      SET invoice_date = v_inv_date
      WHERE id = v_bill_id
        AND tenant_id = v_books_id
        AND status <> 'voided';
    END IF;
  END LOOP;

  UPDATE public.global_shipment_report_snapshots
  SET is_stale = true
  WHERE shipment_id = p_shipment_id
    AND tenant_id = v_books_id
    AND is_stale = false;

  RETURN public.get_shipment_report_summary(p_tenant_id, p_shipment_id, false);
END;
$$;

-- 6. Targeted invalidation triggers (marks snapshot is_stale = true without recomputing)
CREATE OR REPLACE FUNCTION public._trg_mark_global_shipment_report_stale()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_shipment_id bigint;
BEGIN
  IF TG_TABLE_NAME = 'global_shipments' THEN
    v_shipment_id := COALESCE(NEW.id, OLD.id);
  ELSIF TG_TABLE_NAME = 'global_shipment_item_outcomes' THEN
    SELECT gsi.shipment_id INTO v_shipment_id
    FROM public.global_shipment_items gsi
    WHERE gsi.id = COALESCE(NEW.shipment_item_id, OLD.shipment_item_id);
  ELSIF TG_TABLE_NAME = 'global_stocks' THEN
    SELECT gsi.shipment_id INTO v_shipment_id
    FROM public.global_shipment_items gsi
    WHERE gsi.id = COALESCE(NEW.shipment_item_id, OLD.shipment_item_id);
  END IF;

  IF v_shipment_id IS NOT NULL THEN
    UPDATE public.global_shipment_report_snapshots
    SET is_stale = true
    WHERE shipment_id = v_shipment_id
      AND is_stale = false;
  END IF;

  RETURN COALESCE(NEW, OLD);
END;
$$;

DROP TRIGGER IF EXISTS trg_gs_mark_report_stale ON public.global_shipments;
CREATE TRIGGER trg_gs_mark_report_stale
  AFTER UPDATE OF flight_boarded_date, received_date, closed_at, is_closed, costs_locked, received_weight, total_weight_kg
  ON public.global_shipments
  FOR EACH ROW
  EXECUTE FUNCTION public._trg_mark_global_shipment_report_stale();

DROP TRIGGER IF EXISTS trg_gso_mark_report_stale ON public.global_shipment_item_outcomes;
CREATE TRIGGER trg_gso_mark_report_stale
  AFTER INSERT OR UPDATE OR DELETE
  ON public.global_shipment_item_outcomes
  FOR EACH ROW
  EXECUTE FUNCTION public._trg_mark_global_shipment_report_stale();

DROP TRIGGER IF EXISTS trg_gs_stock_mark_report_stale ON public.global_stocks;
CREATE TRIGGER trg_gs_stock_mark_report_stale
  AFTER INSERT OR UPDATE OF quantity, availability, is_archived OR DELETE
  ON public.global_stocks
  FOR EACH ROW
  EXECUTE FUNCTION public._trg_mark_global_shipment_report_stale();

-- Grants
REVOKE ALL ON FUNCTION public.recalculate_shipment_report_snapshot(bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.recalculate_shipment_report_snapshot(bigint, bigint) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.get_shipment_report_summary(bigint, bigint, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_shipment_report_summary(bigint, bigint, boolean) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.update_shipment_report_dates(bigint, bigint, date, date, timestamptz, jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.update_shipment_report_dates(bigint, bigint, date, date, timestamptz, jsonb) TO authenticated, service_role;
