-- Remove dropped pp_order_lines.received_qty / uk_refund_qty / uk_lost_qty from RPCs.

-- Drop leftover overloads that still referenced pp_order_lines.received_qty.
DROP FUNCTION IF EXISTS public.update_pp_order_line_staff(
  bigint, bigint, text, numeric, text, text, text, text,
  numeric, bigint, boolean, text, numeric, numeric, text, numeric, numeric, text[], text
);
DROP FUNCTION IF EXISTS public.update_pp_order_line_staff(
  bigint, bigint, text, numeric, text, text, text, text,
  numeric, bigint, boolean, text, numeric, numeric, text, bigint, text
);
DROP FUNCTION IF EXISTS public.add_pp_order_line_staff(
  bigint, bigint, text, numeric, text, text, text, text,
  numeric, bigint, boolean, text, numeric, numeric, text[], text
);
DROP FUNCTION IF EXISTS public.add_pp_order_line_staff(
  bigint, bigint, text, numeric, text, text, text, text,
  numeric, bigint, boolean, text, numeric, numeric, text[], text, text, text[]
);
DROP FUNCTION IF EXISTS public.update_pp_order_line_supplier(
  bigint, bigint, bigint, numeric, text, text, text, numeric, numeric, numeric
);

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
    'tracking_url', COALESCE(l.tracking_urls[1], l.tracking_url),
    'tracking_urls', to_jsonb(COALESCE(l.tracking_urls, '{}'::text[])),
    'tracking_id', COALESCE(l.tracking_ids[1], l.tracking_id),
    'tracking_ids', to_jsonb(COALESCE(l.tracking_ids, '{}'::text[])),
    'needed_qty', l.needed_qty,
    'cart_qty', l.cart_qty,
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
    'in_flight_qty', l.in_flight_qty,
    'local_warehouse_qty', l.local_warehouse_qty,
    'delivered_qty', l.delivered_qty,
    'local_lost_qty', l.local_lost_qty,
    'local_damaged_qty', l.local_damaged_qty,
    'bill_id', l.bill_id,
    'ar_bill_id', l.ar_bill_id,
    'status', l.status,
    'created_at', l.created_at
  );
$$;

ALTER FUNCTION "public"."_pp_order_line_to_json"("public"."pp_order_lines", bigint, "text") OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_allocatable_qty"(
    "p_tenant_id" bigint,
    "p_line_id" bigint
) RETURNS numeric
    LANGUAGE "sql"
    STABLE
    AS $$
  SELECT GREATEST(
    l.needed_qty
      - public._pp_order_line_batch_refund_sum(p_tenant_id, p_line_id)
      - public._pp_order_line_batch_lost_sum(p_tenant_id, p_line_id),
    0
  )
  FROM public.pp_order_lines l
  WHERE l.tenant_id = p_tenant_id
    AND l.id = p_line_id
    AND l.deleted_at IS NULL;
$$;

ALTER FUNCTION "public"."_pp_order_line_allocatable_qty"(bigint, bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_ap_billable_qty"(
    "p_tenant_id" bigint,
    "p_line_id" bigint
) RETURNS numeric
    LANGUAGE "sql"
    STABLE
    AS $$
  SELECT GREATEST(
    COALESCE(l.placed_qty, 0)
      - public._pp_order_line_batch_refund_sum(p_tenant_id, p_line_id)
      - public._pp_order_line_billed_qty(p_tenant_id, p_line_id, 'proxy_purchase_ap'),
    0
  )
  FROM public.pp_order_lines l
  WHERE l.tenant_id = p_tenant_id
    AND l.id = p_line_id
    AND l.deleted_at IS NULL;
$$;

ALTER FUNCTION "public"."_pp_order_line_ap_billable_qty"(bigint, bigint) OWNER TO "postgres";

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
  v_has_active_transit boolean;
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

  IF v_line.placement_status IN ('cancelled', 'draft')
     OR v_line.status IN ('draft', 'cancelled') THEN
    RETURN;
  END IF;

  v_needed := v_line.needed_qty;
  v_refund := public._pp_order_line_batch_refund_sum(p_tenant_id, p_line_id);
  v_uk_lost := public._pp_order_line_batch_lost_sum(p_tenant_id, p_line_id);
  v_local := public._pp_order_line_local_received_sum(p_tenant_id, p_line_id);

  SELECT COALESCE(sum(sl.local_damaged_qty), 0),
         COALESCE(bool_or(s.status <> 'delivered'), false)
  INTO v_damaged, v_has_active_transit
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
           CASE WHEN s.status IN ('cargo_warehouse', 'in_flight', 'local_warehouse', 'delivered')
             THEN GREATEST(0, sl.qty - sl.cargo_received_qty)
             ELSE 0
           END
         ), 0)
         + COALESCE(sum(
           CASE WHEN s.status IN ('local_warehouse', 'delivered')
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

  IF NOT v_has_active_transit
     AND v_refund + v_uk_lost + v_local + v_damaged + v_accounted >= v_needed THEN
    v_placement := 'delivered';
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
