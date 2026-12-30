-- Desk read bridge: money_kernel.bills → list/detail shapes (legacy-compatible JSON)

CREATE OR REPLACE FUNCTION public._desk_kernel_kind_invoice_type(p_kind text)
RETURNS text
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT CASE
    WHEN p_kind IN ('shipment_cost_ap', 'dropship_courier_ap', 'proxy_purchase_ap', 'proxy_purchase_cargo', 'manual_ap') THEN 'ap'
    WHEN p_kind IN ('proxy_purchase_ar', 'proxy_purchase_ar_cargo') THEN 'ar'
    WHEN p_kind IN ('sales_invoice_wholesale', 'manual_warehouse_sale', 'manual_ar') THEN 'wholesale'
    WHEN p_kind = 'sales_invoice_retail' THEN 'retail'
    WHEN p_kind = 'sales_invoice_dropship' THEN 'dropship'
    WHEN p_kind = 'dropship_courier_ar' THEN 'dropship'
    WHEN p_kind LIKE 'sales_invoice_%' THEN 'wholesale'
    WHEN p_kind IN ('credit_note', 'debit_note') THEN 'ar'
    ELSE 'ap'
  END;
$$;

CREATE OR REPLACE FUNCTION public._desk_kernel_status_payment(p_status text, p_due numeric)
RETURNS text
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT CASE
    WHEN p_status = 'voided' THEN 'voided'
    WHEN p_status = 'draft' THEN 'unpaid'
    WHEN p_status = 'paid' OR p_status = 'written_off' THEN 'paid'
    WHEN p_status = 'partial' THEN 'partially_paid'
    WHEN p_status = 'issued' AND COALESCE(p_due, 0) > 0 THEN 'due'
  WHEN p_status = 'issued' AND COALESCE(p_due, 0) <= 0 THEN 'paid'
    ELSE 'unpaid'
  END;
$$;

CREATE OR REPLACE FUNCTION public._desk_list_status_slug(
  p_invoice_status text,
  p_payment_status text,
  p_due_amount numeric,
  p_kernel_status text DEFAULT NULL
)
RETURNS text
LANGUAGE plpgsql
IMMUTABLE
AS $$
DECLARE
  v_st text := COALESCE(p_kernel_status, p_invoice_status::text);
  v_due numeric := COALESCE(p_due_amount, 0);
BEGIN
  IF v_st IN ('voided') OR p_invoice_status::text = 'voided' THEN
    RETURN 'voided';
  END IF;
  IF v_st IN ('draft', 'proforma_generated') OR p_invoice_status::text IN ('draft', 'proforma_generated') THEN
    RETURN 'draft';
  END IF;
  IF v_st = 'partial' OR p_payment_status = 'partially_paid' THEN
    RETURN 'partial';
  END IF;
  IF v_st IN ('paid', 'written_off') OR p_payment_status = 'paid' OR v_due <= 0 THEN
    RETURN 'paid';
  END IF;
  RETURN 'due';
END;
$$;

CREATE OR REPLACE FUNCTION public._desk_kernel_net_balances_json(p_bill_id bigint)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_b money_kernel.bills;
  v_credits numeric(18, 4);
  v_debits numeric(18, 4);
  v_credit_open numeric(18, 4);
BEGIN
  SELECT * INTO v_b FROM money_kernel.bills WHERE id = p_bill_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'bill not found';
  END IF;

  SELECT COALESCE(SUM(total_amount) FILTER (WHERE kind = 'credit_note'), 0),
         COALESCE(SUM(total_amount) FILTER (WHERE kind = 'debit_note'), 0),
         COALESCE(SUM(due_amount) FILTER (WHERE kind = 'credit_note'), 0)
    INTO v_credits, v_debits, v_credit_open
  FROM money_kernel.bills
  WHERE parent_bill_id = p_bill_id
    AND tenant_id = v_b.tenant_id
    AND kind IN ('credit_note', 'debit_note')
    AND status NOT IN ('voided', 'draft');

  RETURN jsonb_build_object(
    'bill_id', v_b.id,
    'invoice_no', v_b.invoice_no,
    'original_total', v_b.total_amount,
    'paid_amount', v_b.paid_amount,
    'written_off_amount', COALESCE(v_b.written_off_amount, 0),
    'credits_issued', v_credits,
    'debits_issued', v_debits,
    'due_amount', v_b.due_amount,
    'open_books', v_b.due_amount,
    'open_txn', v_b.due_amount,
    'credit_open', v_credit_open,
    'document_kind', CASE
      WHEN v_b.kind IN ('credit_note', 'debit_note') THEN v_b.kind
      ELSE 'standard'
    END
  );
