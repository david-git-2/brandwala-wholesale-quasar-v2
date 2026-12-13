-- Invoice print brands + term groups: tenant-checked staff RPCs (no client writes by row id).

CREATE OR REPLACE FUNCTION public._invoice_brand_staff_can_edit(p_workspace_tenant_id bigint)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO public
AS $$
  SELECT
    public.membership_has_module_action(
      public.resolve_books_tenant_id(p_workspace_tenant_id),
      'invoice_brand',
      'edit'
    )
    OR public.user_can_manage_books_tenant(public.resolve_books_tenant_id(p_workspace_tenant_id));
$$;

CREATE OR REPLACE FUNCTION public.save_invoice_brand_for_staff(
  p_tenant_id bigint,
  p_brand_id bigint DEFAULT NULL,
  p_name text DEFAULT NULL,
  p_address text DEFAULT ''::text,
  p_branch text DEFAULT NULL,
  p_store text DEFAULT NULL,
  p_phone text DEFAULT NULL,
  p_whatsapp text DEFAULT NULL,
  p_email text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $$
DECLARE
  v_books_id bigint;
  v_name text;
  v_row public.invoice_brands%rowtype;
BEGIN
  IF p_tenant_id IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'tenant_id is required');
  END IF;

  v_books_id := public.resolve_books_tenant_id(p_tenant_id);

  IF NOT public._invoice_brand_staff_can_edit(p_tenant_id) THEN
    RETURN jsonb_build_object('success', false, 'error', 'access denied');
  END IF;

  v_name := nullif(btrim(coalesce(p_name, '')), '');
  IF v_name IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'name is required');
  END IF;

  IF p_brand_id IS NOT NULL THEN
    UPDATE public.invoice_brands ib
    SET
      name = v_name,
      address = coalesce(p_address, ''),
      branch = p_branch,
      store = p_store,
      phone = p_phone,
      whatsapp = p_whatsapp,
      email = p_email
    WHERE ib.id = p_brand_id
      AND ib.tenant_id = v_books_id
    RETURNING * INTO v_row;

    IF NOT FOUND THEN
      RETURN jsonb_build_object('success', false, 'error', 'brand not found');
    END IF;
  ELSE
    INSERT INTO public.invoice_brands (
      tenant_id, name, address, branch, store, phone, whatsapp, email
    )
    VALUES (
      v_books_id,
      v_name,
      coalesce(p_address, ''),
      p_branch,
      p_store,
      p_phone,
      p_whatsapp,
      p_email
    )
    RETURNING * INTO v_row;
  END IF;

  RETURN jsonb_build_object('success', true, 'brand', to_jsonb(v_row));
END;
$$;

CREATE OR REPLACE FUNCTION public.delete_invoice_brand_for_staff(
  p_tenant_id bigint,
  p_brand_id bigint
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $$
DECLARE
  v_books_id bigint;
  v_deleted bigint;
BEGIN
  IF p_tenant_id IS NULL OR p_brand_id IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'tenant_id and brand_id are required');
  END IF;

  v_books_id := public.resolve_books_tenant_id(p_tenant_id);

  IF NOT public._invoice_brand_staff_can_edit(p_tenant_id) THEN
    RETURN jsonb_build_object('success', false, 'error', 'access denied');
  END IF;

  DELETE FROM public.invoice_brands ib
  WHERE ib.id = p_brand_id
    AND ib.tenant_id = v_books_id
  RETURNING ib.id INTO v_deleted;

  IF v_deleted IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'brand not found');
  END IF;

  RETURN jsonb_build_object('success', true, 'brand_id', v_deleted);
END;
$$;

