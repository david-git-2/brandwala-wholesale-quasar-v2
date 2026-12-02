-- Expose purchase_batches on order line list RPCs and add dedicated RPCs
-- to upsert/delete individual (origin_order_number, placed_qty) batches
-- under a single order line (1 line = 1 supplier, 1..N store order numbers).

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_purchase_batches_json"(
    "p_tenant_id" bigint,
    "p_order_line_id" bigint
) RETURNS "jsonb"
    LANGUAGE "sql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', b.id,
        'origin_order_number', b.origin_order_number,
        'placed_qty', b.placed_qty,
        'web_purchase_price', b.web_purchase_price,
        'currency_code', b.currency_code,
        'payment_ref', b.payment_ref,
        'uk_good_received', COALESCE((
          SELECT SUM(opi.received_qty)
          FROM public.pp_origin_parcel_items opi
          WHERE opi.purchase_batch_id = b.id
            AND opi.tenant_id = p_tenant_id
            AND opi.item_condition = 'good'
        ), 0),
        'uk_refund_qty', COALESCE(b.uk_refund_qty, 0),
        'uk_lost_qty', COALESCE(b.uk_lost_qty, 0),
        'created_at', b.created_at
      )
      ORDER BY b.id ASC
    ),
    '[]'::jsonb
  )
  FROM public.pp_purchase_batches b
  WHERE b.tenant_id = p_tenant_id
    AND b.order_line_id = p_order_line_id
    AND b.deleted_at IS NULL;
$$;

ALTER FUNCTION "public"."_pp_order_line_purchase_batches_json"(bigint, bigint) OWNER TO "postgres";
GRANT ALL ON FUNCTION "public"."_pp_order_line_purchase_batches_json"(bigint, bigint) TO "anon", "authenticated", "service_role";

-- Update list_pp_order_lines_for_supplier to include purchase_batches
CREATE OR REPLACE FUNCTION "public"."list_pp_order_lines_for_supplier"(
    "p_tenant_id" bigint,
    "p_people_group_member_id" bigint DEFAULT NULL::bigint,
    "p_exclude_placement_statuses" "text"[] DEFAULT NULL::"text"[],
    "p_placement_statuses" "text"[] DEFAULT NULL::"text"[]
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_group_id bigint;
BEGIN
  SELECT r.people_group_id INTO v_group_id
  FROM public._pp_resolve_proxy_supplier_member(p_tenant_id, p_people_group_member_id) r
  LIMIT 1;

  IF v_group_id IS NULL THEN
    RAISE EXCEPTION 'Proxy supplier membership required' USING ERRCODE = '42501';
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
          'purchase_batches', public._pp_order_line_purchase_batches_json(p_tenant_id, l.id)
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
    WHERE l.tenant_id = p_tenant_id
      AND l.pp_supplier_group_id IS NOT NULL
      AND l.pp_supplier_group_id = v_group_id
      AND l.deleted_at IS NULL
      AND (
        p_exclude_placement_statuses IS NULL
        OR cardinality(p_exclude_placement_statuses) = 0
        OR NOT (l.placement_status = ANY (p_exclude_placement_statuses))
      )
      AND (
        p_placement_statuses IS NULL
        OR cardinality(p_placement_statuses) = 0
        OR l.placement_status = ANY (p_placement_statuses)
      )
  );
END;
$$;

-- Update list_pp_order_lines to include purchase_batches
CREATE OR REPLACE FUNCTION "public"."list_pp_order_lines"(
    "p_tenant_id" bigint,
    "p_pp_customer_group_id" bigint DEFAULT NULL::bigint,
    "p_pp_supplier_group_id" bigint DEFAULT NULL::bigint,
    "p_shipment_id" bigint DEFAULT NULL::bigint,
    "p_purchase_request_id" bigint DEFAULT NULL::bigint,
    "p_placement_statuses" "text"[] DEFAULT NULL::"text"[],
    "p_url_hosts" "text"[] DEFAULT NULL::"text"[],
    "p_unbilled_ap" boolean DEFAULT NULL::boolean,
    "p_unbilled_ar" boolean DEFAULT NULL::boolean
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
          'ar_billed_qty', public._pp_order_line_billed_qty(p_tenant_id, l.id, 'proxy_purchase_ar'),
          'purchase_batches', public._pp_order_line_purchase_batches_json(p_tenant_id, l.id)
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
  );
END;
$$;

