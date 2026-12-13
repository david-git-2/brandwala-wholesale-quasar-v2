-- Retired More-hub / old shop-pricing RPCs. Keep remittance + finance hub queue
-- (Collect/Pay still uses get_dropship_finance_hub_data and
-- preview_dropship_courier_payin_settlement).

DROP FUNCTION IF EXISTS public.confirm_dropship_delivered_costing(bigint, numeric, numeric, text);

DROP FUNCTION IF EXISTS public.fetch_customer_shop_categories(bigint);

DROP FUNCTION IF EXISTS public.list_shop_product_listings(bigint);

DROP FUNCTION IF EXISTS public.bulk_apply_shop_markup(bigint, numeric, bigint[]);
DROP FUNCTION IF EXISTS public.bulk_apply_shop_markup(bigint, numeric, text, text, bigint[]);

DROP FUNCTION IF EXISTS public.upsert_shop_pricing_rule(bigint, numeric, boolean);
DROP FUNCTION IF EXISTS public.upsert_shop_pricing_rule(bigint, numeric, boolean, boolean);
DROP FUNCTION IF EXISTS public.upsert_shop_pricing_rule(bigint, numeric, boolean, boolean, integer);
DROP FUNCTION IF EXISTS public.upsert_shop_pricing_rule(bigint, numeric, boolean, boolean, integer, numeric);
