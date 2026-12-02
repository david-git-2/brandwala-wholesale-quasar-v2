-- MVP 4 Task 1.3 (Cases 25, 36): AR Bill Voiding (paid_amount = 0 only + open-bundle unlink)
-- & AR Credit Notes (kind = 'credit_note' + rpc_apply_document_settlement + ar_billed_qty reduction)

-- 1. Update _pp_shipment_line_ar_billed_qty to subtract non-voided AR credit_note quantities
CREATE OR REPLACE FUNCTION "public"."_pp_shipment_line_ar_billed_qty"(
    "p_tenant_id" bigint,
    "p_shipment_line_id" bigint
) RETURNS numeric
    LANGUAGE "sql"
    STABLE
    AS $$
  SELECT GREATEST(
    COALESCE((
      SELECT sum(bl.quantity)
      FROM money_kernel.bill_lines bl
      INNER JOIN money_kernel.bills b
        ON b.tenant_id = bl.tenant_id
        AND b.id = bl.bill_id
      WHERE bl.tenant_id = p_tenant_id
        AND bl.source_entity = 'public.pp_shipment_line'
        AND bl.source_id = p_shipment_line_id::text
        AND b.kind = 'proxy_purchase_ar'
        AND b.status <> 'voided'
    ), 0)
    - COALESCE((
      SELECT sum(bl.quantity)
      FROM money_kernel.bill_lines bl
      INNER JOIN money_kernel.bills b
        ON b.tenant_id = bl.tenant_id
        AND b.id = bl.bill_id
      INNER JOIN money_kernel.bills pb
        ON pb.tenant_id = b.tenant_id
        AND pb.id = b.parent_bill_id
      WHERE bl.tenant_id = p_tenant_id
        AND bl.source_entity = 'public.pp_shipment_line'
        AND bl.source_id = p_shipment_line_id::text
        AND b.kind = 'credit_note'
        AND b.status <> 'voided'
        AND pb.kind = 'proxy_purchase_ar'
    ), 0),
    0
  );
$$;

-- 2. Update _pp_order_line_billed_qty to subtract non-voided AR credit_note quantities when p_kind = 'proxy_purchase_ar'
CREATE OR REPLACE FUNCTION "public"."_pp_order_line_billed_qty"(
    "p_tenant_id" bigint,
    "p_line_id" bigint,
    "p_kind" text
) RETURNS numeric
    LANGUAGE "sql"
    STABLE
    AS $$
  SELECT GREATEST(
    COALESCE((
      SELECT sum(bl.quantity)
      FROM money_kernel.bill_lines bl
      INNER JOIN money_kernel.bills b
        ON b.tenant_id = bl.tenant_id
        AND b.id = bl.bill_id
      WHERE bl.tenant_id = p_tenant_id
        AND b.kind = p_kind
        AND b.status <> 'voided'
        AND (
          (bl.source_entity = 'public.pp_order_lines' AND bl.source_id = p_line_id::text)
          OR (
            p_kind = 'proxy_purchase_ar'
            AND bl.source_entity = 'public.pp_shipment_line'
            AND EXISTS (
              SELECT 1
              FROM public.pp_shipment_line sl
              WHERE sl.tenant_id = p_tenant_id
                AND sl.id::text = bl.source_id
                AND sl.order_line_id = p_line_id
                AND sl.deleted_at IS NULL
            )
          )
        )
    ), 0)
    - CASE
        WHEN p_kind = 'proxy_purchase_ar' THEN
          COALESCE((
            SELECT sum(bl.quantity)
            FROM money_kernel.bill_lines bl
            INNER JOIN money_kernel.bills b
              ON b.tenant_id = bl.tenant_id
              AND b.id = bl.bill_id
            INNER JOIN money_kernel.bills pb
              ON pb.tenant_id = b.tenant_id
              AND pb.id = b.parent_bill_id
            WHERE bl.tenant_id = p_tenant_id
              AND b.kind = 'credit_note'
              AND b.status <> 'voided'
              AND pb.kind = 'proxy_purchase_ar'
              AND (
                (bl.source_entity = 'public.pp_order_lines' AND bl.source_id = p_line_id::text)
                OR (
                  bl.source_entity = 'public.pp_shipment_line'
                  AND EXISTS (
                    SELECT 1
                    FROM public.pp_shipment_line sl
                    WHERE sl.tenant_id = p_tenant_id
                      AND sl.id::text = bl.source_id
                      AND sl.order_line_id = p_line_id
                      AND sl.deleted_at IS NULL
                  )
                )
              )
          ), 0)
        ELSE 0
      END,
    0
  );
$$;

