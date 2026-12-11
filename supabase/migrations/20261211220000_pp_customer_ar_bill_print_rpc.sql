-- Customer-safe AR bill print preview RPC.
-- Scopes strictly to the caller's customer group and excludes internal supplier / actual cost details.

CREATE OR REPLACE FUNCTION "public"."get_pp_ar_bill_for_customer_print"(
    "p_tenant_id" bigint,
    "p_bill_id" bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_group_id      bigint;
  v_bill          money_kernel.bills;
  v_meta          jsonb;
  v_txn_ccy       text;
  v_rate          numeric;
  v_shipping_fee  numeric;
  v_tax_fee       numeric;
  v_other_fee     numeric;
  v_lines         jsonb;
BEGIN
  SELECT r.people_group_id INTO v_group_id
  FROM public._pp_resolve_proxy_customer_member(p_tenant_id) r
  LIMIT 1;

  IF v_group_id IS NULL THEN
    RAISE EXCEPTION 'Proxy customer membership required' USING ERRCODE = '42501';
  END IF;

  SELECT b.* INTO v_bill
  FROM money_kernel.bills b
  WHERE b.id = p_bill_id
    AND b.tenant_id = p_tenant_id
    AND b.status <> 'voided'
    AND b.kind IN ('proxy_purchase_ar', 'proxy_purchase_ar_cargo')
    AND (
      nullif(b.meta->>'pp_customer_group_id', '')::bigint = v_group_id
      OR EXISTS (
        SELECT 1
        FROM public.pp_people_group cg
        WHERE cg.tenant_id = b.tenant_id
          AND cg.type = 'customer'
          AND cg.deleted_at IS NULL
          AND cg.id = v_group_id
          AND cg.profile_id = b.counterparty_profile_id
      )
    );

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: proxy purchase bill %', p_bill_id USING ERRCODE = 'P0002';
  END IF;

  v_meta := COALESCE(v_bill.meta, '{}'::jsonb);

  IF v_bill.kind = 'proxy_purchase_ar_cargo' THEN
    SELECT COALESCE(
      jsonb_agg(
        jsonb_build_object(
          'id', bl.id,
          'purchase_request_id', 0,
          'pp_customer_group_id', v_group_id,
          'url', '',
          'product_name', COALESCE(nullif(btrim(bl.description), ''), 'Cargo Charge'),
          'description', bl.description,
          'image_url', NULL,
          'unit_price', bl.unit_price,
          'currency_code', upper(COALESCE(v_bill.currency_code, 'BDT')),
          'status', 'done',
          'placement_status', 'delivered',
          'needed_qty', bl.quantity,
          'placed_qty', bl.quantity,
          'local_warehouse_qty', 0,
          'delivered_qty', 0,
          'cancelled_qty', 0,
          'billed_qty', bl.quantity,
          'created_at', bl.created_at,
          'updated_at', bl.updated_at
        )
        ORDER BY bl.id ASC
      ),
      '[]'::jsonb
    )
    INTO v_lines
    FROM money_kernel.bill_lines bl
    WHERE bl.tenant_id = p_tenant_id
      AND bl.bill_id = p_bill_id;
  ELSE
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
    SELECT COALESCE(
      jsonb_agg(
        jsonb_build_object(
          'id', l.id,
          'purchase_request_id', l.purchase_request_id,
          'pp_customer_group_id', l.pp_customer_group_id,
          'url', l.url,
          'product_name', l.product_name,
          'description', l.description,
          'image_url', l.image_url,
          'unit_price', l.unit_price,
          'currency_code', l.currency_code,
          'status', l.status,
          'placement_status', l.placement_status,
          'needed_qty', l.needed_qty,
          'placed_qty', l.placed_qty,
          'local_warehouse_qty', l.local_warehouse_qty,
          'delivered_qty', l.delivered_qty,
          'cancelled_qty', l.cancelled_qty,
          'billed_qty', bol.billed_qty,
          'created_at', l.created_at,
          'updated_at', l.updated_at
        )
        ORDER BY l.id ASC
      ),
      '[]'::jsonb
    )
    INTO v_lines
    FROM bill_order_lines bol
    INNER JOIN public.pp_order_lines l
      ON l.id = bol.order_line_id
      AND l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL;
  END IF;

  v_txn_ccy := COALESCE(
    nullif(upper(btrim(v_meta->>'txn_currency_code')), ''),
    nullif(upper(btrim(v_lines->0->>'currency_code')), ''),
    upper(COALESCE(v_bill.currency_code, 'BDT'))
  );

  v_rate := COALESCE(
    nullif(v_meta->>'books_exchange_rate', '')::numeric,
    CASE WHEN v_txn_ccy = 'BDT' THEN 1 ELSE 1 END
  );
  v_shipping_fee := COALESCE(nullif(v_meta->>'shipping_fee', '')::numeric, 0);
  v_tax_fee := COALESCE(nullif(v_meta->>'tax_fee', '')::numeric, 0);
  v_other_fee := COALESCE(nullif(v_meta->>'other_fee', '')::numeric, 0);

  RETURN jsonb_build_object(
    'bill', jsonb_build_object(
      'bill_id', v_bill.id,
      'kind', v_bill.kind,
      'invoice_no', v_bill.invoice_no,
      'status', v_bill.status,
      'currency_code', upper(COALESCE(v_bill.currency_code, 'BDT')),
      'note', v_bill.note,
      'invoice_date', v_bill.invoice_date,
      'due_date', v_bill.due_date,
      'total_amount', v_bill.total_amount,
      'paid_amount', v_bill.paid_amount,
      'due_amount', v_bill.due_amount,
      'profit_pct', nullif(v_meta->>'profit_pct', '')::numeric,
      'books_exchange_rate', v_rate,
      'txn_currency_code', v_txn_ccy,
      'apply_profit_on_fees', COALESCE((v_meta->>'apply_profit_on_fees')::boolean, false),
      'shipping_fee', v_shipping_fee,
      'tax_fee', v_tax_fee,
      'other_fee', v_other_fee,
      'pp_store_host', v_meta->>'pp_store_host',
      'pp_origin_order_number', v_meta->>'pp_origin_order_number'
    ),
    'lines', COALESCE(v_lines, '[]'::jsonb)
  );
END;
$$;

ALTER FUNCTION "public"."get_pp_ar_bill_for_customer_print"(bigint, bigint) OWNER TO "postgres";

GRANT ALL ON FUNCTION "public"."get_pp_ar_bill_for_customer_print"(bigint, bigint) TO "anon", "authenticated", "service_role";
