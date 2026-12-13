-- Staff shop-cart RPCs are SQL-only (no web consumer). Authenticated staff with shop_order_mgmt edit only.

REVOKE ALL ON FUNCTION public.staff_add_to_shop_cart(
  bigint, bigint, bigint, bigint, integer, numeric, bigint, bigint
) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.staff_add_to_shop_cart(
  bigint, bigint, bigint, bigint, integer, numeric, bigint, bigint
) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.staff_get_or_create_shop_cart(bigint, bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.staff_get_or_create_shop_cart(bigint, bigint) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.staff_update_shop_cart_item_qty(bigint, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.staff_update_shop_cart_item_qty(bigint, integer) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.staff_update_shop_cart_item_price(bigint, numeric) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.staff_update_shop_cart_item_price(bigint, numeric) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.staff_remove_shop_cart_item(bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.staff_remove_shop_cart_item(bigint) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.staff_submit_dropship_order_from_cart(
  bigint, bigint, text, text, text, text, text, text, text, bigint, boolean, text,
  numeric, numeric, numeric, numeric, numeric, boolean, boolean
) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.staff_submit_dropship_order_from_cart(
  bigint, bigint, text, text, text, text, text, text, text, bigint, boolean, text,
  numeric, numeric, numeric, numeric, numeric, boolean, boolean
) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.staff_assert_dropship_cart_item_access(bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.staff_assert_dropship_cart_item_access(bigint) TO authenticated, service_role;