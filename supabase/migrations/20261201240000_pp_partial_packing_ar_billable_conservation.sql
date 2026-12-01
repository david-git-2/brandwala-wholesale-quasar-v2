-- MVP 4 Task 1.1 (L314): Enforce partial packing conservation & packing-driven AR billable qty
-- 1) ar_billable_qty = Σ packed_qty - ar_billed_qty (not local_received_qty)
-- 2) Unpacking (reducing packed_qty or soft-deleting) is blocked while ar_billed_qty > remaining packed_qty
-- 3) create_pp_ar_bill_from_lines enforces requested qty <= ar_billable_qty

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_packed_sum"(
    "p_tenant_id" bigint,
    "p_line_id" bigint
) RETURNS numeric
    LANGUAGE "sql"
    STABLE
    AS $$
  SELECT COALESCE(sum(bbsl.packed_qty), 0)
  FROM public.bill_bundle_shipment_lines bbsl
  INNER JOIN public.pp_shipment_line sl
    ON sl.id = bbsl.shipment_line_id
    AND sl.tenant_id = p_tenant_id
    AND sl.deleted_at IS NULL
  INNER JOIN public.pp_shipment s
    ON s.id = sl.shipment_id
    AND s.tenant_id = p_tenant_id
    AND s.deleted_at IS NULL
    AND s.status <> 'cancelled'
  WHERE bbsl.tenant_id = p_tenant_id
    AND bbsl.deleted_at IS NULL
    AND sl.order_line_id = p_line_id;
$$;

ALTER FUNCTION "public"."_pp_order_line_packed_sum"(bigint, bigint) OWNER TO "postgres";
GRANT EXECUTE ON FUNCTION "public"."_pp_order_line_packed_sum"(bigint, bigint) TO authenticated;
GRANT EXECUTE ON FUNCTION "public"."_pp_order_line_packed_sum"(bigint, bigint) TO service_role;

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_ar_billable_qty"(
    "p_tenant_id" bigint,
    "p_line_id" bigint
) RETURNS numeric
    LANGUAGE "sql"
    STABLE
    AS $$
  SELECT GREATEST(
    public._pp_order_line_packed_sum(p_tenant_id, p_line_id)
      - public._pp_order_line_billed_qty(p_tenant_id, p_line_id, 'proxy_purchase_ar'),
    0
  );
$$;

CREATE OR REPLACE FUNCTION "public"."_pp_enforce_bundle_packed_qty_conservation"() RETURNS "trigger"
    LANGUAGE "plpgsql"
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_order_line_id bigint;
  v_packable numeric;
  v_other_packed numeric;
  v_new_packed numeric;
  v_total_packed numeric;
  v_order_line_packed numeric;
  v_ar_billed numeric;
BEGIN
  SELECT sl.order_line_id, GREATEST(0, sl.local_received_qty - sl.local_lost_qty)
  INTO v_order_line_id, v_packable
  FROM public.pp_shipment_line sl
  WHERE sl.id = NEW.shipment_line_id
    AND sl.tenant_id = NEW.tenant_id
    AND sl.deleted_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Shipment line % not found', NEW.shipment_line_id USING ERRCODE = 'P0002';
  END IF;

  SELECT COALESCE(SUM(bbsl.packed_qty), 0) INTO v_other_packed
  FROM public.bill_bundle_shipment_lines bbsl
  WHERE bbsl.tenant_id = NEW.tenant_id
    AND bbsl.shipment_line_id = NEW.shipment_line_id
    AND bbsl.deleted_at IS NULL
    AND bbsl.id IS DISTINCT FROM NEW.id;

  v_new_packed := CASE WHEN NEW.deleted_at IS NULL THEN NEW.packed_qty ELSE 0 END;
  v_total_packed := v_other_packed + v_new_packed;

  IF NEW.deleted_at IS NULL AND v_total_packed > v_packable THEN
    RAISE EXCEPTION 'Total packed_qty (%) exceeds packable qty (local_received_qty - local_lost_qty = %) for shipment line %',
      v_total_packed, v_packable, NEW.shipment_line_id
      USING ERRCODE = '22023';
  END IF;

  -- On unpack (soft-delete or packed_qty reduction), ensure remaining packed qty covers AR-billed qty
  IF TG_OP = 'UPDATE' AND (
    (OLD.deleted_at IS NULL AND NEW.deleted_at IS NOT NULL)
    OR (NEW.deleted_at IS NULL AND NEW.packed_qty < OLD.packed_qty)
  ) THEN
    SELECT COALESCE(SUM(bbsl.packed_qty), 0) INTO v_order_line_packed
    FROM public.bill_bundle_shipment_lines bbsl
    INNER JOIN public.pp_shipment_line sl
      ON sl.id = bbsl.shipment_line_id
      AND sl.tenant_id = NEW.tenant_id
      AND sl.deleted_at IS NULL
    INNER JOIN public.pp_shipment s
      ON s.id = sl.shipment_id
      AND s.tenant_id = NEW.tenant_id
      AND s.deleted_at IS NULL
      AND s.status <> 'cancelled'
    WHERE bbsl.tenant_id = NEW.tenant_id
      AND bbsl.deleted_at IS NULL
      AND sl.order_line_id = v_order_line_id
      AND bbsl.id IS DISTINCT FROM NEW.id;

    v_order_line_packed := v_order_line_packed + v_new_packed;
    v_ar_billed := public._pp_order_line_billed_qty(NEW.tenant_id, v_order_line_id, 'proxy_purchase_ar');

    IF v_ar_billed > v_order_line_packed THEN
      RAISE EXCEPTION 'Cannot unpack: AR-billed qty (%) exceeds remaining packed qty (%) for order line %',
        v_ar_billed, v_order_line_packed, v_order_line_id
        USING ERRCODE = '22023';
    END IF;
  END IF;

  RETURN NEW;
END;
$$;