-- 3. void_pp_ar_bill: strictly guards paid_amount = 0, voids via rpc_void_bill, and unlinks from open bundles
CREATE OR REPLACE FUNCTION "public"."void_pp_ar_bill"(
    "p_tenant_id" bigint,
    "p_bill_id" bigint,
    "p_reason" "text" DEFAULT NULL::"text"
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_bill          money_kernel.bills%ROWTYPE;
  v_void_res      jsonb;
  v_unlinked_cnt  int := 0;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'void');

  SELECT * INTO v_bill
  FROM money_kernel.bills b
  WHERE b.id = p_bill_id
    AND b.tenant_id = p_tenant_id
    AND b.kind = 'proxy_purchase_ar'
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: Store AR Bill %', p_bill_id USING ERRCODE = 'P0002';
  END IF;

  IF v_bill.status = 'voided' THEN
    RETURN jsonb_build_object(
      'ok', true,
      'bill_id', p_bill_id,
      'status', 'voided',
      'idempotent', true
    );
  END IF;

  IF COALESCE(v_bill.paid_amount, 0) > 0 THEN
    RAISE EXCEPTION 'invalid_state: Cannot void Store AR Bill % with paid_amount > 0; issue an AR Credit Note instead',
      p_bill_id USING ERRCODE = '22023';
  END IF;

  v_void_res := public.rpc_void_bill(
    p_tenant_id,
    p_bill_id,
    COALESCE(NULLIF(btrim(p_reason), ''), 'Voided Store AR Bill'),
    false
  );

  DELETE FROM money_kernel.bill_bundle_items bi
  USING money_kernel.bill_bundles bb
  WHERE bi.tenant_id = p_tenant_id
    AND bi.bill_id = p_bill_id
    AND bb.tenant_id = bi.tenant_id
    AND bb.id = bi.bundle_id
    AND bb.status = 'open';
  GET DIAGNOSTICS v_unlinked_cnt = ROW_COUNT;

  RETURN v_void_res || jsonb_build_object(
    'ok', true,
    'unlinked_open_bundles', v_unlinked_cnt
  );
END;
$$;

