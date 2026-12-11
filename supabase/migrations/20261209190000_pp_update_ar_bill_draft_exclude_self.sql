-- Re-saving a draft AR bill must not count this bill's own lines against ar_billable_qty.

CREATE OR REPLACE FUNCTION public._pp_order_line_ar_qty_on_bill(
    p_tenant_id bigint,
    p_line_id bigint,
    p_bill_id bigint
) RETURNS numeric
    LANGUAGE sql
    STABLE
    SET search_path TO public, money_kernel, pg_temp
    AS $$
  SELECT COALESCE(sum(bl.quantity), 0)
  FROM money_kernel.bill_lines bl
  INNER JOIN money_kernel.bills b
    ON b.tenant_id = bl.tenant_id
    AND b.id = bl.bill_id
  WHERE bl.tenant_id = p_tenant_id
    AND bl.bill_id = p_bill_id
    AND b.kind = 'proxy_purchase_ar'
    AND b.status <> 'voided'
    AND (
      (bl.source_entity = 'public.pp_order_lines' AND bl.source_id = p_line_id::text)
      OR (
        bl.source_entity = 'public.pp_shipment_line'
        AND EXISTS (
          SELECT 1
          FROM public.pp_shipment_line sl
          WHERE sl.tenant_id = p_tenant_id
            AND sl.id::text = bl.source_id
            AND sl.order_line_id = p_line_id
            AND sl.deleted_at IS NULL
        )
      )
      OR NULLIF(btrim(bl.meta->>'pp_order_line_id'), '')::bigint = p_line_id
    );
$$;

CREATE OR REPLACE FUNCTION public._pp_order_line_ar_billable_qty_for_update(
    p_tenant_id bigint,
    p_line_id bigint,
    p_bill_id bigint
) RETURNS numeric
    LANGUAGE sql
    STABLE
    SET search_path TO public, money_kernel, pg_temp
    AS $$
  SELECT GREATEST(
    public._pp_order_line_ar_billable_qty(p_tenant_id, p_line_id)
      + public._pp_order_line_ar_qty_on_bill(p_tenant_id, p_line_id, p_bill_id),
    0
  );
$$;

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