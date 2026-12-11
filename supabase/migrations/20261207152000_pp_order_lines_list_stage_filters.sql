-- pp_order_lines list RPC: p_stages / p_statuses + UK warehouse stage matchers
CREATE OR REPLACE FUNCTION "public"."_pp_order_line_active_cargo_shipped_qty"(
    "p_tenant_id" bigint,
    "p_line_id" bigint
) RETURNS numeric
    LANGUAGE "sql"
    STABLE
    AS $$
  SELECT COALESCE(
    sum(GREATEST(0, sl.qty - COALESCE(sl.returned_to_uk_qty, 0))),
    0
  )
  FROM public.pp_shipment_line sl
  INNER JOIN public.pp_shipment s
    ON s.id = sl.shipment_id
    AND s.tenant_id = p_tenant_id
    AND s.deleted_at IS NULL
    AND s.status <> 'cancelled'
  WHERE sl.tenant_id = p_tenant_id
    AND sl.order_line_id = p_line_id
    AND sl.deleted_at IS NULL;
$$;

ALTER FUNCTION "public"."_pp_order_line_active_cargo_shipped_qty"(bigint, bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_uk_good_qty"(
    "p_tenant_id" bigint,
    "p_line_id" bigint
) RETURNS numeric
    LANGUAGE "sql"
    STABLE
    AS $$
  SELECT COALESCE(sum(opi.received_qty), 0)
  FROM public.pp_origin_parcel_items opi
  INNER JOIN public.pp_purchase_batches b
    ON b.id = opi.purchase_batch_id
    AND b.tenant_id = p_tenant_id
    AND b.order_line_id = p_line_id
    AND b.deleted_at IS NULL
  WHERE opi.tenant_id = p_tenant_id
    AND opi.item_condition = 'good';
$$;

ALTER FUNCTION "public"."_pp_order_line_uk_good_qty"(bigint, bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_uk_ready_qty"(
    "p_tenant_id" bigint,
    "p_line_id" bigint
) RETURNS numeric
    LANGUAGE "sql"
    STABLE
    AS $$
  SELECT GREATEST(
    0,
    public._pp_order_line_uk_good_qty(p_tenant_id, p_line_id)
      - public._pp_order_line_active_cargo_shipped_qty(p_tenant_id, p_line_id)
  );
$$;

ALTER FUNCTION "public"."_pp_order_line_uk_ready_qty"(bigint, bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_matches_stage"(
    "p_tenant_id" bigint,
    "l" "public"."pp_order_lines",
    "p_stage" "text"
) RETURNS boolean
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_placed_sum numeric := 0;
  v_uk_good numeric := 0;
  v_uk_refund numeric := 0;
  v_uk_lost numeric := 0;
  v_open_complaint numeric := 0;
  v_uk_pending numeric := 0;
  v_unplaced_open numeric := 0;
