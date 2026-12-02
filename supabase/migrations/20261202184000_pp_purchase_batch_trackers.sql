-- Store tracking_urls[] and tracking_ids[] per purchase batch (Order #)
-- and sync aggregated line-level tracking + pp_origin_parcels.

ALTER TABLE "public"."pp_purchase_batches"
  ADD COLUMN IF NOT EXISTS "tracking_urls" "text"[] DEFAULT '{}'::"text"[] NOT NULL,
  ADD COLUMN IF NOT EXISTS "tracking_ids" "text"[] DEFAULT '{}'::"text"[] NOT NULL;

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_purchase_batches_json"(
    "p_tenant_id" bigint,
    "p_order_line_id" bigint
) RETURNS "jsonb"
    LANGUAGE "sql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', b.id,
        'origin_order_number', b.origin_order_number,
        'placed_qty', b.placed_qty,
        'web_purchase_price', b.web_purchase_price,
        'currency_code', b.currency_code,
        'payment_ref', b.payment_ref,
        'tracking_urls', to_jsonb(COALESCE(b.tracking_urls, '{}'::text[])),
        'tracking_ids', to_jsonb(COALESCE(b.tracking_ids, '{}'::text[])),
        'uk_good_received', COALESCE((
          SELECT SUM(opi.received_qty)
          FROM public.pp_origin_parcel_items opi
          WHERE opi.purchase_batch_id = b.id
            AND opi.tenant_id = p_tenant_id
            AND opi.item_condition = 'good'
        ), 0),
        'uk_refund_qty', COALESCE(b.uk_refund_qty, 0),
        'uk_lost_qty', COALESCE(b.uk_lost_qty, 0),
        'created_at', b.created_at
      )
      ORDER BY b.id ASC
    ),
    '[]'::jsonb
  )
  FROM public.pp_purchase_batches b
  WHERE b.tenant_id = p_tenant_id
    AND b.order_line_id = p_order_line_id
    AND b.deleted_at IS NULL;
$$;

CREATE OR REPLACE FUNCTION "public"."update_pp_purchase_batch_trackers"(
    "p_tenant_id" bigint,
    "p_batch_id" bigint,
    "p_tracking_urls" "text"[] DEFAULT '{}'::"text"[],
    "p_tracking_ids" "text"[] DEFAULT '{}'::"text"[],
    "p_people_group_member_id" bigint DEFAULT NULL::bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_batch public.pp_purchase_batches%ROWTYPE;
  v_line public.pp_order_lines%ROWTYPE;
  v_supplier_group_id bigint;
  v_urls text[] := COALESCE(p_tracking_urls, '{}'::text[]);
  v_ids text[] := COALESCE(p_tracking_ids, '{}'::text[]);
  v_all_urls text[];
  v_all_ids text[];
BEGIN
  SELECT * INTO v_batch
  FROM public.pp_purchase_batches b
  WHERE b.id = p_batch_id
    AND b.tenant_id = p_tenant_id
    AND b.deleted_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Purchase batch not found' USING ERRCODE = 'P0002';
  END IF;

  SELECT * INTO v_line
  FROM public.pp_order_lines l
  WHERE l.id = v_batch.order_line_id
    AND l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
  FOR UPDATE;

  IF p_people_group_member_id IS NOT NULL THEN
    SELECT r.people_group_id INTO v_supplier_group_id
    FROM public._pp_resolve_proxy_supplier_member(p_tenant_id, p_people_group_member_id) r
    LIMIT 1;

    IF v_supplier_group_id IS NULL OR v_line.pp_supplier_group_id IS DISTINCT FROM v_supplier_group_id THEN
      RAISE EXCEPTION 'Not allowed for this order line' USING ERRCODE = '42501';
    END IF;
  ELSIF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  UPDATE public.pp_purchase_batches b
  SET tracking_urls = v_urls,
      tracking_ids = v_ids,
      updated_at = now()
  WHERE b.id = p_batch_id
    AND b.tenant_id = p_tenant_id;

  -- Aggregate all batch trackers onto pp_order_lines and sync pp_origin_parcels
  SELECT
    COALESCE(array_agg(u) FILTER (WHERE u IS NOT NULL AND length(trim(u)) > 0), '{}'::text[]),
    COALESCE(array_agg(t) FILTER (WHERE t IS NOT NULL AND length(trim(t)) > 0), '{}'::text[])
  INTO v_all_urls, v_all_ids
  FROM (
    SELECT unnest(b.tracking_urls) AS u, NULL::text AS t
    FROM public.pp_purchase_batches b
    WHERE b.tenant_id = p_tenant_id AND b.order_line_id = v_batch.order_line_id AND b.deleted_at IS NULL
    UNION ALL
    SELECT NULL::text AS u, unnest(b.tracking_ids) AS t
    FROM public.pp_purchase_batches b
    WHERE b.tenant_id = p_tenant_id AND b.order_line_id = v_batch.order_line_id AND b.deleted_at IS NULL
  ) agg;

  UPDATE public.pp_order_lines l
  SET tracking_urls = v_all_urls,
      tracking_url = v_all_urls[1],
      tracking_ids = v_all_ids,
      tracking_id = v_all_ids[1],
      updated_at = now()
  WHERE l.id = v_batch.order_line_id
    AND l.tenant_id = p_tenant_id;

  PERFORM public._pp_sync_order_line_tracking_ids(
    p_tenant_id,
    v_batch.order_line_id,
    CASE WHEN cardinality(v_all_ids) > 0 THEN v_all_ids ELSE v_all_urls END
  );

  RETURN public._pp_order_line_purchase_batches_json(p_tenant_id, v_batch.order_line_id);
END;
$$;

ALTER FUNCTION "public"."update_pp_purchase_batch_trackers"(bigint, bigint, text[], text[], bigint) OWNER TO "postgres";
GRANT ALL ON FUNCTION "public"."update_pp_purchase_batch_trackers"(bigint, bigint, text[], text[], bigint) TO "anon", "authenticated", "service_role";
