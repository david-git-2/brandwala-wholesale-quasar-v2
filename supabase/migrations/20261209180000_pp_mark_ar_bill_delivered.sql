-- Mark issued proxy_purchase_ar bill delivered: bump pp_order_lines.delivered_qty for linked lines.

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
    RETURN jsonb_build_object(
      'ok', true,
      'bill_id', p_bill_id,
      'fulfillment_status', 'delivered',
      'idempotent', true,
      'lines_updated', 0
    );
  END IF;

  FOR v_bl IN
    SELECT bl.quantity, bl.source_id
    FROM money_kernel.bill_lines bl
    WHERE bl.tenant_id = p_tenant_id
      AND bl.bill_id = p_bill_id
      AND bl.source_entity = 'public.pp_order_lines'
      AND nullif(btrim(bl.source_id), '') IS NOT NULL
  LOOP
    v_line_id := v_bl.source_id::bigint;
    v_add := GREATEST(0, COALESCE(v_bl.quantity, 0));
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

ALTER FUNCTION "public"."mark_pp_ar_bill_delivered"(bigint, bigint) OWNER TO "postgres";

REVOKE ALL ON FUNCTION "public"."mark_pp_ar_bill_delivered"(bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION "public"."mark_pp_ar_bill_delivered"(bigint, bigint) TO authenticated;
GRANT EXECUTE ON FUNCTION "public"."mark_pp_ar_bill_delivered"(bigint, bigint) TO service_role;