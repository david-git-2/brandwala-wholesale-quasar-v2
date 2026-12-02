-- MVP 4 Task 1.3 hardening: guard create_pp_ar_credit_note against over-crediting
-- when multiple partial AR Credit Notes are issued against the same Store AR Bill.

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
  v_parent              money_kernel.bills%ROWTYPE;
  v_bl                  money_kernel.bill_lines%ROWTYPE;
  v_lines_json          jsonb := '[]'::jsonb;
  v_prior_credited      numeric := 0;
  v_rem_bill_total      numeric := 0;
  v_line_credited_qty   numeric := 0;
  v_line_credited_amt   numeric := 0;
  v_rem_line_qty        numeric := 0;
  v_rem_line_amt        numeric := 0;
  v_cred_qty            numeric;
  v_line_total          numeric;
  v_total               numeric := 0;
  v_note                text;
  v_idem                text;
  v_payload             jsonb;
  v_res                 jsonb;
  v_cn_bill_id          bigint;
  v_apply_amt           numeric;
  v_settle_res          jsonb := NULL;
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

  SELECT COALESCE(SUM(b.total_amount), 0)
  INTO v_prior_credited
  FROM money_kernel.bills b
  WHERE b.tenant_id = p_tenant_id
    AND b.parent_bill_id = p_parent_bill_id
    AND b.kind = 'credit_note'
    AND b.status <> 'voided';

  v_rem_bill_total := GREATEST(0, v_parent.total_amount - v_prior_credited);
  IF v_rem_bill_total <= 0 THEN
    RAISE EXCEPTION 'invalid_state: Store AR Bill % is already fully credited',
      p_parent_bill_id USING ERRCODE = '22023';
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
        SELECT
          COALESCE(SUM(cbl.quantity), 0),
          COALESCE(SUM(cbl.line_total), 0)
        INTO v_line_credited_qty, v_line_credited_amt
        FROM money_kernel.bill_lines cbl
        INNER JOIN money_kernel.bills cb
          ON cb.tenant_id = cbl.tenant_id
          AND cb.id = cbl.bill_id
        WHERE cb.tenant_id = p_tenant_id
          AND cb.parent_bill_id = p_parent_bill_id
          AND cb.kind = 'credit_note'
          AND cb.status <> 'voided'
          AND (
            NULLIF(cbl.meta->>'parent_bill_line_id', '')::bigint = v_bl.id
            OR (
              NULLIF(cbl.meta->>'parent_bill_line_id', '') IS NULL
              AND v_bl.source_entity IS NOT NULL
              AND cbl.source_entity = v_bl.source_entity
              AND cbl.source_id = v_bl.source_id
            )
          );

        v_rem_line_qty := GREATEST(0, v_bl.quantity - v_line_credited_qty);
        v_rem_line_amt := GREATEST(0, v_bl.line_total - v_line_credited_amt);

        IF v_cred_qty > v_rem_line_qty THEN
          RAISE EXCEPTION 'invalid_arguments: credit qty (%) exceeds remaining creditable qty (%) for bill line %',
            v_cred_qty, v_rem_line_qty, v_bl.id USING ERRCODE = '22023';
        END IF;

        v_line_total := CASE
          WHEN v_cred_qty = v_rem_line_qty THEN v_rem_line_amt
          ELSE LEAST(v_rem_line_amt, round(v_bl.unit_price * v_cred_qty, 0))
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
  ELSIF p_amount IS NULL OR round(p_amount, 2) = v_rem_bill_total THEN
    -- Full remaining credit: copy remaining uncredited parent lines so item ar_billed_qty is released
    FOR v_bl IN
      SELECT bl.*
      FROM money_kernel.bill_lines bl
      WHERE bl.tenant_id = p_tenant_id
        AND bl.bill_id = p_parent_bill_id
      ORDER BY bl.id ASC
    LOOP
      SELECT
        COALESCE(SUM(cbl.quantity), 0),
        COALESCE(SUM(cbl.line_total), 0)
      INTO v_line_credited_qty, v_line_credited_amt
      FROM money_kernel.bill_lines cbl
      INNER JOIN money_kernel.bills cb
        ON cb.tenant_id = cbl.tenant_id
        AND cb.id = cbl.bill_id
      WHERE cb.tenant_id = p_tenant_id
        AND cb.parent_bill_id = p_parent_bill_id
        AND cb.kind = 'credit_note'
        AND cb.status <> 'voided'
        AND (
          NULLIF(cbl.meta->>'parent_bill_line_id', '')::bigint = v_bl.id
          OR (
            NULLIF(cbl.meta->>'parent_bill_line_id', '') IS NULL
            AND v_bl.source_entity IS NOT NULL
            AND cbl.source_entity = v_bl.source_entity
            AND cbl.source_id = v_bl.source_id
          )
        );

      v_rem_line_qty := GREATEST(0, v_bl.quantity - v_line_credited_qty);
      v_rem_line_amt := GREATEST(0, v_bl.line_total - v_line_credited_amt);

      IF v_rem_line_amt > 0 THEN
        v_cred_qty := CASE WHEN v_rem_line_qty > 0 THEN v_rem_line_qty ELSE v_bl.quantity END;
        v_lines_json := v_lines_json || jsonb_build_array(
          jsonb_build_object(
            'item_kind', 'credit',
            'description', COALESCE(v_bl.description, 'AR Credit Note'),
            'quantity', v_cred_qty,
            'unit_price', CASE WHEN v_cred_qty > 0 THEN round(v_rem_line_amt / v_cred_qty, 4) ELSE v_bl.unit_price END,
            'line_total', v_rem_line_amt,
            'source_entity', v_bl.source_entity,
            'source_id', v_bl.source_id,
            'meta', COALESCE(v_bl.meta, '{}'::jsonb) || jsonb_build_object(
              'parent_bill_line_id', v_bl.id,
              'credited_qty', v_cred_qty
            )
          )
        );
        v_total := v_total + v_rem_line_amt;
      END IF;
    END LOOP;
  ELSE
    v_total := round(p_amount, 2);
    IF v_total <= 0 OR v_total > v_rem_bill_total THEN
      RAISE EXCEPTION 'invalid_arguments: credit note amount (%) must be > 0 and <= remaining creditable total (%)',
        v_total, v_rem_bill_total USING ERRCODE = '22023';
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

  IF v_total > v_rem_bill_total THEN
    RAISE EXCEPTION 'invalid_arguments: credit note total (%) exceeds remaining creditable total (%)',
      v_total, v_rem_bill_total USING ERRCODE = '22023';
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
      'reason', COALESCE(v_note, 'AR Credit Note for ' || COALESCE(v_parent.invoice_no, p_parent_bill_id::text)),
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
