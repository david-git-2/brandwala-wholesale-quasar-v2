-- Filter list_pp_order_numbers_for_store_supplier to only return open/undelivered
-- and unbilled (no issued Store AP Bill) orders for the store + supplier.

CREATE OR REPLACE FUNCTION "public"."list_pp_order_numbers_for_store_supplier"(
    "p_tenant_id" bigint,
    "p_supplier_group_id" bigint,
    "p_url_host" "text",
    "p_people_group_member_id" bigint DEFAULT NULL::bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_host text := lower(trim(coalesce(p_url_host, '')));
  v_supplier_group_id bigint := p_supplier_group_id;
  v_member_group_id bigint;
BEGIN
  IF v_host = '' OR v_supplier_group_id IS NULL THEN
    RETURN '[]'::jsonb;
  END IF;

  IF p_people_group_member_id IS NOT NULL THEN
    SELECT r.people_group_id INTO v_member_group_id
    FROM public._pp_resolve_proxy_supplier_member(p_tenant_id, p_people_group_member_id) r
    LIMIT 1;

    IF v_member_group_id IS NULL OR v_member_group_id IS DISTINCT FROM v_supplier_group_id THEN
      RAISE EXCEPTION 'Proxy supplier membership required' USING ERRCODE = '42501';
    END IF;
  ELSIF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  RETURN (
    SELECT COALESCE(
      jsonb_agg(
        jsonb_build_object(
          'origin_order_number', sub.origin_order_number,
          'line_count', sub.line_count,
          'total_qty', sub.total_qty,
          'last_created_at', sub.last_created_at
        )
        ORDER BY sub.last_created_at DESC
      ),
      '[]'::jsonb
    )
    FROM (
      SELECT
        b.origin_order_number,
        COUNT(DISTINCT b.order_line_id)::int AS line_count,
        COALESCE(SUM(b.placed_qty), 0) AS total_qty,
        MAX(b.created_at) AS last_created_at
      FROM public.pp_purchase_batches b
      JOIN public.pp_order_lines l
        ON l.id = b.order_line_id
        AND l.tenant_id = p_tenant_id
        AND l.deleted_at IS NULL
      WHERE b.tenant_id = p_tenant_id
        AND b.deleted_at IS NULL
        AND b.pp_supplier_group_id = v_supplier_group_id
        AND public._pp_order_line_url_host(l.url) = v_host
      GROUP BY b.origin_order_number
      HAVING
        NOT BOOL_OR(
          EXISTS (
            SELECT 1
            FROM money_kernel.bill_lines bl2
            JOIN money_kernel.bills mb2 ON mb2.id = bl2.bill_id
            WHERE bl2.source_entity = 'pp_purchase_batches'
              AND bl2.source_id = b.id::text
              AND mb2.status NOT IN ('draft', 'void', 'cancelled')
          )
        )
        AND (
          NOT EXISTS (
            SELECT 1
            FROM public.pp_origin_parcels p
            JOIN public.pp_purchase_batches b2
              ON b2.id = p.purchase_batch_id
              AND b2.tenant_id = p_tenant_id
              AND b2.deleted_at IS NULL
            WHERE p.tenant_id = p_tenant_id
              AND b2.pp_supplier_group_id = v_supplier_group_id
              AND b2.origin_order_number = b.origin_order_number
          )
          OR EXISTS (
            SELECT 1
            FROM public.pp_origin_parcels p
            JOIN public.pp_purchase_batches b2
              ON b2.id = p.purchase_batch_id
              AND b2.tenant_id = p_tenant_id
              AND b2.deleted_at IS NULL
            WHERE p.tenant_id = p_tenant_id
              AND b2.pp_supplier_group_id = v_supplier_group_id
              AND b2.origin_order_number = b.origin_order_number
              AND p.status = 'pending'
          )
          OR COALESCE(SUM(b.placed_qty), 0) > COALESCE(SUM(
            COALESCE((
              SELECT SUM(opi.received_qty)
              FROM public.pp_origin_parcel_items opi
              WHERE opi.purchase_batch_id = b.id
                AND opi.tenant_id = p_tenant_id
                AND opi.item_condition = 'good'
            ), 0) + COALESCE(b.uk_refund_qty, 0) + COALESCE(b.uk_lost_qty, 0)
          ), 0)
        )
      ORDER BY MAX(b.created_at) DESC
      LIMIT 20
    ) sub
  );
END;
$$;

ALTER FUNCTION "public"."list_pp_order_numbers_for_store_supplier"(bigint, bigint, text, bigint) OWNER TO "postgres";
GRANT ALL ON FUNCTION "public"."list_pp_order_numbers_for_store_supplier"(bigint, bigint, text, bigint) TO "anon", "authenticated", "service_role";
