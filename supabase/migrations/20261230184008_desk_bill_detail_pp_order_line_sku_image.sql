-- Populate image_url and sku (PP-<order_line_id>) from pp_order_lines for proxy purchase bill lines
-- in _get_bill_detail_bundle_from_kernel without affecting non-proxy-purchase bills.

CREATE OR REPLACE FUNCTION public._get_bill_detail_bundle_from_kernel(
  p_tenant_id bigint,
  p_bill_id bigint
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_parent_id bigint;
  v_b money_kernel.bills;
  v_parent_b money_kernel.bills;
  v_invoice_type text;
  v_invoice_status text;
  v_payment_status text;
  v_counterparty_id bigint;
  v_bill_json jsonb;
  v_bill_lines jsonb := '[]'::jsonb;
  v_adjustments jsonb := '[]'::jsonb;
  v_stock_items jsonb := '[]'::jsonb;
  v_ap_kind text;
BEGIN
  v_parent_id := public.resolve_books_tenant_id(p_tenant_id);

  IF NOT (
    public.user_can_manage_books_tenant(v_parent_id)
    OR public.membership_has_module_action(v_parent_id, 'global_invoice', 'view')
  ) THEN
    RAISE EXCEPTION 'Access denied';
  END IF;

  SELECT * INTO v_b
  FROM money_kernel.bills
  WHERE id = p_bill_id AND tenant_id = v_parent_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'bill not found';
  END IF;

  v_invoice_type := NULL;
  IF v_b.kind IN ('credit_note', 'debit_note') AND v_b.parent_bill_id IS NOT NULL THEN
    SELECT * INTO v_parent_b
    FROM money_kernel.bills
    WHERE id = v_b.parent_bill_id AND tenant_id = v_parent_id;
    IF FOUND THEN
      v_invoice_type := public._desk_kernel_kind_invoice_type(v_parent_b.kind);
    END IF;
  END IF;
  v_invoice_type := COALESCE(v_invoice_type, public._desk_kernel_kind_invoice_type(v_b.kind));

  v_counterparty_id := COALESCE(
    v_b.counterparty_profile_id,
    CASE
      WHEN v_b.kind IN ('credit_note', 'debit_note') AND v_invoice_type = 'ap' THEN v_b.from_profile_id
      WHEN v_b.kind IN ('credit_note', 'debit_note') THEN v_b.to_profile_id
      WHEN v_invoice_type = 'ap' THEN v_b.to_profile_id
      ELSE v_b.from_profile_id
    END
  );
  v_invoice_status := CASE v_b.status
    WHEN 'draft' THEN 'draft'
    WHEN 'voided' THEN 'voided'
    WHEN 'proforma_generated' THEN 'draft'
    ELSE 'issued'
  END;
  v_payment_status := public._desk_kernel_status_payment(v_b.status, v_b.due_amount);
  v_ap_kind := COALESCE(v_b.meta->>'ap_kind', NULL);

  v_bill_json := jsonb_build_object(
    'id', v_b.id,
    'tenant_id', v_b.tenant_id,
    'invoice_no', v_b.invoice_no,
    'invoice_date', v_b.invoice_date,
    'due_date', v_b.due_date,
    'invoice_type', v_invoice_type,
    'invoice_status', v_invoice_status,
    'payment_status', v_payment_status,
    'document_kind', CASE v_b.kind WHEN 'credit_note' THEN 'credit_note' WHEN 'debit_note' THEN 'debit_note' ELSE 'standard' END,
    'total_amount', v_b.total_amount,
    'subtotal_amount', COALESCE((v_b.meta->>'subtotal_amount')::numeric, v_b.total_amount),
    'discount_amount', COALESCE((v_b.meta->>'discount_amount')::numeric, 0),
    'due_amount', v_b.due_amount,
    'paid_amount', v_b.paid_amount,
    'written_off_amount', COALESCE(v_b.written_off_amount, 0),
    'currency_code', v_b.currency_code,
    'from_profile_id', v_b.from_profile_id,
    'to_profile_id', v_b.to_profile_id,
    'profile_id', v_counterparty_id,
    'source_type', v_b.source_type,
    'source_id', v_b.source_id,
    'source_key', v_b.source_key,
    'parent_bill_id', v_b.parent_bill_id,
    'ap_kind', v_ap_kind,
    'channel_meta', coalesce(v_b.meta, '{}'::jsonb) || jsonb_build_object('money_kernel_v2', true),
    'settlement_kind', nullif(v_b.meta->>'delivery_kind', ''),
    'note', v_b.note,
    'spine', 'kernel',
    'kernel_kind', v_b.kind
  )
  || jsonb_build_object(
    'profiles', public._desk_profile_json_public(v_counterparty_id),
    'from_profile', public._desk_profile_json_public(v_b.from_profile_id),
    'to_profile', public._desk_profile_json_public(v_b.to_profile_id)
  );

  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'id', bl.id,
      'name_snapshot', COALESCE(
        NULLIF(
          CASE
            WHEN trim(lower(bl.description)) IN ('item', 'line') THEN NULL
            ELSE nullif(trim(bl.description), '')
          END,
          ''
        ),
        nullif(trim(gsi.name), ''),
        nullif(trim(p.name), ''),
        'Line'
      ),
      'currency_code', upper(v_b.currency_code),
      'line_total_amount', bl.line_total,
      'books_amount', bl.line_total,
      'quantity', bl.quantity,
      'sell_price_amount', bl.unit_price,
      'line_discount_amount', COALESCE((bl.meta->>'line_discount_amount')::numeric, 0),
      'global_stock_id', bl.global_stock_id,
      'product_id', coalesce(bl.product_id, gsi.product_id),
      'shipment_item_id', bl.shipment_item_id,
      'shipment_id', bl.shipment_id,
      'image_url', coalesce(
        nullif(trim(gsi.image_url), ''),
        nullif(trim(p.image_url), ''),
        nullif(trim(ppol.image_url), '')
      ),
      'sku', CASE
        WHEN bl.global_stock_id IS NOT NULL AND bl.global_stock_id > 0 THEN
          public.format_global_stock_sku(
            bl.global_stock_id,
            coalesce(bl.shipment_id, gsi.shipment_id),
            coalesce(bl.product_id, gsi.product_id),
            coalesce(bl.shipment_item_id, gs.shipment_item_id),
            t.slug,
            t.name,
            gs.grade_tag_id
          )
        WHEN ppol.id IS NOT NULL THEN
          'PP-' || ppol.id::text
        ELSE NULL
      END,
      'meta', coalesce(bl.meta, '{}'::jsonb)
    )
    ORDER BY bl.line_no
  ), '[]'::jsonb)
  INTO v_bill_lines
  FROM money_kernel.bill_lines bl
  LEFT JOIN public.global_stocks gs ON gs.id = bl.global_stock_id
  LEFT JOIN public.global_shipment_items gsi ON gsi.id = coalesce(bl.shipment_item_id, gs.shipment_item_id)
  LEFT JOIN public.tags t ON t.id = gs.grade_tag_id
  LEFT JOIN public.products p ON p.id = coalesce(bl.product_id, gsi.product_id)
  LEFT JOIN public.pp_purchase_batches ppb
    ON bl.source_entity IN ('public.pp_purchase_batches', 'pp_purchase_batches')
   AND ppb.id = NULLIF(bl.source_id, '')::bigint
   AND ppb.tenant_id = v_parent_id
  LEFT JOIN public.pp_shipment_line psl
    ON bl.source_entity IN ('public.pp_shipment_line', 'pp_shipment_line')
   AND psl.id = NULLIF(bl.source_id, '')::bigint
   AND psl.tenant_id = v_parent_id
  LEFT JOIN public.pp_order_lines ppol
    ON ppol.tenant_id = v_parent_id
   AND ppol.id = COALESCE(
     NULLIF(bl.meta->>'pp_order_line_id', '')::bigint,
     ppb.order_line_id,
     psl.order_line_id,
     CASE WHEN bl.source_entity IN ('public.pp_order_lines', 'pp_order_lines') THEN NULLIF(bl.source_id, '')::bigint END
   )
  WHERE bl.bill_id = p_bill_id AND bl.tenant_id = v_parent_id;

  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'id', c.id,
      'invoice_no', c.invoice_no,
      'document_kind', c.kind,
      'invoice_status', CASE c.status
        WHEN 'draft' THEN 'draft'
        WHEN 'voided' THEN 'voided'
        WHEN 'proforma_generated' THEN 'draft'
        ELSE 'issued'
      END,
      'total_amount', c.total_amount,
      'due_amount', c.due_amount,
      'paid_amount', c.paid_amount
    )
    ORDER BY c.id
  ), '[]'::jsonb)
  INTO v_adjustments
  FROM money_kernel.bills c
  WHERE c.parent_bill_id = p_bill_id
    AND c.tenant_id = v_parent_id
    AND c.kind IN ('credit_note', 'debit_note')
    AND c.status <> 'voided';

  IF v_b.kind LIKE 'sales_invoice_%' THEN
    SELECT COALESCE(
      jsonb_agg(
        jsonb_build_object(
          'id', bl.id,
          'invoice_id', p_bill_id,
          'global_stock_id', COALESCE(bl.global_stock_id, 0),
          'name_snapshot', COALESCE(
            NULLIF(
              CASE
                WHEN trim(lower(bl.description)) IN ('item', 'line') THEN NULL
                ELSE nullif(trim(bl.description), '')
              END,
              ''
            ),
            nullif(trim(gsi.name), ''),
            nullif(trim(p.name), ''),
            'Line'
          ),
          'quantity', bl.quantity,
          'sell_price_amount', COALESCE(bl.unit_price, 0),
          'line_discount_amount', COALESCE((bl.meta->>'line_discount_amount')::numeric, 0),
          'line_total_amount', bl.line_total,
          'return_quantity', 0,
          'shipment_item_id', bl.shipment_item_id,
          'shipment_id', bl.shipment_id,
          'product_id', coalesce(bl.product_id, gsi.product_id),
          'image_url', coalesce(nullif(trim(gsi.image_url), ''), nullif(trim(p.image_url), '')),
          'sku', CASE
            WHEN bl.global_stock_id IS NOT NULL AND bl.global_stock_id > 0 THEN
              public.format_global_stock_sku(
                bl.global_stock_id,
                coalesce(bl.shipment_id, gsi.shipment_id),
                coalesce(bl.product_id, gsi.product_id),
                coalesce(bl.shipment_item_id, gs.shipment_item_id),
                t.slug,
                t.name,
                gs.grade_tag_id
              )
            ELSE NULL
          END
        )
        ORDER BY bl.line_no
      ),
      '[]'::jsonb
    )
    INTO v_stock_items
    FROM money_kernel.bill_lines bl
    LEFT JOIN public.global_stocks gs ON gs.id = bl.global_stock_id
    LEFT JOIN public.global_shipment_items gsi ON gsi.id = coalesce(bl.shipment_item_id, gs.shipment_item_id)
    LEFT JOIN public.tags t ON t.id = gs.grade_tag_id
    LEFT JOIN public.products p ON p.id = coalesce(bl.product_id, gsi.product_id)
    WHERE bl.bill_id = p_bill_id
      AND bl.tenant_id = v_parent_id;
  ELSE
    SELECT COALESCE(
      jsonb_agg(
        jsonb_build_object(
          'id', bl.id,
          'global_stock_id', bl.global_stock_id,
          'quantity', bl.quantity,
          'sell_price_amount', bl.unit_price,
          'image_url', coalesce(nullif(trim(gsi.image_url), ''), nullif(trim(p.image_url), '')),
          'sku', public.format_global_stock_sku(
            bl.global_stock_id,
            coalesce(bl.shipment_id, gsi.shipment_id),
            coalesce(bl.product_id, gsi.product_id),
            coalesce(bl.shipment_item_id, gs.shipment_item_id),
            t.slug,
            t.name,
            gs.grade_tag_id
          )
        )
        ORDER BY bl.line_no
      ),
      '[]'::jsonb
    )
    INTO v_stock_items
    FROM money_kernel.bill_lines bl
    LEFT JOIN public.global_stocks gs ON gs.id = bl.global_stock_id
    LEFT JOIN public.global_shipment_items gsi ON gsi.id = coalesce(bl.shipment_item_id, gs.shipment_item_id)
    LEFT JOIN public.tags t ON t.id = gs.grade_tag_id
    LEFT JOIN public.products p ON p.id = coalesce(bl.product_id, gsi.product_id)
    WHERE bl.bill_id = p_bill_id
      AND bl.tenant_id = v_parent_id
      AND bl.global_stock_id IS NOT NULL
      AND bl.quantity > 0;
  END IF;

  RETURN jsonb_build_object(
    'bill', v_bill_json,
    'payment_history', public._desk_kernel_payment_history_json(v_parent_id, p_bill_id),
    'net_balances', public._desk_kernel_net_balances_json(p_bill_id),
    'adjustments', v_adjustments,
    'stock_items', v_stock_items,
    'bill_lines', v_bill_lines,
    'pay_cashbook_legs', public._desk_bill_pay_cashbook_legs_json(
      p_tenant_id,
      v_invoice_type,
      v_b.from_profile_id,
      v_b.to_profile_id,
      v_b.currency_code
    )
  );
END;
$$;
