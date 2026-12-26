-- Enable cashbook & payment profile read RPCs for proxy purchase people groups
-- (pp_customer, pp_supplier, pp_cargo).

CREATE OR REPLACE FUNCTION public._kernel_cashbook_money_profile_id(
  p_books_id bigint,
  p_entity_type text,
  p_entity_id bigint
) RETURNS bigint
LANGUAGE sql
STABLE
SET search_path TO public
AS $$
  SELECT CASE p_entity_type
    WHEN 'tenant' THEN (
      SELECT pr.id FROM public.profiles pr
      WHERE pr.tenant_id = p_books_id
        AND pr.profile_type = 'tenant'::public.profile_party_type
        AND pr.subject_id = p_books_id
      LIMIT 1
    )
    WHEN 'customer' THEN p_entity_id
    WHEN 'vendor' THEN (
      SELECT pr.id FROM public.profiles pr
      WHERE pr.tenant_id = p_books_id
        AND pr.profile_type = 'vendor'::public.profile_party_type
        AND pr.subject_id = p_entity_id
      LIMIT 1
    )
    WHEN 'cargo_company' THEN (
      SELECT pr.id FROM public.profiles pr
      WHERE pr.tenant_id = p_books_id
        AND pr.profile_type = 'cargo'::public.profile_party_type
        AND pr.subject_id = p_entity_id
      LIMIT 1
    )
    WHEN 'courier' THEN (
      SELECT pr.id FROM public.profiles pr
      WHERE pr.tenant_id = p_books_id
        AND pr.profile_type = 'courier'::public.profile_party_type
        AND pr.subject_id = p_entity_id
      LIMIT 1
    )
    WHEN 'investor' THEN (
      SELECT pr.id FROM public.profiles pr
      WHERE pr.tenant_id = p_books_id
        AND pr.profile_type = 'investor'::public.profile_party_type
        AND pr.subject_id = p_entity_id
      LIMIT 1
    )
    WHEN 'pp_customer' THEN (
      SELECT pr.id FROM public.profiles pr
      WHERE pr.tenant_id = p_books_id
        AND pr.profile_type = 'pp_customer'::public.profile_party_type
        AND pr.subject_id = p_entity_id
      LIMIT 1
    )
    WHEN 'pp_supplier' THEN (
      SELECT pr.id FROM public.profiles pr
      WHERE pr.tenant_id = p_books_id
        AND pr.profile_type = 'pp_supplier'::public.profile_party_type
        AND pr.subject_id = p_entity_id
      LIMIT 1
    )
    WHEN 'pp_cargo' THEN (
      SELECT pr.id FROM public.profiles pr
      WHERE pr.tenant_id = p_books_id
        AND pr.profile_type = 'pp_cargo'::public.profile_party_type
        AND pr.subject_id = p_entity_id
      LIMIT 1
    )
  ELSE p_entity_id
  END;
$$;

CREATE OR REPLACE FUNCTION public."get_cashbook_detail_for_staff"(
  "p_tenant_id" bigint,
  "p_entity_type" text,
  "p_entity_id" bigint,
  "p_currency_code" text DEFAULT 'BDT'::text
) RETURNS jsonb
    LANGUAGE "plpgsql" STABLE SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_books_id bigint;
  v_operating_id bigint;
  v_name text;
  v_code text;
  v_caption text;
  v_source_uuid uuid;
  v_entity_id bigint;
  v_account jsonb;
