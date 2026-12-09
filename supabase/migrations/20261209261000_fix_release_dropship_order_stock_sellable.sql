-- Fix release_dropship_order_stock when order placement directly decremented
-- global_stocks.quantity on a sellable lot (staff_create_dropship_order / place_shop_order)
-- instead of creating a held stock row, and avoid treating confirmed_quantity = 0 as release qty 0.

CREATE OR REPLACE FUNCTION public.release_dropship_order_stock(
  p_order_id bigint,
  p_restore_display boolean DEFAULT true
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_order public.shop_orders%rowtype;
  v_item record;
  v_pick record;
  v_skip_stock_release boolean := false;
  v_invoice_status public.global_invoice_status;
  v_books_tenant_id bigint;
  v_stock public.global_stocks%rowtype;
  v_new_override_qty integer;
  v_new_sellable_qty integer;
  v_grade_tag_id bigint;
  v_held_stock_id bigint;
  v_release_qty integer;
BEGIN
  SELECT * INTO v_order FROM public.shop_orders WHERE id = p_order_id;
  IF v_order.id IS NULL THEN RETURN; END IF;

  IF coalesce(v_order.shop_type_snapshot, (
    SELECT shop_type FROM public.shops WHERE id = v_order.shop_id
  )) <> 'dropship' THEN
    RETURN;
  END IF;

  IF v_order.global_invoice_id IS NOT NULL THEN
    SELECT invoice_status INTO v_invoice_status
    FROM public.bills WHERE id = v_order.global_invoice_id;
    IF v_invoice_status = 'issued'::public.global_invoice_status THEN
      v_skip_stock_release := true;
    END IF;
  END IF;

  v_books_tenant_id := public.resolve_books_tenant_id(v_order.tenant_id);

  IF NOT v_skip_stock_release THEN
    FOR v_pick IN
      SELECT * FROM public.shop_order_item_stock_picks WHERE order_id = p_order_id
    LOOP
      IF v_pick.held_stock_id IS NULL THEN CONTINUE; END IF;

      v_held_stock_id := v_pick.held_stock_id;
      v_release_qty := v_pick.quantity;

      UPDATE public.shop_order_item_stock_picks
      SET held_stock_id = NULL, updated_at = now()
      WHERE id = v_pick.id;

      SELECT * INTO v_stock FROM public.global_stocks WHERE id = v_held_stock_id FOR UPDATE;
      IF FOUND
         AND v_stock.availability = 'held'::public.stock_availability
         AND v_stock.quantity >= v_release_qty THEN
        PERFORM public.create_and_post_stock_movement(
          p_tenant_id => v_books_tenant_id,
          p_stock_id => v_stock.id,
          p_quantity => v_release_qty,
          p_to_location_id => v_stock.location_id,
          p_to_availability => 'sellable'::public.stock_availability,
          p_to_grade_tag_id => v_stock.grade_tag_id,
          p_movement_type => 'availability_transfer'::public.stock_movement_type,
          p_notes => 'Dropship order release (pick)',
          p_reference_type => 'shop_order',
          p_reference_id => p_order_id::text
        );
      END IF;
    END LOOP;
  END IF;

  FOR v_item IN SELECT * FROM public.shop_order_items WHERE order_id = p_order_id
  LOOP
    v_grade_tag_id := coalesce(
      v_item.grade_tag_id,
      (SELECT gs.grade_tag_id FROM public.global_stocks gs WHERE gs.id = v_item.global_stock_id),
      public.default_stock_grade_tag_id()
    );

    IF p_restore_display THEN
      IF v_item.listing_id IS NOT NULL THEN
        UPDATE public.shop_product_listings
        SET display_quantity_override = display_quantity_override + v_item.quantity
        WHERE id = v_item.listing_id AND display_quantity_override IS NOT NULL;
      END IF;
    END IF;

    IF NOT v_skip_stock_release
       AND v_item.global_stock_id IS NOT NULL
       AND NOT EXISTS (
         SELECT 1 FROM public.shop_order_item_stock_picks sp
         WHERE sp.order_item_id = v_item.id
       ) THEN
      v_release_qty := greatest(0, coalesce(nullif(v_item.confirmed_quantity, 0), v_item.quantity, 0));
      SELECT * INTO v_stock FROM public.global_stocks WHERE id = v_item.global_stock_id FOR UPDATE;
      IF FOUND AND v_release_qty > 0 THEN
        IF v_stock.availability = 'held'::public.stock_availability
           AND v_stock.quantity >= v_release_qty THEN
          PERFORM public.create_and_post_stock_movement(
            p_tenant_id => v_books_tenant_id,
            p_stock_id => v_stock.id,
            p_quantity => v_release_qty,
            p_to_location_id => v_stock.location_id,
            p_to_availability => 'sellable'::public.stock_availability,
            p_to_grade_tag_id => v_stock.grade_tag_id,
            p_movement_type => 'availability_transfer'::public.stock_movement_type,
            p_notes => 'Dropship order release (legacy line)',
            p_reference_type => 'shop_order',
            p_reference_id => p_order_id::text
          );
        ELSIF v_stock.availability = 'sellable'::public.stock_availability THEN
          UPDATE public.global_stocks
          SET quantity = quantity + v_release_qty, updated_at = now()
          WHERE id = v_stock.id;

          UPDATE public.shop_order_items
          SET global_stock_id = NULL, updated_at = now()
          WHERE id = v_item.id;
        END IF;
      END IF;
    END IF;

    IF v_item.listing_id IS NOT NULL THEN
      v_new_sellable_qty := public.shop_product_grade_available_units(
        v_order.tenant_id, v_item.product_id, v_grade_tag_id
      );
      SELECT display_quantity_override INTO v_new_override_qty
      FROM public.shop_product_listings WHERE id = v_item.listing_id;
      IF coalesce(v_new_override_qty, v_new_sellable_qty, 0) > 0 THEN
        UPDATE public.shop_product_listings SET is_active = true WHERE id = v_item.listing_id;
      END IF;
    END IF;
  END LOOP;
END;
$$;