-- Helper: sync pp_order_lines aggregate placed_qty, origin_order_number, and placement_status from its active batches
CREATE OR REPLACE FUNCTION "public"."_pp_sync_order_line_from_batches"(
    "p_tenant_id" bigint,
    "p_order_line_id" bigint
) RETURNS void
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_line public.pp_order_lines%ROWTYPE;
  v_total_placed numeric := 0;
  v_first_origin text;
  v_next_placement text;
BEGIN
  SELECT * INTO v_line
  FROM public.pp_order_lines l
  WHERE l.id = p_order_line_id
    AND l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RETURN;
  END IF;

  SELECT
    COALESCE(SUM(b.placed_qty), 0),
    (
      SELECT b2.origin_order_number
      FROM public.pp_purchase_batches b2
      WHERE b2.tenant_id = p_tenant_id
        AND b2.order_line_id = p_order_line_id
        AND b2.deleted_at IS NULL
      ORDER BY b2.id ASC
      LIMIT 1
    )
  INTO v_total_placed, v_first_origin
  FROM public.pp_purchase_batches b
  WHERE b.tenant_id = p_tenant_id
    AND b.order_line_id = p_order_line_id
    AND b.deleted_at IS NULL;

  IF v_total_placed > 0 THEN
    v_next_placement := 'order_placed';
  ELSIF v_line.placement_status = 'order_placed' THEN
    v_next_placement := CASE WHEN v_line.is_added_to_cart THEN 'added_to_cart' ELSE 'not_in_cart' END;
  ELSE
    v_next_placement := v_line.placement_status;
  END IF;

  UPDATE public.pp_order_lines l
  SET placed_qty = NULLIF(v_total_placed, 0),
      origin_order_number = v_first_origin,
      placement_status = v_next_placement,
      status = public.pp_derive_order_line_status_from_placement(v_next_placement),
      updated_at = now()
  WHERE l.id = p_order_line_id
    AND l.tenant_id = p_tenant_id;

  PERFORM public.pp_recompute_order_line_placement(p_tenant_id, p_order_line_id);
END;
$$;

ALTER FUNCTION "public"."_pp_sync_order_line_from_batches"(bigint, bigint) OWNER TO "postgres";

