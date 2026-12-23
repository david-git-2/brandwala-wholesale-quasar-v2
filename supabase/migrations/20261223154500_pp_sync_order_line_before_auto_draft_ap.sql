-- Sync pp_order_lines.placed_qty from pp_purchase_batches before auto-drafting AP bills
-- so _pp_order_line_ap_billable_qty sees the updated placed_qty inside the trigger.
CREATE OR REPLACE FUNCTION "public"."_pp_trg_auto_draft_ap_from_batch"()
RETURNS trigger
LANGUAGE "plpgsql"
SECURITY DEFINER
SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
AS $$
DECLARE
  v_store_host text;
BEGIN
  IF NEW.deleted_at IS NULL
     AND NEW.placed_qty > 0
     AND NEW.web_purchase_price IS NOT NULL
     AND NEW.web_purchase_price > 0
     AND NEW.pp_supplier_group_id IS NOT NULL
     AND NULLIF(btrim(COALESCE(NEW.origin_order_number, '')), '') IS NOT NULL THEN
    SELECT public._pp_order_line_url_host(l.url)
    INTO v_store_host
    FROM public.pp_order_lines l
    WHERE l.id = NEW.order_line_id
      AND l.tenant_id = NEW.tenant_id
      AND l.deleted_at IS NULL;

    PERFORM public._pp_sync_order_line_from_batches(NEW.tenant_id, NEW.order_line_id);

    PERFORM public._pp_auto_upsert_draft_ap_bill_for_order_host(
      NEW.tenant_id,
      NEW.pp_supplier_group_id,
      v_store_host,
      NEW.origin_order_number
    );
  END IF;
  RETURN NEW;
END;
$$;