BEGIN
  v_books_id := public.resolve_books_tenant_id(p_tenant_id);
  v_operating_id := p_tenant_id;
  v_entity_id := p_entity_id;

  IF NOT (
    public.cashbook_staff_can_view(p_tenant_id)
    OR public.membership_has_module_action(v_books_id, 'payments', 'view')
    OR public.membership_has_module_action(p_tenant_id, 'payments', 'view')
  ) THEN
    RETURN jsonb_build_object('success', false, 'error', 'access denied');
  END IF;

  IF p_entity_type = 'tenant' THEN
    v_entity_id := v_books_id;
    SELECT t.name INTO v_name FROM public.tenants t WHERE t.id = v_books_id;
    IF v_name IS NULL THEN
      RETURN jsonb_build_object('success', false, 'error', 'entity not found');
    END IF;
    v_caption := 'Company cash pool';

  ELSIF p_entity_type = 'customer' THEN
    SELECT
      CASE WHEN cg.name IS NOT NULL THEN cg.name || ' · ' || pr.name ELSE pr.name END,
      nullif(trim(concat_ws(' • ', pr.phone, pr.email)), '')
    INTO v_name, v_caption
    FROM public.profiles pr
    LEFT JOIN public.customer_groups cg ON cg.id = pr.customer_group_id
    WHERE pr.id = p_entity_id
      AND (
        pr.tenant_id = v_books_id
        OR pr.operating_tenant_id = v_books_id
        OR pr.operating_tenant_id IN (SELECT t.id FROM public.tenants t WHERE t.parent_id = v_books_id)
      );
    IF v_name IS NULL THEN
      RETURN jsonb_build_object('success', false, 'error', 'entity not found');
    END IF;

  ELSIF p_entity_type = 'vendor' THEN
    SELECT v.name, v.code, nullif(trim(concat_ws(' • ', v.phone, v.email)), '')
    INTO v_name, v_code, v_caption
    FROM public.vendors v WHERE v.id = p_entity_id AND v.tenant_id = v_books_id;
    IF v_name IS NULL THEN RETURN jsonb_build_object('success', false, 'error', 'entity not found'); END IF;

  ELSIF p_entity_type = 'cargo_company' THEN
    SELECT c.name, c.code, nullif(trim(concat_ws(' • ', c.phone, c.email)), '')
    INTO v_name, v_code, v_caption
    FROM public.cargo_companies c WHERE c.id = p_entity_id AND c.tenant_id = v_books_id;
    IF v_name IS NULL THEN RETURN jsonb_build_object('success', false, 'error', 'entity not found'); END IF;

  ELSIF p_entity_type = 'courier' THEN
    SELECT cs.name, upper(cs.code), coalesce(nullif(trim(cs.notes), ''), 'Courier service'), cs.id
    INTO v_name, v_code, v_caption, v_source_uuid
    FROM public.courier_services cs
    WHERE cs.wallet_entity_id = p_entity_id AND cs.is_active = true
      AND (cs.tenant_id IS NULL OR cs.tenant_id = v_books_id
           OR cs.tenant_id IN (SELECT t.id FROM public.tenants t WHERE t.parent_id = v_books_id));
    IF v_name IS NULL THEN RETURN jsonb_build_object('success', false, 'error', 'entity not found'); END IF;

  ELSIF p_entity_type = 'investor' THEN
    SELECT i.name, nullif(trim(concat_ws(' • ', i.phone, i.email)), '')
    INTO v_name, v_caption
    FROM public.investors i WHERE i.id = p_entity_id AND i.tenant_id = v_books_id;
    IF v_name IS NULL THEN RETURN jsonb_build_object('success', false, 'error', 'entity not found'); END IF;

  ELSIF p_entity_type IN ('pp_customer', 'pp_supplier', 'pp_cargo') THEN
    SELECT g.name, initcap(g.type)
    INTO v_name, v_caption
    FROM public.pp_people_group g
    WHERE g.id = p_entity_id
      AND g.tenant_id = v_books_id
      AND g.deleted_at IS NULL
      AND g.type = replace(p_entity_type, 'pp_', '');
    IF v_name IS NULL THEN RETURN jsonb_build_object('success', false, 'error', 'entity not found'); END IF;

  ELSE
    RETURN jsonb_build_object('success', false, 'error', 'invalid entity_type');
  END IF;

  v_account := public.get_cashbook_account_balances(v_books_id, p_entity_type, v_entity_id, p_currency_code);

  RETURN jsonb_build_object(
    'success', true,
    'books_tenant_id', v_books_id,
    'operating_tenant_id', v_operating_id,
    'entity', jsonb_build_object(
      'entity_type', p_entity_type,
      'entity_id', v_entity_id,
      'name', v_name,
      'code', v_code,
      'caption', v_caption,
      'source_uuid', v_source_uuid
    ),
    'account', jsonb_build_object(
      'currency_code', coalesce(v_account->>'currency_code', p_currency_code),
      'available_balance', coalesce((v_account->>'available_balance')::numeric, 0),
      'pending_balance', coalesce((v_account->>'pending_balance')::numeric, 0),
      'locked_balance', coalesce((v_account->>'locked_balance')::numeric, 0),
      'total_balance', coalesce((v_account->>'total_balance')::numeric, 0),
      'account_class', coalesce(v_account->>'account_class', case when p_entity_type = 'tenant' then 'tenant_asset' else 'profile_custody' end)
    ),
    'permissions', jsonb_build_object(
      'can_record_manual', public.cashbook_staff_can_edit(p_tenant_id),
      'can_reverse', public.cashbook_staff_can_edit(p_tenant_id)
    )
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.get_payment_profile_for_staff(
  p_tenant_id bigint,
  p_entity_type text,
  p_entity_id bigint,
  p_currency_code text DEFAULT 'BDT'::text,
  p_ledger_limit integer DEFAULT 50,
  p_pays_limit integer DEFAULT 50
) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO public
    AS $$
DECLARE
  v_books_id bigint;
  v_detail jsonb;
  v_ledger_entity_id bigint;
  v_ledger jsonb := '[]'::jsonb;
  v_pays jsonb := '[]'::jsonb;
  v_due_total numeric(18, 4) := 0;
  v_ledger_lim integer;
  v_pays_lim integer;
  v_money_profile_id bigint;
BEGIN
  IF p_entity_type NOT IN (
    'tenant', 'customer', 'vendor', 'courier', 'cargo_company', 'investor',
    'pp_customer', 'pp_supplier', 'pp_cargo'
  ) THEN
    RETURN jsonb_build_object('success', false, 'error', 'invalid entity_type');
  END IF;

  v_books_id := public.resolve_books_tenant_id(p_tenant_id);
  v_money_profile_id := public._kernel_cashbook_money_profile_id(v_books_id, p_entity_type, p_entity_id);

  IF NOT (
    public.cashbook_staff_can_view(p_tenant_id)
    OR public.membership_has_module_action(v_books_id, 'payments', 'view')
    OR public.membership_has_module_action(p_tenant_id, 'payments', 'view')
  ) THEN
    RETURN jsonb_build_object('success', false, 'error', 'access denied');
  END IF;

  v_detail := public.get_cashbook_detail_for_staff(
    p_tenant_id, p_entity_type, p_entity_id, p_currency_code
  );
  IF coalesce((v_detail->>'success')::boolean, false) IS NOT TRUE THEN
    RETURN v_detail;
  END IF;

  v_ledger_entity_id := p_entity_id;
  IF p_entity_type = 'tenant' THEN
    v_ledger_entity_id := v_books_id;
  END IF;

  v_ledger_lim := greatest(least(coalesce(p_ledger_limit, 50), 200), 1);
  v_pays_lim := greatest(least(coalesce(p_pays_limit, 50), 200), 1);

  SELECT coalesce(jsonb_agg(row_data ORDER BY sort_created DESC, sort_id DESC), '[]'::jsonb)
  INTO v_ledger
  FROM (
    SELECT
      jsonb_build_object(
        'id', l.id::text,
        'type', l.type,
        'amount', l.amount,
        'balance_after', l.balance_after,
        'source_type', l.source_type,
        'source_id', l.source_id,
        'created_at', l.created_at,
        'is_reversal', (l.metadata ? 'reversal_of'),
        'metadata', coalesce(l.metadata, '{}'::jsonb),
        'cashbook_point_id', l.cashbook_point_id,
        'cashbook_point_name', cp.name
      ) AS row_data,
      l.created_at AS sort_created,
      l.id AS sort_id
    FROM public.cashbook_entries l
    LEFT JOIN public.cashbook_points cp ON cp.id = l.cashbook_point_id
    WHERE l.tenant_id = v_books_id
      AND l.entity_type = p_entity_type
      AND l.entity_id = v_ledger_entity_id
    ORDER BY l.created_at DESC, l.id DESC
    LIMIT v_ledger_lim
  ) ledger_rows;

  IF p_entity_type <> 'tenant' THEN
    SELECT coalesce(sum(kb.due_amount), 0::numeric)
    INTO v_due_total
    FROM money_kernel.bills kb
    WHERE kb.tenant_id = v_books_id
      AND kb.counterparty_profile_id = coalesce(v_money_profile_id, p_entity_id)
      AND kb.status = 'issued'
      AND coalesce(kb.due_amount, 0) > 0;
  END IF;

  IF p_entity_type = 'tenant' THEN
    SELECT coalesce(jsonb_agg(row_data ORDER BY sort_payment_date DESC, sort_id DESC), '[]'::jsonb)
    INTO v_pays
    FROM (
      SELECT
        public._kernel_pay_row_json(
          py,
          public._kernel_pay_direction_tenant(py.source),
          coalesce((SELECT pr.name FROM public.profiles pr WHERE pr.id = py.profile_id), ''),
          'tenant'
        ) AS row_data,
        py.payment_date AS sort_payment_date,
        py.id AS sort_id
      FROM public.pays py
      WHERE py.tenant_id = v_books_id
        AND py.voided_at IS NULL
      ORDER BY py.payment_date DESC, py.id DESC
      LIMIT v_pays_lim
    ) pay_rows;
  ELSE
    SELECT coalesce(jsonb_agg(row_data ORDER BY sort_payment_date DESC, sort_id DESC), '[]'::jsonb)
    INTO v_pays
    FROM (
      SELECT merged.row_data, merged.sort_payment_date, merged.sort_id
      FROM (
        SELECT
          public._kernel_profile_pay_row_json(
            py,
            coalesce(v_money_profile_id, p_entity_id)
          ) AS row_data,
          py.payment_date AS sort_payment_date,
          py.id AS sort_id
        FROM money_kernel.pays py
        WHERE py.tenant_id = v_books_id
          AND py.kind = 'payment'
          AND py.status = 'posted'
          AND (
            py.from_profile_id = coalesce(v_money_profile_id, p_entity_id)
            OR py.to_profile_id = coalesce(v_money_profile_id, p_entity_id)
            OR EXISTS (
              SELECT 1
                FROM money_kernel.bill_settlements bs
                JOIN money_kernel.bills b
                  ON b.id = bs.bill_id AND b.tenant_id = py.tenant_id
               WHERE bs.pays_id = py.id
                 AND bs.settlement_kind = 'pay'
                 AND (
                   b.from_profile_id = coalesce(v_money_profile_id, p_entity_id)
                   OR b.to_profile_id = coalesce(v_money_profile_id, p_entity_id)
                 )
            )
          )

        UNION ALL

        SELECT
          public._kernel_pay_row_json(
            py,
            public._kernel_pay_direction_party(py.source, p_entity_type),
            NULL,
            'party'
          ) AS row_data,
          py.payment_date AS sort_payment_date,
          py.id AS sort_id
        FROM public.pays py
        WHERE py.tenant_id = v_books_id
          AND (
            py.from_profile_id = coalesce(v_money_profile_id, p_entity_id)
            OR py.to_profile_id = coalesce(v_money_profile_id, p_entity_id)
            OR (
              py.from_profile_id IS NULL
              AND py.to_profile_id IS NULL
              AND py.profile_id = coalesce(v_money_profile_id, p_entity_id)
            )
          )
          AND py.voided_at IS NULL
      ) merged
      ORDER BY merged.sort_payment_date DESC, merged.sort_id DESC
      LIMIT v_pays_lim
    ) pay_rows;
  END IF;

  RETURN jsonb_build_object(
    'success', true,
    'detail', v_detail,
    'due_total', v_due_total,
    'ledger', v_ledger,
    'pays', v_pays
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.list_profile_activity_for_staff(
  p_tenant_id bigint,
  p_entity_type text,
  p_entity_id bigint,
  p_kind text DEFAULT 'payments',
  p_limit integer DEFAULT 50,
  p_cursor text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO public
AS $$
DECLARE
  v_books_id bigint;
  v_ledger_entity_id bigint;
  v_lim integer;
  v_items jsonb := '[]'::jsonb;
  v_next_cursor text;
  v_cursor_pay_id bigint;
  v_cursor_bill_id bigint;
  v_cursor_created timestamptz;
  v_cursor_entry_id uuid;
  v_money_profile_id bigint;
BEGIN
  IF p_kind NOT IN ('payments', 'custody', 'bills') THEN
    RETURN jsonb_build_object('success', false, 'error', 'invalid kind');
  END IF;

  IF p_entity_type NOT IN (
    'tenant', 'customer', 'vendor', 'courier', 'cargo_company', 'investor',
    'pp_customer', 'pp_supplier', 'pp_cargo'
  ) THEN
    RETURN jsonb_build_object('success', false, 'error', 'invalid entity_type');
  END IF;

  v_books_id := public.resolve_books_tenant_id(p_tenant_id);
  v_money_profile_id := public._kernel_cashbook_money_profile_id(v_books_id, p_entity_type, p_entity_id);

  IF NOT (
    public.cashbook_staff_can_view(p_tenant_id)
    OR public.membership_has_module_action(v_books_id, 'payments', 'view')
    OR public.membership_has_module_action(p_tenant_id, 'payments', 'view')
  ) THEN
    RETURN jsonb_build_object('success', false, 'error', 'access denied');
  END IF;

  v_lim := greatest(least(coalesce(p_limit, 50), 200), 1);
  v_ledger_entity_id := p_entity_id;
  IF p_entity_type = 'tenant' THEN
    v_ledger_entity_id := v_books_id;
  END IF;

  IF p_kind = 'payments' THEN
    v_cursor_pay_id := NULLIF(btrim(coalesce(p_cursor, '')), '')::bigint;

    IF p_entity_type = 'tenant' THEN
      SELECT coalesce(jsonb_agg(row_data ORDER BY sort_payment_date DESC, sort_id DESC), '[]'::jsonb)
      INTO v_items
      FROM (
        SELECT
          public._kernel_pay_row_json(
            py,
            public._kernel_pay_direction_tenant(py.source),
            coalesce((SELECT pr.name FROM public.profiles pr WHERE pr.id = py.profile_id), ''),
            'tenant'
          ) AS row_data,
          py.payment_date AS sort_payment_date,
          py.id AS sort_id
        FROM public.pays py
        WHERE py.tenant_id = v_books_id
          AND py.voided_at IS NULL
          AND (v_cursor_pay_id IS NULL OR py.id < v_cursor_pay_id)
        ORDER BY py.payment_date DESC, py.id DESC
        LIMIT v_lim + 1
      ) pay_rows;

    ELSE
      SELECT coalesce(jsonb_agg(row_data ORDER BY sort_payment_date DESC, sort_id DESC), '[]'::jsonb)
      INTO v_items
      FROM (
        SELECT merged.row_data, merged.sort_payment_date, merged.sort_id
        FROM (
          SELECT
            public._kernel_profile_pay_row_json(
              py,
              coalesce(v_money_profile_id, p_entity_id)
            ) AS row_data,
            py.payment_date AS sort_payment_date,
            py.id AS sort_id
          FROM money_kernel.pays py
          WHERE py.tenant_id = v_books_id
            AND py.kind = 'payment'
            AND py.status = 'posted'
            AND (
              py.from_profile_id = coalesce(v_money_profile_id, p_entity_id)
              OR py.to_profile_id = coalesce(v_money_profile_id, p_entity_id)
              OR EXISTS (
                SELECT 1
                  FROM money_kernel.bill_settlements bs
                  JOIN money_kernel.bills b
                    ON b.id = bs.bill_id AND b.tenant_id = py.tenant_id
                 WHERE bs.pays_id = py.id
                   AND bs.settlement_kind = 'pay'
                   AND (
                     b.from_profile_id = coalesce(v_money_profile_id, p_entity_id)
                     OR b.to_profile_id = coalesce(v_money_profile_id, p_entity_id)
                   )
              )
            )

          UNION ALL

          SELECT
            public._kernel_pay_row_json(
              py,
              public._kernel_pay_direction_party(py.source, p_entity_type),
              NULL,
              'party'
            ) AS row_data,
            py.payment_date AS sort_payment_date,
            py.id AS sort_id
          FROM public.pays py
          WHERE py.tenant_id = v_books_id
            AND (
              py.from_profile_id = coalesce(v_money_profile_id, p_entity_id)
              OR py.to_profile_id = coalesce(v_money_profile_id, p_entity_id)
              OR (
                py.from_profile_id IS NULL
                AND py.to_profile_id IS NULL
                AND py.profile_id = coalesce(v_money_profile_id, p_entity_id)
              )
            )
            AND py.voided_at IS NULL
        ) merged
        WHERE v_cursor_pay_id IS NULL OR merged.sort_id < v_cursor_pay_id
        ORDER BY merged.sort_payment_date DESC, merged.sort_id DESC
        LIMIT v_lim + 1
      ) pay_rows;
    END IF;

    IF jsonb_array_length(v_items) > v_lim THEN
      v_next_cursor := (v_items->(v_lim - 1)->>'id');
      v_items := (
        SELECT coalesce(jsonb_agg(elem), '[]'::jsonb)
        FROM jsonb_array_elements(v_items) WITH ORDINALITY AS t(elem, ord)
        WHERE ord <= v_lim
      );
    END IF;

  ELSIF p_kind = 'custody' THEN
    IF p_cursor IS NOT NULL AND position('|' in p_cursor) > 0 THEN
      v_cursor_created := split_part(p_cursor, '|', 1)::timestamptz;
      v_cursor_entry_id := split_part(p_cursor, '|', 2)::uuid;
    END IF;

    SELECT coalesce(jsonb_agg(row_data ORDER BY sort_created DESC, sort_id DESC), '[]'::jsonb)
    INTO v_items
    FROM (
      SELECT
        jsonb_build_object(
          'id', l.id::text,
          'type', l.type,
          'amount', l.amount,
          'balance_after', l.balance_after,
          'source_type', l.source_type,
          'source_id', l.source_id,
          'created_at', l.created_at,
          'is_reversal', (l.metadata ? 'reversal_of'),
          'metadata', coalesce(l.metadata, '{}'::jsonb),
          'cashbook_point_id', l.cashbook_point_id,
          'cashbook_point_name', cp.name
        ) AS row_data,
        l.created_at AS sort_created,
        l.id AS sort_id
      FROM public.cashbook_entries l
      LEFT JOIN public.cashbook_points cp ON cp.id = l.cashbook_point_id
      WHERE l.tenant_id = v_books_id
        AND l.entity_type = p_entity_type
        AND l.entity_id = v_ledger_entity_id
        AND (
          v_cursor_created IS NULL
          OR (l.created_at, l.id) < (v_cursor_created, v_cursor_entry_id)
        )
      ORDER BY l.created_at DESC, l.id DESC
      LIMIT v_lim + 1
    ) ledger_rows;

    IF jsonb_array_length(v_items) > v_lim THEN
      v_next_cursor := (v_items->(v_lim - 1)->>'created_at') || '|' || (v_items->(v_lim - 1)->>'id');
      v_items := (
        SELECT coalesce(jsonb_agg(elem), '[]'::jsonb)
        FROM jsonb_array_elements(v_items) WITH ORDINALITY AS t(elem, ord)
        WHERE ord <= v_lim
      );
    END IF;

  ELSIF p_kind = 'bills' THEN
    v_cursor_bill_id := NULLIF(btrim(coalesce(p_cursor, '')), '')::bigint;

    SELECT coalesce(jsonb_agg(row_data ORDER BY sort_bill_id DESC), '[]'::jsonb)
    INTO v_items
    FROM (
      SELECT
        jsonb_build_object(
          'id', b.id,
          'invoice_no', coalesce(b.bill_number, 'BILL-' || b.id::text),
          'bill_kind', b.bill_kind,
          'document_kind', b.document_kind,
          'total_amount', b.total_amount,
          'due_amount', b.due_amount,
          'status', b.status,
          'created_at', b.created_at
        ) AS row_data,
        b.id AS sort_bill_id
      FROM money_kernel.bills b
      WHERE b.tenant_id = v_books_id
        AND p_entity_type <> 'tenant'
        AND b.counterparty_profile_id = coalesce(v_money_profile_id, p_entity_id)
        AND (v_cursor_bill_id IS NULL OR b.id < v_cursor_bill_id)
      ORDER BY b.id DESC
      LIMIT v_lim + 1
    ) bill_rows;

    IF jsonb_array_length(v_items) > v_lim THEN
      v_next_cursor := (v_items->(v_lim - 1)->>'id');
      v_items := (
        SELECT coalesce(jsonb_agg(elem), '[]'::jsonb)
        FROM jsonb_array_elements(v_items) WITH ORDINALITY AS t(elem, ord)
        WHERE ord <= v_lim
      );
    END IF;
  END IF;

  RETURN jsonb_build_object(
    'success', true,
    'items', v_items,
    'next_cursor', v_next_cursor
  );
END;
$$;
