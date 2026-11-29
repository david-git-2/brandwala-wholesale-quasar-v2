-- Add web_purchase_price to pp_order_lines and support web purchase price + shipping fee in create_pp_ap_bill_from_lines.

ALTER TABLE "public"."pp_order_lines"
  ADD COLUMN IF NOT EXISTS "web_purchase_price" numeric;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_constraint
    WHERE conname = 'pp_order_lines_web_purchase_price_nonneg'
      AND conrelid = 'public.pp_order_lines'::regclass
  ) THEN
    ALTER TABLE "public"."pp_order_lines"
      ADD CONSTRAINT "pp_order_lines_web_purchase_price_nonneg"
      CHECK (("web_purchase_price" IS NULL OR "web_purchase_price" >= (0)::numeric));
  END IF;
END $$;

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_to_json"(
    "l" "public"."pp_order_lines",
    "p_shipment_id" bigint DEFAULT NULL::bigint,
    "p_shipment_status" "text" DEFAULT NULL::"text"
) RETURNS "jsonb"
    LANGUAGE "sql"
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
    'web_purchase_price', l.web_purchase_price,
    'currency_code', l.currency_code,
    'pp_supplier_group_id', l.pp_supplier_group_id,
    'shipment_id', p_shipment_id,
    'shipment_status', p_shipment_status,
    'is_added_to_cart', l.is_added_to_cart,
    'added_to_cart_at', l.added_to_cart_at,
    'placement_status', l.placement_status,
    'placed_qty', l.placed_qty,
    'origin_order_number', l.origin_order_number,
    'payment_ref', l.payment_ref,
    'received_qty', l.received_qty,
    'uk_refund_qty', l.uk_refund_qty,
    'uk_lost_qty', l.uk_lost_qty,
    'bill_id', l.bill_id,
    'ar_bill_id', l.ar_bill_id,
    'status', l.status,
    'created_at', l.created_at
  );
$$;

DROP FUNCTION IF EXISTS "public"."create_pp_ap_bill_from_lines"(bigint, bigint[], "text", "text", jsonb);

CREATE OR REPLACE FUNCTION "public"."create_pp_ap_bill_from_lines"(
    "p_tenant_id" bigint,
    "p_line_ids" bigint[],
    "p_currency_code" "text",
    "p_note" "text" DEFAULT NULL::"text",
    "p_quantities" jsonb DEFAULT NULL::jsonb,
    "p_web_purchase_prices" jsonb DEFAULT NULL::jsonb,
    "p_shipping_fee" numeric DEFAULT 0
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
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
  v_web_price     numeric;
  v_price         numeric;
  v_shipping_fee  numeric;
  v_line_total    numeric;
  v_desc          text;
  v_note          text;
  v_payload       jsonb;
  v_result        jsonb;
  v_bill_id       bigint;
  v_idem          text;
  v_seen          int := 0;
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  IF p_line_ids IS NULL OR cardinality(p_line_ids) = 0 THEN
    RAISE EXCEPTION 'invalid_arguments: at least one line id required';
  END IF;

  v_shipping_fee := COALESCE(p_shipping_fee, 0);
  IF v_shipping_fee < 0 THEN
    RAISE EXCEPTION 'invalid_arguments: shipping fee cannot be negative';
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

    v_qty := COALESCE(
      NULLIF((p_quantities->>v_line.id::text)::numeric, NULL),
      public._pp_order_line_ap_billable_qty(p_tenant_id, v_line.id)
    );
    IF v_qty IS NULL OR v_qty <= 0 THEN
      RAISE EXCEPTION 'invalid_state: line % has no remaining billable quantity', v_line.id;
    END IF;

    v_web_price := NULLIF((p_web_purchase_prices->>v_line.id::text)::numeric, NULL);
    IF v_web_price IS NOT NULL AND v_web_price < 0 THEN
      RAISE EXCEPTION 'invalid_arguments: web_purchase_price cannot be negative for line %', v_line.id;
    END IF;

    v_price := COALESCE(v_web_price, v_line.web_purchase_price, v_line.unit_price, 0);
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

  IF v_shipping_fee > 0 THEN
    v_lines_json := v_lines_json || jsonb_build_array(
      jsonb_build_object(
        'item_kind', 'charge',
        'description', 'Store shipping fee',
        'quantity', 1,
        'unit_price', round(v_shipping_fee, 2),
        'line_total', round(v_shipping_fee, 2),
        'meta', jsonb_build_object(
          'kind', 'store_shipping_fee',
          'pp_store_host', v_url_host
        )
      )
    );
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
  )::text;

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
      placed_qty = COALESCE(
        NULLIF((p_quantities->>l.id::text)::numeric, NULL),
        COALESCE(l.placed_qty, l.needed_qty)
      ),
      web_purchase_price = COALESCE(
        NULLIF((p_web_purchase_prices->>l.id::text)::numeric, NULL),
        l.web_purchase_price
      ),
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

ALTER FUNCTION "public"."create_pp_ap_bill_from_lines"(
  "p_tenant_id" bigint,
  "p_line_ids" bigint[],
  "p_currency_code" "text",
  "p_note" "text",
  "p_quantities" jsonb,
  "p_web_purchase_prices" jsonb,
  "p_shipping_fee" numeric
) OWNER TO "postgres";

GRANT EXECUTE ON FUNCTION "public"."create_pp_ap_bill_from_lines"(bigint, bigint[], "text", "text", jsonb, jsonb, numeric) TO authenticated;
GRANT EXECUTE ON FUNCTION "public"."create_pp_ap_bill_from_lines"(bigint, bigint[], "text", "text", jsonb, jsonb, numeric) TO service_role;
