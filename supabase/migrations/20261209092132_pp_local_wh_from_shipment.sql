-- Warehouse qty from shipment lines only; AR bill JSON includes list extras.

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_local_warehouse_qty"(
    "p_tenant_id" bigint,
    "p_line_id" bigint
) RETURNS numeric
    LANGUAGE "sql"
    STABLE
    AS $$
  SELECT COALESCE((
    SELECT sum(
      GREATEST(
        0,
        CASE
          WHEN s.status IN ('local_warehouse') THEN
            GREATEST(sl.local_received_qty, sl.cargo_received_qty, sl.qty)
              - sl.local_lost_qty - sl.local_damaged_qty
          ELSE GREATEST(0, sl.local_received_qty - sl.local_lost_qty)
        END
      )
    )
    FROM public.pp_shipment_line sl
    INNER JOIN public.pp_shipment s
      ON s.id = sl.shipment_id
      AND s.tenant_id = p_tenant_id
      AND s.deleted_at IS NULL
      AND s.status <> 'cancelled'
    WHERE sl.tenant_id = p_tenant_id
      AND sl.order_line_id = p_line_id
      AND sl.deleted_at IS NULL
  ), 0);
$$;

ALTER FUNCTION "public"."_pp_order_line_local_warehouse_qty"(bigint, bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_ar_billable_qty"(
    "p_tenant_id" bigint,
    "p_line_id" bigint
) RETURNS numeric
    LANGUAGE "sql"
    STABLE
    AS $$
  SELECT GREATEST(
    public._pp_order_line_local_warehouse_qty(p_tenant_id, p_line_id)
      - public._pp_order_line_billed_qty(p_tenant_id, p_line_id, 'proxy_purchase_ar'),
    0
  );
$$;

