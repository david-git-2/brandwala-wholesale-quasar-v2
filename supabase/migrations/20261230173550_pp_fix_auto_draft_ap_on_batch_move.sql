-- Fix auto-draft Store AP trigger when a purchase batch changes origin_order_number / supplier
-- or is soft-deleted / zeroed out:
-- 1. _pp_auto_upsert_draft_ap_bill_for_order_host:
--    - Delete the draft AP bill when no eligible batches remain for (supplier, store_host, origin_order_number).
--    - Exclude batches already present on any OTHER non-voided AP bill (including other drafts) so a batch
--      can never be double-billed across two AP drafts.
-- 2. _pp_trg_auto_draft_ap_from_batch:
--    - On UPDATE, when (supplier, origin_order_number) changes or the batch becomes ineligible,
--      re-sync/clean the OLD draft AP bill FIRST before upserting the NEW draft AP bill.
-- 3. Trigger trg_pp_purchase_batches_auto_draft_ap:
--    - Also fire on UPDATE OF deleted_at so soft-deleting a batch cleans up its draft AP bill.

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
          AND mb.status <> 'voided'
          AND (
            mb.status <> 'draft'
            OR mb.id IS DISTINCT FROM v_draft_bill_id
          )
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
    IF v_draft_bill_id IS NOT NULL THEN
      BEGIN
        PERFORM public.delete_pp_ap_bill_draft(p_tenant_id, v_draft_bill_id);
      EXCEPTION
        WHEN OTHERS THEN
          IF SQLERRM LIKE 'access_denied:%' THEN
            RETURN v_draft_bill_id;
          END IF;
          RAISE;
      END;
    END IF;
    RETURN NULL;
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

CREATE OR REPLACE FUNCTION "public"."_pp_trg_auto_draft_ap_from_batch"()
RETURNS trigger
LANGUAGE "plpgsql"
SECURITY DEFINER
SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
AS $$
DECLARE
  v_store_host  text;
  v_old_origin  text;
  v_new_origin  text;
  v_old_ok      boolean := false;
  v_new_ok      boolean := false;
BEGIN
  SELECT public._pp_order_line_url_host(l.url)
  INTO v_store_host
  FROM public.pp_order_lines l
  WHERE l.id = NEW.order_line_id
    AND l.tenant_id = NEW.tenant_id
    AND l.deleted_at IS NULL;

  v_new_origin := NULLIF(btrim(COALESCE(NEW.origin_order_number, '')), '');
  v_new_ok := (
    NEW.deleted_at IS NULL
    AND NEW.placed_qty > 0
    AND NEW.web_purchase_price IS NOT NULL
    AND NEW.web_purchase_price > 0
    AND NEW.pp_supplier_group_id IS NOT NULL
    AND v_new_origin IS NOT NULL
  );

  IF TG_OP = 'UPDATE' THEN
    v_old_origin := NULLIF(btrim(COALESCE(OLD.origin_order_number, '')), '');
    v_old_ok := (
      OLD.deleted_at IS NULL
      AND OLD.placed_qty > 0
      AND OLD.web_purchase_price IS NOT NULL
      AND OLD.web_purchase_price > 0
      AND OLD.pp_supplier_group_id IS NOT NULL
      AND v_old_origin IS NOT NULL
    );

    IF v_old_ok AND (
      NOT v_new_ok
      OR OLD.pp_supplier_group_id IS DISTINCT FROM NEW.pp_supplier_group_id
      OR v_old_origin IS DISTINCT FROM v_new_origin
    ) THEN
      PERFORM public._pp_sync_order_line_from_batches(OLD.tenant_id, OLD.order_line_id);
      PERFORM public._pp_auto_upsert_draft_ap_bill_for_order_host(
        OLD.tenant_id,
        OLD.pp_supplier_group_id,
        v_store_host,
        v_old_origin
      );
    END IF;
  END IF;

  IF v_new_ok THEN
    PERFORM public._pp_sync_order_line_from_batches(NEW.tenant_id, NEW.order_line_id);

    PERFORM public._pp_auto_upsert_draft_ap_bill_for_order_host(
      NEW.tenant_id,
      NEW.pp_supplier_group_id,
      v_store_host,
      v_new_origin
    );
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS "trg_pp_purchase_batches_auto_draft_ap" ON "public"."pp_purchase_batches";
CREATE TRIGGER "trg_pp_purchase_batches_auto_draft_ap"
  AFTER INSERT OR UPDATE OF "placed_qty", "web_purchase_price", "origin_order_number", "pp_supplier_group_id", "deleted_at"
  ON "public"."pp_purchase_batches"
  FOR EACH ROW
  EXECUTE FUNCTION "public"."_pp_trg_auto_draft_ap_from_batch"();
