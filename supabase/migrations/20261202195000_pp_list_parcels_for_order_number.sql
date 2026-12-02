-- List existing parcels on other order lines that share the same Store Order #
-- so users can select and reuse an existing parcel instead of re-typing it.

CREATE OR REPLACE FUNCTION "public"."list_pp_parcels_for_order_number"(
    "p_tenant_id" bigint,
    "p_origin_order_number" "text",
    "p_exclude_batch_id" bigint DEFAULT NULL::bigint,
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
BEGIN
  IF v_origin = '' THEN
    RETURN '[]'::jsonb;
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

  RETURN (
    SELECT COALESCE(
      jsonb_agg(
        jsonb_build_object(
          'tracking_number', sub.tracking_number,
          'tracking_url', sub.tracking_url,
          'dispatched_at', sub.dispatched_at,
          'estimated_arrival_at', sub.estimated_arrival_at,
          'status', sub.status
        )
        ORDER BY sub.tracking_number ASC
      ),
      '[]'::jsonb
    )
    FROM (
      SELECT DISTINCT ON (p.tracking_number)
        p.tracking_number,
        p.tracking_url,
        p.dispatched_at,
        p.estimated_arrival_at,
        p.status
      FROM public.pp_origin_parcels p
      JOIN public.pp_purchase_batches b
        ON b.id = p.purchase_batch_id
        AND b.tenant_id = p_tenant_id
        AND b.deleted_at IS NULL
      WHERE p.tenant_id = p_tenant_id
        AND b.origin_order_number = v_origin
        AND (v_supplier_group_id IS NULL OR b.pp_supplier_group_id = v_supplier_group_id)
        AND (p_exclude_batch_id IS NULL OR p.purchase_batch_id IS DISTINCT FROM p_exclude_batch_id)
        AND (
          p_exclude_batch_id IS NULL
          OR NOT EXISTS (
            SELECT 1
            FROM public.pp_origin_parcels existing_p
            WHERE existing_p.tenant_id = p_tenant_id
              AND existing_p.purchase_batch_id = p_exclude_batch_id
              AND existing_p.tracking_number = p.tracking_number
          )
        )
      ORDER BY p.tracking_number ASC, p.id DESC
    ) sub
  );
END;
$$;

ALTER FUNCTION "public"."list_pp_parcels_for_order_number"(bigint, text, bigint, bigint) OWNER TO "postgres";
GRANT ALL ON FUNCTION "public"."list_pp_parcels_for_order_number"(bigint, text, bigint, bigint) TO "anon", "authenticated", "service_role";
