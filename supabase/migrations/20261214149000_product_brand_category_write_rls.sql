-- Brand and category writes follow the same company check as products.

DROP POLICY IF EXISTS product_brands_delete_authenticated ON public.product_brands;
DROP POLICY IF EXISTS product_brands_insert_authenticated ON public.product_brands;
DROP POLICY IF EXISTS product_brands_update_authenticated ON public.product_brands;
DROP POLICY IF EXISTS product_categories_delete_authenticated ON public.product_categories;
DROP POLICY IF EXISTS product_categories_insert_authenticated ON public.product_categories;
DROP POLICY IF EXISTS product_categories_update_authenticated ON public.product_categories;

CREATE POLICY product_brands_delete_authenticated
  ON public.product_brands
  FOR DELETE
  TO authenticated
  USING (public.can_manage_products_for_books_tenant(tenant_id));

CREATE POLICY product_brands_insert_authenticated
  ON public.product_brands
  FOR INSERT
  TO authenticated
  WITH CHECK (public.can_manage_products_for_books_tenant(tenant_id));

CREATE POLICY product_brands_update_authenticated
  ON public.product_brands
  FOR UPDATE
  TO authenticated
  USING (public.can_manage_products_for_books_tenant(tenant_id))
  WITH CHECK (public.can_manage_products_for_books_tenant(tenant_id));

CREATE POLICY product_categories_delete_authenticated
  ON public.product_categories
  FOR DELETE
  TO authenticated
  USING (public.can_manage_products_for_books_tenant(tenant_id));

CREATE POLICY product_categories_insert_authenticated
  ON public.product_categories
  FOR INSERT
  TO authenticated
  WITH CHECK (public.can_manage_products_for_books_tenant(tenant_id));

CREATE POLICY product_categories_update_authenticated
  ON public.product_categories
  FOR UPDATE
  TO authenticated
  USING (public.can_manage_products_for_books_tenant(tenant_id))
  WITH CHECK (public.can_manage_products_for_books_tenant(tenant_id));
