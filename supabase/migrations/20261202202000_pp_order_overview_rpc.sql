-- Return full overview of a Store Order (origin_order_number):
-- all items/batches sharing that Order # and all parcels under them.

CREATE OR REPLACE FUNCTION "public"."get_pp_order_overview"(
    "p_tenant_id" bigint,
    "p_origin_order_number" "text",
    "p_people_group_member_id" bigint DEFAULT NULL::bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_origin text := trim(coalesce(p_origin_order_number, ''));
  v_supplier_group_id bigint;
  v_items jsonb;
  v_parcels jsonb;
  v_has_issued_bill boolean := false;
  v_ap_invoice_no text;
BEGIN
  IF v_origin = '' THEN
    RETURN jsonb_build_object(
      'origin_order_number', '',
      'has_issued_ap_bill', false,
      'ap_bill_invoice_no', null,
      'items', '[]'::jsonb,
      'parcels', '[]'::jsonb
    );
  END IF;

  IF p_people_group_member_id IS NOT NULL THEN
    SELECT r.people_group_id INTO v_supplier_group_id
    FROM public._pp_resolve_proxy_supplier_member(p_tenant_id, p_people_group_member_id) r
    LIMIT 1;

    IF v_supplier_group_id IS NULL THEN
      RAISE EXCEPTION 'Proxy supplier membership required' USING ERRCODE = '42501';
    END IF;
  ELSIF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  SELECT EXISTS (
    SELECT 1
    FROM public.pp_purchase_batches b
    JOIN money_kernel.bill_lines bl
      ON bl.source_entity = 'pp_purchase_batches'
      AND bl.source_id = b.id::text
    JOIN money_kernel.bills mb
      ON mb.id = bl.bill_id
    WHERE b.tenant_id = p_tenant_id
      AND b.origin_order_number = v_origin
      AND b.deleted_at IS NULL
      AND (v_supplier_group_id IS NULL OR b.pp_supplier_group_id = v_supplier_group_id)
      AND mb.status NOT IN ('draft', 'void', 'cancelled')
  ) INTO v_has_issued_bill;

  SELECT mb.invoice_no INTO v_ap_invoice_no
  FROM public.pp_purchase_batches b
  JOIN money_kernel.bill_lines bl
    ON bl.source_entity = 'pp_purchase_batches'
    AND bl.source_id = b.id::text
  JOIN money_kernel.bills mb
    ON mb.id = bl.bill_id
  WHERE b.tenant_id = p_tenant_id
    AND b.origin_order_number = v_origin
    AND b.deleted_at IS NULL
    AND (v_supplier_group_id IS NULL OR b.pp_supplier_group_id = v_supplier_group_id)
    AND mb.status NOT IN ('void', 'cancelled')
  ORDER BY mb.id DESC
  LIMIT 1;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'batch_id', b.id,
        'order_line_id', b.order_line_id,
        'product_name', COALESCE(l.product_name, l.url),
        'needed_qty', l.needed_qty,
        'placed_qty', b.placed_qty,
        'web_purchase_price', b.web_purchase_price,
        'currency_code', b.currency_code,
        'uk_good_received', COALESCE((
          SELECT SUM(opi.received_qty)
          FROM public.pp_origin_parcel_items opi
          WHERE opi.purchase_batch_id = b.id
            AND opi.tenant_id = p_tenant_id
            AND opi.item_condition = 'good'
        ), 0),
        'has_issued_ap_bill', EXISTS (
          SELECT 1
          FROM money_kernel.bill_lines bl2
          JOIN money_kernel.bills mb2 ON mb2.id = bl2.bill_id
          WHERE bl2.source_entity = 'pp_purchase_batches'
            AND bl2.source_id = b.id::text
            AND mb2.status NOT IN ('draft', 'void', 'cancelled')
        )
      )
      ORDER BY b.id ASC
    ),
    '[]'::jsonb
  ) INTO v_items
  FROM public.pp_purchase_batches b
  JOIN public.pp_order_lines l
    ON l.id = b.order_line_id
    AND l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
  WHERE b.tenant_id = p_tenant_id
    AND b.origin_order_number = v_origin
    AND b.deleted_at IS NULL
    AND (v_supplier_group_id IS NULL OR b.pp_supplier_group_id = v_supplier_group_id);

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', p.id,
        'purchase_batch_id', p.purchase_batch_id,
        'order_line_id', p.order_line_id,
        'product_name', COALESCE(l.product_name, l.url),
        'tracking_number', p.tracking_number,
        'tracking_url', p.tracking_url,
        'status', p.status,
        'dispatched_at', p.dispatched_at,
        'estimated_arrival_at', p.estimated_arrival_at,
        'received_at', p.received_at,
        'received_qty', COALESCE((
          SELECT SUM(opi.received_qty)
          FROM public.pp_origin_parcel_items opi
          WHERE opi.parcel_id = p.id
            AND opi.tenant_id = p_tenant_id
        ), 0)
      )
      ORDER BY p.id ASC
    ),
    '[]'::jsonb
  ) INTO v_parcels
  FROM public.pp_origin_parcels p
  JOIN public.pp_purchase_batches b
    ON b.id = p.purchase_batch_id
    AND b.tenant_id = p_tenant_id
    AND b.deleted_at IS NULL
  JOIN public.pp_order_lines l
    ON l.id = p.order_line_id
    AND l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
  WHERE p.tenant_id = p_tenant_id
    AND b.origin_order_number = v_origin
    AND (v_supplier_group_id IS NULL OR b.pp_supplier_group_id = v_supplier_group_id);

  RETURN jsonb_build_object(
    'origin_order_number', v_origin,
    'has_issued_ap_bill', v_has_issued_bill,
    'ap_bill_invoice_no', v_ap_invoice_no,
    'items', v_items,
    'parcels', v_parcels
  );
END;
$$;

ALTER FUNCTION "public"."get_pp_order_overview"(bigint, text, bigint) OWNER TO "postgres";
GRANT ALL ON FUNCTION "public"."get_pp_order_overview"(bigint, text, bigint) TO "anon", "authenticated", "service_role";
