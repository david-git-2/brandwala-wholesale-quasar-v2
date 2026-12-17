-- Order overview packages: list every product on a shared parcel, not only the creating batch.

CREATE OR REPLACE FUNCTION public.get_pp_order_overview(
  p_tenant_id bigint,
  p_origin_order_number text,
  p_people_group_member_id bigint DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO public
AS $$
DECLARE
  v_origin text := trim(coalesce(p_origin_order_number, ''));
  v_supplier_group_id bigint;
  v_items jsonb;
  v_parcels jsonb;
  v_has_issued_bill boolean := false;
  v_ap_invoice_no text;
  v_order_url text;
BEGIN
  IF v_origin = '' THEN
    RETURN jsonb_build_object(
      'origin_order_number', '',
      'order_url', null,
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

  SELECT b.order_url INTO v_order_url
  FROM public.pp_purchase_batches b
  WHERE b.tenant_id = p_tenant_id
    AND lower(btrim(b.origin_order_number)) = lower(v_origin)
    AND b.deleted_at IS NULL
    AND b.order_url IS NOT NULL
    AND (v_supplier_group_id IS NULL OR b.pp_supplier_group_id = v_supplier_group_id)
  ORDER BY b.id DESC
  LIMIT 1;

  SELECT EXISTS (
    SELECT 1
    FROM public.pp_purchase_batches b
    JOIN money_kernel.bill_lines bl
      ON bl.source_entity IN ('public.pp_purchase_batches', 'pp_purchase_batches')
      AND bl.source_id = b.id::text
    JOIN money_kernel.bills mb ON mb.id = bl.bill_id
    WHERE b.tenant_id = p_tenant_id
      AND lower(btrim(b.origin_order_number)) = lower(v_origin)
      AND b.deleted_at IS NULL
      AND (v_supplier_group_id IS NULL OR b.pp_supplier_group_id = v_supplier_group_id)
      AND mb.status NOT IN ('draft', 'void', 'cancelled')
  ) INTO v_has_issued_bill;

  SELECT mb.invoice_no INTO v_ap_invoice_no
  FROM public.pp_purchase_batches b
  JOIN money_kernel.bill_lines bl
    ON bl.source_entity IN ('public.pp_purchase_batches', 'pp_purchase_batches')
    AND bl.source_id = b.id::text
  JOIN money_kernel.bills mb ON mb.id = bl.bill_id
  WHERE b.tenant_id = p_tenant_id
    AND lower(btrim(b.origin_order_number)) = lower(v_origin)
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
          WHERE bl2.source_entity IN ('public.pp_purchase_batches', 'pp_purchase_batches')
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
    AND lower(btrim(b.origin_order_number)) = lower(v_origin)
    AND b.deleted_at IS NULL
    AND (v_supplier_group_id IS NULL OR b.pp_supplier_group_id = v_supplier_group_id);

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', sub.id,
        'purchase_batch_id', sub.purchase_batch_id,
        'order_line_id', sub.order_line_id,
        'product_name', sub.product_name,
        'tracking_number', sub.tracking_number,
        'tracking_url', sub.tracking_url,
        'status', sub.status,
        'dispatched_at', sub.dispatched_at,
        'estimated_arrival_at', sub.estimated_arrival_at,
        'received_at', sub.received_at,
        'received_qty', sub.received_qty
      )
      ORDER BY sub.id ASC
    ),
    '[]'::jsonb
  ) INTO v_parcels
  FROM (
    SELECT
      p.id,
      min(a.purchase_batch_id) AS purchase_batch_id,
      min(b.order_line_id) AS order_line_id,
      string_agg(
        DISTINCT COALESCE(l.product_name, l.url),
        ' · ' ORDER BY COALESCE(l.product_name, l.url)
      ) AS product_name,
      p.tracking_number,
      p.tracking_url,
      p.status,
      p.dispatched_at,
      p.estimated_arrival_at,
      p.received_at,
      COALESCE((
        SELECT SUM(opi.received_qty)
        FROM public.pp_origin_parcel_items opi
        WHERE opi.parcel_id = p.id
          AND opi.tenant_id = p_tenant_id
      ), 0) AS received_qty
    FROM public.pp_origin_parcels p
    INNER JOIN public.pp_batch_parcel_alloc a
      ON a.parcel_id = p.id
      AND a.tenant_id = p_tenant_id
    INNER JOIN public.pp_purchase_batches b
      ON b.id = a.purchase_batch_id
      AND b.tenant_id = p_tenant_id
      AND b.deleted_at IS NULL
    INNER JOIN public.pp_order_lines l
      ON l.id = b.order_line_id
      AND l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL
    WHERE p.tenant_id = p_tenant_id
      AND lower(btrim(COALESCE(p.origin_order_number, b.origin_order_number))) = lower(v_origin)
      AND (v_supplier_group_id IS NULL OR COALESCE(p.pp_supplier_group_id, b.pp_supplier_group_id) = v_supplier_group_id)
    GROUP BY p.id
  ) sub;

  RETURN jsonb_build_object(
    'origin_order_number', v_origin,
    'order_url', v_order_url,
    'has_issued_ap_bill', v_has_issued_bill,
    'ap_bill_invoice_no', v_ap_invoice_no,
    'items', v_items,
    'parcels', v_parcels
  );
END;
$$;
