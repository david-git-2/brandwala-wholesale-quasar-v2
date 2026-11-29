-- Include store_host (from meta->>'pp_store_host') in list_pp_ap_bills output.

CREATE OR REPLACE FUNCTION "public"."list_pp_ap_bills"(
    "p_tenant_id" bigint,
    "p_limit" integer DEFAULT 100,
    "p_status_bucket" "text" DEFAULT NULL::"text",
    "p_side" "text" DEFAULT 'all'::"text"
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_limit integer;
  v_bucket text;
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  v_limit := greatest(1, least(COALESCE(p_limit, 100), 500));
  v_bucket := nullif(lower(btrim(COALESCE(p_status_bucket, ''))), '');

  IF v_bucket IS NOT NULL AND v_bucket NOT IN ('draft', 'issued', 'paid') THEN
    RAISE EXCEPTION 'invalid_arguments: status_bucket must be draft, issued, paid, or null';
  END IF;

  IF lower(btrim(coalesce(p_side, 'all'))) NOT IN ('all', 'ap', 'ar', 'cargo') THEN
    RAISE EXCEPTION 'invalid_arguments: p_side must be all, ap, ar, or cargo';
  END IF;

  RETURN (
    SELECT COALESCE(jsonb_agg(q.row_json ORDER BY q.bill_id DESC), '[]'::jsonb)
    FROM (
      SELECT
        b.id AS bill_id,
        jsonb_build_object(
          'bill_id', b.id,
          'kind', b.kind,
          'status', b.status,
          'invoice_no', b.invoice_no,
          'invoice_date', b.invoice_date,
          'currency_code', b.currency_code,
          'total_amount', b.total_amount,
          'paid_amount', b.paid_amount,
          'due_amount', b.due_amount,
          'note', b.note,
          'store_host', b.meta->>'pp_store_host',
          'created_at', b.created_at,
          'updated_at', b.updated_at
        ) AS row_json
      FROM money_kernel.bills b
      WHERE b.tenant_id = p_tenant_id
        AND (
          (
            lower(btrim(coalesce(p_side, 'all'))) = 'all'
            AND b.kind IN ('proxy_purchase_ap', 'proxy_purchase_ar', 'proxy_purchase_cargo')
          )
          OR (
            lower(btrim(coalesce(p_side, 'all'))) = 'ap'
            AND b.kind = 'proxy_purchase_ap'
          )
          OR (
            lower(btrim(coalesce(p_side, 'all'))) = 'ar'
            AND b.kind = 'proxy_purchase_ar'
          )
          OR (
            lower(btrim(coalesce(p_side, 'all'))) = 'cargo'
            AND b.kind = 'proxy_purchase_cargo'
          )
        )
        AND b.status <> 'voided'
        AND (
          v_bucket IS NULL
          OR (v_bucket = 'draft' AND b.status = 'draft')
          OR (v_bucket = 'issued' AND b.status IN ('issued', 'partial'))
          OR (v_bucket = 'paid' AND b.status IN ('paid', 'written_off'))
        )
      ORDER BY b.id DESC
      LIMIT v_limit
    ) q
  );
END;
$$;