ALTER FUNCTION "public"."_pp_order_line_ar_billable_qty"(bigint, bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."pp_recompute_order_line_placement"(
    "p_tenant_id" bigint,
    "p_line_id" bigint
) RETURNS void
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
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
         COALESCE(bool_or(s.status IN ('draft', 'cargo_warehouse', 'in_flight')), false)
  INTO v_damaged, v_has_open_flight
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

ALTER FUNCTION "public"."pp_recompute_order_line_placement"(bigint, bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_matches_stage"(
    "p_tenant_id" bigint,
    "l" "public"."pp_order_lines",
    "p_stage" "text"
) RETURNS boolean
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_placed_sum numeric := 0;
  v_uk_good numeric := 0;
  v_uk_refund numeric := 0;
  v_uk_lost numeric := 0;
  v_open_complaint numeric := 0;
  v_uk_pending numeric := 0;
  v_unplaced_open numeric := 0;
BEGIN
  CASE p_stage
    WHEN 'unassigned_supplier' THEN
      RETURN l.pp_supplier_group_id IS NULL;
    WHEN 'in_cart' THEN
      RETURN COALESCE(l.cart_qty, 0) > 0
        AND COALESCE(l.placed_qty, 0) < l.needed_qty;
    WHEN 'in_flight' THEN
      RETURN EXISTS (
        SELECT 1
        FROM public.pp_shipment_line sl
        INNER JOIN public.pp_shipment s
          ON s.id = sl.shipment_id
          AND s.tenant_id = p_tenant_id
          AND s.deleted_at IS NULL
          AND s.status = 'in_flight'
        WHERE sl.tenant_id = p_tenant_id
          AND sl.order_line_id = l.id
          AND sl.deleted_at IS NULL
          AND GREATEST(0, sl.qty - sl.local_received_qty - sl.local_lost_qty - sl.local_damaged_qty) > 0
      );
    WHEN 'local_warehouse' THEN
      RETURN public._pp_order_line_local_warehouse_qty(p_tenant_id, l.id) > 0;
    WHEN 'delivered' THEN
      RETURN COALESCE(l.delivered_qty, 0) > 0;
    WHEN 'cancelled' THEN
      RETURN COALESCE(l.cancelled_qty, 0) > 0 OR l.status = 'cancelled';
    WHEN 'uk_ready' THEN
      RETURN public._pp_order_line_uk_ready_qty(p_tenant_id, l.id) > 0;
    ELSE
      NULL;
  END CASE;

  SELECT
    COALESCE(sum(b.placed_qty), 0),
    COALESCE(sum(b.uk_refund_qty), 0),
    COALESCE(sum(b.uk_lost_qty), 0)
  INTO v_placed_sum, v_uk_refund, v_uk_lost
  FROM public.pp_purchase_batches b
  WHERE b.tenant_id = p_tenant_id
    AND b.order_line_id = l.id
    AND b.deleted_at IS NULL;

  IF v_placed_sum = 0 THEN
    v_placed_sum := COALESCE(l.placed_qty, 0);
  END IF;

  v_uk_good := public._pp_order_line_uk_good_qty(p_tenant_id, l.id);

  SELECT COALESCE(sum(c.qty), 0) INTO v_open_complaint
  FROM public.pp_uk_complaints c
  INNER JOIN public.pp_purchase_batches b
    ON b.id = c.purchase_batch_id
    AND b.tenant_id = p_tenant_id
    AND b.order_line_id = l.id
    AND b.deleted_at IS NULL
  WHERE c.tenant_id = p_tenant_id
    AND c.status = 'open';

  v_uk_pending := GREATEST(0, v_placed_sum - v_uk_good - v_open_complaint - v_uk_refund - v_uk_lost);
  v_unplaced_open := GREATEST(0, l.needed_qty - v_placed_sum - COALESCE(l.cancelled_qty, 0));

  CASE p_stage
    WHEN 'unplaced' THEN RETURN v_unplaced_open > 0;
    WHEN 'uk_pending' THEN RETURN v_uk_pending > 0;
    WHEN 'open_complaint' THEN RETURN v_open_complaint > 0;
    WHEN 'no_parcel' THEN
      RETURN EXISTS (
        SELECT 1
        FROM public.pp_purchase_batches b
        WHERE b.tenant_id = p_tenant_id
          AND b.order_line_id = l.id
          AND b.deleted_at IS NULL
      )
      AND EXISTS (
        SELECT 1
        FROM public.pp_purchase_batches b
        WHERE b.tenant_id = p_tenant_id
          AND b.order_line_id = l.id
          AND b.deleted_at IS NULL
          AND NOT EXISTS (
            SELECT 1
            FROM public.pp_origin_parcels p
            WHERE p.tenant_id = p_tenant_id
              AND p.purchase_batch_id = b.id
          )
      );
    WHEN 'refunded_lost' THEN
      RETURN v_uk_refund > 0
        OR v_uk_lost > 0
        OR COALESCE(l.local_lost_qty, 0) > 0
        OR COALESCE(l.local_damaged_qty, 0) > 0;
    ELSE
      RETURN false;
  END CASE;
END;
$$;

ALTER FUNCTION "public"."_pp_order_line_matches_stage"(bigint, "public"."pp_order_lines", text) OWNER TO "postgres";

DROP FUNCTION IF EXISTS "public"."list_pp_order_lines"(
  bigint,
  bigint,
  bigint,
  bigint,
  bigint,
  text[],
  text[],
  boolean,
  boolean
);

CREATE OR REPLACE FUNCTION "public"."get_pp_ar_bill"(
    "p_tenant_id" bigint,
    "p_bill_id" bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_bill          money_kernel.bills;
  v_customer_id   bigint;
  v_txn_ccy       text;
  v_lines         jsonb;
  v_candidates    jsonb;
  v_meta          jsonb;
  v_bill_line_ids bigint[];
  v_rate          numeric;
  v_shipping_fee  numeric;
  v_tax_fee       numeric;
  v_other_fee     numeric;
  v_extras_summary jsonb;
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_bill
  FROM money_kernel.bills b
  WHERE b.id = p_bill_id
    AND b.tenant_id = p_tenant_id
    AND b.kind = 'proxy_purchase_ar';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: proxy purchase bill %', p_bill_id USING ERRCODE = 'P0002';
  END IF;

  v_meta := COALESCE(v_bill.meta, '{}'::jsonb);

  WITH bill_order_lines AS (
    SELECT
      COALESCE(
        NULLIF(bl.meta->>'pp_order_line_id', '')::bigint,
        sl.order_line_id,
        CASE WHEN bl.source_entity = 'public.pp_order_lines' THEN NULLIF(bl.source_id, '')::bigint ELSE NULL END
      ) AS order_line_id,
      SUM(bl.quantity) AS billed_qty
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
  )
  SELECT
    COALESCE(
      jsonb_agg(
        public._pp_order_line_to_json(l, ship.shipment_id, ship.shipment_status)
        || jsonb_build_object(
          'customer_group_name', cg.name,
          'supplier_group_name', sg.name,
          'request_number', req.request_number,
          'request_bucket_instructions', req.bucket_instructions,
          'ar_invoice_no', v_bill.invoice_no,
          'billed_qty', bol.billed_qty,
          'ar_billed_qty', public._pp_order_line_billed_qty(p_tenant_id, l.id, 'proxy_purchase_ar'),
          'shipment_allocations', public._pp_order_line_shipments_json(p_tenant_id, l.id),
          'purchase_batches', public._pp_order_line_purchase_batches_json(p_tenant_id, l.id),
          'ar_billable_qty', public._pp_order_line_ar_billable_qty(p_tenant_id, l.id)
        )
        ORDER BY l.id ASC
      ),
      '[]'::jsonb
    ),
    COALESCE(array_agg(l.id ORDER BY l.id ASC), ARRAY[]::bigint[])
  INTO v_lines, v_bill_line_ids
  FROM bill_order_lines bol
  INNER JOIN public.pp_order_lines l
    ON l.id = bol.order_line_id
    AND l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
  LEFT JOIN LATERAL (
    SELECT s.id AS shipment_id, s.status::text AS shipment_status
    FROM public.pp_shipment_line sl
    INNER JOIN public.pp_shipment s
      ON s.id = sl.shipment_id
      AND s.tenant_id = l.tenant_id
      AND s.deleted_at IS NULL
    WHERE sl.tenant_id = l.tenant_id
      AND sl.order_line_id = l.id
      AND sl.deleted_at IS NULL
    ORDER BY s.created_at DESC, s.id DESC
    LIMIT 1
  ) ship ON true
  LEFT JOIN public.pp_people_group cg ON cg.id = l.pp_customer_group_id AND cg.deleted_at IS NULL
  LEFT JOIN public.pp_people_group sg ON sg.id = l.pp_supplier_group_id AND sg.deleted_at IS NULL
  LEFT JOIN public.pp_purchase_requests req
    ON req.id = l.purchase_request_id
    AND req.tenant_id = p_tenant_id
    AND req.deleted_at IS NULL;

  SELECT l.pp_customer_group_id, upper(btrim(l.currency_code))
  INTO v_customer_id, v_txn_ccy
  FROM public.pp_order_lines l
  WHERE l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
    AND l.id = ANY(v_bill_line_ids)
  ORDER BY l.id
  LIMIT 1;

  IF v_customer_id IS NULL THEN
    v_customer_id := nullif(v_meta->>'pp_customer_group_id', '')::bigint;
  END IF;
  IF v_txn_ccy IS NULL OR btrim(v_txn_ccy) = '' THEN
    v_txn_ccy := upper(btrim(v_meta->>'txn_currency_code'));
  END IF;

  IF v_customer_id IS NOT NULL AND v_txn_ccy IS NOT NULL AND btrim(v_txn_ccy) <> '' THEN
    SELECT COALESCE(
      jsonb_agg(
        public._pp_order_line_to_json(l, ship.shipment_id, ship.shipment_status)
        || jsonb_build_object(
          'customer_group_name', cg.name,
          'supplier_group_name', sg.name,
          'request_number', req.request_number,
          'request_bucket_instructions', req.bucket_instructions,
          'ar_invoice_no', NULL,
          'shipment_allocations', public._pp_order_line_shipments_json(p_tenant_id, l.id),
          'purchase_batches', public._pp_order_line_purchase_batches_json(p_tenant_id, l.id),
          'ar_billed_qty', public._pp_order_line_billed_qty(p_tenant_id, l.id, 'proxy_purchase_ar'),
          'ar_billable_qty', public._pp_order_line_ar_billable_qty(p_tenant_id, l.id)
        )
        ORDER BY l.id ASC
      ),
      '[]'::jsonb
    )
    INTO v_candidates
    FROM public.pp_order_lines l
    LEFT JOIN LATERAL (
      SELECT s.id AS shipment_id, s.status::text AS shipment_status
      FROM public.pp_shipment_line sl
      INNER JOIN public.pp_shipment s
        ON s.id = sl.shipment_id
        AND s.tenant_id = l.tenant_id
        AND s.deleted_at IS NULL
      WHERE sl.tenant_id = l.tenant_id
        AND sl.order_line_id = l.id
        AND sl.deleted_at IS NULL
      ORDER BY s.created_at DESC, s.id DESC
      LIMIT 1
    ) ship ON true
    LEFT JOIN public.pp_people_group cg ON cg.id = l.pp_customer_group_id AND cg.deleted_at IS NULL
    LEFT JOIN public.pp_people_group sg ON sg.id = l.pp_supplier_group_id AND sg.deleted_at IS NULL
    LEFT JOIN public.pp_purchase_requests req
      ON req.id = l.purchase_request_id
      AND req.tenant_id = p_tenant_id
      AND req.deleted_at IS NULL
    WHERE l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL
      AND public._pp_order_line_ar_billable_qty(p_tenant_id, l.id) > 0
      AND l.pp_customer_group_id = v_customer_id
      AND upper(btrim(l.currency_code)) = v_txn_ccy;
  ELSE
    v_candidates := '[]'::jsonb;
  END IF;

  v_rate := COALESCE(NULLIF(v_meta->>'books_exchange_rate', '')::numeric, 1);

  SELECT
    COALESCE(SUM(COALESCE(NULLIF(bl.meta->>'source_amount', '')::numeric, CASE WHEN v_rate > 0 THEN bl.line_total / v_rate ELSE 0 END)) FILTER (WHERE bl.meta->>'kind' = 'store_shipping_fee'), 0),
    COALESCE(SUM(COALESCE(NULLIF(bl.meta->>'source_amount', '')::numeric, CASE WHEN v_rate > 0 THEN bl.line_total / v_rate ELSE 0 END)) FILTER (WHERE bl.meta->>'kind' = 'store_tax_fee'), 0),
    COALESCE(SUM(COALESCE(NULLIF(bl.meta->>'source_amount', '')::numeric, CASE WHEN v_rate > 0 THEN bl.line_total / v_rate ELSE 0 END)) FILTER (WHERE bl.meta->>'kind' = 'store_other_fee'), 0)
  INTO v_shipping_fee, v_tax_fee, v_other_fee
  FROM money_kernel.bill_lines bl
  WHERE bl.tenant_id = p_tenant_id
    AND bl.bill_id = v_bill.id;

  v_extras_summary := public._pp_ap_bills_extras_summary(
    p_tenant_id,
    v_customer_id,
    v_bill_line_ids,
    p_bill_id
  );

  RETURN jsonb_build_object(
    'bill', jsonb_build_object(
      'bill_id', v_bill.id,
      'invoice_no', v_bill.invoice_no,
      'status', v_bill.status,
      'currency_code', v_bill.currency_code,
      'note', v_bill.note,
      'invoice_date', v_bill.invoice_date,
      'due_date', v_bill.due_date,
      'total_amount', v_bill.total_amount,
      'paid_amount', v_bill.paid_amount,
      'due_amount', v_bill.due_amount,
      'profit_pct', (v_meta->>'profit_pct')::numeric,
      'books_exchange_rate', (v_meta->>'books_exchange_rate')::numeric,
      'txn_currency_code', v_meta->>'txn_currency_code',
      'shipping_fee', v_shipping_fee,
      'tax_fee', v_tax_fee,
      'other_fee', v_other_fee,
      'apply_profit_on_fees', COALESCE((v_meta->>'apply_profit_on_fees')::boolean, false),
      'pp_store_host', v_meta->>'pp_store_host',
      'pp_origin_order_number', v_meta->>'pp_origin_order_number',
      'pp_ar_bill_group_key', v_meta->>'pp_ar_bill_group_key',
      'pp_is_group_charges_bill', COALESCE((v_meta->>'pp_is_group_charges_bill')::boolean, false)
    ),
    'lines', v_lines,
    'candidates', v_candidates,
    'ap_extras_summary', v_extras_summary,
    'bill_lines', (
      SELECT COALESCE(
        jsonb_agg(
          jsonb_build_object(
            'bill_line_id', bl.id,
            'description', bl.description,
            'quantity', bl.quantity,
            'unit_price', bl.unit_price,
            'line_total', bl.line_total,
            'source_entity', bl.source_entity,
            'source_id', bl.source_id,
            'credited_qty', COALESCE(cred.credited_qty, 0),
            'remaining_qty', GREATEST(0, bl.quantity - COALESCE(cred.credited_qty, 0))
          )
          ORDER BY bl.id ASC
        ),
        '[]'::jsonb
      )
      FROM money_kernel.bill_lines bl
      LEFT JOIN LATERAL (
        SELECT COALESCE(SUM(cbl.quantity), 0) AS credited_qty
        FROM money_kernel.bill_lines cbl
        INNER JOIN money_kernel.bills cb
          ON cb.tenant_id = cbl.tenant_id
          AND cb.id = cbl.bill_id
        WHERE cb.tenant_id = p_tenant_id
          AND cb.parent_bill_id = v_bill.id
          AND cb.kind = 'credit_note'
          AND cb.status <> 'voided'
          AND (
            NULLIF(cbl.meta->>'parent_bill_line_id', '')::bigint = bl.id
            OR (
              NULLIF(cbl.meta->>'parent_bill_line_id', '') IS NULL
              AND bl.source_entity IS NOT NULL
              AND cbl.source_entity = bl.source_entity
              AND cbl.source_id = bl.source_id
            )
          )
      ) cred ON true
      WHERE bl.tenant_id = p_tenant_id
        AND bl.bill_id = v_bill.id
    ),
    'credit_notes', (
      SELECT COALESCE(
        jsonb_agg(
          jsonb_build_object(
            'bill_id', cn.id,
            'parent_bill_id', cn.parent_bill_id,
            'invoice_no', cn.invoice_no,
            'status', cn.status,
            'currency_code', cn.currency_code,
            'total_amount', cn.total_amount,
            'due_amount', cn.due_amount,
            'note', cn.note,
            'created_at', cn.created_at
          )
          ORDER BY cn.id DESC
        ),
        '[]'::jsonb
      )
      FROM money_kernel.bills cn
      WHERE cn.tenant_id = p_tenant_id
        AND cn.parent_bill_id = v_bill.id
        AND cn.kind = 'credit_note'
        AND cn.status <> 'voided'
    )
  );
END;
$$;

ALTER FUNCTION "public"."get_pp_ar_bill"("p_tenant_id" bigint, "p_bill_id" bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION public.update_pp_ar_bill_draft(
  p_tenant_id bigint,
  p_bill_id bigint,
  p_line_ids bigint[],
  p_profit_pct numeric,
  p_books_exchange_rate numeric,
  p_note text DEFAULT NULL,
  p_invoice_date date DEFAULT NULL,
  p_quantities jsonb DEFAULT NULL,
  p_shipping_fee numeric DEFAULT 0,
  p_tax_fee numeric DEFAULT 0,
  p_other_fee numeric DEFAULT 0,
  p_apply_profit_on_fees boolean DEFAULT false,
  p_ap_fee_allocations jsonb DEFAULT NULL,
  p_request_nonce uuid DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public, money_kernel, pg_temp
AS $$
DECLARE
  v_bill money_kernel.bills;
  v_line public.pp_order_lines%ROWTYPE;
  v_customer_id bigint;
  v_txn_ccy text;
  v_profit numeric;
  v_rate numeric;
  v_shipping_fee numeric;
  v_tax_fee numeric;
  v_other_fee numeric;
  v_lines_json jsonb := '[]'::jsonb;
  v_qty numeric;
  v_source_price numeric;
  v_billed_src numeric;
  v_unit_bdt numeric;
  v_line_total numeric;
  v_desc text;
  v_note text;
  v_payload jsonb;
  v_result jsonb;
  v_seen int := 0;
  v_avail numeric;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;
  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');
  IF p_line_ids IS NULL OR cardinality(p_line_ids) = 0 THEN
    RAISE EXCEPTION 'invalid_arguments: at least one line id required';
  END IF;
  v_shipping_fee := COALESCE(p_shipping_fee, 0);
  v_tax_fee := COALESCE(p_tax_fee, 0);
  v_other_fee := COALESCE(p_other_fee, 0);
  v_profit := coalesce(p_profit_pct, 0);
  v_rate := coalesce(p_books_exchange_rate, 1);
  SELECT * INTO v_bill FROM money_kernel.bills b
  WHERE b.id = p_bill_id AND b.tenant_id = p_tenant_id AND b.kind = 'proxy_purchase_ar' FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: proxy purchase bill %', p_bill_id USING ERRCODE = 'P0002';
  END IF;
  IF v_bill.status <> 'draft' THEN
    RAISE EXCEPTION 'invalid_state: only draft bills can be updated (got %)', v_bill.status;
  END IF;
  FOR v_line IN
    SELECT l.* FROM public.pp_order_lines l
    WHERE l.tenant_id = p_tenant_id AND l.deleted_at IS NULL AND l.id = ANY(p_line_ids)
    ORDER BY l.id FOR UPDATE
  LOOP
    v_seen := v_seen + 1;
    v_avail := public._pp_order_line_ar_billable_qty_for_update(p_tenant_id, v_line.id, p_bill_id);
    IF v_avail <= 0 THEN
      RAISE EXCEPTION 'invalid_state: line % has no local received quantity to bill', v_line.id;
    END IF;
    IF v_customer_id IS NULL THEN v_customer_id := v_line.pp_customer_group_id;
    ELSIF v_customer_id IS DISTINCT FROM v_line.pp_customer_group_id THEN
      RAISE EXCEPTION 'invalid_arguments: all lines must share the same customer group';
    END IF;
    IF v_txn_ccy IS NULL THEN v_txn_ccy := upper(btrim(v_line.currency_code));
    ELSIF v_txn_ccy IS DISTINCT FROM upper(btrim(v_line.currency_code)) THEN
      RAISE EXCEPTION 'invalid_arguments: all lines must share the same currency';
    END IF;
    v_qty := COALESCE(
      NULLIF((p_quantities->>v_line.id::text)::numeric, NULL),
      v_avail
    );
    IF v_qty IS NULL OR v_qty <= 0 THEN
      RAISE EXCEPTION 'invalid_state: line % has no remaining billable quantity', v_line.id;
    END IF;
    IF v_qty > v_avail THEN
      RAISE EXCEPTION 'invalid_state: requested qty (%) exceeds ar_billable_qty (%) for line %',
        v_qty, v_avail, v_line.id;
    END IF;
    v_source_price := coalesce(v_line.unit_price, 0);
    v_billed_src := round(v_source_price * (1 + v_profit / 100), 4);
    v_unit_bdt := round(v_billed_src * v_rate, 4);
    v_line_total := round(v_unit_bdt * v_qty, 0);
    v_desc := coalesce(nullif(btrim(v_line.product_name), ''), nullif(btrim(v_line.description), ''), nullif(btrim(v_line.url), ''), 'Proxy purchase line');
    v_lines_json := v_lines_json || jsonb_build_array(jsonb_build_object(
      'item_kind', 'charge', 'description', v_desc, 'quantity', v_qty,
      'unit_price', v_unit_bdt, 'line_total', v_line_total,
      'source_entity', 'public.pp_order_lines', 'source_id', v_line.id::text,
      'meta', jsonb_build_object('pp_order_line_id', v_line.id, 'url', v_line.url,
        'source_unit_price', v_source_price, 'source_currency', v_txn_ccy,
        'billed_unit_source', v_billed_src, 'profit_pct', v_profit, 'books_exchange_rate', v_rate)
    ));
  END LOOP;
  IF v_seen <> cardinality(p_line_ids) THEN
    RAISE EXCEPTION 'invalid_arguments: one or more line ids not found';
  END IF;
  v_lines_json := v_lines_json || public._pp_ar_store_extra_lines_json(
    v_shipping_fee, v_tax_fee, v_other_fee, v_txn_ccy, v_profit, p_apply_profit_on_fees, v_rate, p_ap_fee_allocations
  );
  v_note := nullif(btrim(coalesce(p_note, '')), '');
  v_payload := jsonb_build_object(
    'currency_code', 'BDT', 'note', COALESCE(v_note, v_bill.note),
    'invoice_date', COALESCE(p_invoice_date, v_bill.invoice_date),
    'meta', COALESCE(v_bill.meta, '{}'::jsonb) || jsonb_build_object(
      'profit_pct', v_profit, 'books_exchange_rate', v_rate, 'txn_currency_code', v_txn_ccy,
      'pp_customer_group_id', v_customer_id, 'apply_profit_on_fees', COALESCE(p_apply_profit_on_fees, false)
    ),
    'lines', v_lines_json
  );
  v_result := public.rpc_update_draft_bill_v2(p_tenant_id, p_bill_id, v_payload);
  RETURN v_result || jsonb_build_object(
    'line_ids', to_jsonb(p_line_ids), 'pp_customer_group_id', v_customer_id,
    'profit_pct', v_profit, 'books_exchange_rate', v_rate, 'txn_currency_code', v_txn_ccy
  );
END;
$$;

CREATE OR REPLACE FUNCTION "public"."list_pp_ar_billable_lines"(
    "p_tenant_id" bigint,
    "p_customer_group_id" bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  IF p_customer_group_id IS NULL THEN
    RETURN '[]'::jsonb;
  END IF;

  RETURN (
    SELECT COALESCE(
      jsonb_agg(
        public._pp_order_line_to_json(l, ship.shipment_id, ship.shipment_status)
        || jsonb_build_object(
          'customer_group_name', cg.name,
          'supplier_group_name', sg.name,
          'request_number', req.request_number,
          'request_bucket_instructions', req.bucket_instructions,
          'ar_billable_qty', public._pp_order_line_ar_billable_qty(p_tenant_id, l.id),
          'ar_billed_qty', public._pp_order_line_billed_qty(p_tenant_id, l.id, 'proxy_purchase_ar'),
          'shipment_allocations', public._pp_order_line_shipments_json(p_tenant_id, l.id),
          'purchase_batches', public._pp_order_line_purchase_batches_json(p_tenant_id, l.id)
        )
        ORDER BY l.id ASC
      ),
      '[]'::jsonb
    )
    FROM public.pp_order_lines l
    LEFT JOIN LATERAL (
      SELECT s.id AS shipment_id, s.status::text AS shipment_status
      FROM public.pp_shipment_line sl
      INNER JOIN public.pp_shipment s
        ON s.id = sl.shipment_id
        AND s.tenant_id = l.tenant_id
        AND s.deleted_at IS NULL
      WHERE sl.tenant_id = l.tenant_id
        AND sl.order_line_id = l.id
        AND sl.deleted_at IS NULL
      ORDER BY s.created_at DESC, s.id DESC
      LIMIT 1
    ) ship ON true
    LEFT JOIN public.pp_people_group cg ON cg.id = l.pp_customer_group_id AND cg.deleted_at IS NULL
    LEFT JOIN public.pp_people_group sg ON sg.id = l.pp_supplier_group_id AND sg.deleted_at IS NULL
    LEFT JOIN public.pp_purchase_requests req
      ON req.id = l.purchase_request_id
      AND req.tenant_id = p_tenant_id
      AND req.deleted_at IS NULL
    WHERE l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL
      AND l.pp_customer_group_id = p_customer_group_id
      AND public._pp_order_line_ar_billable_qty(p_tenant_id, l.id) > 0
  );
END;
$$;


UPDATE public.pp_order_lines l
SET local_warehouse_qty = public._pp_order_line_local_warehouse_qty(l.tenant_id, l.id),
    updated_at = now()
WHERE l.deleted_at IS NULL
  AND l.local_warehouse_qty IS DISTINCT FROM public._pp_order_line_local_warehouse_qty(l.tenant_id, l.id);
