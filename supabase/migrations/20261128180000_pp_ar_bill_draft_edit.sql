-- get_pp_ar_bill + update_pp_ar_bill_draft (proxy purchase AR draft bill edit)

CREATE OR REPLACE FUNCTION public.get_pp_ar_bill(
    p_tenant_id bigint,
    p_bill_id bigint
) RETURNS jsonb
    LANGUAGE plpgsql
    STABLE
    SECURITY DEFINER
    SET search_path TO public, money_kernel, pg_temp
    AS $$
DECLARE
  v_bill          money_kernel.bills;
  v_customer_id   bigint;
  v_txn_ccy       text;
  v_lines         jsonb;
  v_candidates    jsonb;
  v_meta          jsonb;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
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

  SELECT COALESCE(
    jsonb_agg(
      public._pp_order_line_to_json(l, s.status)
      || jsonb_build_object(
        'customer_group_name', cg.name,
        'supplier_group_name', sg.name,
        'request_number', req.request_number,
        'request_bucket_instructions', req.bucket_instructions,
        'ar_invoice_no', b2.invoice_no
      )
      ORDER BY l.id ASC
    ),
    '[]'::jsonb
  )
  INTO v_lines
  FROM public.pp_order_lines l
  LEFT JOIN public.pp_shipment s ON s.id = l.shipment_id AND s.deleted_at IS NULL
  LEFT JOIN public.pp_people_group cg ON cg.id = l.pp_customer_group_id AND cg.deleted_at IS NULL
  LEFT JOIN public.pp_people_group sg ON sg.id = l.pp_supplier_group_id AND sg.deleted_at IS NULL
  LEFT JOIN public.pp_purchase_requests req
    ON req.id = l.purchase_request_id
    AND req.tenant_id = p_tenant_id
    AND req.deleted_at IS NULL
  LEFT JOIN money_kernel.bills b2
    ON b2.id = l.ar_bill_id
    AND b2.tenant_id = p_tenant_id
  WHERE l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
    AND l.ar_bill_id = p_bill_id;

  SELECT l.pp_customer_group_id, upper(btrim(l.currency_code))
  INTO v_customer_id, v_txn_ccy
  FROM public.pp_order_lines l
  WHERE l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
    AND l.ar_bill_id = p_bill_id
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
        public._pp_order_line_to_json(l, s.status)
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
    LEFT JOIN public.pp_shipment s ON s.id = l.shipment_id AND s.deleted_at IS NULL
    LEFT JOIN public.pp_people_group cg ON cg.id = l.pp_customer_group_id AND cg.deleted_at IS NULL
    LEFT JOIN public.pp_people_group sg ON sg.id = l.pp_supplier_group_id AND sg.deleted_at IS NULL
    LEFT JOIN public.pp_purchase_requests req
      ON req.id = l.purchase_request_id
      AND req.tenant_id = p_tenant_id
      AND req.deleted_at IS NULL
    WHERE l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL
      AND l.ar_bill_id IS NULL
      AND l.placement_status = 'local_warehouse'
      AND l.pp_customer_group_id = v_customer_id
      AND upper(btrim(l.currency_code)) = v_txn_ccy;
  ELSE
    v_candidates := '[]'::jsonb;
  END IF;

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
      'due_amount', v_bill.due_amount,
      'profit_pct', (v_meta->>'profit_pct')::numeric,
      'books_exchange_rate', (v_meta->>'books_exchange_rate')::numeric,
      'txn_currency_code', v_meta->>'txn_currency_code'
    ),
    'lines', v_lines,
    'candidates', v_candidates
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.update_pp_ar_bill_draft(
    p_tenant_id bigint,
    p_bill_id bigint,
    p_line_ids bigint[],
    p_profit_pct numeric,
    p_books_exchange_rate numeric,
    p_note text DEFAULT NULL::text,
    p_invoice_date date DEFAULT NULL::date
) RETURNS jsonb
    LANGUAGE plpgsql
    SECURITY DEFINER
    SET search_path TO public, money_kernel, pg_temp
    AS $$