CREATE OR REPLACE FUNCTION public.save_bill_brand_term_for_staff(
  p_tenant_id bigint,
  p_invoice_brand_id bigint,
  p_term_id bigint DEFAULT NULL,
  p_kind public.bill_brand_term_kind DEFAULT 'other'::public.bill_brand_term_kind,
  p_title text DEFAULT NULL,
  p_body_html text DEFAULT ''::text,
  p_sort_order integer DEFAULT 0
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $$
DECLARE
  v_books_id bigint;
  v_title text;
  v_row public.bill_brand_terms%rowtype;
BEGIN
  IF p_tenant_id IS NULL OR p_invoice_brand_id IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'tenant_id and invoice_brand_id are required');
  END IF;

  v_books_id := public.resolve_books_tenant_id(p_tenant_id);

  IF NOT public._invoice_brand_staff_can_edit(p_tenant_id) THEN
    RETURN jsonb_build_object('success', false, 'error', 'access denied');
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.invoice_brands ib
    WHERE ib.id = p_invoice_brand_id
      AND ib.tenant_id = v_books_id
  ) THEN
    RETURN jsonb_build_object('success', false, 'error', 'brand not found');
  END IF;

  v_title := nullif(btrim(coalesce(p_title, '')), '');
  IF v_title IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'title is required');
  END IF;

  IF p_term_id IS NOT NULL THEN
    UPDATE public.bill_brand_terms t
    SET
      kind = coalesce(p_kind, 'other'::public.bill_brand_term_kind),
      title = v_title,
      body_html = coalesce(p_body_html, ''),
      sort_order = coalesce(p_sort_order, 0)
    WHERE t.id = p_term_id
      AND t.tenant_id = v_books_id
      AND t.invoice_brand_id = p_invoice_brand_id
    RETURNING * INTO v_row;

    IF NOT FOUND THEN
      RETURN jsonb_build_object('success', false, 'error', 'term not found');
    END IF;
  ELSE
    INSERT INTO public.bill_brand_terms (
      tenant_id, invoice_brand_id, kind, title, body_html, sort_order
    )
    VALUES (
      v_books_id,
      p_invoice_brand_id,
      coalesce(p_kind, 'other'::public.bill_brand_term_kind),
      v_title,
      coalesce(p_body_html, ''),
      coalesce(p_sort_order, 0)
    )
    RETURNING * INTO v_row;
  END IF;

  RETURN jsonb_build_object('success', true, 'term', to_jsonb(v_row));
END;
$$;

CREATE OR REPLACE FUNCTION public.delete_bill_brand_term_for_staff(
  p_tenant_id bigint,
  p_term_id bigint
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $$
DECLARE
  v_books_id bigint;
  v_deleted bigint;
BEGIN
  IF p_tenant_id IS NULL OR p_term_id IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'tenant_id and term_id are required');
  END IF;

  v_books_id := public.resolve_books_tenant_id(p_tenant_id);

  IF NOT public._invoice_brand_staff_can_edit(p_tenant_id) THEN
    RETURN jsonb_build_object('success', false, 'error', 'access denied');
  END IF;

  DELETE FROM public.bill_brand_terms t
  WHERE t.id = p_term_id
    AND t.tenant_id = v_books_id
  RETURNING t.id INTO v_deleted;

  IF v_deleted IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'term not found');
  END IF;

  RETURN jsonb_build_object('success', true, 'term_id', v_deleted);
END;
$$;

GRANT EXECUTE ON FUNCTION public._invoice_brand_staff_can_edit(bigint) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.save_invoice_brand_for_staff(
  bigint, bigint, text, text, text, text, text, text, text
) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.delete_invoice_brand_for_staff(bigint, bigint)
  TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.save_bill_brand_term_for_staff(
  bigint, bigint, bigint, public.bill_brand_term_kind, text, text, integer
) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.delete_bill_brand_term_for_staff(bigint, bigint)
  TO authenticated, service_role;

REVOKE INSERT, UPDATE, DELETE ON TABLE public.invoice_brands FROM authenticated;
REVOKE INSERT, UPDATE, DELETE ON TABLE public.bill_brand_terms FROM authenticated;