REVOKE ALL ON FUNCTION "public"."void_pp_ar_bill"(bigint, bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION "public"."void_pp_ar_bill"(bigint, bigint, text) TO authenticated;
GRANT EXECUTE ON FUNCTION "public"."void_pp_ar_bill"(bigint, bigint, text) TO service_role;

-- 4. create_pp_ar_credit_note: issues a credit_note against a live Store AR Bill and optionally settles it
CREATE OR REPLACE FUNCTION "public"."create_pp_ar_credit_note"(
    "p_tenant_id" bigint,
    "p_parent_bill_id" bigint,
    "p_amount" numeric DEFAULT NULL::numeric,
    "p_line_quantities" jsonb DEFAULT NULL::jsonb,
    "p_note" "text" DEFAULT NULL::"text",
    "p_apply_to_parent" boolean DEFAULT true,
    "p_request_nonce" uuid DEFAULT NULL::uuid
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_parent          money_kernel.bills%ROWTYPE;
  v_bl              money_kernel.bill_lines%ROWTYPE;
  v_lines_json      jsonb := '[]'::jsonb;
  v_cred_qty        numeric;
  v_line_total      numeric;
  v_total           numeric := 0;
  v_note            text;
  v_idem            text;
  v_payload         jsonb;
  v_res             jsonb;
  v_cn_bill_id      bigint;
  v_apply_amt       numeric;
  v_settle_res      jsonb := NULL;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  SELECT * INTO v_parent
  FROM money_kernel.bills b
  WHERE b.id = p_parent_bill_id
    AND b.tenant_id = p_tenant_id
    AND b.kind = 'proxy_purchase_ar'
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: Store AR Bill %', p_parent_bill_id USING ERRCODE = 'P0002';
  END IF;

  IF v_parent.status NOT IN ('issued', 'partial', 'paid', 'written_off') THEN
    RAISE EXCEPTION 'invalid_state: AR Credit Note parent bill % must be issued/partial/paid/written_off, got %',
      p_parent_bill_id, v_parent.status USING ERRCODE = '22023';
  END IF;

  IF p_line_quantities IS NOT NULL AND jsonb_typeof(p_line_quantities) = 'object' THEN
    FOR v_bl IN
      SELECT bl.*
      FROM money_kernel.bill_lines bl
      WHERE bl.tenant_id = p_tenant_id
        AND bl.bill_id = p_parent_bill_id
      ORDER BY bl.id ASC
    LOOP
      v_cred_qty := COALESCE(
        NULLIF((p_line_quantities->>v_bl.id::text)::numeric, NULL),
        CASE WHEN v_bl.source_id IS NOT NULL THEN NULLIF((p_line_quantities->>v_bl.source_id)::numeric, NULL) ELSE NULL END,
        0
      );

      IF v_cred_qty > 0 THEN
        IF v_cred_qty > v_bl.quantity THEN
          RAISE EXCEPTION 'invalid_arguments: credit qty (%) exceeds billed qty (%) for bill line %',
            v_cred_qty, v_bl.quantity, v_bl.id USING ERRCODE = '22023';
        END IF;

        v_line_total := CASE
          WHEN v_cred_qty = v_bl.quantity THEN v_bl.line_total
          ELSE round(v_bl.unit_price * v_cred_qty, 0)
        END;

        v_lines_json := v_lines_json || jsonb_build_array(
          jsonb_build_object(
            'item_kind', 'credit',
            'description', COALESCE(v_bl.description, 'AR Credit Note'),
            'quantity', v_cred_qty,
            'unit_price', CASE WHEN v_cred_qty > 0 THEN round(v_line_total / v_cred_qty, 4) ELSE v_bl.unit_price END,
            'line_total', v_line_total,
            'source_entity', v_bl.source_entity,
            'source_id', v_bl.source_id,
            'meta', COALESCE(v_bl.meta, '{}'::jsonb) || jsonb_build_object(
              'parent_bill_line_id', v_bl.id,
              'credited_qty', v_cred_qty
            )
          )
        );
        v_total := v_total + v_line_total;
      END IF;
    END LOOP;
  ELSIF p_amount IS NULL OR round(p_amount, 2) = v_parent.total_amount THEN
    -- Full credit: copy all parent lines so item ar_billed_qty is fully released
    FOR v_bl IN
      SELECT bl.*
      FROM money_kernel.bill_lines bl
      WHERE bl.tenant_id = p_tenant_id
        AND bl.bill_id = p_parent_bill_id
      ORDER BY bl.id ASC
    LOOP
      v_lines_json := v_lines_json || jsonb_build_array(
        jsonb_build_object(
          'item_kind', 'credit',
          'description', COALESCE(v_bl.description, 'AR Credit Note'),
          'quantity', v_bl.quantity,
          'unit_price', v_bl.unit_price,
          'line_total', v_bl.line_total,
          'source_entity', v_bl.source_entity,
          'source_id', v_bl.source_id,
          'meta', COALESCE(v_bl.meta, '{}'::jsonb) || jsonb_build_object(
            'parent_bill_line_id', v_bl.id,
            'credited_qty', v_bl.quantity
          )
        )
      );
      v_total := v_total + v_bl.line_total;
    END LOOP;
  ELSE
    v_total := round(p_amount, 2);
    IF v_total <= 0 OR v_total > v_parent.total_amount THEN
      RAISE EXCEPTION 'invalid_arguments: credit note amount (%) must be > 0 and <= parent total (%)',
        v_total, v_parent.total_amount USING ERRCODE = '22023';
    END IF;

    v_lines_json := jsonb_build_array(
      jsonb_build_object(
        'item_kind', 'credit',
        'description', COALESCE(NULLIF(btrim(p_note), ''), 'AR Credit Note for ' || COALESCE(v_parent.invoice_no, p_parent_bill_id::text)),
        'quantity', 1,
        'unit_price', v_total,
        'line_total', v_total,
        'meta', jsonb_build_object('pp_ar_credit_scope', 'bill_amount')
      )
    );
  END IF;

  IF jsonb_array_length(v_lines_json) = 0 OR v_total <= 0 THEN
    RAISE EXCEPTION 'invalid_arguments: AR Credit Note must have positive total' USING ERRCODE = '22023';
  END IF;

  v_note := NULLIF(btrim(COALESCE(p_note, '')), '');
  v_idem := 'pp-ar-cn-' || p_tenant_id::text || '-' || COALESCE(p_request_nonce, gen_random_uuid())::text;

  v_payload := jsonb_build_object(
    'tenant_id', p_tenant_id,
    'kind', 'credit_note',
    'parent_bill_id', p_parent_bill_id,
    'counterparty_profile_id', v_parent.counterparty_profile_id,
    'source_type', 'proxy_purchase',
    'note', COALESCE(v_note, 'AR Credit Note for ' || COALESCE(v_parent.invoice_no, p_parent_bill_id::text)),
    'idempotency_key', v_idem,
    'auto_issue', true,
    'meta', jsonb_build_object(
      'pp_ar_credit_note', true,
      'parent_bill_id', p_parent_bill_id,
      'parent_invoice_no', v_parent.invoice_no,
      'pp_customer_group_id', v_parent.meta->'pp_customer_group_id'
    ),
    'lines', v_lines_json
  );

  v_res := public.rpc_create_bill(v_payload);
  v_cn_bill_id := NULLIF(v_res->>'bill_id', '')::bigint;

  IF COALESCE(p_apply_to_parent, true) AND v_cn_bill_id IS NOT NULL AND v_parent.due_amount > 0 THEN
    v_apply_amt := LEAST(v_total, v_parent.due_amount);
    IF v_apply_amt > 0 THEN
      v_settle_res := public.rpc_apply_document_settlement(
        p_tenant_id,
        v_cn_bill_id,
        p_parent_bill_id,
        v_apply_amt,
        'pp-ar-cn-apply-' || v_cn_bill_id::text
      );
    END IF;
  END IF;

  RETURN v_res || jsonb_build_object(
    'ok', true,
    'parent_bill_id', p_parent_bill_id,
    'credit_amount', v_total,
    'settlement', v_settle_res
  );
END;
$$;

REVOKE ALL ON FUNCTION "public"."create_pp_ar_credit_note"(bigint, bigint, numeric, jsonb, text, boolean, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION "public"."create_pp_ar_credit_note"(bigint, bigint, numeric, jsonb, text, boolean, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION "public"."create_pp_ar_credit_note"(bigint, bigint, numeric, jsonb, text, boolean, uuid) TO service_role;