DECLARE
  v_bill            money_kernel.bills;
  v_line            public.pp_order_lines%ROWTYPE;
  v_customer_id     bigint;
  v_txn_ccy         text;
  v_profit          numeric;
  v_rate            numeric;
  v_lines_json      jsonb := '[]'::jsonb;
  v_qty             numeric;
  v_source_price    numeric;
  v_billed_src      numeric;
  v_unit_bdt        numeric;
  v_line_total      numeric;
  v_desc            text;
  v_note            text;
  v_payload         jsonb;
  v_result          jsonb;
  v_seen            int := 0;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  IF p_line_ids IS NULL OR cardinality(p_line_ids) = 0 THEN
    RAISE EXCEPTION 'invalid_arguments: at least one line id required';
  END IF;

  v_profit := coalesce(p_profit_pct, 0);
  IF v_profit < 0 OR v_profit > 1000 THEN
    RAISE EXCEPTION 'invalid_arguments: profit_pct out of range';
  END IF;

  v_rate := coalesce(p_books_exchange_rate, 1);
  IF v_rate <= 0 THEN
    RAISE EXCEPTION 'invalid_arguments: books_exchange_rate must be positive';
  END IF;

  SELECT * INTO v_bill
  FROM money_kernel.bills b
  WHERE b.id = p_bill_id
    AND b.tenant_id = p_tenant_id
    AND b.kind = 'proxy_purchase_ar'
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: proxy purchase bill %', p_bill_id USING ERRCODE = 'P0002';
  END IF;

  IF v_bill.status <> 'draft' THEN
    RAISE EXCEPTION 'invalid_state: only draft bills can be updated (got %)', v_bill.status;
  END IF;

  v_customer_id := NULL;
  v_txn_ccy := NULL;

  FOR v_line IN
    SELECT l.*
    FROM public.pp_order_lines l
    WHERE l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL
      AND l.id = ANY(p_line_ids)
    ORDER BY l.id
    FOR UPDATE
  LOOP
    v_seen := v_seen + 1;

    IF v_line.ar_bill_id IS NOT NULL AND v_line.ar_bill_id IS DISTINCT FROM p_bill_id THEN
      RAISE EXCEPTION 'invalid_state: line % already has AR bill %', v_line.id, v_line.ar_bill_id;
    END IF;

    IF v_line.placement_status IS DISTINCT FROM 'local_warehouse' THEN
      RAISE EXCEPTION 'invalid_state: line % must be in local warehouse', v_line.id;
    END IF;

    IF v_customer_id IS NULL THEN
      v_customer_id := v_line.pp_customer_group_id;
    ELSIF v_customer_id IS DISTINCT FROM v_line.pp_customer_group_id THEN
      RAISE EXCEPTION 'invalid_arguments: all lines must share the same customer group';
    END IF;

    IF v_line.currency_code IS NULL OR btrim(v_line.currency_code) = '' THEN
      RAISE EXCEPTION 'invalid_state: line % has no currency_code', v_line.id;
    END IF;

    IF v_txn_ccy IS NULL THEN
      v_txn_ccy := upper(btrim(v_line.currency_code));
    ELSIF v_txn_ccy IS DISTINCT FROM upper(btrim(v_line.currency_code)) THEN
      RAISE EXCEPTION 'invalid_arguments: all lines must share the same currency';
    END IF;

    v_qty := coalesce(v_line.placed_qty, v_line.needed_qty);
    IF v_qty IS NULL OR v_qty <= 0 THEN
      RAISE EXCEPTION 'invalid_state: line % has no billable quantity', v_line.id;
    END IF;

    v_source_price := coalesce(v_line.unit_price, 0);
    IF v_source_price <= 0 THEN
      RAISE EXCEPTION 'invalid_state: line % has no unit price', v_line.id;
    END IF;

    IF upper(v_txn_ccy) = 'BDT' AND v_rate <> 1 THEN
      v_rate := 1;
    END IF;

    v_billed_src := round(v_source_price * (1 + v_profit / 100), 4);
    v_unit_bdt := round(v_billed_src * v_rate, 4);
    v_line_total := round(v_unit_bdt * v_qty, 2);

    v_desc := coalesce(
      nullif(btrim(v_line.product_name), ''),
      nullif(btrim(v_line.description), ''),
      nullif(btrim(v_line.url), ''),
      'Proxy purchase line'
    );

    v_lines_json := v_lines_json || jsonb_build_array(
      jsonb_build_object(
        'item_kind', 'charge',
        'description', v_desc,
        'quantity', v_qty,
        'unit_price', v_unit_bdt,
        'line_total', v_line_total,
        'source_entity', 'public.pp_order_lines',
        'source_id', v_line.id::text,
        'meta', jsonb_build_object(
          'pp_order_line_id', v_line.id,
          'url', v_line.url,
          'source_unit_price', v_source_price,
          'source_currency', v_txn_ccy,
          'billed_unit_source', v_billed_src,
          'profit_pct', v_profit,
          'books_exchange_rate', v_rate
        )
      )
    );
  END LOOP;

  IF v_seen <> cardinality(p_line_ids) THEN
    RAISE EXCEPTION 'invalid_arguments: one or more line ids not found';
  END IF;

  UPDATE public.pp_order_lines l
  SET ar_bill_id = NULL,
      updated_at = now()
  WHERE l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
    AND l.ar_bill_id = p_bill_id
    AND NOT (l.id = ANY(p_line_ids));

  UPDATE public.pp_order_lines l
  SET ar_bill_id = p_bill_id,
      updated_at = now()
  WHERE l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
    AND l.id = ANY(p_line_ids);

  v_note := nullif(btrim(coalesce(p_note, '')), '');

  v_payload := jsonb_build_object(
    'currency_code', 'BDT',
    'note', COALESCE(v_note, v_bill.note),
    'invoice_date', COALESCE(p_invoice_date, v_bill.invoice_date),
    'meta', COALESCE(v_bill.meta, '{}'::jsonb) || jsonb_build_object(
      'profit_pct', v_profit,
      'books_exchange_rate', v_rate,
      'txn_currency_code', v_txn_ccy,
      'pp_customer_group_id', v_customer_id
    ),
    'lines', v_lines_json
  );

  v_result := public.rpc_update_draft_bill_v2(p_tenant_id, p_bill_id, v_payload);

  RETURN v_result || jsonb_build_object(
    'line_ids', to_jsonb(p_line_ids),
    'pp_customer_group_id', v_customer_id,
    'profit_pct', v_profit,
    'books_exchange_rate', v_rate,
    'txn_currency_code', v_txn_ccy
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public.get_pp_ar_bill(bigint, bigint) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.update_pp_ar_bill_draft(bigint, bigint, bigint[], numeric, numeric, text, date) TO authenticated, service_role;