BEGIN
  CASE p_stage
    WHEN 'unassigned_supplier' THEN
      RETURN l.pp_supplier_group_id IS NULL;
    WHEN 'in_cart' THEN
      RETURN COALESCE(l.cart_qty, 0) > 0
        AND COALESCE(l.placed_qty, 0) < l.needed_qty;
    WHEN 'in_flight' THEN
      RETURN COALESCE(l.in_flight_qty, 0) > 0;
    WHEN 'local_warehouse' THEN
      RETURN COALESCE(l.local_warehouse_qty, 0) > 0;
    WHEN 'delivered' THEN
      RETURN COALESCE(l.delivered_qty, 0) > 0;
    WHEN 'cancelled' THEN
      RETURN COALESCE(l.cancelled_qty, 0) > 0 OR l.status = 'cancelled';
    WHEN 'uk_ready' THEN
      RETURN public._pp_order_line_uk_ready_qty(p_tenant_id, l.id) > 0;
    ELSE
      NULL;
  END CASE;

  SELECT
    COALESCE(sum(b.placed_qty), 0),
    COALESCE(sum(b.uk_refund_qty), 0),
    COALESCE(sum(b.uk_lost_qty), 0)
  INTO v_placed_sum, v_uk_refund, v_uk_lost
  FROM public.pp_purchase_batches b
  WHERE b.tenant_id = p_tenant_id
    AND b.order_line_id = l.id
    AND b.deleted_at IS NULL;

  IF v_placed_sum = 0 THEN
    v_placed_sum := COALESCE(l.placed_qty, 0);
  END IF;

  v_uk_good := public._pp_order_line_uk_good_qty(p_tenant_id, l.id);

  SELECT COALESCE(sum(c.qty), 0) INTO v_open_complaint
  FROM public.pp_uk_complaints c
  INNER JOIN public.pp_purchase_batches b
    ON b.id = c.purchase_batch_id
    AND b.tenant_id = p_tenant_id
    AND b.order_line_id = l.id
    AND b.deleted_at IS NULL
  WHERE c.tenant_id = p_tenant_id
    AND c.status = 'open';

  v_uk_pending := GREATEST(0, v_placed_sum - v_uk_good - v_open_complaint - v_uk_refund - v_uk_lost);
  v_unplaced_open := GREATEST(0, l.needed_qty - v_placed_sum - COALESCE(l.cancelled_qty, 0));

  CASE p_stage
    WHEN 'unplaced' THEN RETURN v_unplaced_open > 0;
    WHEN 'uk_pending' THEN RETURN v_uk_pending > 0;
    WHEN 'open_complaint' THEN RETURN v_open_complaint > 0;
    WHEN 'no_parcel' THEN
      RETURN EXISTS (
        SELECT 1
        FROM public.pp_purchase_batches b
        WHERE b.tenant_id = p_tenant_id
          AND b.order_line_id = l.id
          AND b.deleted_at IS NULL
      )
      AND EXISTS (
        SELECT 1
        FROM public.pp_purchase_batches b
        WHERE b.tenant_id = p_tenant_id
          AND b.order_line_id = l.id
          AND b.deleted_at IS NULL
          AND NOT EXISTS (
            SELECT 1
            FROM public.pp_origin_parcels p
            WHERE p.tenant_id = p_tenant_id
              AND p.purchase_batch_id = b.id
          )
      );
    WHEN 'refunded_lost' THEN
      RETURN v_uk_refund > 0
        OR v_uk_lost > 0
        OR COALESCE(l.local_lost_qty, 0) > 0
        OR COALESCE(l.local_damaged_qty, 0) > 0;
    ELSE
      RETURN false;
  END CASE;
END;
$$;

ALTER FUNCTION "public"."_pp_order_line_matches_stage"(bigint, "public"."pp_order_lines", text) OWNER TO "postgres";

DROP FUNCTION IF EXISTS "public"."list_pp_order_lines"(
  bigint,
  bigint,
  bigint,
  bigint,
  bigint,
  text[],
  text[],
  boolean,
  boolean
);