END;
$$;

CREATE OR REPLACE FUNCTION public._desk_kernel_payment_history_json(
  p_tenant_id bigint,
  p_bill_id bigint
)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
  SELECT COALESCE(jsonb_agg(row_obj ORDER BY sort_at DESC, entry_id DESC), '[]'::jsonb)
  FROM (
    SELECT
      jsonb_build_object(
        'entry_type', 'payment',
        'entry_id', bs.id,
        'payment_id', bs.pays_id,
        'payment_date', COALESCE(p.payment_date, bs.created_at::date),
        'amount', COALESCE(NULLIF(bs.allocated_books_amount, 0), bs.allocated_amount),
        'receipt_amount', COALESCE(
          NULLIF(p.books_amount, 0),
          NULLIF(bs.allocated_books_amount, 0),
          bs.allocated_amount
        ),
        'voided_at', CASE WHEN p.status = 'voided' THEN p.updated_at ELSE NULL END,
        'method', NULL,
        'note', p.meta->>'note',
        'write_off_reason', NULL,
        'settlement_currency_code', p.currency_code,
        'foreign_amount', p.amount,
        'exchange_rate', CASE
          WHEN upper(coalesce(p.currency_code, 'BDT')) <> 'BDT'
            THEN COALESCE(NULLIF(p.books_rate, 0), NULLIF(p.exchange_rate, 0), 1)
          ELSE p.exchange_rate
        END,
        'instruments', '[]'::jsonb,
        'payment_source', 'kernel',
        'related_invoice_no', NULL,
        'related_document_kind', NULL
      ) AS row_obj,
      bs.created_at AS sort_at,
      bs.id AS entry_id
    FROM money_kernel.bill_settlements bs
    LEFT JOIN money_kernel.pays p ON p.id = bs.pays_id
    WHERE bs.bill_id = p_bill_id
      AND bs.tenant_id = p_tenant_id
      AND bs.settlement_kind = 'pay'

    UNION ALL

    SELECT
      jsonb_build_object(
        'entry_type', 'write_off',
        'entry_id', b.id,
        'payment_id', NULL,
        'payment_date', COALESCE(
          NULLIF(trim(b.meta->>'last_write_off_at'), '')::date,
          b.updated_at::date
        ),
        'amount', b.written_off_amount,
        'receipt_amount', 0,
        'voided_at', NULL,
        'method', 'write_off',
        'note', b.meta->>'last_write_off_reason',
        'write_off_reason', b.meta->>'last_write_off_reason',
        'settlement_currency_code', b.currency_code,
        'foreign_amount', NULL,
        'exchange_rate', 1,
        'instruments', '[]'::jsonb,
        'payment_source', 'kernel',
        'related_invoice_no', NULL,
        'related_document_kind', NULL
      ) AS row_obj,
      COALESCE(
        NULLIF(trim(b.meta->>'last_write_off_at'), '')::timestamptz,
        b.updated_at
      ) AS sort_at,
      b.id AS entry_id
    FROM money_kernel.bills b
    WHERE b.id = p_bill_id
      AND b.tenant_id = p_tenant_id
      AND COALESCE(b.written_off_amount, 0) > 0
  ) hist;
$$;

CREATE OR REPLACE FUNCTION public._desk_profile_json_public(p_profile_id bigint)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT jsonb_build_object(
    'id', p.id,
    'name', p.name,
    'email', p.email,
    'phone', p.phone,
    'address', p.address,
    'color', p.accent_color,
    'customer_group_id', p.customer_group_id,
    'customer_group_name', cg.name
  )
  FROM public.profiles p
  LEFT JOIN public.customer_groups cg ON cg.id = p.customer_group_id
  WHERE p.id = p_profile_id;
$$;

CREATE OR REPLACE FUNCTION public._desk_can_load_pay_cashbook(p_tenant_id bigint)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT
    public.cashbook_staff_can_view(p_tenant_id)
    OR public.membership_has_module_action(public.resolve_books_tenant_id(p_tenant_id), 'payments', 'view')
    OR public.membership_has_module_action(p_tenant_id, 'payments', 'view');
