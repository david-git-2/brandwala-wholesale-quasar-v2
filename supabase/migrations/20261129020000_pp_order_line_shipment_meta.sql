-- Phase 5: line shipment_id legacy; list meta from pp_shipment_line only.

DROP FUNCTION IF EXISTS public._pp_order_line_to_json(public.pp_order_lines, text);
DROP FUNCTION IF EXISTS public.update_pp_order_line_staff(bigint, bigint, text, numeric, text, text, text, text, numeric, bigint, bigint, boolean, text, numeric, numeric, text, numeric, numeric);
DROP FUNCTION IF EXISTS public.update_pp_order_line_staff(bigint, bigint, text, numeric, text, text, text, text, numeric, bigint, bigint, boolean, text, numeric, numeric);
DROP FUNCTION IF EXISTS public.add_pp_order_line_staff(bigint, bigint, text, numeric, text, text, text, text, numeric, bigint, bigint, boolean, text, numeric, numeric);

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_primary_shipment_meta"(
    "p_tenant_id" bigint,
    "p_line_id" bigint
) RETURNS TABLE("shipment_id" bigint, "shipment_status" "text")
    LANGUAGE "sql"
    STABLE
    AS $$
  SELECT s.id, s.status::text
  FROM public.pp_shipment_line sl
  INNER JOIN public.pp_shipment s
    ON s.id = sl.shipment_id
    AND s.tenant_id = p_tenant_id
    AND s.deleted_at IS NULL
  WHERE sl.tenant_id = p_tenant_id
    AND sl.order_line_id = p_line_id
    AND sl.deleted_at IS NULL
  ORDER BY s.created_at DESC, s.id DESC
  LIMIT 1;
$$;

ALTER FUNCTION "public"."_pp_order_line_primary_shipment_meta"(bigint, bigint) OWNER TO "postgres";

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

