-- Resolve pp_order_lines from pp_shipment_line bill lines when marking AR bill delivered.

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