CREATE OR REPLACE FUNCTION "public"."list_pp_order_lines"(
    "p_tenant_id" bigint,
    "p_pp_customer_group_id" bigint DEFAULT NULL::bigint,
    "p_pp_supplier_group_id" bigint DEFAULT NULL::bigint,
    "p_shipment_id" bigint DEFAULT NULL::bigint,
    "p_purchase_request_id" bigint DEFAULT NULL::bigint,
    "p_placement_statuses" "text"[] DEFAULT NULL::"text"[],
    "p_url_hosts" "text"[] DEFAULT NULL::"text"[],
    "p_unbilled_ap" boolean DEFAULT NULL::boolean,
    "p_unbilled_ar" boolean DEFAULT NULL::boolean,
    "p_stages" "text"[] DEFAULT NULL::"text"[],
    "p_statuses" "text"[] DEFAULT NULL::"text"[]
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  RETURN (
    SELECT COALESCE(
      jsonb_agg(
        public._pp_order_line_to_json(l, ship.shipment_id, ship.shipment_status)
        || jsonb_build_object(
          'customer_group_name', cg.name,
          'supplier_group_name', sg.name,
          'request_number', req.request_number,
          'request_bucket_instructions', req.bucket_instructions,
          'invoice_no', b.invoice_no,
          'ar_invoice_no', arb.invoice_no,
          'ap_bills', public._pp_order_line_linked_bills_json(p_tenant_id, l.id, 'proxy_purchase_ap'),
          'ar_bills', public._pp_order_line_linked_bills_json(p_tenant_id, l.id, 'proxy_purchase_ar'),
          'shipment_allocations', public._pp_order_line_shipments_json(p_tenant_id, l.id),
          'shipped_qty', public._pp_order_line_shipped_qty(p_tenant_id, l.id),
          'ap_billed_qty', public._pp_order_line_billed_qty(p_tenant_id, l.id, 'proxy_purchase_ap'),
          'ar_billed_qty', public._pp_order_line_billed_qty(p_tenant_id, l.id, 'proxy_purchase_ar')
        )
        ORDER BY l.created_at DESC, l.id DESC
      ),
      '[]'::jsonb
    )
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
    LEFT JOIN money_kernel.bills b
      ON b.id = l.bill_id
      AND b.tenant_id = p_tenant_id
    LEFT JOIN money_kernel.bills arb
      ON arb.id = l.ar_bill_id
      AND arb.tenant_id = p_tenant_id
    WHERE l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL
      AND (p_pp_customer_group_id IS NULL OR l.pp_customer_group_id = p_pp_customer_group_id)
      AND (p_pp_supplier_group_id IS NULL OR l.pp_supplier_group_id = p_pp_supplier_group_id)
      AND (
        p_shipment_id IS NULL
        OR EXISTS (
          SELECT 1
          FROM public.pp_shipment_line slf
          WHERE slf.tenant_id = p_tenant_id
            AND slf.order_line_id = l.id
            AND slf.shipment_id = p_shipment_id
            AND slf.deleted_at IS NULL
        )
      )
      AND (p_purchase_request_id IS NULL OR l.purchase_request_id = p_purchase_request_id)
      AND (
        p_placement_statuses IS NULL
        OR cardinality(p_placement_statuses) = 0
        OR l.placement_status = ANY(p_placement_statuses)
      )
      AND (
        p_url_hosts IS NULL
        OR cardinality(p_url_hosts) = 0
        OR public._pp_order_line_url_host(l.url) = ANY(p_url_hosts)
      )
      AND (
        p_unbilled_ap IS NOT TRUE
        OR public._pp_order_line_ap_billable_qty(p_tenant_id, l.id) > 0
      )
      AND (
        p_unbilled_ar IS NOT TRUE
        OR public._pp_order_line_ar_billable_qty(p_tenant_id, l.id) > 0
      )
      AND (
        p_stages IS NULL
        OR cardinality(p_stages) = 0
        OR EXISTS (
          SELECT 1
          FROM unnest(p_stages) AS st(stage)
          WHERE public._pp_order_line_matches_stage(p_tenant_id, l, st.stage)
        )
      )
      AND (
        p_statuses IS NULL
        OR cardinality(p_statuses) = 0
        OR l.status = ANY (p_statuses)
      )
  );
END;
$$;

ALTER FUNCTION "public"."list_pp_order_lines"(
  "p_tenant_id" bigint,
  "p_pp_customer_group_id" bigint,
  "p_pp_supplier_group_id" bigint,
  "p_shipment_id" bigint,
  "p_purchase_request_id" bigint,
  "p_placement_statuses" "text"[],
  "p_url_hosts" "text"[],
  "p_unbilled_ap" boolean,
  "p_unbilled_ar" boolean,
  "p_stages" "text"[],
  "p_statuses" "text"[]
) OWNER TO "postgres";

GRANT ALL ON FUNCTION public.list_pp_order_lines(bigint, bigint, bigint, bigint, bigint, text[], text[], boolean, boolean, text[], text[]) TO anon, authenticated, service_role;
