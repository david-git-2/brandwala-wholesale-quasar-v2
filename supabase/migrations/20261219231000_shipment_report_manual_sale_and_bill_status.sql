-- Include written_off sales bills (net of written_off_amount) in get_tenant_shipment_report_detail.

-- Shipment report detail: vendor credit notes, net P&L, ap books BDT total, shipment no fallback
CREATE OR REPLACE FUNCTION public.get_tenant_shipment_report_detail (
  p_tenant_id   bigint,
  p_shipment_id bigint
)
  RETURNS jsonb
  LANGUAGE plpgsql
  STABLE
  SECURITY DEFINER
  SET search_path TO 'public', 'money_kernel'
  AS $function$
DECLARE
  v_books_id bigint;
  v_profit jsonb;
  v_pnl jsonb;
  v_header jsonb;
  v_ap_bills jsonb;
  v_ap_totals jsonb;
  v_customer_bills jsonb;
  v_customer_revenue numeric(18,4) := 0;
  v_fx jsonb;
  v_exchange_rates jsonb;
  v_qty_summary jsonb;
  v_cost_buckets jsonb;
  v_sell_lines jsonb;
  v_profit_matrix jsonb;
  v_unpaid_customers jsonb;
  v_total_sell numeric(18,4) := 0;
  v_total_cost_bdt numeric(18,4) := 0;
  v_receive_loss_bdt numeric(18,4) := 0;
  v_unpaid_total_bdt numeric(18,4) := 0;
  v_vendor_credit_notes jsonb;
  v_vendor_credit_bdt numeric(18,4) := 0;
  v_ap_books_total_bdt numeric(18,4) := 0;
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

  IF NOT EXISTS (
    SELECT 1
    FROM public.global_shipments s
    WHERE s.id = p_shipment_id
      AND s.tenant_id = v_books_id
  ) THEN
    RAISE EXCEPTION 'shipment not found';
  END IF;

  SELECT jsonb_build_object(
    'shipment_id', s.id,
    'shipment_name', s.name,
    'shipment_no', coalesce(
      CASE
        WHEN s.tenant_shipment_id IS NOT NULL THEN
          public.format_assigned_document_number(v_books_id, 'shipment', s.tenant_shipment_id::bigint, s.created_at)
      END,
      public.format_assigned_document_number(v_books_id, 'shipment', s.id::bigint, s.created_at)
    ),
    'tenant_shipment_id', s.tenant_shipment_id,
    'shipment_status', s.status,
    'shipment_type', s.type,
    'vendor_id', s.vendor_id,
    'vendor_name', v.name,
    'created_at', s.created_at,
    'received_date', s.received_date
  )
  INTO v_header
  FROM public.global_shipments s
  LEFT JOIN public.vendors v ON v.id = s.vendor_id
  WHERE s.id = p_shipment_id;

  v_profit := public.get_tenant_shipment_profit_report(
    p_tenant_id,
    p_shipment_id,
    null,
    null,
    null,
    1,
    1
  );
  v_pnl := coalesce(v_profit->'shipments'->0, 'null'::jsonb);

  v_fx := public._global_shipment_landed_fx_inputs(p_shipment_id);
  v_exchange_rates := jsonb_build_object(
    'product_rate', coalesce((v_fx ->> 'product_conversion_rate')::numeric, 1),
    'freight_rate', coalesce((v_fx ->> 'cargo_conversion_rate')::numeric, 1),
    'blended_rate', coalesce((v_fx ->> 'transaction_rate')::numeric, 1),
    'cargo_foreign_per_kg', nullif((v_fx ->> 'cargo_rate')::numeric, 0),
    'material_payment_count', coalesce((v_fx -> 'material' ->> 'payment_count')::integer, 0),
    'freight_payment_count', coalesce((v_fx -> 'freight' ->> 'payment_count')::integer, 0)
  );

  WITH ap_src AS (
    SELECT
      b.id,
      b.invoice_no,
      b.status,
      b.due_amount,
      b.currency_code,
      b.meta,
      b.source_key,
      b.total_amount,
      coalesce(
        nullif(btrim(b.meta->>'ap_kind'), ''),
        nullif(split_part(coalesce(b.source_key, ''), ':', 1), '')
      ) AS ap_kind
    FROM money_kernel.bills b
    WHERE b.tenant_id = v_books_id
      AND b.status <> 'voided'
      AND b.kind = 'shipment_cost_ap'
      AND (
        (b.source_type = 'shipment_cost' AND b.source_id = p_shipment_id::text)
        OR (b.meta->>'shipment_id')::bigint = p_shipment_id
      )
  ),
  ap_kind_totals AS (
    SELECT
      ap_kind,
      coalesce(sum(total_amount), 0)::numeric(18, 4) AS kind_txn_total
    FROM ap_src
    GROUP BY ap_kind
  ),
  ap_enriched AS (
    SELECT
      s.*,
      CASE
        WHEN s.ap_kind = 'material'
          AND coalesce((v_fx -> 'material' ->> 'payment_count')::int, 0) > 0
          THEN round(
            coalesce((v_fx -> 'material' ->> 'bdt_paid')::numeric(18, 4), s.total_amount)
            * (s.total_amount / nullif(kt.kind_txn_total, 0)),
            4
          )
        WHEN s.ap_kind = 'freight'
          AND coalesce((v_fx -> 'freight' ->> 'payment_count')::int, 0) > 0
          THEN round(
            coalesce((v_fx -> 'freight' ->> 'bdt_paid')::numeric(18, 4), s.total_amount)
            * (s.total_amount / nullif(kt.kind_txn_total, 0)),
            4
          )
        ELSE s.total_amount
      END AS bdt_amount
    FROM ap_src s
    LEFT JOIN ap_kind_totals kt ON kt.ap_kind = s.ap_kind
  )
  SELECT coalesce(
    jsonb_agg(
      jsonb_build_object(
        'id', e.id,
        'invoice_no', e.invoice_no,
        'ap_kind', e.ap_kind,
        'invoice_status', e.status,
        'payment_status', public._desk_kernel_status_payment(e.status, e.due_amount),
        'currency_code', e.currency_code,
        'txn_currency_code', coalesce(nullif(btrim(e.meta->>'txn_currency_code'), ''), e.currency_code),
        'txn_total_amount', coalesce((e.meta->>'txn_total_amount')::numeric(18, 4), e.total_amount),
        'books_exchange_rate', (e.meta->>'books_exchange_rate')::numeric(18, 4),
        'total_amount', e.total_amount,
        'bdt_amount', e.bdt_amount,
        'due_amount', e.due_amount,
        'open_books', coalesce((public._desk_kernel_net_balances_json(e.id)->>'open_books')::numeric, e.due_amount)
      )
      ORDER BY e.id
    ),
    '[]'::jsonb
  )
  INTO v_ap_bills
  FROM ap_enriched e;

  SELECT coalesce(sum((elem ->> 'bdt_amount')::numeric(18,4)), 0)
  INTO v_ap_books_total_bdt
  FROM jsonb_array_elements(coalesce(v_ap_bills, '[]'::jsonb)) AS elem;

  WITH shipment_ap_ids AS (
    SELECT b.id
    FROM money_kernel.bills b
    WHERE b.tenant_id = v_books_id
      AND b.status <> 'voided'
      AND b.kind = 'shipment_cost_ap'
      AND (
        (b.source_type = 'shipment_cost' AND b.source_id = p_shipment_id::text)
        OR (b.meta->>'shipment_id')::bigint = p_shipment_id
      )
  ),
  cn_src AS (
    SELECT cn.*
    FROM money_kernel.bills cn
    WHERE cn.tenant_id = v_books_id
      AND cn.status <> 'voided'
      AND cn.kind = 'credit_note'
      AND (
        cn.parent_bill_id IN (SELECT id FROM shipment_ap_ids)
        OR (cn.meta->>'shipment_id')::bigint = p_shipment_id
      )
  ),
  cn_enriched AS (
    SELECT
      cn.id,
      cn.invoice_no,
      cn.parent_bill_id,
      pb.invoice_no AS parent_invoice_no,
      cn.total_amount AS txn_amount,
      coalesce(nullif(btrim(cn.currency_code), ''), 'BDT') AS txn_currency_code,
      cn.status,
      cn.due_amount,
      coalesce(nullif(btrim(cn.meta->>'reason'), ''), cn.meta->>'note') AS reason,
      coalesce(
        (
          SELECT sum(
            CASE
              WHEN p.books_rate > 1.0001 AND p.books_amount > 0
                THEN p.books_amount
              WHEN upper(coalesce(p.currency_code, '')) <> 'BDT'
                AND coalesce((v_fx ->> 'product_conversion_rate')::numeric, 0) > 1.0001
                THEN round(cn.total_amount * (v_fx ->> 'product_conversion_rate')::numeric, 4)
              ELSE coalesce(p.books_amount, cn.total_amount)
            END
          )::numeric(18,4)
          FROM money_kernel.pays p
          WHERE p.tenant_id = v_books_id
            AND p.status = 'posted'
            AND (
              (p.refs->>'credit_note_id')::bigint = cn.id
              OR EXISTS (
                SELECT 1
                FROM money_kernel.bill_settlements bs
                WHERE bs.bill_id = cn.id
                  AND bs.pays_id = p.id
              )
            )
        ),
        CASE
          WHEN upper(coalesce(nullif(btrim(cn.currency_code), ''), 'BDT')) <> 'BDT'
            AND coalesce((v_fx ->> 'product_conversion_rate')::numeric, 0) > 1.0001
            THEN round(cn.total_amount * (v_fx ->> 'product_conversion_rate')::numeric, 4)
          ELSE cn.total_amount
        END
      ) AS bdt_credit,
      (
        SELECT coalesce(
          jsonb_agg(
            jsonb_build_object(
              'description', bl.description,
              'quantity', bl.quantity,
              'line_total', bl.line_total
            )
            ORDER BY bl.line_no, bl.id
          ),
          '[]'::jsonb
        )
        FROM money_kernel.bill_lines bl
        WHERE bl.bill_id = cn.id
      ) AS lines
    FROM cn_src cn
    LEFT JOIN money_kernel.bills pb ON pb.id = cn.parent_bill_id
  )
  SELECT
    coalesce(
      jsonb_agg(
        jsonb_build_object(
          'id', e.id,
          'invoice_no', e.invoice_no,
          'parent_bill_id', e.parent_bill_id,
          'parent_invoice_no', e.parent_invoice_no,
          'txn_amount', e.txn_amount,
          'txn_currency_code', e.txn_currency_code,
          'bdt_credit', e.bdt_credit,
          'invoice_status', e.status,
          'payment_status', public._desk_kernel_status_payment(e.status, e.due_amount),
          'reason', e.reason,
          'lines', e.lines
        )
        ORDER BY e.id
      ),
      '[]'::jsonb
    ),
    coalesce(sum(e.bdt_credit), 0)
  INTO v_vendor_credit_notes, v_vendor_credit_bdt
  FROM cn_enriched e;

  SELECT coalesce(
    jsonb_agg(
      jsonb_build_object(
        'currency_code', g.currency_code,
        'bill_count', g.bill_count,
        'txn_total_amount', g.txn_total_amount,
        'books_total_amount', g.books_total_amount
      )
      ORDER BY g.currency_code
    ),
    '[]'::jsonb
  )
  INTO v_ap_totals
  FROM (
    SELECT
      coalesce(
        nullif(btrim(b.meta->>'txn_currency_code'), ''),
        nullif(btrim(b.currency_code), ''),
        'BDT'
      ) AS currency_code,
      count(*)::int AS bill_count,
      coalesce(sum(coalesce((b.meta->>'txn_total_amount')::numeric(18, 4), b.total_amount)), 0)::numeric(18,4) AS txn_total_amount,
      coalesce(sum(b.total_amount), 0)::numeric(18,4) AS books_total_amount
    FROM money_kernel.bills b
    WHERE b.tenant_id = v_books_id
      AND b.status <> 'voided'
      AND b.kind = 'shipment_cost_ap'
      AND (
        (b.source_type = 'shipment_cost' AND b.source_id = p_shipment_id::text)
        OR (b.meta->>'shipment_id')::bigint = p_shipment_id
      )
    GROUP BY 1
  ) g;

  WITH bill_attr AS (
    SELECT
      b.id AS bill_id,
      b.invoice_no,
      b.invoice_date,
      b.status AS bill_status,
      public._desk_kernel_kind_invoice_type(b.kind) AS invoice_type,
      nullif(btrim(b.meta->>'delivery_kind'), '') AS delivery_kind,
      b.currency_code,
      b.from_profile_id AS profile_id,
      coalesce(nullif(btrim(b.meta->>'external_from_description'), ''), p.name, 'Customer') AS customer_name,
      coalesce(sum(
        bl.line_total
        - CASE
          WHEN b.kind = 'sales_invoice_dropship' THEN 0.00
          ELSE coalesce(b.written_off_amount, 0.00)
            * (bl.line_total / nullif(b.total_amount, 0.00))
        END
      ), 0)::numeric(18,4) AS attributed_revenue_bdt,
      coalesce(sum(bl.quantity), 0)::int AS attributed_qty
    FROM money_kernel.bill_lines bl
    JOIN money_kernel.bills b ON b.id = bl.bill_id
    LEFT JOIN public.global_stocks gs ON gs.id = bl.global_stock_id
    JOIN public.global_shipment_items gsi
      ON gsi.shipment_id = p_shipment_id
     AND gsi.id = coalesce(
       bl.shipment_item_id,
       nullif(bl.meta->'shipment_ref'->>'shipment_item_id', '')::bigint,
       gs.shipment_item_id,
       (
         SELECT gsi_fb.id
         FROM public.global_shipment_items gsi_fb
         WHERE gsi_fb.shipment_id = p_shipment_id
           AND gsi_fb.product_id IS NOT NULL
           AND gsi_fb.product_id = bl.product_id
         ORDER BY gsi_fb.id
         LIMIT 1
       )
     )
    LEFT JOIN public.profiles p ON p.id = b.from_profile_id
    WHERE gsi.shipment_id = p_shipment_id
      AND b.tenant_id = v_books_id
      AND b.status IN ('draft', 'issued', 'partial', 'paid', 'written_off')
      AND b.kind IN (
        'sales_invoice_wholesale',
        'sales_invoice_retail',
        'sales_invoice_dropship',
        'manual_warehouse_sale'
      )
    GROUP BY
      b.id, b.invoice_no, b.invoice_date, b.status, b.kind, b.meta->>'delivery_kind', b.meta->>'external_from_description', b.currency_code, b.from_profile_id, p.name
    HAVING coalesce(sum(bl.quantity), 0) > 0
  )
  SELECT
    coalesce(
      jsonb_agg(
        jsonb_build_object(
          'id', bill_attr.bill_id,
          'invoice_no', bill_attr.invoice_no,
          'invoice_date', bill_attr.invoice_date,
          'bill_status', bill_attr.bill_status,
          'invoice_type', bill_attr.invoice_type,
          'delivery_kind', bill_attr.delivery_kind,
          'currency_code', bill_attr.currency_code,
          'profile_id', bill_attr.profile_id,
          'customer_name', bill_attr.customer_name,
          'attributed_revenue_bdt', bill_attr.attributed_revenue_bdt,
          'attributed_qty', bill_attr.attributed_qty
        )
        ORDER BY bill_attr.invoice_date DESC, bill_attr.bill_id DESC
      ),
      '[]'::jsonb
    ),
    coalesce(sum(bill_attr.attributed_revenue_bdt), 0)
  INTO v_customer_bills, v_customer_revenue
  FROM bill_attr;

  SELECT
    coalesce(sum(coalesce(oc.lost_qty, 0) * coalesce(gsi.landed_cost_bdt, 0)), 0)::numeric(18,4)
  INTO v_receive_loss_bdt
  FROM public.global_shipment_items gsi
  LEFT JOIN LATERAL (
    SELECT
      coalesce(sum(o.quantity) FILTER (
        WHERE o.reason IN (
          'missing'::public.global_shipment_outcome_reason,
          'damaged'::public.global_shipment_outcome_reason
        )
      ), 0)::int AS lost_qty
    FROM public.global_shipment_item_outcomes o
    WHERE o.shipment_item_id = gsi.id
  ) oc ON true
  WHERE gsi.shipment_id = p_shipment_id;

  SELECT jsonb_build_object(
    'should_arrive', coalesce(sum(gsi.ordered_quantity), 0)::int,
    'arrived', coalesce(
      sum(
        coalesce(
          oc.go_to_stock,
          greatest(gsi.ordered_quantity - coalesce(oc.lost_qty, 0), 0)
        )
      ),
      0
    )::int,
    'loss_at_shipment', coalesce(sum(coalesce(oc.lost_qty, 0)), 0)::int,
    'warehouse_stalled', coalesce((v_pnl ->> 'held_stock_qty')::int, 0),
    'warehouse_remaining', coalesce((v_pnl ->> 'sellable_stock_qty')::int, 0),
    'sold', coalesce((v_pnl ->> 'net_sold_quantity')::int, 0),
    'warehouse_value_bdt', coalesce((
      SELECT sum(gs.quantity * coalesce(gsi.landed_cost_bdt, 0))::numeric(18, 4)
      FROM public.global_shipment_items gsi
      JOIN public.global_stocks gs ON gs.shipment_item_id = gsi.id
      WHERE gsi.shipment_id = p_shipment_id
        AND gs.availability IN ('sellable', 'held')
    ), 0)
  )
  INTO v_qty_summary
  FROM public.global_shipment_items gsi
  LEFT JOIN LATERAL (
    SELECT
      coalesce(sum(o.quantity) FILTER (
        WHERE o.kind = 'sellable'::public.global_shipment_outcome_kind
          AND o.reason NOT IN (
            'ordered'::public.global_shipment_outcome_reason,
            'vendor_discount'::public.global_shipment_outcome_reason
          )
      ), 0)::int AS go_to_stock,
      coalesce(sum(o.quantity) FILTER (
        WHERE o.reason IN (
          'missing'::public.global_shipment_outcome_reason,
          'damaged'::public.global_shipment_outcome_reason
        )
      ), 0)::int AS lost_qty
    FROM public.global_shipment_item_outcomes o
    WHERE o.shipment_item_id = gsi.id
  ) oc ON true
  WHERE gsi.shipment_id = p_shipment_id;

  WITH shipment_ap AS (
    SELECT
      b.total_amount,
      coalesce((b.meta->>'txn_total_amount')::numeric(18, 4), b.total_amount) AS txn_total,
      coalesce(
        nullif(btrim(b.meta->>'txn_currency_code'), ''),
        nullif(btrim(b.currency_code), ''),
        'BDT'
      ) AS txn_ccy,
      coalesce(
        nullif(btrim(b.meta->>'ap_kind'), ''),
        nullif(split_part(coalesce(b.source_key, ''), ':', 1), ''),
        'other'
      ) AS ap_kind
    FROM money_kernel.bills b
    WHERE b.tenant_id = v_books_id
      AND b.status <> 'voided'
      AND b.kind = 'shipment_cost_ap'
      AND (
        (b.source_type = 'shipment_cost' AND b.source_id = p_shipment_id::text)
        OR (b.meta->>'shipment_id')::bigint = p_shipment_id
      )
  ),
  kind_bdt AS (
    SELECT ap_kind, coalesce(sum(total_amount), 0)::numeric(18,4) AS bdt_amount
    FROM shipment_ap
    GROUP BY ap_kind
  ),
  kind_foreign AS (
    SELECT
      ap_kind,
      txn_ccy AS currency_code,
      coalesce(sum(txn_total), 0)::numeric(18,4) AS amount
    FROM shipment_ap
    WHERE upper(txn_ccy) <> 'BDT'
    GROUP BY ap_kind, txn_ccy
  ),
  legs AS (
    SELECT
      ap_kind,
      coalesce(
        jsonb_agg(
          jsonb_build_object('currency_code', currency_code, 'amount', amount)
          ORDER BY currency_code
        ),
        '[]'::jsonb
      ) AS foreign_legs
    FROM kind_foreign
    GROUP BY ap_kind
  ),
  dominant_foreign AS (
    SELECT DISTINCT ON (ap_kind)
      ap_kind,
      currency_code AS foreign_currency,
      amount AS foreign_amount
    FROM kind_foreign
    ORDER BY ap_kind, amount DESC, currency_code
  )
  SELECT coalesce(
    jsonb_agg(
      jsonb_build_object(
        'ap_kind', k.ap_kind,
        'label', CASE k.ap_kind
          WHEN 'material' THEN 'Goods'
          WHEN 'freight' THEN 'Flight'
          WHEN 'customs' THEN 'Customs'
          WHEN 'handling' THEN 'Handling'
          WHEN 'finance' THEN 'Finance'
          WHEN 'vendor' THEN 'Vendor'
          WHEN 'cargo' THEN 'Cargo'
          WHEN 'local' THEN 'Local'
          WHEN 'other' THEN 'Other'
          ELSE initcap(replace(k.ap_kind, '_', ' '))
        END,
        'bdt_amount', CASE
          WHEN k.ap_kind = 'material'
            AND coalesce((v_fx -> 'material' ->> 'payment_count')::int, 0) > 0
            THEN coalesce((v_fx -> 'material' ->> 'bdt_paid')::numeric(18,4), k.bdt_amount)
          WHEN k.ap_kind = 'freight'
            AND coalesce((v_fx -> 'freight' ->> 'payment_count')::int, 0) > 0
            THEN coalesce((v_fx -> 'freight' ->> 'bdt_paid')::numeric(18,4), k.bdt_amount)
          ELSE k.bdt_amount
        END,
        'foreign_legs', CASE
          WHEN k.ap_kind = 'material'
            AND coalesce((v_fx -> 'material' ->> 'payment_count')::int, 0) > 0
            AND coalesce((v_fx -> 'material' ->> 'foreign_paid')::numeric, 0) > 0
            THEN jsonb_build_array(
              jsonb_build_object(
                'currency_code', coalesce(df.foreign_currency, 'GBP'),
                'amount', (v_fx -> 'material' ->> 'foreign_paid')::numeric(18,4)
              )
            )
          WHEN k.ap_kind = 'freight'
            AND coalesce((v_fx -> 'freight' ->> 'payment_count')::int, 0) > 0
            AND coalesce((v_fx -> 'freight' ->> 'foreign_paid')::numeric, 0) > 0
            THEN jsonb_build_array(
              jsonb_build_object(
                'currency_code', coalesce(df.foreign_currency, 'GBP'),
                'amount', (v_fx -> 'freight' ->> 'foreign_paid')::numeric(18,4)
              )
            )
          ELSE coalesce(l.foreign_legs, '[]'::jsonb)
        END,
        'foreign_amount', CASE
          WHEN k.ap_kind = 'material'
            AND coalesce((v_fx -> 'material' ->> 'payment_count')::int, 0) > 0
            AND coalesce((v_fx -> 'material' ->> 'foreign_paid')::numeric, 0) > 0
            THEN (v_fx -> 'material' ->> 'foreign_paid')::numeric(18,4)
          WHEN k.ap_kind = 'freight'
            AND coalesce((v_fx -> 'freight' ->> 'payment_count')::int, 0) > 0
            AND coalesce((v_fx -> 'freight' ->> 'foreign_paid')::numeric, 0) > 0
            THEN (v_fx -> 'freight' ->> 'foreign_paid')::numeric(18,4)
          ELSE df.foreign_amount
        END,
        'foreign_currency', CASE
          WHEN k.ap_kind = 'material'
            AND coalesce((v_fx -> 'material' ->> 'payment_count')::int, 0) > 0
            AND coalesce((v_fx -> 'material' ->> 'foreign_paid')::numeric, 0) > 0
            THEN coalesce(df.foreign_currency, 'GBP')
          WHEN k.ap_kind = 'freight'
            AND coalesce((v_fx -> 'freight' ->> 'payment_count')::int, 0) > 0
            AND coalesce((v_fx -> 'freight' ->> 'foreign_paid')::numeric, 0) > 0
            THEN coalesce(df.foreign_currency, 'GBP')
          ELSE df.foreign_currency
        END
      )
      ORDER BY
        CASE k.ap_kind
          WHEN 'material' THEN 1
          WHEN 'freight' THEN 2
          WHEN 'customs' THEN 3
          WHEN 'handling' THEN 4
          WHEN 'finance' THEN 5
          ELSE 10
        END,
        k.ap_kind
    ),
    '[]'::jsonb
  )
  INTO v_cost_buckets
  FROM kind_bdt k
  LEFT JOIN legs l ON l.ap_kind = k.ap_kind
  LEFT JOIN dominant_foreign df ON df.ap_kind = k.ap_kind;

  WITH line_attr AS (
    SELECT
      b.id AS bill_id,
      b.invoice_no,
      bl.id AS invoice_item_id,
      coalesce(nullif(btrim(gsi.name), ''), nullif(btrim(bl.description), ''), 'Item') AS product_name,
      greatest(bl.quantity, 0)::int AS qty,
      (
        bl.line_total
        - CASE
          WHEN b.kind = 'sales_invoice_dropship' THEN 0.00
          ELSE coalesce(b.written_off_amount, 0.00)
            * (bl.line_total / nullif(b.total_amount, 0.00))
        END
      )::numeric(18,4) AS amount_bdt
    FROM money_kernel.bill_lines bl
    JOIN money_kernel.bills b ON b.id = bl.bill_id
    LEFT JOIN public.global_stocks gs ON gs.id = bl.global_stock_id
    JOIN public.global_shipment_items gsi
      ON gsi.shipment_id = p_shipment_id
     AND gsi.id = coalesce(
       bl.shipment_item_id,
       nullif(bl.meta->'shipment_ref'->>'shipment_item_id', '')::bigint,
       gs.shipment_item_id,
       (
         SELECT gsi_fb.id
         FROM public.global_shipment_items gsi_fb
         WHERE gsi_fb.shipment_id = p_shipment_id
           AND gsi_fb.product_id IS NOT NULL
           AND gsi_fb.product_id = bl.product_id
         ORDER BY gsi_fb.id
         LIMIT 1
       )
     )
    WHERE gsi.shipment_id = p_shipment_id
      AND b.tenant_id = v_books_id
      AND b.status IN ('draft', 'issued', 'partial', 'paid', 'written_off')
      AND b.kind IN (
        'sales_invoice_wholesale',
        'sales_invoice_retail',
        'sales_invoice_dropship',
        'manual_warehouse_sale'
      )
  )
  SELECT
    coalesce(
      jsonb_agg(
        jsonb_build_object(
          'bill_id', line_attr.bill_id,
          'invoice_no', line_attr.invoice_no,
          'invoice_item_id', line_attr.invoice_item_id,
          'product_name', line_attr.product_name,
          'qty', line_attr.qty,
          'amount_bdt', line_attr.amount_bdt
        )
        ORDER BY line_attr.invoice_no, line_attr.invoice_item_id
      ),
      '[]'::jsonb
    ),
    coalesce(sum(line_attr.amount_bdt), 0)
  INTO v_sell_lines, v_total_sell
  FROM line_attr
  WHERE line_attr.qty > 0;

  WITH shipment_sale_bills AS (
    SELECT DISTINCT ON (b.id)
      b.id AS bill_id,
      b.invoice_no,
      coalesce(p.name, 'Customer') AS customer_name,
      public._desk_kernel_status_payment(b.status, b.due_amount) AS payment_status,
      coalesce(
        (public._desk_kernel_net_balances_json(b.id) ->> 'open_books')::numeric(18,4),
        b.due_amount,
        0
      ) AS open_bdt
    FROM money_kernel.bill_lines bl
    JOIN money_kernel.bills b ON b.id = bl.bill_id
    LEFT JOIN public.global_stocks gs ON gs.id = bl.global_stock_id
    JOIN public.global_shipment_items gsi
      ON gsi.shipment_id = p_shipment_id
     AND gsi.id = coalesce(
       bl.shipment_item_id,
       nullif(bl.meta->'shipment_ref'->>'shipment_item_id', '')::bigint,
       gs.shipment_item_id,
       (
         SELECT gsi_fb.id
         FROM public.global_shipment_items gsi_fb
         WHERE gsi_fb.shipment_id = p_shipment_id
           AND gsi_fb.product_id IS NOT NULL
           AND gsi_fb.product_id = bl.product_id
         ORDER BY gsi_fb.id
         LIMIT 1
       )
     )
    LEFT JOIN public.profiles p ON p.id = b.from_profile_id
    WHERE gsi.shipment_id = p_shipment_id
      AND b.tenant_id = v_books_id
      AND b.status IN ('draft', 'issued', 'partial', 'paid', 'written_off')
      AND b.kind IN (
        'sales_invoice_wholesale',
        'sales_invoice_retail',
        'sales_invoice_dropship',
        'manual_warehouse_sale'
      )
      AND bl.quantity > 0
    ORDER BY b.id, b.invoice_no
  )
  SELECT
    coalesce(
      jsonb_agg(
        jsonb_build_object(
          'bill_id', shipment_sale_bills.bill_id,
          'invoice_no', shipment_sale_bills.invoice_no,
          'customer_name', shipment_sale_bills.customer_name,
          'payment_status', shipment_sale_bills.payment_status,
          'open_bdt', shipment_sale_bills.open_bdt
        )
        ORDER BY shipment_sale_bills.invoice_no
      ),
      '[]'::jsonb
    ),
    coalesce(sum(shipment_sale_bills.open_bdt) FILTER (WHERE shipment_sale_bills.open_bdt > 0.009), 0)
  INTO v_unpaid_customers, v_unpaid_total_bdt
  FROM shipment_sale_bills
  WHERE shipment_sale_bills.open_bdt > 0.009;

  SELECT coalesce(sum((elem ->> 'bdt_amount')::numeric(18,4)), 0)
  INTO v_total_cost_bdt
  FROM jsonb_array_elements(coalesce(v_cost_buckets, '[]'::jsonb)) AS elem;

  WITH shipment_ap AS (
    SELECT
      coalesce(
        nullif(btrim(b.meta->>'txn_currency_code'), ''),
        nullif(btrim(b.currency_code), ''),
        'BDT'
      ) AS txn_ccy,
      coalesce((b.meta->>'txn_total_amount')::numeric(18, 4), b.total_amount) AS txn_total
    FROM money_kernel.bills b
    WHERE b.tenant_id = v_books_id
      AND b.status <> 'voided'
      AND b.kind = 'shipment_cost_ap'
      AND (
        (b.source_type = 'shipment_cost' AND b.source_id = p_shipment_id::text)
        OR (b.meta->>'shipment_id')::bigint = p_shipment_id
      )
  ),
  by_ccy AS (
    SELECT
      txn_ccy AS currency_code,
      coalesce(sum(txn_total), 0)::numeric(18,4) AS amount
    FROM shipment_ap
    WHERE upper(txn_ccy) <> 'BDT'
    GROUP BY txn_ccy
  )
  SELECT jsonb_build_object(
    'total_cost_bdt', coalesce(v_total_cost_bdt, 0),
    'total_cost_by_currency', coalesce(
      (SELECT jsonb_agg(
        jsonb_build_object('currency_code', currency_code, 'amount', amount)
        ORDER BY currency_code
      ) FROM by_ccy),
      '[]'::jsonb
    ),
    'total_sell_bdt', coalesce(v_total_sell, 0),
    'receive_loss_bdt', coalesce(v_receive_loss_bdt, 0),
    'unpaid_total_bdt', coalesce(v_unpaid_total_bdt, 0),
    'profit_loss_bdt', coalesce(v_total_sell, 0) - coalesce(v_total_cost_bdt, 0),
    'profit_loss_pct', CASE
      WHEN coalesce(v_total_sell, 0) > 0
      THEN round(
        ((coalesce(v_total_sell, 0) - coalesce(v_total_cost_bdt, 0)) / v_total_sell * 100)::numeric,
        2
      )
      ELSE 0::numeric
    END,
    'vendor_credit_bdt', coalesce(v_vendor_credit_bdt, 0),
    'vendor_credit_count', coalesce(jsonb_array_length(coalesce(v_vendor_credit_notes, '[]'::jsonb)), 0),
    'net_cost_bdt', greatest(coalesce(v_total_cost_bdt, 0) - coalesce(v_vendor_credit_bdt, 0), 0),
    'net_profit_loss_bdt', coalesce(v_total_sell, 0) - greatest(coalesce(v_total_cost_bdt, 0) - coalesce(v_vendor_credit_bdt, 0), 0),
    'net_profit_loss_pct', CASE
      WHEN coalesce(v_total_sell, 0) > 0
      THEN round(
        (
          (coalesce(v_total_sell, 0) - greatest(coalesce(v_total_cost_bdt, 0) - coalesce(v_vendor_credit_bdt, 0), 0))
          / v_total_sell * 100
        )::numeric,
        2
      )
      ELSE 0::numeric
    END
  )
  INTO v_profit_matrix;

  RETURN jsonb_build_object(
    'header', coalesce(v_header, '{}'::jsonb),
    'pnl', v_pnl,
    'ap_bills', coalesce(v_ap_bills, '[]'::jsonb),
    'ap_totals_by_currency', coalesce(v_ap_totals, '[]'::jsonb),
    'customer_bills', coalesce(v_customer_bills, '[]'::jsonb),
    'customer_attributed_revenue_bdt', coalesce(v_customer_revenue, 0),
    'exchange_rates', coalesce(v_exchange_rates, '{}'::jsonb),
    'qty_summary', coalesce(v_qty_summary, '{}'::jsonb),
    'cost_buckets', coalesce(v_cost_buckets, '[]'::jsonb),
    'sell_lines', coalesce(v_sell_lines, '[]'::jsonb),
    'profit_matrix', coalesce(v_profit_matrix, '{}'::jsonb),
    'unpaid_customers', coalesce(v_unpaid_customers, '[]'::jsonb),
    'vendor_credit_notes', coalesce(v_vendor_credit_notes, '[]'::jsonb),
    'ap_books_total_bdt', coalesce(v_ap_books_total_bdt, 0)
  );
END;
$function$;

COMMENT ON FUNCTION public.get_tenant_shipment_report_detail(bigint, bigint) IS 'Read-only shipment admin report: qty, cost buckets, sell lines, gross/net profit matrix, vendor credit notes, AP bills, FX.';

GRANT ALL ON FUNCTION public.get_tenant_shipment_report_detail(bigint, bigint) TO anon;

GRANT ALL ON FUNCTION public.get_tenant_shipment_report_detail(bigint, bigint) TO authenticated;

GRANT ALL ON FUNCTION public.get_tenant_shipment_report_detail(bigint, bigint) TO service_role;
