-- Re-apply anon revoke (first migration may have applied before anon was explicit).

REVOKE ALL ON FUNCTION public.staff_add_to_shop_cart(
  bigint, bigint, bigint, bigint, integer, numeric, bigint, bigint
) FROM anon;

REVOKE ALL ON FUNCTION public.staff_get_or_create_shop_cart(bigint, bigint) FROM anon;

REVOKE ALL ON FUNCTION public.staff_update_shop_cart_item_qty(bigint, integer) FROM anon;

REVOKE ALL ON FUNCTION public.staff_update_shop_cart_item_price(bigint, numeric) FROM anon;

REVOKE ALL ON FUNCTION public.staff_remove_shop_cart_item(bigint) FROM anon;

REVOKE ALL ON FUNCTION public.staff_submit_dropship_order_from_cart(
  bigint, bigint, text, text, text, text, text, text, text, bigint, boolean, text,
  numeric, numeric, numeric, numeric, numeric, boolean, boolean
) FROM anon;

REVOKE ALL ON FUNCTION public.staff_assert_dropship_cart_item_access(bigint) FROM anon;