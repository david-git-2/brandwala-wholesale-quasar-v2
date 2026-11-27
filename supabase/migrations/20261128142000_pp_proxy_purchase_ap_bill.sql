-- Proxy purchase AP bills: line bill_id, kernel kind, create/list RPCs

ALTER TABLE public.pp_order_lines
  ADD COLUMN IF NOT EXISTS bill_id bigint;

CREATE INDEX IF NOT EXISTS pp_order_lines_bill_id_active_idx
  ON public.pp_order_lines (bill_id)
  WHERE deleted_at IS NULL AND bill_id IS NOT NULL;

INSERT INTO money_kernel.bill_kind_registry
  (kind, numbering_prefix, required_meta, can_be_paid, description)
VALUES
  ('proxy_purchase_ap', 'AP-PP', '{}', true, 'Proxy purchase supplier AP bill')
ON CONFLICT (kind) DO NOTHING;

CREATE OR REPLACE FUNCTION public._desk_kernel_kind_invoice_type(p_kind text)
RETURNS text
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT CASE
    WHEN p_kind IN ('shipment_cost_ap', 'dropship_courier_ap', 'proxy_purchase_ap') THEN 'ap'
    WHEN p_kind = 'sales_invoice_wholesale' THEN 'wholesale'
    WHEN p_kind = 'sales_invoice_retail' THEN 'retail'
    WHEN p_kind = 'sales_invoice_dropship' THEN 'dropship'
    WHEN p_kind = 'dropship_courier_ar' THEN 'dropship'
    WHEN p_kind LIKE 'sales_invoice_%' THEN 'wholesale'
    WHEN p_kind IN ('credit_note', 'debit_note') THEN 'ar'
    ELSE 'ap'
  END;
$$;

CREATE OR REPLACE FUNCTION public._pp_order_line_to_json(
    l public.pp_order_lines,
    p_shipment_status text DEFAULT NULL::text
) RETURNS jsonb
    LANGUAGE sql
    IMMUTABLE
AS $$
  SELECT jsonb_build_object(
    'id', l.id,
    'purchase_request_id', l.purchase_request_id,
    'pp_customer_group_id', l.pp_customer_group_id,
    'url', l.url,
    'tracking_url', l.tracking_url,
    'needed_qty', l.needed_qty,
    'description', l.description,
    'product_name', l.product_name,
    'image_url', l.image_url,
    'unit_price', l.unit_price,
    'pp_supplier_group_id', l.pp_supplier_group_id,
    'shipment_id', l.shipment_id,
    'shipment_status', p_shipment_status,
    'is_added_to_cart', l.is_added_to_cart,
    'added_to_cart_at', l.added_to_cart_at,
    'placement_status', l.placement_status,
    'placed_qty', l.placed_qty,
    'received_qty', l.received_qty,
    'bill_id', l.bill_id,
    'status', l.status,
    'created_at', l.created_at
  );
$$;

-- Functions body copied from supabase/schemas/proxy_purchase/03_rpcs.sql (get + create)

CREATE OR REPLACE FUNCTION public.get_pp_order_lines_by_ids(
    p_tenant_id bigint,
    p_line_ids bigint[]
) RETURNS jsonb
    LANGUAGE plpgsql
    STABLE
    SECURITY DEFINER
    SET search_path TO public
