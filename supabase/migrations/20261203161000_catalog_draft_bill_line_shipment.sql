-- list_catalog_draft_bill_lines: shipment id + name for create-bill stock dialog.

CREATE OR REPLACE FUNCTION public.list_catalog_draft_bill_lines(p_bill_id bigint)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_books_tenant_id bigint;
  v_lines jsonb;
BEGIN
  IF p_bill_id IS NULL OR p_bill_id <= 0 THEN
    RETURN jsonb_build_object('success', false, 'error', 'bill_id required');
  END IF;

  SELECT kb.tenant_id
  INTO v_books_tenant_id
  FROM money_kernel.bills kb
  WHERE kb.id = p_bill_id;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'error', 'bill not found');
  END IF;

  IF NOT (
    public.user_can_manage_books_tenant(v_books_tenant_id)
    OR public.membership_has_module_action(v_books_tenant_id, 'global_invoice', 'view')
  ) THEN
    RETURN jsonb_build_object('success', false, 'error', 'access denied');
  END IF;

  SELECT coalesce(
    jsonb_agg(
      jsonb_build_object(
        'id', bl.id,
        'item_kind', bl.item_kind::text,
        'global_stock_id', bl.global_stock_id,
        'name_snapshot', bl.description,
        'quantity', bl.quantity,
        'sell_price_amount', bl.unit_price,
        'line_total_amount', bl.line_total,
        'shipment_item_id', bl.shipment_item_id,
        'shipment_id', coalesce(bl.shipment_id, gsi.shipment_id),
        'shipment_name', gship.name,
        'product_id', bl.product_id,
        'source_entity', bl.source_entity,
        'source_id', bl.source_id,
        'line_meta', coalesce(bl.meta, '{}'::jsonb)
      )
      ORDER BY bl.line_no, bl.id
    ),
    '[]'::jsonb
  )
  INTO v_lines
  FROM money_kernel.bill_lines bl
  LEFT JOIN public.global_stocks gs ON gs.id = bl.global_stock_id
  LEFT JOIN public.global_shipment_items gsi
    ON gsi.id = coalesce(bl.shipment_item_id, gs.shipment_item_id)
  LEFT JOIN public.global_shipments gship
    ON gship.id = coalesce(bl.shipment_id, gsi.shipment_id)
  WHERE bl.bill_id = p_bill_id
    AND bl.tenant_id = v_books_tenant_id
    AND bl.item_kind IN ('stock', 'charge');

  RETURN jsonb_build_object(
    'success', true,
    'bill_id', p_bill_id,
    'lines', v_lines
  );
END;
$$;
