-- Auto-create/sync draft Store AP bill when purchase batches are placed,
-- and default AR profit_pct from pp_people_group.profit_rate when NULL.

CREATE OR REPLACE FUNCTION "public"."_pp_auto_upsert_draft_ap_bill_for_order"(
    "p_tenant_id" bigint,
    "p_supplier_group_id" bigint,
    "p_origin_order_number" text
) RETURNS bigint
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_origin          text := NULLIF(btrim(COALESCE(p_origin_order_number, '')), '');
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

  -- Check if an existing draft AP bill already exists for this (supplier, origin_order_number)
  SELECT b.id, b.currency_code, b.note, b.invoice_date
  INTO v_draft_bill_id, v_draft_ccy, v_draft_note, v_draft_date
  FROM money_kernel.bills b
  WHERE b.tenant_id = p_tenant_id
    AND b.kind = 'proxy_purchase_ap'
    AND b.status = 'draft'
    AND (b.meta->>'pp_supplier_group_id') ~ '^[0-9]+$'
    AND (b.meta->>'pp_supplier_group_id')::bigint = p_supplier_group_id
    AND b.meta->>'pp_origin_order_number' = v_origin
  ORDER BY b.id DESC
  LIMIT 1;

  -- Collect all active batches for this (supplier, origin_order_number) with valid price & qty
  -- that are not already covered by an issued/partial/paid AP bill
  FOR r IN
    SELECT
      b.order_line_id,
      b.placed_qty,
      COALESCE(b.web_purchase_price, l.unit_price) AS effective_price,
      UPPER(btrim(COALESCE(NULLIF(b.currency_code, ''), NULLIF(l.currency_code, ''), 'GBP'))) AS ccy
    FROM public.pp_purchase_batches b
    INNER JOIN public.pp_order_lines l
      ON l.id = b.order_line_id
      AND l.tenant_id = b.tenant_id
      AND l.deleted_at IS NULL
    WHERE b.tenant_id = p_tenant_id
      AND b.pp_supplier_group_id = p_supplier_group_id
      AND b.origin_order_number = v_origin
      AND b.deleted_at IS NULL
      AND b.placed_qty > 0
      AND COALESCE(b.web_purchase_price, l.unit_price, 0) > 0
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
            (bl.source_entity = 'public.pp_purchase_batches' AND bl.source_id = b.id::text)
            OR (bl.source_entity = 'public.pp_order_lines' AND bl.source_id = b.order_line_id::text)
          )
      )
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
  END IF;
END;
$$;

-- Trigger on pp_purchase_batches to auto-upsert draft Store AP bill on insert/update
CREATE OR REPLACE FUNCTION "public"."_pp_trg_auto_draft_ap_from_batch"()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'money_kernel', 'pg_temp'
AS $$
BEGIN
  IF NEW.deleted_at IS NULL
     AND NEW.placed_qty > 0
     AND NEW.pp_supplier_group_id IS NOT NULL
     AND NULLIF(btrim(COALESCE(NEW.origin_order_number, '')), '') IS NOT NULL THEN
    PERFORM public._pp_auto_upsert_draft_ap_bill_for_order(
      NEW.tenant_id,
      NEW.pp_supplier_group_id,
      NEW.origin_order_number
    );
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_pp_purchase_batches_auto_draft_ap ON public.pp_purchase_batches;
CREATE TRIGGER trg_pp_purchase_batches_auto_draft_ap
  AFTER INSERT OR UPDATE OF placed_qty, web_purchase_price, origin_order_number, pp_supplier_group_id
  ON public.pp_purchase_batches
  FOR EACH ROW
  EXECUTE FUNCTION public._pp_trg_auto_draft_ap_from_batch();

-- Patch create_pp_ar_bill_from_lines to default p_profit_pct from pp_people_group.profit_rate when NULL
DO $$
DECLARE
  v_oid oid;
  v_def text;
  v_new text;
BEGIN
  SELECT p.oid INTO v_oid
  FROM pg_proc p
  WHERE p.pronamespace = 'public'::regnamespace
    AND p.proname = 'create_pp_ar_bill_from_lines'
  LIMIT 1;

  IF v_oid IS NOT NULL THEN
    SELECT pg_get_functiondef(v_oid) INTO v_def;
    v_new := replace(
      v_def,
      'v_profit := coalesce(p_profit_pct, 0);',
      'v_profit := p_profit_pct;'
    );
    v_new := replace(
      v_new,
      'IF v_customer_id IS NULL THEN
      v_customer_id := v_line.pp_customer_group_id;
    ELSIF v_customer_id IS DISTINCT FROM v_line.pp_customer_group_id THEN
      RAISE EXCEPTION ''invalid_arguments: all lines must share the same customer group'';
    END IF;',
      'IF v_customer_id IS NULL THEN
      v_customer_id := v_line.pp_customer_group_id;
      IF v_profit IS NULL THEN
        SELECT COALESCE(g.profit_rate, 0) INTO v_profit
        FROM public.pp_people_group g
        WHERE g.id = v_customer_id AND g.tenant_id = p_tenant_id AND g.deleted_at IS NULL;
        v_profit := COALESCE(v_profit, 0);
      END IF;
    ELSIF v_customer_id IS DISTINCT FROM v_line.pp_customer_group_id THEN
      RAISE EXCEPTION ''invalid_arguments: all lines must share the same customer group'';
    END IF;'
    );
    IF v_new IS DISTINCT FROM v_def THEN
      EXECUTE v_new;
    END IF;
  END IF;
END $$;