-- RPC: Add or update a purchase batch (Order # + Ordered qty) on an order line (staff or supplier)
CREATE OR REPLACE FUNCTION "public"."upsert_pp_order_line_purchase_batch"(
    "p_tenant_id" bigint,
    "p_order_line_id" bigint,
    "p_origin_order_number" "text",
    "p_placed_qty" numeric,
    "p_batch_id" bigint DEFAULT NULL::bigint,
    "p_payment_ref" "text" DEFAULT NULL::"text",
    "p_web_purchase_price" numeric DEFAULT NULL::numeric,
    "p_people_group_member_id" bigint DEFAULT NULL::bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_supplier_group_id bigint;
  v_line public.pp_order_lines%ROWTYPE;
  v_origin text := nullif(trim(coalesce(p_origin_order_number, '')), '');
  v_payment text := nullif(trim(coalesce(p_payment_ref, '')), '');
  v_currency text;
BEGIN
  SELECT * INTO v_line
  FROM public.pp_order_lines l
  WHERE l.id = p_order_line_id
    AND l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Order line not found' USING ERRCODE = 'P0002';
  END IF;

  IF p_people_group_member_id IS NOT NULL THEN
    SELECT r.people_group_id INTO v_supplier_group_id
    FROM public._pp_resolve_proxy_supplier_member(p_tenant_id, p_people_group_member_id) r
    LIMIT 1;

    IF v_supplier_group_id IS NULL OR v_line.pp_supplier_group_id IS DISTINCT FROM v_supplier_group_id THEN
      RAISE EXCEPTION 'Not allowed for this order line' USING ERRCODE = '42501';
    END IF;
  ELSIF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  IF v_line.pp_supplier_group_id IS NULL THEN
    RAISE EXCEPTION 'Assign a supplier before recording an order placement' USING ERRCODE = '22023';
  END IF;

  IF v_origin IS NULL THEN
    RAISE EXCEPTION 'Store Order # is required' USING ERRCODE = '22023';
  END IF;

  IF p_placed_qty IS NULL OR p_placed_qty <= 0 THEN
    RAISE EXCEPTION 'Ordered quantity must be greater than 0' USING ERRCODE = '22023';
  END IF;

  v_currency := COALESCE(nullif(upper(btrim(coalesce(v_line.currency_code, ''))), ''), 'GBP');

  IF p_batch_id IS NOT NULL THEN
    UPDATE public.pp_purchase_batches b
    SET origin_order_number = v_origin,
        placed_qty = p_placed_qty,
        payment_ref = COALESCE(v_payment, b.payment_ref),
        web_purchase_price = COALESCE(p_web_purchase_price, b.web_purchase_price),
        updated_at = now()
    WHERE b.id = p_batch_id
      AND b.tenant_id = p_tenant_id
      AND b.order_line_id = p_order_line_id
      AND b.deleted_at IS NULL;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Purchase batch not found' USING ERRCODE = 'P0002';
    END IF;
  ELSE
    PERFORM public._pp_upsert_purchase_batch(
      p_tenant_id,
      p_order_line_id,
      v_line.pp_supplier_group_id,
      v_origin,
      COALESCE(v_payment, v_line.payment_ref),
      v_currency,
      p_placed_qty,
      COALESCE(p_web_purchase_price, v_line.web_purchase_price)
    );
  END IF;

  PERFORM public._pp_sync_order_line_from_batches(p_tenant_id, p_order_line_id);

  RETURN public._pp_order_line_purchase_batches_json(p_tenant_id, p_order_line_id);
END;
$$;

ALTER FUNCTION "public"."upsert_pp_order_line_purchase_batch"(bigint, bigint, text, numeric, bigint, text, numeric, bigint) OWNER TO "postgres";
GRANT ALL ON FUNCTION "public"."upsert_pp_order_line_purchase_batch"(bigint, bigint, text, numeric, bigint, text, numeric, bigint) TO "anon", "authenticated", "service_role";

-- RPC: Delete an unreceived, unbilled purchase batch on an order line
CREATE OR REPLACE FUNCTION "public"."delete_pp_order_line_purchase_batch"(
    "p_tenant_id" bigint,
    "p_batch_id" bigint,
    "p_people_group_member_id" bigint DEFAULT NULL::bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_batch public.pp_purchase_batches%ROWTYPE;
  v_line public.pp_order_lines%ROWTYPE;
  v_supplier_group_id bigint;
BEGIN
  SELECT * INTO v_batch
  FROM public.pp_purchase_batches b
  WHERE b.id = p_batch_id
    AND b.tenant_id = p_tenant_id
    AND b.deleted_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Purchase batch not found' USING ERRCODE = 'P0002';
  END IF;

  SELECT * INTO v_line
  FROM public.pp_order_lines l
  WHERE l.id = v_batch.order_line_id
    AND l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
  FOR UPDATE;

  IF p_people_group_member_id IS NOT NULL THEN
    SELECT r.people_group_id INTO v_supplier_group_id
    FROM public._pp_resolve_proxy_supplier_member(p_tenant_id, p_people_group_member_id) r
    LIMIT 1;

    IF v_supplier_group_id IS NULL OR v_line.pp_supplier_group_id IS DISTINCT FROM v_supplier_group_id THEN
      RAISE EXCEPTION 'Not allowed for this order line' USING ERRCODE = '42501';
    END IF;
  ELSIF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  IF EXISTS (
       SELECT 1 FROM public.pp_origin_parcel_items opi
       WHERE opi.purchase_batch_id = p_batch_id
     )
     OR EXISTS (
       SELECT 1 FROM public.pp_shipment_line sl
       WHERE sl.purchase_batch_id = p_batch_id AND sl.deleted_at IS NULL
     )
     OR EXISTS (
       SELECT 1 FROM public.pp_uk_complaints c
       WHERE c.purchase_batch_id = p_batch_id AND c.status = 'open'
     )
     OR EXISTS (
       SELECT 1 FROM money_kernel.bill_lines bl
       WHERE bl.source_entity = 'pp_purchase_batches'
         AND bl.source_id = p_batch_id
         AND bl.deleted_at IS NULL
     ) THEN
    RAISE EXCEPTION 'Cannot remove a batch that already has receipts, shipments, complaints, or bills' USING ERRCODE = '22023';
  END IF;

  UPDATE public.pp_purchase_batches
  SET deleted_at = now(),
      updated_at = now()
  WHERE id = p_batch_id
    AND tenant_id = p_tenant_id;

  PERFORM public._pp_sync_order_line_from_batches(p_tenant_id, v_batch.order_line_id);

  RETURN public._pp_order_line_purchase_batches_json(p_tenant_id, v_batch.order_line_id);
END;
$$;

ALTER FUNCTION "public"."delete_pp_order_line_purchase_batch"(bigint, bigint, bigint) OWNER TO "postgres";
GRANT ALL ON FUNCTION "public"."delete_pp_order_line_purchase_batch"(bigint, bigint, bigint) TO "anon", "authenticated", "service_role";