AS $$
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  IF p_line_ids IS NULL OR cardinality(p_line_ids) = 0 THEN
    RETURN '[]'::jsonb;
  END IF;

  RETURN (
    SELECT COALESCE(
      jsonb_agg(
        public._pp_order_line_to_json(l, s.status)
        || jsonb_build_object(
          'customer_group_name', cg.name,
          'supplier_group_name', sg.name,
          'request_number', req.request_number,
          'request_bucket_instructions', req.bucket_instructions
        )
        ORDER BY l.id ASC
      ),
      '[]'::jsonb
    )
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
      AND l.id = ANY(p_line_ids)
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.create_pp_ap_bill_from_lines(
    p_tenant_id bigint,
    p_line_ids bigint[],
    p_currency_code text,
    p_note text DEFAULT NULL::text
) RETURNS jsonb
    LANGUAGE plpgsql
    SECURITY DEFINER
    SET search_path TO public, money_kernel, pg_temp
AS $$
DECLARE
  v_line          public.pp_order_lines%ROWTYPE;
  v_supplier_id   bigint;
  v_url_host      text;
  v_from_profile  bigint;
  v_to_profile    bigint;
  v_currency      text;
  v_lines_json    jsonb := '[]'::jsonb;
  v_qty           numeric;
  v_price         numeric;
  v_line_total    numeric;
  v_desc          text;
  v_note          text;
  v_payload       jsonb;
  v_result        jsonb;
  v_bill_id       bigint;
  v_idem          text;
  v_seen          int := 0;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  IF p_line_ids IS NULL OR cardinality(p_line_ids) = 0 THEN
    RAISE EXCEPTION 'invalid_arguments: at least one line id required';
  END IF;

  v_currency := upper(btrim(COALESCE(p_currency_code, 'BDT')));
  IF NOT EXISTS (SELECT 1 FROM public.global_currencies c WHERE c.code = v_currency) THEN
    RAISE EXCEPTION 'invalid_arguments: currency % not in global_currencies', v_currency;
  END IF;

  v_supplier_id := NULL;
  v_url_host := NULL;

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

    IF v_line.bill_id IS NOT NULL THEN
      RAISE EXCEPTION 'invalid_state: line % already has bill %', v_line.id, v_line.bill_id;
    END IF;

    IF v_line.pp_supplier_group_id IS NULL THEN
      RAISE EXCEPTION 'invalid_state: line % has no supplier group', v_line.id;
    END IF;

    IF v_supplier_id IS NULL THEN
      v_supplier_id := v_line.pp_supplier_group_id;
    ELSIF v_supplier_id IS DISTINCT FROM v_line.pp_supplier_group_id THEN
      RAISE EXCEPTION 'invalid_arguments: all lines must share the same supplier group';
    END IF;

    IF v_url_host IS NULL THEN
      v_url_host := public._pp_order_line_url_host(v_line.url);
    ELSIF v_url_host IS DISTINCT FROM public._pp_order_line_url_host(v_line.url) THEN
      RAISE EXCEPTION 'invalid_arguments: all lines must share the same store URL host';
    END IF;

    v_qty := COALESCE(v_line.placed_qty, v_line.needed_qty);
    IF v_qty IS NULL OR v_qty <= 0 THEN
      RAISE EXCEPTION 'invalid_state: line % has no billable quantity', v_line.id;
    END IF;

    v_price := COALESCE(v_line.unit_price, 0);
    IF v_price <= 0 THEN
      RAISE EXCEPTION 'invalid_state: line % has no unit price', v_line.id;
    END IF;

    v_line_total := round(v_qty * v_price, 2);
    v_desc := COALESCE(
      NULLIF(btrim(v_line.product_name), ''),
      NULLIF(btrim(v_line.description), ''),
      NULLIF(btrim(v_line.url), ''),
      'Proxy purchase line'
    );

    v_lines_json := v_lines_json || jsonb_build_array(
      jsonb_build_object(
        'item_kind', 'charge',
        'description', v_desc,
        'quantity', v_qty,
        'unit_price', v_price,
        'line_total', v_line_total,
        'source_entity', 'public.pp_order_lines',
        'source_id', v_line.id::text,
        'meta', jsonb_build_object(
          'pp_order_line_id', v_line.id,
          'url', v_line.url
        )
      )
    );
  END LOOP;

  IF v_seen <> cardinality(p_line_ids) THEN
    RAISE EXCEPTION 'invalid_arguments: one or more line ids not found';
  END IF;

  SELECT g.profile_id INTO v_to_profile
  FROM public.pp_people_group g
  WHERE g.id = v_supplier_id
    AND g.tenant_id = p_tenant_id
    AND g.deleted_at IS NULL
    AND g.type = 'supplier';

  IF v_to_profile IS NULL THEN
    RAISE EXCEPTION 'invalid_state: supplier group % has no profile', v_supplier_id;
  END IF;

  v_from_profile := public._shipment_cost_ap_ensure_public_from_profile(p_tenant_id);
  IF v_from_profile IS NULL THEN
    RAISE EXCEPTION 'invalid_state: tenant self profile missing';
  END IF;

  v_note := COALESCE(
    NULLIF(btrim(p_note), ''),
    NULLIF(btrim(v_url_host), '')
  );

  v_idem := 'pp-ap-lines-' || p_tenant_id::text || '-'
    || md5(array_to_string(ARRAY(SELECT unnest(p_line_ids) ORDER BY 1), ','));

  v_payload := jsonb_build_object(
    'tenant_id', p_tenant_id,
    'kind', 'proxy_purchase_ap',
    'currency_code', v_currency,
    'from_profile_id', v_from_profile,
    'to_profile_id', v_to_profile,
    'counterparty_profile_id', v_to_profile,
    'source_type', 'proxy_purchase',
    'note', v_note,
    'idempotency_key', v_idem,
    'meta', jsonb_build_object(
      'pp_supplier_group_id', v_supplier_id,
      'pp_store_host', v_url_host
    ),
    'lines', v_lines_json
  );

  v_result := public.rpc_create_bill(v_payload);
  v_bill_id := NULLIF(v_result->>'bill_id', '')::bigint;

  IF v_bill_id IS NULL THEN
    RAISE EXCEPTION 'create_bill_failed: missing bill_id';
  END IF;

  UPDATE public.pp_order_lines l
  SET bill_id = v_bill_id,
      updated_at = now()
  WHERE l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
    AND l.id = ANY(p_line_ids);

  RETURN v_result || jsonb_build_object(
    'line_ids', to_jsonb(p_line_ids),
    'pp_supplier_group_id', v_supplier_id,
    'store_host', v_url_host
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public.get_pp_order_lines_by_ids(bigint, bigint[]) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_pp_order_lines_by_ids(bigint, bigint[]) TO service_role;
GRANT EXECUTE ON FUNCTION public.create_pp_ap_bill_from_lines(bigint, bigint[], text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.create_pp_ap_bill_from_lines(bigint, bigint[], text, text) TO service_role;