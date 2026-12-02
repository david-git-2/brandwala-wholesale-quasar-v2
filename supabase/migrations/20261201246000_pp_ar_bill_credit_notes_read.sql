-- MVP 4 Task 2.3: expose paid_amount, bill_lines (with remaining creditable qty), and linked AR credit_notes
-- on get_pp_ar_bill, plus list_pp_ar_credit_notes for AR bill list & bundle views.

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
  v_mk_bill_lines jsonb;
  v_credit_notes  jsonb;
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
          'billed_qty', bol.billed_qty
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
          'ar_invoice_no', NULL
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
  INTO v_mk_bill_lines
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
    AND bl.bill_id = v_bill.id;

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
  INTO v_credit_notes
  FROM money_kernel.bills cn
  WHERE cn.tenant_id = p_tenant_id
    AND cn.parent_bill_id = v_bill.id
    AND cn.kind = 'credit_note'
    AND cn.status <> 'voided';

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
    'bill_lines', v_mk_bill_lines,
    'credit_notes', v_credit_notes
  );
END;
$$;

CREATE OR REPLACE FUNCTION "public"."list_pp_ar_credit_notes"(
    "p_tenant_id" bigint,
    "p_parent_bill_ids" bigint[]
) RETURNS "jsonb"
    LANGUAGE "sql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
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
    AND cn.parent_bill_id = ANY(COALESCE(p_parent_bill_ids, ARRAY[]::bigint[]))
    AND cn.kind = 'credit_note'
    AND cn.status <> 'voided'
    AND public.has_active_tenant_membership(p_tenant_id);
$$;

REVOKE ALL ON FUNCTION "public"."list_pp_ar_credit_notes"(bigint, bigint[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION "public"."list_pp_ar_credit_notes"(bigint, bigint[]) TO authenticated;
GRANT EXECUTE ON FUNCTION "public"."list_pp_ar_credit_notes"(bigint, bigint[]) TO service_role;
