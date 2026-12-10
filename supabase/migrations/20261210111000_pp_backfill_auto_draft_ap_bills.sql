-- Backfill draft Store AP bills for existing active purchase batches that have
-- placed_qty > 0, web_purchase_price > 0, pp_supplier_group_id, and origin_order_number
-- and are not yet covered by any non-voided proxy_purchase_ap bill.

DO $$
DECLARE
  r          record;
  v_user_id  uuid;
  v_email    text;
  v_last_tid bigint := NULL;
BEGIN
  FOR r IN
    SELECT DISTINCT
      b.tenant_id,
      b.pp_supplier_group_id,
      public._pp_order_line_url_host(l.url) AS store_host,
      b.origin_order_number
    FROM public.pp_purchase_batches b
    INNER JOIN public.pp_order_lines l
      ON l.id = b.order_line_id
      AND l.tenant_id = b.tenant_id
      AND l.deleted_at IS NULL
    WHERE b.deleted_at IS NULL
      AND b.placed_qty > 0
      AND b.web_purchase_price IS NOT NULL
      AND b.web_purchase_price > 0
      AND b.pp_supplier_group_id IS NOT NULL
      AND NULLIF(btrim(COALESCE(b.origin_order_number, '')), '') IS NOT NULL
      AND NOT EXISTS (
        SELECT 1
        FROM money_kernel.bill_lines bl
        INNER JOIN money_kernel.bills mb
          ON mb.tenant_id = bl.tenant_id
          AND mb.id = bl.bill_id
        WHERE bl.tenant_id = b.tenant_id
          AND mb.kind = 'proxy_purchase_ap'
          AND mb.status <> 'voided'
          AND (
            (bl.source_entity IN ('public.pp_purchase_batches', 'pp_purchase_batches') AND bl.source_id = b.id::text)
            OR (bl.source_entity IN ('public.pp_order_lines', 'pp_order_lines') AND bl.source_id = b.order_line_id::text)
          )
      )
    ORDER BY b.tenant_id, b.pp_supplier_group_id, store_host, b.origin_order_number
  LOOP
    IF v_last_tid IS DISTINCT FROM r.tenant_id THEN
      v_user_id := NULL;
      v_email := NULL;
      SELECT u.id, m.email
      INTO v_user_id, v_email
      FROM public.memberships m
      INNER JOIN auth.users u
        ON lower(btrim(COALESCE(u.email, ''))) = lower(btrim(COALESCE(m.email, '')))
      WHERE m.tenant_id = r.tenant_id
        AND m.is_active = true
        AND NULLIF(btrim(COALESCE(m.email, '')), '') IS NOT NULL
      ORDER BY
        CASE m.role WHEN 'owner' THEN 0 WHEN 'admin' THEN 1 ELSE 2 END,
        m.id
      LIMIT 1;

      IF v_user_id IS NOT NULL THEN
        PERFORM set_config(
          'request.jwt.claims',
          jsonb_build_object('sub', v_user_id::text, 'email', v_email, 'role', 'authenticated')::text,
          true
        );
        PERFORM set_config('request.jwt.claim.sub', v_user_id::text, true);
        PERFORM set_config('request.jwt.claim.email', v_email, true);
      END IF;
      v_last_tid := r.tenant_id;
    END IF;

    IF v_user_id IS NOT NULL THEN
      PERFORM public._pp_auto_upsert_draft_ap_bill_for_order_host(
        r.tenant_id,
        r.pp_supplier_group_id,
        r.store_host,
        r.origin_order_number
      );
    END IF;
  END LOOP;
END;
$$;