ALTER FUNCTION "public"."_pp_order_line_to_json"("public"."pp_order_lines", bigint, "text") OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."list_pp_order_lines_for_request"("p_tenant_id" bigint, "p_request_id" bigint)
RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
BEGIN
  PERFORM public._pp_assert_customer_request_access(p_tenant_id, p_request_id);

  RETURN (
    SELECT COALESCE(
      jsonb_agg(
        public._pp_order_line_to_json(l, ship.shipment_id, ship.shipment_status)
        ORDER BY l.created_at ASC, l.id ASC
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
    WHERE l.tenant_id = p_tenant_id
      AND l.purchase_request_id = p_request_id
      AND l.deleted_at IS NULL
  );
END;
$$;

ALTER FUNCTION "public"."list_pp_order_lines_for_request"("p_tenant_id" bigint, "p_request_id" bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."list_pp_order_lines_for_customer"("p_tenant_id" bigint)
RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_group_id bigint;
BEGIN
  SELECT r.people_group_id INTO v_group_id
  FROM public._pp_resolve_proxy_customer_member(p_tenant_id) r
  LIMIT 1;

  IF v_group_id IS NULL THEN
    RAISE EXCEPTION 'Proxy customer membership required' USING ERRCODE = '42501';
  END IF;

  RETURN (
    SELECT COALESCE(
      jsonb_agg(
        public._pp_order_line_to_json(l, ship.shipment_id, ship.shipment_status)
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
    WHERE l.tenant_id = p_tenant_id
      AND l.pp_customer_group_id = v_group_id
      AND l.deleted_at IS NULL
  );
END;
$$;

ALTER FUNCTION "public"."list_pp_order_lines_for_customer"("p_tenant_id" bigint) OWNER TO "postgres";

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
          'request_bucket_instructions', req.bucket_instructions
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

ALTER FUNCTION "public"."list_pp_order_lines_for_supplier"("p_tenant_id" bigint, "p_people_group_member_id" bigint, "p_exclude_placement_statuses" "text"[], "p_placement_statuses" "text"[]) OWNER TO "postgres";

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
  "p_unbilled_ar" boolean
) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."list_pp_order_lines_staff_filter_options"("p_tenant_id" bigint)
RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  RETURN jsonb_build_object(
    'url_hosts', (
      SELECT COALESCE(
        jsonb_agg(host ORDER BY host),
        '[]'::jsonb
      )
      FROM (
        SELECT DISTINCT public._pp_order_line_url_host(l.url) AS host
        FROM public.pp_order_lines l
        WHERE l.tenant_id = p_tenant_id
          AND l.deleted_at IS NULL
          AND length(public._pp_order_line_url_host(l.url)) > 0
      ) hosts
    ),
    'placement_statuses', (
      SELECT COALESCE(
        jsonb_agg(ps.placement_status ORDER BY ps.placement_status),
        '[]'::jsonb
      )
      FROM (
        SELECT DISTINCT l.placement_status
        FROM public.pp_order_lines l
        WHERE l.tenant_id = p_tenant_id
          AND l.deleted_at IS NULL
      ) ps
    ),
    'customer_groups', (
      SELECT COALESCE(
        jsonb_agg(
          jsonb_build_object('id', g.id, 'name', g.name)
          ORDER BY g.name, g.id
        ),
        '[]'::jsonb
      )
      FROM (
        SELECT DISTINCT l.pp_customer_group_id AS id
        FROM public.pp_order_lines l
        WHERE l.tenant_id = p_tenant_id
          AND l.deleted_at IS NULL
          AND l.pp_customer_group_id IS NOT NULL
      ) cids
      INNER JOIN public.pp_people_group g ON g.id = cids.id AND g.deleted_at IS NULL
    ),
    'supplier_groups', (
      SELECT COALESCE(
        jsonb_agg(
          jsonb_build_object('id', g.id, 'name', g.name)
          ORDER BY g.name, g.id
        ),
        '[]'::jsonb
      )
      FROM (
        SELECT DISTINCT l.pp_supplier_group_id AS id
        FROM public.pp_order_lines l
        WHERE l.tenant_id = p_tenant_id
          AND l.deleted_at IS NULL
          AND l.pp_supplier_group_id IS NOT NULL
      ) sids
      INNER JOIN public.pp_people_group g ON g.id = sids.id AND g.deleted_at IS NULL
    ),
    'shipments', (
      SELECT COALESCE(
        jsonb_agg(
          jsonb_build_object(
            'id', sh.id,
            'name', sh.name,
            'shipment_code', sh.shipment_code
          )
          ORDER BY sh.created_at DESC, sh.id DESC
        ),
        '[]'::jsonb
      )
      FROM (
        SELECT DISTINCT sl.shipment_id AS id
        FROM public.pp_shipment_line sl
        WHERE sl.tenant_id = p_tenant_id
          AND sl.deleted_at IS NULL
      ) shids
      INNER JOIN public.pp_shipment sh
        ON sh.id = shids.id
        AND sh.tenant_id = p_tenant_id
        AND sh.deleted_at IS NULL
    ),
    'purchase_requests', (
      SELECT COALESCE(
        jsonb_agg(
          jsonb_build_object(
            'id', req.id,
            'request_number', req.request_number,
            'people_group_name', g.name
          )
          ORDER BY req.created_at DESC, req.id DESC
        ),
        '[]'::jsonb
      )
      FROM (
        SELECT DISTINCT l.purchase_request_id AS id
        FROM public.pp_order_lines l
        WHERE l.tenant_id = p_tenant_id
          AND l.deleted_at IS NULL
          AND l.purchase_request_id IS NOT NULL
      ) rids
      INNER JOIN public.pp_purchase_requests req
        ON req.id = rids.id
        AND req.tenant_id = p_tenant_id
        AND req.deleted_at IS NULL
      LEFT JOIN public.pp_people_group g
        ON g.id = req.people_group_id
        AND g.deleted_at IS NULL
    )
  );
END;
$$;

ALTER FUNCTION "public"."list_pp_order_lines_staff_filter_options"("p_tenant_id" bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."update_pp_order_line_staff"(
    "p_tenant_id" bigint,
    "p_line_id" bigint,
    "p_url" "text",
    "p_needed_qty" numeric,
    "p_tracking_url" "text" DEFAULT NULL::"text",
    "p_description" "text" DEFAULT NULL::"text",
    "p_product_name" "text" DEFAULT NULL::"text",
    "p_image_url" "text" DEFAULT NULL::"text",
    "p_unit_price" numeric DEFAULT NULL::numeric,
    "p_pp_supplier_group_id" bigint DEFAULT NULL::bigint,
    "p_is_added_to_cart" boolean DEFAULT NULL::boolean,
    "p_placement_status" "text" DEFAULT NULL::"text",
    "p_placed_qty" numeric DEFAULT NULL::numeric,
    "p_received_qty" numeric DEFAULT NULL::numeric,
    "p_currency_code" "text" DEFAULT NULL::"text",
    "p_uk_refund_qty" numeric DEFAULT NULL::numeric,
    "p_uk_lost_qty" numeric DEFAULT NULL::numeric
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_url text := trim(coalesce(p_url, ''));
  v_tracking text := nullif(trim(coalesce(p_tracking_url, '')), '');
  v_desc text := nullif(trim(coalesce(p_description, '')), '');
  v_product_name text := nullif(trim(coalesce(p_product_name, '')), '');
  v_image_url text := nullif(trim(coalesce(p_image_url, '')), '');
  v_qty numeric := p_needed_qty;
  v_row public.pp_order_lines%ROWTYPE;
  v_shipment_id bigint;
  v_shipment_status text;
  v_placement text := lower(trim(coalesce(p_placement_status, '')));
  v_final_placement text;
  v_not_in_cart boolean;
  v_currency text;
  v_uk_refund numeric;
  v_uk_lost numeric;
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  IF length(v_url) = 0 THEN
    RAISE EXCEPTION 'URL is required' USING ERRCODE = '22023';
  END IF;

  IF v_qty IS NULL OR v_qty <= 0 THEN
    RAISE EXCEPTION 'Quantity must be positive' USING ERRCODE = '22023';
  END IF;

  IF p_received_qty IS NOT NULL AND p_received_qty < 0 THEN
    RAISE EXCEPTION 'Received quantity cannot be negative' USING ERRCODE = '22023';
  END IF;

  IF p_uk_refund_qty IS NOT NULL AND p_uk_refund_qty < 0 THEN
    RAISE EXCEPTION 'UK refund qty cannot be negative' USING ERRCODE = '22023';
  END IF;

  IF p_uk_lost_qty IS NOT NULL AND p_uk_lost_qty < 0 THEN
    RAISE EXCEPTION 'UK lost qty cannot be negative' USING ERRCODE = '22023';
  END IF;

  IF p_currency_code IS NOT NULL THEN
    v_currency := upper(btrim(p_currency_code));
    IF length(v_currency) = 0 THEN
      RAISE EXCEPTION 'Currency code cannot be blank' USING ERRCODE = '22023';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM public.global_currencies c WHERE c.code = v_currency) THEN
      RAISE EXCEPTION 'Invalid currency code: %', v_currency USING ERRCODE = '22023';
    END IF;
  END IF;

  IF v_placement <> '' AND v_placement NOT IN (
    'none', 'draft', 'requested', 'processing', 'cancelled',
    'added_to_cart', 'order_placed', 'cargo_warehouse',
    'in_flight', 'local_warehouse', 'delivered', 'lost'
  ) THEN
    RAISE EXCEPTION 'Invalid placement status: %', p_placement_status USING ERRCODE = '22023';
  END IF;

  IF v_placement IN ('cargo_warehouse', 'in_flight', 'local_warehouse', 'delivered', 'lost') THEN
    RAISE EXCEPTION 'Transit fulfillment is derived from shipments' USING ERRCODE = '22023';
  END IF;

  IF p_pp_supplier_group_id IS NOT NULL THEN
    PERFORM 1
    FROM public.pp_people_group g
    WHERE g.id = p_pp_supplier_group_id
      AND g.tenant_id = p_tenant_id
      AND g.type = 'supplier'
      AND g.deleted_at IS NULL;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Invalid supplier group' USING ERRCODE = '22023';
    END IF;
  END IF;

  SELECT CASE WHEN v_placement = '' THEN l.placement_status ELSE v_placement END
  INTO v_final_placement
  FROM public.pp_order_lines l
  WHERE l.id = p_line_id
    AND l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Order line not found' USING ERRCODE = 'P0002';
  END IF;

  v_not_in_cart := v_final_placement IN ('none', 'draft', 'requested', 'processing', 'cancelled');

  SELECT COALESCE(p_uk_refund_qty, l.uk_refund_qty),
         COALESCE(p_uk_lost_qty, l.uk_lost_qty)
  INTO v_uk_refund, v_uk_lost
  FROM public.pp_order_lines l
  WHERE l.id = p_line_id
    AND l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL;

  IF v_uk_refund + v_uk_lost > v_qty THEN
    RAISE EXCEPTION 'UK refund and lost cannot exceed ordered qty' USING ERRCODE = '22023';
  END IF;

  UPDATE public.pp_order_lines l
  SET url = v_url,
      tracking_url = CASE
        WHEN p_tracking_url IS NULL THEN l.tracking_url
        ELSE v_tracking
      END,
      needed_qty = v_qty,
      description = v_desc,
      product_name = v_product_name,
      image_url = v_image_url,
      unit_price = p_unit_price,
      pp_supplier_group_id = p_pp_supplier_group_id,
      placement_status = v_final_placement,
      is_added_to_cart = CASE
        WHEN v_placement <> '' THEN NOT v_not_in_cart
        ELSE coalesce(p_is_added_to_cart, l.is_added_to_cart)
      END,
      added_to_cart_at = CASE
        WHEN v_not_in_cart THEN NULL
        WHEN v_placement <> '' AND NOT v_not_in_cart AND NOT l.is_added_to_cart THEN now()
        WHEN v_placement <> '' AND NOT v_not_in_cart THEN l.added_to_cart_at
        WHEN p_is_added_to_cart IS TRUE AND NOT l.is_added_to_cart THEN now()
        WHEN p_is_added_to_cart IS FALSE THEN NULL
        ELSE l.added_to_cart_at
      END,
      placed_qty = p_placed_qty,
      uk_refund_qty = v_uk_refund,
      uk_lost_qty = v_uk_lost,
      currency_code = CASE
        WHEN p_currency_code IS NULL THEN l.currency_code
        ELSE v_currency
      END,
      status = public.pp_derive_order_line_status_from_placement(v_final_placement),
      updated_at = now()
  WHERE l.id = p_line_id
    AND l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
  RETURNING * INTO v_row;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Order line not found' USING ERRCODE = 'P0002';
  END IF;

  PERFORM public.pp_recompute_order_line_placement(p_tenant_id, p_line_id);

  SELECT * INTO v_row
  FROM public.pp_order_lines l
  WHERE l.id = p_line_id;

  SELECT m.shipment_id, m.shipment_status
  INTO v_shipment_id, v_shipment_status
  FROM public._pp_order_line_primary_shipment_meta(p_tenant_id, p_line_id) m;

  RETURN public._pp_order_line_to_json(v_row, v_shipment_id, v_shipment_status);
END;
$$;

ALTER FUNCTION "public"."update_pp_order_line_staff"(
  "p_tenant_id" bigint, "p_line_id" bigint, "p_url" "text", "p_needed_qty" numeric,
  "p_tracking_url" "text", "p_description" "text", "p_product_name" "text", "p_image_url" "text",
  "p_unit_price" numeric, "p_pp_supplier_group_id" bigint,
  "p_is_added_to_cart" boolean, "p_placement_status" "text", "p_placed_qty" numeric,
  "p_received_qty" numeric, "p_currency_code" "text", "p_uk_refund_qty" numeric, "p_uk_lost_qty" numeric
) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."update_pp_order_line_supplier"(
    "p_tenant_id" bigint,
    "p_people_group_member_id" bigint,
    "p_line_id" bigint,
    "p_placed_qty" numeric DEFAULT NULL::numeric,
    "p_placement_status" "text" DEFAULT NULL::"text",
    "p_origin_order_number" "text" DEFAULT NULL::"text",
    "p_payment_ref" "text" DEFAULT NULL::"text"
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_group_id bigint;
  v_row public.pp_order_lines%ROWTYPE;
  v_placement text := lower(trim(coalesce(p_placement_status, '')));
  v_next_placement text;
  v_not_in_cart boolean;
  v_shipment_id bigint;
  v_shipment_status text;
  v_origin text;
  v_payment text;
BEGIN
  SELECT r.people_group_id INTO v_group_id
  FROM public._pp_resolve_proxy_supplier_member(p_tenant_id, p_people_group_member_id) r
  LIMIT 1;

  IF v_group_id IS NULL THEN
    RAISE EXCEPTION 'Proxy supplier membership required' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_row
  FROM public.pp_order_lines l
  WHERE l.id = p_line_id
    AND l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Order line not found' USING ERRCODE = 'P0002';
  END IF;

  IF v_row.pp_supplier_group_id IS DISTINCT FROM v_group_id THEN
    RAISE EXCEPTION 'Not allowed for this order line' USING ERRCODE = '42501';
  END IF;

  IF p_placed_qty IS NOT NULL AND p_placed_qty < 0 THEN
    RAISE EXCEPTION 'Placed quantity cannot be negative' USING ERRCODE = '22023';
  END IF;

  v_next_placement := v_row.placement_status;

  IF p_placement_status IS NOT NULL AND v_placement <> '' THEN
    IF v_placement NOT IN ('added_to_cart', 'order_placed') THEN
      RAISE EXCEPTION 'Invalid placement status: %', p_placement_status USING ERRCODE = '22023';
    END IF;

    IF v_placement = 'order_placed' AND v_row.placement_status <> 'added_to_cart' THEN
      IF v_row.placement_status <> 'order_placed' THEN
        RAISE EXCEPTION 'Placement can only advance from added to cart to order placed' USING ERRCODE = '22023';
      END IF;
    END IF;

    IF v_placement = 'added_to_cart' AND v_row.placement_status = 'order_placed' THEN
      RAISE EXCEPTION 'Cannot revert placement to added to cart' USING ERRCODE = '22023';
    END IF;

    IF v_row.placement_status NOT IN ('added_to_cart', 'order_placed')
      AND v_placement <> lower(v_row.placement_status) THEN
      RAISE EXCEPTION 'Placement cannot be changed at this stage' USING ERRCODE = '22023';
    END IF;

    v_next_placement := v_placement;
  END IF;

  IF p_placed_qty IS NOT NULL
    AND v_next_placement NOT IN ('added_to_cart', 'order_placed') THEN
    RAISE EXCEPTION 'Placed quantity cannot be updated at this stage' USING ERRCODE = '22023';
  END IF;

  v_not_in_cart := v_next_placement IN ('none', 'draft', 'requested', 'processing', 'cancelled');

  v_origin := nullif(trim(coalesce(p_origin_order_number, '')), '');
  v_payment := nullif(trim(coalesce(p_payment_ref, '')), '');

  IF v_next_placement = 'order_placed' THEN
    IF v_origin IS NULL THEN
      v_origin := nullif(trim(coalesce(v_row.origin_order_number, '')), '');
    END IF;
    IF v_payment IS NULL THEN
      v_payment := nullif(trim(coalesce(v_row.payment_ref, '')), '');
    END IF;
    IF v_origin IS NULL OR v_payment IS NULL THEN
      RAISE EXCEPTION 'Order number and payment reference are required when placing' USING ERRCODE = '22023';
    END IF;
  END IF;

  UPDATE public.pp_order_lines l
  SET placed_qty = CASE WHEN p_placed_qty IS NULL THEN l.placed_qty ELSE p_placed_qty END,
      placement_status = v_next_placement,
      origin_order_number = CASE
        WHEN p_origin_order_number IS NOT NULL THEN v_origin
        ELSE l.origin_order_number
      END,
      payment_ref = CASE
        WHEN p_payment_ref IS NOT NULL THEN v_payment
        ELSE l.payment_ref
      END,
      is_added_to_cart = NOT v_not_in_cart,
      added_to_cart_at = CASE
        WHEN v_not_in_cart THEN NULL
        WHEN NOT l.is_added_to_cart THEN now()
        ELSE l.added_to_cart_at
      END,
      status = public.pp_derive_order_line_status_from_placement(v_next_placement),
      updated_at = now()
  WHERE l.id = p_line_id
    AND l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
  RETURNING * INTO v_row;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Order line not found' USING ERRCODE = 'P0002';
  END IF;

  SELECT m.shipment_id, m.shipment_status
  INTO v_shipment_id, v_shipment_status
  FROM public._pp_order_line_primary_shipment_meta(p_tenant_id, p_line_id) m;

  RETURN public._pp_order_line_to_json(v_row, v_shipment_id, v_shipment_status);
END;
$$;

ALTER FUNCTION "public"."update_pp_order_line_supplier"(
  "p_tenant_id" bigint, "p_people_group_member_id" bigint, "p_line_id" bigint,
  "p_placed_qty" numeric, "p_placement_status" "text",
  "p_origin_order_number" "text", "p_payment_ref" "text"
) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."add_pp_order_line_staff"(
    "p_tenant_id" bigint,
    "p_request_id" bigint,
    "p_url" "text",
    "p_needed_qty" numeric,
    "p_tracking_url" "text" DEFAULT NULL::"text",
    "p_description" "text" DEFAULT NULL::"text",
    "p_product_name" "text" DEFAULT NULL::"text",
    "p_image_url" "text" DEFAULT NULL::"text",
    "p_unit_price" numeric DEFAULT NULL::numeric,
    "p_pp_supplier_group_id" bigint DEFAULT NULL::bigint,
    "p_is_added_to_cart" boolean DEFAULT NULL::boolean,
    "p_placement_status" "text" DEFAULT NULL::"text",
    "p_placed_qty" numeric DEFAULT NULL::numeric,
    "p_received_qty" numeric DEFAULT NULL::numeric
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_req public.pp_purchase_requests%ROWTYPE;
  v_url text := trim(coalesce(p_url, ''));
  v_tracking text := nullif(trim(coalesce(p_tracking_url, '')), '');
  v_desc text := nullif(trim(coalesce(p_description, '')), '');
  v_product_name text := nullif(trim(coalesce(p_product_name, '')), '');
  v_image_url text := nullif(trim(coalesce(p_image_url, '')), '');
  v_qty numeric := p_needed_qty;
  v_row public.pp_order_lines%ROWTYPE;
  v_placement text := lower(trim(coalesce(p_placement_status, 'requested')));
  v_final_placement text := v_placement;
  v_not_in_cart boolean;
  v_in_cart boolean;
  v_line_status text;
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_req
  FROM public.pp_purchase_requests r
  WHERE r.id = p_request_id
    AND r.tenant_id = p_tenant_id
    AND r.deleted_at IS NULL;

  IF v_req.id IS NULL THEN
    RAISE EXCEPTION 'Purchase request not found' USING ERRCODE = 'P0002';
  END IF;

  IF v_req.status <> 'requested' THEN
    RAISE EXCEPTION 'Only requested purchase requests can receive new items' USING ERRCODE = '22023';
  END IF;

  IF length(v_url) = 0 THEN
    RAISE EXCEPTION 'URL is required' USING ERRCODE = '22023';
  END IF;

  IF v_qty IS NULL OR v_qty <= 0 THEN
    RAISE EXCEPTION 'Quantity must be positive' USING ERRCODE = '22023';
  END IF;

  IF p_received_qty IS NOT NULL AND p_received_qty < 0 THEN
    RAISE EXCEPTION 'Received quantity cannot be negative' USING ERRCODE = '22023';
  END IF;

  IF v_final_placement NOT IN (
    'none', 'draft', 'requested', 'processing', 'cancelled',
    'added_to_cart', 'order_placed', 'cargo_warehouse',
    'in_flight', 'local_warehouse', 'delivered', 'lost'
  ) THEN
    RAISE EXCEPTION 'Invalid placement status: %', p_placement_status USING ERRCODE = '22023';
  END IF;

  IF p_pp_supplier_group_id IS NOT NULL THEN
    PERFORM 1
    FROM public.pp_people_group g
    WHERE g.id = p_pp_supplier_group_id
      AND g.tenant_id = p_tenant_id
      AND g.type = 'supplier'
      AND g.deleted_at IS NULL;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Invalid supplier group' USING ERRCODE = '22023';
    END IF;
  END IF;

  v_not_in_cart := v_final_placement IN ('none', 'draft', 'requested', 'processing', 'cancelled');
  v_in_cart := CASE
    WHEN p_is_added_to_cart IS NOT NULL THEN p_is_added_to_cart
    ELSE NOT v_not_in_cart
  END;
  v_line_status := public.pp_derive_order_line_status_from_placement(v_final_placement);

  INSERT INTO public.pp_order_lines (
    tenant_id,
    purchase_request_id,
    pp_customer_group_id,
    url,
    tracking_url,
    needed_qty,
    description,
    product_name,
    image_url,
    unit_price,
    pp_supplier_group_id,
    placement_status,
    is_added_to_cart,
    added_to_cart_at,
    placed_qty,
    received_qty,
    status
  ) VALUES (
    p_tenant_id,
    p_request_id,
    v_req.people_group_id,
    v_url,
    v_tracking,
    v_qty,
    v_desc,
    v_product_name,
    v_image_url,
    p_unit_price,
    p_pp_supplier_group_id,
    v_final_placement,
    v_in_cart,
    CASE WHEN v_in_cart THEN now() ELSE NULL END,
    p_placed_qty,
    p_received_qty,
    v_line_status
  )
  RETURNING * INTO v_row;

  RETURN public._pp_order_line_to_json(v_row, NULL::bigint, NULL::text);
END;
$$;

ALTER FUNCTION "public"."add_pp_order_line_staff"(
  "p_tenant_id" bigint,
  "p_request_id" bigint,
  "p_url" "text",
  "p_needed_qty" numeric,
  "p_tracking_url" "text",
  "p_description" "text",
  "p_product_name" "text",
  "p_image_url" "text",
  "p_unit_price" numeric,
  "p_pp_supplier_group_id" bigint,
  "p_is_added_to_cart" boolean,
  "p_placement_status" "text",
  "p_placed_qty" numeric,
  "p_received_qty" numeric
) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."bulk_update_pp_order_lines_staff"(
    "p_tenant_id" bigint,
    "p_line_ids" bigint[],
    "p_patch" "jsonb"
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_line_id bigint;
  v_line public.pp_order_lines%ROWTYPE;
  v_placement text;
  v_supplier bigint;
  v_placed numeric;
  v_received numeric;
  v_cart boolean;
  v_currency text;
  v_updated integer := 0;
  v_supplier_id_text text;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  IF p_line_ids IS NULL OR cardinality(p_line_ids) = 0 THEN
    RETURN jsonb_build_object('updated_count', 0);
  END IF;

  IF p_patch IS NULL OR p_patch = '{}'::jsonb THEN
    RAISE EXCEPTION 'Bulk patch is required' USING ERRCODE = '22023';
  END IF;

  IF p_patch ? 'placement_status' THEN
    v_placement := lower(trim(coalesce(p_patch->>'placement_status', '')));
    IF v_placement = '' OR v_placement NOT IN (
      'none', 'draft', 'requested', 'processing', 'cancelled',
      'added_to_cart', 'order_placed', 'cargo_warehouse',
      'in_flight', 'local_warehouse', 'delivered', 'lost'
    ) THEN
      RAISE EXCEPTION 'Invalid placement status: %', p_patch->>'placement_status' USING ERRCODE = '22023';
    END IF;
    IF v_placement IN ('cargo_warehouse', 'in_flight', 'local_warehouse', 'delivered', 'lost') THEN
      RAISE EXCEPTION 'Transit fulfillment is derived from shipments' USING ERRCODE = '22023';
    END IF;
  END IF;

  IF p_patch ? 'currency_code' THEN
    v_currency := upper(btrim(p_patch->>'currency_code'));
    IF length(v_currency) = 0 THEN
      RAISE EXCEPTION 'Currency code cannot be blank' USING ERRCODE = '22023';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM public.global_currencies c WHERE c.code = v_currency) THEN
      RAISE EXCEPTION 'Invalid currency code: %', v_currency USING ERRCODE = '22023';
    END IF;
  END IF;

  IF p_patch ? 'pp_supplier_group_id' THEN
    IF jsonb_typeof(p_patch->'pp_supplier_group_id') = 'null' THEN
      NULL;
    ELSE
      v_supplier_id_text := nullif(trim(p_patch->>'pp_supplier_group_id'), '');
      v_supplier := v_supplier_id_text::bigint;
      PERFORM 1
      FROM public.pp_people_group g
      WHERE g.id = v_supplier
        AND g.tenant_id = p_tenant_id
        AND g.type = 'supplier'
        AND g.deleted_at IS NULL;
      IF NOT FOUND THEN
        RAISE EXCEPTION 'Invalid supplier group' USING ERRCODE = '22023';
      END IF;
    END IF;
  END IF;

  FOREACH v_line_id IN ARRAY p_line_ids
  LOOP
    SELECT * INTO v_line
    FROM public.pp_order_lines l
    WHERE l.id = v_line_id
      AND l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Order line % not found', v_line_id USING ERRCODE = 'P0002';
    END IF;

    v_placement := CASE
      WHEN p_patch ? 'placement_status' THEN lower(trim(p_patch->>'placement_status'))
      ELSE ''
    END;

    v_supplier := CASE
      WHEN NOT (p_patch ? 'pp_supplier_group_id') THEN v_line.pp_supplier_group_id
      WHEN jsonb_typeof(p_patch->'pp_supplier_group_id') = 'null' THEN NULL::bigint
      ELSE nullif(trim(p_patch->>'pp_supplier_group_id'), '')::bigint
    END;

    v_placed := v_line.placed_qty;
    IF coalesce((p_patch->>'set_placed_qty_from_needed')::boolean, false) THEN
      v_placed := v_line.needed_qty;
    END IF;

    v_received := v_line.received_qty;
    IF coalesce((p_patch->>'set_received_qty_from_placed')::boolean, false) THEN
      v_received := coalesce(v_placed, v_line.placed_qty, v_line.needed_qty);
    END IF;

    v_cart := CASE
      WHEN p_patch ? 'placement_status' THEN NULL::boolean
      ELSE v_line.is_added_to_cart
    END;

  v_currency := CASE
    WHEN p_patch ? 'currency_code' THEN upper(btrim(p_patch->>'currency_code'))
    ELSE NULL::text
  END;

    PERFORM public.update_pp_order_line_staff(
      p_tenant_id,
      v_line_id,
      v_line.url,
      v_line.needed_qty,
      v_line.tracking_url,
      v_line.description,
      v_line.product_name,
      v_line.image_url,
      v_line.unit_price,
      v_supplier,
      v_cart,
      v_placement,
      v_placed,
      v_received,
      v_currency,
      CASE
        WHEN p_patch ? 'uk_refund_qty' THEN nullif(p_patch->>'uk_refund_qty', '')::numeric
        ELSE NULL::numeric
      END,
      CASE
        WHEN p_patch ? 'uk_lost_qty' THEN nullif(p_patch->>'uk_lost_qty', '')::numeric
        ELSE NULL::numeric
      END
    );

    v_updated := v_updated + 1;
  END LOOP;

  RETURN jsonb_build_object('updated_count', v_updated);
END;
$$;

ALTER FUNCTION "public"."bulk_update_pp_order_lines_staff"("p_tenant_id" bigint, "p_line_ids" bigint[], "p_patch" "jsonb") OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."get_pp_order_lines_by_ids"(
    "p_tenant_id" bigint,
    "p_line_ids" bigint[]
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

  IF p_line_ids IS NULL OR cardinality(p_line_ids) = 0 THEN
    RETURN '[]'::jsonb;
  END IF;

  RETURN (
    SELECT COALESCE(
      jsonb_agg(
        public._pp_order_line_to_json(l, ship.shipment_id, ship.shipment_status)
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
      AND l.deleted_at IS NULL
      AND l.id = ANY(p_line_ids)
  );
END;
$$;

ALTER FUNCTION "public"."get_pp_order_lines_by_ids"("p_tenant_id" bigint, "p_line_ids" bigint[]) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."get_pp_ap_bill"(
    "p_tenant_id" bigint,
    "p_bill_id" bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_bill          money_kernel.bills;
  v_supplier_id   bigint;
  v_url_host      text;
  v_lines         jsonb;
  v_candidates    jsonb;
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_bill
  FROM money_kernel.bills b
  WHERE b.id = p_bill_id
    AND b.tenant_id = p_tenant_id
    AND b.kind = 'proxy_purchase_ap';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: proxy purchase bill %', p_bill_id USING ERRCODE = 'P0002';
  END IF;

  SELECT COALESCE(
    jsonb_agg(
      public._pp_order_line_to_json(l, ship.shipment_id, ship.shipment_status)
      || jsonb_build_object(
        'customer_group_name', cg.name,
        'supplier_group_name', sg.name,
        'request_number', req.request_number,
        'request_bucket_instructions', req.bucket_instructions,
        'invoice_no', b2.invoice_no
      )
      ORDER BY l.id ASC
    ),
    '[]'::jsonb
  )
  INTO v_lines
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
  LEFT JOIN money_kernel.bills b2
    ON b2.id = l.bill_id
    AND b2.tenant_id = p_tenant_id
  WHERE l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
    AND l.bill_id = p_bill_id;

  SELECT l.pp_supplier_group_id, public._pp_order_line_url_host(l.url)
  INTO v_supplier_id, v_url_host
  FROM public.pp_order_lines l
  WHERE l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
    AND l.bill_id = p_bill_id
  ORDER BY l.id
  LIMIT 1;

  IF v_supplier_id IS NOT NULL AND v_url_host IS NOT NULL THEN
    SELECT COALESCE(
      jsonb_agg(
        public._pp_order_line_to_json(l, ship.shipment_id, ship.shipment_status)
        || jsonb_build_object(
          'customer_group_name', cg.name,
          'supplier_group_name', sg.name,
          'request_number', req.request_number,
          'request_bucket_instructions', req.bucket_instructions,
          'invoice_no', NULL
        )
        ORDER BY l.id ASC
      ),
      '[]'::jsonb
    )
    INTO v_candidates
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
      AND l.deleted_at IS NULL
      AND public._pp_order_line_ap_billable_qty(p_tenant_id, l.id) > 0
      AND (l.bill_id IS NULL OR l.bill_id = p_bill_id)
      AND l.pp_supplier_group_id = v_supplier_id
      AND public._pp_order_line_url_host(l.url) = v_url_host;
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
      'due_amount', v_bill.due_amount
    ),
    'lines', v_lines,
    'candidates', v_candidates
  );
END;
$$;

ALTER FUNCTION "public"."get_pp_ap_bill"("p_tenant_id" bigint, "p_bill_id" bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."get_pp_ar_bill"(
    "p_tenant_id" bigint,
    "p_bill_id" bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_bill          money_kernel.bills;
  v_customer_id   bigint;
  v_txn_ccy       text;
  v_lines         jsonb;
  v_candidates    jsonb;
  v_meta          jsonb;
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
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
      public._pp_order_line_to_json(l, ship.shipment_id, ship.shipment_status)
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
        public._pp_order_line_to_json(l, ship.shipment_id, ship.shipment_status)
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
      AND l.deleted_at IS NULL
      AND public._pp_order_line_ar_billable_qty(p_tenant_id, l.id) > 0
      AND (l.ar_bill_id IS NULL OR l.ar_bill_id = p_bill_id)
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

ALTER FUNCTION "public"."get_pp_ar_bill"("p_tenant_id" bigint, "p_bill_id" bigint) OWNER TO "postgres";

GRANT ALL ON FUNCTION public._pp_order_line_primary_shipment_meta(bigint, bigint) TO anon, authenticated, service_role;
GRANT ALL ON FUNCTION public._pp_order_line_to_json(public.pp_order_lines, bigint, text) TO anon, authenticated, service_role;