$$;

CREATE OR REPLACE FUNCTION public._desk_profile_cashbook_leg_json(
  p_books_tenant_id bigint,
  p_bill_profile_id bigint,
  p_currency_code text
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, money_kernel, pg_temp
AS $$
DECLARE
  v_account_id bigint;
  v_default_pot bigint;
  v_ccy_pot bigint;
  v_ccy text;
  v_points jsonb;
  v_pots jsonb;
BEGIN
  IF p_bill_profile_id IS NULL THEN
    RETURN NULL;
  END IF;

  v_ccy := upper(trim(coalesce(p_currency_code, 'BDT')));
  IF v_ccy = '' THEN
    v_ccy := 'BDT';
  END IF;

  BEGIN
    PERFORM public.money_kernel_assert_profile_in_tenant(p_books_tenant_id, p_bill_profile_id);
  EXCEPTION WHEN OTHERS THEN
    RETURN NULL;
  END;

  PERFORM public.fn_provision_kernel_cashbook_for_profile_row(p_books_tenant_id, p_bill_profile_id);

  SELECT ca.id, ca.default_cash_bundle_id
  INTO v_account_id, v_default_pot
  FROM money_kernel.cashbooks ca
  WHERE ca.tenant_id = p_books_tenant_id
    AND ca.profile_id = p_bill_profile_id
  LIMIT 1;

  IF v_account_id IS NULL THEN
    RETURN NULL;
  END IF;

  SELECT pp.id INTO v_ccy_pot
  FROM money_kernel.cash_bundles pp
  JOIN money_kernel.cash_locations pt ON pt.id = pp.cash_location_id
  WHERE pt.cashbook_id = v_account_id
    AND upper(trim(pp.currency_code)) = v_ccy
    AND pp.closed_at IS NULL
  ORDER BY
    (upper(coalesce(pt.default_currency_code, '')) = v_ccy AND pt.location_code <> 'courier_bdt') DESC,
    (pt.location_code = 'main') DESC,
    (upper(coalesce(pt.default_currency_code, '')) = v_ccy) DESC,
    pt.location_code,
    pp.id
  LIMIT 1;

  v_default_pot := coalesce(v_ccy_pot, v_default_pot);

  SELECT coalesce(jsonb_agg(
    jsonb_build_object(
      'id', cp.id,
      'code', cp.location_code,
      'name', cp.name,
      'is_active', true,
      'default_currency_code', cp.default_currency_code
    )
    ORDER BY cp.name, cp.id
  ), '[]'::jsonb)
  INTO v_points
  FROM money_kernel.cash_locations cp
  WHERE cp.cashbook_id = v_account_id;

  SELECT coalesce(jsonb_agg(
    jsonb_build_object(
      'id', pp.id,
      'cash_location_id', pp.cash_location_id,
      'cashbook_point_id', pp.cash_location_id,
      'currency_code', upper(trim(pp.currency_code)),
      'amount', pp.amount,
      'books_rate', pp.books_rate,
      'drawer_group', pp.drawer_group,
      'point_code', pt.location_code,
      'point_name', pt.name
    )
    ORDER BY pt.name, pp.currency_code, pp.id
  ), '[]'::jsonb)
  INTO v_pots
  FROM money_kernel.cash_bundles pp
  JOIN money_kernel.cash_locations pt ON pt.id = pp.cash_location_id
  WHERE pt.cashbook_id = v_account_id
    AND pp.closed_at IS NULL;

  RETURN jsonb_build_object(
    'profile_id', p_bill_profile_id,
    'cashbook_id', v_account_id,
    'default_pot_id', v_default_pot,
    'points', v_points,
    'pots', v_pots
  );
END;
$$;

CREATE OR REPLACE FUNCTION public._desk_bill_pay_cashbook_legs_json(
  p_tenant_id bigint,
  p_invoice_type text,
  p_from_profile_id bigint,
  p_to_profile_id bigint,
  p_currency_code text
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, money_kernel, pg_temp
AS $$
DECLARE
  v_books_id bigint;
  v_ccy text;
BEGIN
  v_books_id := public.resolve_books_tenant_id(p_tenant_id);
  v_ccy := upper(trim(coalesce(p_currency_code, 'BDT')));
  IF v_ccy = '' THEN
    v_ccy := 'BDT';
  END IF;

  RETURN jsonb_build_object(
    'currency_code', v_ccy,
    'from_leg', public._desk_profile_cashbook_leg_json(v_books_id, p_from_profile_id, v_ccy),
    'to_leg', public._desk_profile_cashbook_leg_json(v_books_id, p_to_profile_id, v_ccy)
  );
END;
$$;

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

CREATE OR REPLACE FUNCTION public.get_bill_detail_bundle(
  p_tenant_id bigint,
  p_bill_id bigint
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
BEGIN
  IF p_tenant_id IS NULL OR p_bill_id IS NULL THEN
    RAISE EXCEPTION 'Tenant and bill are required.';
  END IF;

  RETURN public._get_bill_detail_bundle_from_kernel(p_tenant_id, p_bill_id);
END;
$$;

CREATE OR REPLACE FUNCTION public.get_bill_detail_bundles(
  p_tenant_id bigint,
  p_bill_ids bigint[]
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_parent_id bigint;
  v_id bigint;
  v_bundles jsonb := '[]'::jsonb;
  v_missing bigint[] := '{}';
  v_seen bigint[] := '{}';
  v_count int := 0;
BEGIN
  IF p_tenant_id IS NULL THEN
    RAISE EXCEPTION 'Tenant is required.';
  END IF;

  v_parent_id := public.resolve_books_tenant_id(p_tenant_id);

  IF NOT (
    public.user_can_manage_books_tenant(v_parent_id)
    OR public.membership_has_module_action(v_parent_id, 'global_invoice', 'view')
  ) THEN
    RAISE EXCEPTION 'Access denied';
  END IF;

  IF p_bill_ids IS NULL OR cardinality(p_bill_ids) = 0 THEN
    RETURN jsonb_build_object('success', true, 'bundles', '[]'::jsonb, 'missing_ids', '[]'::jsonb);
  END IF;

  FOREACH v_id IN ARRAY p_bill_ids
  LOOP
  IF v_id IS NULL OR v_id <= 0 THEN
    CONTINUE;
  END IF;
  IF v_id = ANY(v_seen) THEN
    CONTINUE;
  END IF;
  v_seen := array_append(v_seen, v_id);
  v_count := v_count + 1;
  IF v_count > 50 THEN
    RAISE EXCEPTION 'At most 50 bill ids per request';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM money_kernel.bills b
    WHERE b.id = v_id AND b.tenant_id = v_parent_id
  ) THEN
    v_bundles := v_bundles || jsonb_build_array(
      public._get_bill_detail_bundle_from_kernel(p_tenant_id, v_id)
    );
  ELSE
    v_missing := array_append(v_missing, v_id);
  END IF;
  END LOOP;

  RETURN jsonb_build_object(
    'success', true,
    'bundles', v_bundles,
    'missing_ids', to_jsonb(v_missing)
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.list_bills_desk_page(
  p_tenant_id bigint,
  p_to_profile_type text DEFAULT NULL,
  p_from_profile_id bigint DEFAULT NULL,
  p_invoice_status text DEFAULT NULL,
  p_payment_status text DEFAULT NULL,
  p_quick_filter text DEFAULT NULL,
  p_page_size integer DEFAULT 25,
  p_cursor bigint DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_parent_id bigint;
  v_limit integer;
  v_data jsonb;
  v_fetched integer;
  v_has_more boolean := false;
  v_next_cursor bigint;
  v_to_type text := nullif(trim(coalesce(p_to_profile_type, '')), '');
BEGIN
  IF p_tenant_id IS NULL THEN
    RAISE EXCEPTION 'tenant_id is required';
  END IF;

  v_parent_id := public.resolve_books_tenant_id(p_tenant_id);

  IF NOT (
    public.membership_has_module_action(v_parent_id, 'global_invoice', 'view')
    OR public.user_can_manage_books_tenant(v_parent_id)
  ) THEN
    RAISE EXCEPTION 'Access denied';
  END IF;

  v_limit := greatest(COALESCE(p_page_size, 25), 1);

  SELECT COALESCE(jsonb_agg(row_json ORDER BY sort_id DESC), '[]'::jsonb)
  INTO v_data
  FROM (
    SELECT sort_id, row_json
    FROM (
      SELECT
        b.id AS sort_id,
        jsonb_build_object(
          'id', b.id,
          'invoice_no', b.invoice_no,
          'invoice_date', b.invoice_date,
          'invoice_type', public._desk_kernel_kind_invoice_type(b.kind),
          'invoice_status', CASE b.status WHEN 'draft' THEN 'draft' WHEN 'voided' THEN 'voided' ELSE 'issued' END,
          'payment_status', public._desk_kernel_status_payment(b.status, b.due_amount),
          'total_amount', b.total_amount,
          'due_amount', b.due_amount,
          'currency_code', upper(b.currency_code),
          'from_profile_id', b.from_profile_id,
          'from_profile_name', from_pr.name,
          'from_profile_type', from_pr.profile_type,
          'to_profile_id', b.to_profile_id,
          'to_profile_name', to_pr.name,
          'to_profile_type', to_pr.profile_type,
          'profile_name', to_pr.name,
          'ap_kind', COALESCE(b.meta->>'ap_kind', NULL),
          'document_kind', CASE b.kind WHEN 'credit_note' THEN 'credit_note' WHEN 'debit_note' THEN 'debit_note' ELSE 'standard' END,
          'parent_bill_id', b.parent_bill_id,
          'spine', 'kernel',
          'kind', b.kind,
          'list_status', public._desk_list_status_slug(
            CASE b.status WHEN 'draft' THEN 'draft' WHEN 'voided' THEN 'voided' ELSE 'issued' END,
            public._desk_kernel_status_payment(b.status, b.due_amount),
            b.due_amount,
            b.status
          )
        ) AS row_json
      FROM money_kernel.bills b
      INNER JOIN public.profiles to_pr
        ON to_pr.id = b.to_profile_id AND to_pr.tenant_id = b.tenant_id
      LEFT JOIN public.profiles from_pr
        ON from_pr.id = b.from_profile_id AND from_pr.tenant_id = b.tenant_id
      WHERE b.tenant_id = v_parent_id
        AND (v_to_type IS NULL OR to_pr.profile_type::text = v_to_type)
        AND (p_from_profile_id IS NULL OR b.from_profile_id = p_from_profile_id)
        AND (p_payment_status IS NULL OR public._desk_kernel_status_payment(b.status, b.due_amount) = p_payment_status)
        AND (
          p_invoice_status IS NULL
          OR (p_invoice_status = 'draft' AND b.status = 'draft')
          OR (p_invoice_status = 'voided' AND b.status = 'voided')
          OR (p_invoice_status = 'issued' AND b.status IN ('issued', 'partial', 'paid', 'written_off'))
        )
        AND (
          p_quick_filter IS NULL OR p_quick_filter = ''
          OR (p_quick_filter = 'paid' AND (b.status IN ('paid', 'written_off') OR b.due_amount <= 0))
          OR (p_quick_filter = 'unpaid' AND b.due_amount > 0 AND b.status NOT IN ('voided', 'draft', 'paid', 'written_off'))
        )
        AND (p_cursor IS NULL OR b.id < p_cursor)
    ) combined
    ORDER BY sort_id DESC
    LIMIT v_limit + 1
  ) q;

  v_fetched := COALESCE(jsonb_array_length(v_data), 0);
  IF v_fetched > v_limit THEN
    v_has_more := true;
    v_data := COALESCE(
      (
        SELECT jsonb_agg(elem ORDER BY (elem->>'id')::bigint DESC)
        FROM (
          SELECT elem
          FROM jsonb_array_elements(v_data) AS elem
          LIMIT v_limit
        ) trimmed
      ),
      '[]'::jsonb
    );
  END IF;

  IF COALESCE(jsonb_array_length(v_data), 0) > 0 THEN
    v_next_cursor := (v_data->(jsonb_array_length(v_data) - 1)->>'id')::bigint;
  ELSE
    v_next_cursor := NULL;
  END IF;

  IF NOT v_has_more THEN
    v_next_cursor := NULL;
  END IF;

  RETURN jsonb_build_object(
    'data', v_data,
    'meta', jsonb_build_object(
      'has_more', v_has_more,
      'next_cursor', v_next_cursor
    )
  );
END;
$$;

DROP FUNCTION IF EXISTS public.list_bills_desk_page(
  bigint, bigint, text, text, text, text, text, integer, bigint
);

GRANT EXECUTE ON FUNCTION public.list_bills_desk_page(
  bigint, text, bigint, text, text, text, integer, bigint
) TO authenticated, service_role;
