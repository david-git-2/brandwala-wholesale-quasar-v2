-- Keep pp_order_lines.placement_status and local_warehouse_qty in sync with
-- pp_shipment / pp_shipment_line changes via triggers, and advance intermediate
-- shipment stages (cargo_warehouse -> in_flight -> local_warehouse).

CREATE OR REPLACE FUNCTION public.pp_recompute_order_line_placement(
    p_tenant_id bigint,
    p_line_id bigint
) RETURNS void
    LANGUAGE plpgsql
    SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_line public.pp_order_lines%ROWTYPE;
  v_needed numeric;
  v_refund numeric;
  v_uk_lost numeric;
  v_local numeric;
  v_damaged numeric;
  v_accounted numeric;
  v_has_open_flight boolean;
  v_has_in_flight boolean;
  v_has_cargo_warehouse boolean;
  v_placement text;
BEGIN
  SELECT * INTO v_line
  FROM public.pp_order_lines l
  WHERE l.id = p_line_id
    AND l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RETURN;
  END IF;

  v_local := public._pp_order_line_local_warehouse_qty(p_tenant_id, p_line_id);

  UPDATE public.pp_order_lines l
  SET local_warehouse_qty = v_local,
      updated_at = now()
  WHERE l.id = p_line_id
    AND l.tenant_id = p_tenant_id
    AND l.local_warehouse_qty IS DISTINCT FROM v_local;

  IF v_line.placement_status IN ('cancelled', 'draft', 'delivered')
     OR v_line.status IN ('draft', 'cancelled', 'done') THEN
    RETURN;
  END IF;

  v_needed := v_line.needed_qty;
  v_refund := public._pp_order_line_batch_refund_sum(p_tenant_id, p_line_id);
  v_uk_lost := public._pp_order_line_batch_lost_sum(p_tenant_id, p_line_id);

  SELECT COALESCE(sum(sl.local_damaged_qty), 0),
         COALESCE(bool_or(s.status IN ('draft', 'cargo_warehouse', 'in_flight')), false),
         COALESCE(bool_or(s.status = 'in_flight'), false),
         COALESCE(bool_or(s.status = 'cargo_warehouse'), false)
  INTO v_damaged, v_has_open_flight, v_has_in_flight, v_has_cargo_warehouse
  FROM public.pp_shipment_line sl
  INNER JOIN public.pp_shipment s
    ON s.id = sl.shipment_id
    AND s.tenant_id = p_tenant_id
    AND s.deleted_at IS NULL
    AND s.status <> 'cancelled'
  WHERE sl.tenant_id = p_tenant_id
    AND sl.order_line_id = p_line_id
    AND sl.deleted_at IS NULL;

  SELECT COALESCE(sum(
           CASE WHEN s.status IN ('cargo_warehouse', 'in_flight', 'local_warehouse')
             THEN GREATEST(0, sl.qty - sl.cargo_received_qty)
             ELSE 0
           END
         ), 0)
         + COALESCE(sum(
           CASE WHEN s.status = 'local_warehouse'
             THEN GREATEST(0, sl.cargo_received_qty - sl.local_received_qty - sl.local_damaged_qty)
             ELSE 0
           END
         ), 0)
  INTO v_accounted
  FROM public.pp_shipment_line sl
  INNER JOIN public.pp_shipment s
    ON s.id = sl.shipment_id
    AND s.tenant_id = p_tenant_id
    AND s.deleted_at IS NULL
    AND s.status <> 'cancelled'
  WHERE sl.tenant_id = p_tenant_id
    AND sl.order_line_id = p_line_id
    AND sl.deleted_at IS NULL;

  IF NOT v_has_open_flight
     AND v_refund + v_uk_lost + v_local + v_damaged + v_accounted >= v_needed THEN
    v_placement := 'local_warehouse';
  ELSIF v_has_in_flight
        AND v_line.placement_status IN ('added_to_cart', 'order_placed', 'cargo_warehouse', 'processing') THEN
    v_placement := 'in_flight';
  ELSIF v_has_cargo_warehouse
        AND v_line.placement_status IN ('added_to_cart', 'order_placed', 'processing') THEN
    v_placement := 'cargo_warehouse';
  ELSE
    v_placement := v_line.placement_status;
  END IF;

  IF v_placement IS DISTINCT FROM v_line.placement_status
     AND v_placement IN (
       'added_to_cart', 'order_placed', 'cargo_warehouse', 'in_flight',
       'local_warehouse', 'delivered', 'lost', 'processing'
     ) THEN
    UPDATE public.pp_order_lines l
    SET placement_status = v_placement,
        status = public.pp_derive_order_line_status_from_placement(v_placement),
        updated_at = now()
    WHERE l.id = p_line_id
      AND l.tenant_id = p_tenant_id;
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public._pp_trg_sync_order_line_from_shipment_line()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
  v_tenant_id bigint;
  v_line_id bigint;
BEGIN
  v_tenant_id := COALESCE(NEW.tenant_id, OLD.tenant_id);
  v_line_id := COALESCE(NEW.order_line_id, OLD.order_line_id);
  IF v_tenant_id IS NOT NULL AND v_line_id IS NOT NULL THEN
    PERFORM public.pp_recompute_order_line_placement(v_tenant_id, v_line_id);
  END IF;
  RETURN COALESCE(NEW, OLD);
END;
$$;

ALTER FUNCTION public._pp_trg_sync_order_line_from_shipment_line() OWNER TO postgres;

DROP TRIGGER IF EXISTS trg_pp_shipment_line_sync_order_line ON public.pp_shipment_line;
CREATE TRIGGER trg_pp_shipment_line_sync_order_line
  AFTER INSERT OR UPDATE OR DELETE ON public.pp_shipment_line
  FOR EACH ROW
  EXECUTE FUNCTION public._pp_trg_sync_order_line_from_shipment_line();

CREATE OR REPLACE FUNCTION public._pp_trg_sync_order_lines_from_shipment()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
  v_line_id bigint;
BEGIN
  FOR v_line_id IN
    SELECT DISTINCT sl.order_line_id
    FROM public.pp_shipment_line sl
    WHERE sl.shipment_id = NEW.id
      AND sl.tenant_id = NEW.tenant_id
      AND sl.deleted_at IS NULL
  LOOP
    PERFORM public.pp_recompute_order_line_placement(NEW.tenant_id, v_line_id);
  END LOOP;
  RETURN NEW;
END;
$$;

ALTER FUNCTION public._pp_trg_sync_order_lines_from_shipment() OWNER TO postgres;

DROP TRIGGER IF EXISTS trg_pp_shipment_sync_order_lines ON public.pp_shipment;
CREATE TRIGGER trg_pp_shipment_sync_order_lines
  AFTER UPDATE OF status, deleted_at ON public.pp_shipment
  FOR EACH ROW
  WHEN (NEW.status IS DISTINCT FROM OLD.status OR NEW.deleted_at IS DISTINCT FROM OLD.deleted_at)
  EXECUTE FUNCTION public._pp_trg_sync_order_lines_from_shipment();

-- Backfill any order lines whose shipment is already at cargo_warehouse/in_flight/local_warehouse
-- but placement_status is still stuck at an earlier stage.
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
      AND s.status IN ('cargo_warehouse', 'in_flight', 'local_warehouse')
      AND l.placement_status IN ('added_to_cart', 'order_placed', 'cargo_warehouse', 'processing')
  LOOP
    PERFORM public.pp_recompute_order_line_placement(r.tenant_id, r.order_line_id);
  END LOOP;
END $$;
