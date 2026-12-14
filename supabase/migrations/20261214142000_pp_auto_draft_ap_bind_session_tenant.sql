-- Bind the purchase tenant when saving a draft supplier bill and no session tenant is set.

CREATE OR REPLACE FUNCTION "public"."_pp_auto_upsert_draft_ap_bill_for_order_host"(
    "p_tenant_id" bigint,
    "p_supplier_group_id" bigint,
    "p_store_host" "text",
    "p_origin_order_number" "text"
) RETURNS bigint
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_origin          text := NULLIF(btrim(COALESCE(p_origin_order_number, '')), '');
  v_store_host      text := NULLIF(btrim(COALESCE(p_store_host, '')), '');
  v_draft_bill_id   bigint;
  v_draft_ccy       text;
  v_draft_note      text;
  v_draft_date      date;
  v_ship_fee        numeric := 0;
  v_tax_fee         numeric := 0;
  v_other_fee       numeric := 0;
  v_line_ids        bigint[] := ARRAY[]::bigint[];
  v_quantities      jsonb := '{}'::jsonb;
  v_web_prices      jsonb := '{}'::jsonb;
  v_currency_code   text;
  v_res             jsonb;
  r                 record;
BEGIN
  IF p_supplier_group_id IS NULL OR v_origin IS NULL THEN
    RETURN NULL;
  END IF;

  -- Placement already checked tenant membership. Bind the books tenant when the
  -- request has no session tenant so the draft bill can be saved.
  IF public.auth_tenant_id() IS NULL THEN
    PERFORM set_config('request.jwt.claim.tenant_id', p_tenant_id::text, true);
  END IF;

  SELECT b.id, b.currency_code, b.note, b.invoice_date
  INTO v_draft_bill_id, v_draft_ccy, v_draft_note, v_draft_date
  FROM money_kernel.bills b
  WHERE b.tenant_id = p_tenant_id
    AND b.kind = 'proxy_purchase_ap'
    AND b.status = 'draft'
    AND (b.meta->>'pp_supplier_group_id') ~ '^[0-9]+$'
    AND (b.meta->>'pp_supplier_group_id')::bigint = p_supplier_group_id
    AND b.meta->>'pp_origin_order_number' = v_origin
    AND NULLIF(btrim(COALESCE(b.meta->>'pp_store_host', '')), '') IS NOT DISTINCT FROM v_store_host
  ORDER BY b.id DESC
  LIMIT 1;

  FOR r IN
    SELECT
      b.order_line_id,
      SUM(b.placed_qty) AS placed_qty,
      (ARRAY_AGG(b.web_purchase_price ORDER BY b.id DESC))[1] AS effective_price,
      (ARRAY_AGG(UPPER(btrim(COALESCE(NULLIF(b.currency_code, ''), NULLIF(l.currency_code, ''), 'GBP'))) ORDER BY b.id DESC))[1] AS ccy
    FROM public.pp_purchase_batches b
    INNER JOIN public.pp_order_lines l
      ON l.id = b.order_line_id
      AND l.tenant_id = b.tenant_id
      AND l.deleted_at IS NULL
    WHERE b.tenant_id = p_tenant_id
      AND b.pp_supplier_group_id = p_supplier_group_id
      AND b.origin_order_number = v_origin
      AND public._pp_order_line_url_host(l.url) IS NOT DISTINCT FROM v_store_host
      AND b.deleted_at IS NULL
      AND b.placed_qty > 0
      AND b.web_purchase_price IS NOT NULL
      AND b.web_purchase_price > 0
      AND NOT EXISTS (
        SELECT 1
        FROM money_kernel.bill_lines bl
        INNER JOIN money_kernel.bills mb
          ON mb.tenant_id = bl.tenant_id
          AND mb.id = bl.bill_id
        WHERE bl.tenant_id = p_tenant_id
          AND mb.kind = 'proxy_purchase_ap'
          AND mb.status NOT IN ('draft', 'voided')
          AND (
            (bl.source_entity IN ('public.pp_purchase_batches', 'pp_purchase_batches') AND bl.source_id = b.id::text)
            OR (bl.source_entity IN ('public.pp_order_lines', 'pp_order_lines') AND bl.source_id = b.order_line_id::text)
          )
      )
    GROUP BY b.order_line_id
    ORDER BY b.order_line_id
  LOOP
    v_line_ids := array_append(v_line_ids, r.order_line_id);
    v_quantities := v_quantities || jsonb_build_object(r.order_line_id::text, r.placed_qty);
    v_web_prices := v_web_prices || jsonb_build_object(r.order_line_id::text, r.effective_price);
    IF v_currency_code IS NULL THEN
      v_currency_code := r.ccy;
    END IF;
  END LOOP;

  IF cardinality(v_line_ids) = 0 THEN
    RETURN v_draft_bill_id;
  END IF;

  IF v_draft_bill_id IS NULL THEN
    BEGIN
      v_res := public.create_pp_ap_bill_from_lines(
        p_tenant_id,
        v_line_ids,
        COALESCE(v_currency_code, 'GBP'),
        NULL,
        v_quantities,
        v_web_prices,
        0, 0, 0,
        NULL
      );
      RETURN NULLIF(v_res->>'bill_id', '')::bigint;
    EXCEPTION
      WHEN OTHERS THEN
        IF SQLERRM LIKE 'access_denied:%' THEN
          RETURN NULL;
        END IF;
        RAISE;
    END;
  ELSE
    SELECT
      COALESCE(SUM(CASE WHEN bl.meta->>'kind' = 'store_shipping_fee' THEN bl.line_total ELSE 0 END), 0),
      COALESCE(SUM(CASE WHEN bl.meta->>'kind' = 'store_tax_fee' THEN bl.line_total ELSE 0 END), 0),
      COALESCE(SUM(CASE WHEN bl.meta->>'kind' = 'store_other_fee' THEN bl.line_total ELSE 0 END), 0)
    INTO v_ship_fee, v_tax_fee, v_other_fee
    FROM money_kernel.bill_lines bl
    WHERE bl.tenant_id = p_tenant_id
      AND bl.bill_id = v_draft_bill_id;

    BEGIN
      PERFORM public.update_pp_ap_bill_draft(
        p_tenant_id,
        v_draft_bill_id,
        v_line_ids,
        COALESCE(v_draft_ccy, v_currency_code, 'GBP'),
        v_draft_note,
        v_draft_date,
        v_quantities,
        v_web_prices,
        v_ship_fee,
        v_tax_fee,
        v_other_fee,
        NULL
      );
      RETURN v_draft_bill_id;
    EXCEPTION
      WHEN OTHERS THEN
        IF SQLERRM LIKE 'access_denied:%' THEN
          RETURN v_draft_bill_id;
        END IF;
        RAISE;
    END;
  END IF;
END;
$$;
