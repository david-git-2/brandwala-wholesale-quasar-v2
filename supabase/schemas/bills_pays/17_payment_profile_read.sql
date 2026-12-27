-- Payments profile page: one round-trip for header, due, ledger, and pays.
-- Profile activity list (BP26): two-sided pay reads.

CREATE OR REPLACE FUNCTION public._kernel_pay_direction_tenant(p_source text)
RETURNS text
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT CASE
    WHEN p_source = ANY (ARRAY[
      'customer_cash'::text,
      'bank'::text,
      'store_credit'::text,
      'courier_remittance'::text
    ]) THEN 'in'
    WHEN p_source = ANY (ARRAY['ap_payout'::text, 'commission'::text, 'owner_withdraw'::text]) THEN 'out'
    WHEN p_source = 'deposit'::text THEN 'in'
    ELSE 'in'
  END;
$$;

CREATE OR REPLACE FUNCTION public._kernel_pay_direction_party(
  p_source text,
  p_entity_type text
) RETURNS text
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT CASE
    WHEN public._kernel_pay_direction_tenant(p_source) = 'in' THEN 'out'
    ELSE 'in'
  END;
$$;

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

CREATE OR REPLACE FUNCTION public._kernel_pay_row_json(
  py public.pays,
  p_direction text,
  p_counterparty_name text DEFAULT NULL,
  p_perspective text DEFAULT 'party'
) RETURNS jsonb
LANGUAGE sql
STABLE
AS $$
  SELECT jsonb_build_object(
    'id', py.id,
    'payment_date', py.payment_date,
    'amount', py.amount,
    'unallocated_amount', coalesce(py.unallocated_amount, 0),
    'source', py.source,
    'direction', p_direction,
    'method', py.method,
    'reference', py.reference,
    'note', py.note,
    'voided_at', py.voided_at,
    'from_profile_id', py.from_profile_id,
    'to_profile_id', py.to_profile_id,
    'from_profile_name', (
      SELECT pr.name FROM public.profiles pr WHERE pr.id = py.from_profile_id
    ),
    'to_profile_name', (
      SELECT pr.name FROM public.profiles pr WHERE pr.id = py.to_profile_id
    ),
    'description', py.description,
    'profile_id', py.profile_id,
    'profile_name', (SELECT pr.name FROM public.profiles pr WHERE pr.id = py.profile_id),
    'counterparty_name', coalesce(
      nullif(btrim(p_counterparty_name), ''),
      (SELECT pr.name FROM public.profiles pr WHERE pr.id = py.profile_id)
    ),
    'shop_order_id', py.shop_order_id,
    'settlement_currency_code', coalesce(py.settlement_currency_code, 'BDT'),
    'foreign_amount', py.foreign_amount,
    'exchange_rate', coalesce(py.exchange_rate, 1),
    'cashbook_point_id', py.cashbook_point_id,
    'cashbook_point_name', (
      SELECT cp.name FROM public.cashbook_points cp WHERE cp.id = py.cashbook_point_id
    ),
    'related_invoice_no', (
      SELECT b.invoice_no
      FROM public.pay_allocations pa
      INNER JOIN public.bills b ON b.id = COALESCE(pa.bill_id, pa.global_invoice_id)
      WHERE pa.payment_id = py.id
      ORDER BY pa.id ASC
      LIMIT 1
    ),
    'perspective', p_perspective
  );
$$;

CREATE OR REPLACE FUNCTION public._kernel_bundle_owner_profile_id(p_bundle_id bigint)
RETURNS bigint
LANGUAGE sql
STABLE
SET search_path = money_kernel, public, pg_temp
AS $$
  SELECT a.profile_id
    FROM money_kernel.cash_bundles cb
    JOIN money_kernel.cash_locations cl ON cl.id = cb.cash_location_id
    JOIN money_kernel.cashbooks a ON a.id = cl.cashbook_id
   WHERE cb.id = p_bundle_id
   LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION public._kernel_profile_pay_row_json(
  py money_kernel.pays,
  p_viewed_profile_id bigint
) RETURNS jsonb
LANGUAGE sql
STABLE
SET search_path = money_kernel, public, pg_temp
AS $$
  WITH prof AS (
    SELECT
      coalesce(
        py.from_profile_id,
        public._kernel_bundle_owner_profile_id(py.from_cash_bundle_id)
      ) AS from_pid,
      coalesce(
        py.to_profile_id,
        public._kernel_bundle_owner_profile_id(py.to_cash_bundle_id),
        CASE
          WHEN py.kind = 'payment' THEN (
            SELECT b.to_profile_id
              FROM money_kernel.bill_settlements bs
              JOIN money_kernel.bills b
                ON b.id = bs.bill_id AND b.tenant_id = py.tenant_id
             WHERE bs.pays_id = py.id
               AND bs.settlement_kind = 'pay'
             ORDER BY bs.id
             LIMIT 1
          )
          ELSE NULL
        END
      ) AS to_pid
  )
  SELECT jsonb_build_object(
    'id', py.id,
    'spine', 'kernel',
    'kernel_kind', py.kind,
    'payment_date', coalesce(
      nullif(btrim(py.meta->>'instrument_date'), ''),
      nullif(btrim(py.meta->>'cheque_date'), ''),
      nullif(btrim(py.meta->>'paid_on'), ''),
      py.payment_date::text
    ),
    'amount', coalesce(
      py.books_amount,
      round(
        py.amount * coalesce(nullif(py.books_rate, 0), py.exchange_rate, 1),
        4
      )
    ),
    'unallocated_amount', 0,
    'source', 'kernel_' || py.kind,
    'direction', CASE
      WHEN py.kind = 'deposit' THEN 'in'
      WHEN py.kind = 'withdrawal' THEN 'out'
      WHEN p_viewed_profile_id IS NOT NULL AND prof.from_pid = p_viewed_profile_id THEN 'out'
      ELSE 'in'
    END,
    'method', null,
    'reference', null,
    'note', coalesce(py.meta->>'note', py.meta->>'revert_reason'),
    'voided_at', CASE WHEN py.status = 'voided' THEN py.voided_at ELSE NULL END,
    'from_profile_id', prof.from_pid,
    'to_profile_id', prof.to_pid,
    'from_profile_name', (SELECT pr.name FROM public.profiles pr WHERE pr.id = prof.from_pid),
    'to_profile_name', (SELECT pr.name FROM public.profiles pr WHERE pr.id = prof.to_pid),
    'description', CASE py.kind
      WHEN 'deposit' THEN 'Deposit'
      WHEN 'withdrawal' THEN 'Withdrawal'
      WHEN 'transfer' THEN 'Transfer'
      ELSE py.kind
    END,
    'profile_id', p_viewed_profile_id,
    'profile_name', (SELECT pr.name FROM public.profiles pr WHERE pr.id = p_viewed_profile_id),
    'settlement_currency_code', coalesce(py.currency_code, 'BDT'),
    'foreign_amount', CASE
      WHEN upper(coalesce(py.currency_code, 'BDT')) <> 'BDT' THEN py.amount
      ELSE NULL
    END,
    'exchange_rate', coalesce(nullif(py.books_rate, 0), py.exchange_rate, 1),
    'reverted_at', py.meta->>'reverted_at',
    'revert_reason', py.meta->>'revert_reason',
    'is_reversal', (py.refs ? 'reverses_pays_id'),
    'reverses_pays_id', nullif(py.refs->>'reverses_pays_id', '')::bigint,
    'perspective', 'party'
  )
  FROM prof;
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

  ELSIF p_entity_type IN ('customer', 'vendor', 'courier', 'cargo_company', 'investor') THEN
    SELECT coalesce(jsonb_agg(row_data ORDER BY sort_payment_date DESC, sort_id DESC), '[]'::jsonb)
    INTO v_pays
    FROM (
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
      ORDER BY py.payment_date DESC, py.id DESC
      LIMIT v_pays_lim
    ) pay_rows;
  END IF;

  RETURN v_detail
    || jsonb_build_object(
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

    IF v_money_profile_id IS NOT NULL AND EXISTS (
      SELECT 1 FROM money_kernel.cashbooks a
      WHERE a.tenant_id = v_books_id AND a.profile_id = v_money_profile_id
    ) THEN
      SELECT coalesce(jsonb_agg(row_data ORDER BY sort_payment_date DESC, sort_id DESC), '[]'::jsonb)
      INTO v_items
      FROM (
        SELECT merged.row_data, merged.sort_payment_date, merged.sort_id
        FROM (
          SELECT
            public._kernel_profile_pay_row_json(py, v_money_profile_id) AS row_data,
            py.payment_date AS sort_payment_date,
            py.id AS sort_id
          FROM money_kernel.pays py
          WHERE py.tenant_id = v_books_id
            AND py.kind IN ('deposit', 'withdrawal', 'transfer', 'payment')
            AND py.status = 'posted'
            AND (
              py.from_profile_id = v_money_profile_id
              OR py.to_profile_id = v_money_profile_id
              OR EXISTS (
                SELECT 1
                  FROM money_kernel.bill_settlements bs
                  JOIN money_kernel.bills b
                    ON b.id = bs.bill_id AND b.tenant_id = py.tenant_id
                 WHERE bs.pays_id = py.id
                   AND bs.settlement_kind = 'pay'
                   AND (
                     b.from_profile_id = v_money_profile_id
                     OR b.to_profile_id = v_money_profile_id
                   )
              )
              OR py.from_cash_bundle_id IN (
                SELECT cb.id
                  FROM money_kernel.cash_bundles cb
                  JOIN money_kernel.cash_locations cl ON cl.id = cb.cash_location_id
                  JOIN money_kernel.cashbooks a ON a.id = cl.cashbook_id
                 WHERE a.tenant_id = v_books_id
                   AND a.profile_id = v_money_profile_id
              )
              OR py.to_cash_bundle_id IN (
                SELECT cb.id
                  FROM money_kernel.cash_bundles cb
                  JOIN money_kernel.cash_locations cl ON cl.id = cb.cash_location_id
                  JOIN money_kernel.cashbooks a ON a.id = cl.cashbook_id
                 WHERE a.tenant_id = v_books_id
                   AND a.profile_id = v_money_profile_id
              )
            )

          UNION ALL

          SELECT
            public._kernel_pay_row_json(
              py,
              CASE
                WHEN p_entity_type = 'tenant' THEN public._kernel_pay_direction_tenant(py.source)
                ELSE public._kernel_pay_direction_party(py.source, p_entity_type)
              END,
              CASE
                WHEN p_entity_type = 'tenant' THEN
                  coalesce((SELECT pr.name FROM public.profiles pr WHERE pr.id = py.profile_id), '')
                ELSE NULL
              END,
              CASE WHEN p_entity_type = 'tenant' THEN 'tenant' ELSE 'party' END
            ) AS row_data,
            py.payment_date AS sort_payment_date,
            py.id AS sort_id
          FROM public.pays py
          WHERE py.tenant_id = v_books_id
            AND py.voided_at IS NULL
            AND (
              p_entity_type = 'tenant'
              OR py.from_profile_id = v_money_profile_id
              OR py.to_profile_id = v_money_profile_id
              OR (
                py.from_profile_id IS NULL
                AND py.to_profile_id IS NULL
                AND py.profile_id = v_money_profile_id
              )
            )
        ) merged
        WHERE v_cursor_pay_id IS NULL OR merged.sort_id < v_cursor_pay_id
        ORDER BY merged.sort_payment_date DESC, merged.sort_id DESC
        LIMIT v_lim + 1
      ) pay_rows;

    ELSIF p_entity_type = 'tenant' THEN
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
    IF coalesce(btrim(p_cursor), '') <> '' THEN
      v_cursor_entry_id := p_cursor::uuid;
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
        AND (v_cursor_entry_id IS NULL OR l.created_at < (
          SELECT l2.created_at FROM public.cashbook_entries l2 WHERE l2.id = v_cursor_entry_id
        ))
      ORDER BY l.created_at DESC, l.id DESC
      LIMIT v_lim + 1
    ) ledger_rows;

    IF jsonb_array_length(v_items) > v_lim THEN
      v_next_cursor := (v_items->(v_lim - 1)->>'id');
      v_items := (
        SELECT coalesce(jsonb_agg(elem), '[]'::jsonb)
        FROM jsonb_array_elements(v_items) WITH ORDINALITY AS t(elem, ord)
        WHERE ord <= v_lim
      );
    END IF;

  ELSIF p_kind = 'bills' THEN
    v_cursor_bill_id := NULLIF(btrim(coalesce(p_cursor, '')), '')::bigint;

    SELECT coalesce(jsonb_agg(row_data ORDER BY sort_id DESC), '[]'::jsonb)
    INTO v_items
    FROM (
      SELECT
        jsonb_build_object(
          'bill_id', s.bill_id,
          'invoice_no', s.invoice_no,
          'total_amount', s.total_amount,
          'open_books', s.open_books,
          'due_date', s.due_date,
          'invoice_type', s.invoice_type,
          'document_kind', s.document_kind,
          'lifecycle_status', s.lifecycle_status,
          'payment_status', s.payment_status,
          'profile_id', s.profile_id,
          'from_profile_id', s.from_profile_id,
          'to_profile_id', s.to_profile_id
        ) AS row_data,
        s.bill_id AS sort_id
      FROM public.v_kernel_bill_summaries s
      WHERE s.tenant_id = v_books_id
        AND s.lifecycle_status = 'issued'::public.bill_lifecycle_status
        AND (
          (p_entity_type = 'tenant' AND s.tenant_id = v_books_id)
          OR (
            p_entity_type <> 'tenant'
            AND (
              s.profile_id = coalesce(v_money_profile_id, p_entity_id)
              OR s.from_profile_id = coalesce(v_money_profile_id, p_entity_id)
              OR s.to_profile_id = coalesce(v_money_profile_id, p_entity_id)
            )
          )
        )
        AND (v_cursor_bill_id IS NULL OR s.bill_id < v_cursor_bill_id)
      ORDER BY s.bill_id DESC
      LIMIT v_lim + 1
    ) bill_rows;

    IF jsonb_array_length(v_items) > v_lim THEN
      v_next_cursor := (v_items->(v_lim - 1)->>'bill_id');
      v_items := (
        SELECT coalesce(jsonb_agg(elem), '[]'::jsonb)
        FROM jsonb_array_elements(v_items) WITH ORDINALITY AS t(elem, ord)
        WHERE ord <= v_lim
      );
    END IF;
  END IF;

  RETURN jsonb_build_object(
    'success', true,
    'kind', p_kind,
    'items', v_items,
    'next_cursor', v_next_cursor
  );
END;
$$;

CREATE OR REPLACE FUNCTION public._kernel_cash_bundle_detail_json(p_bundle_id bigint)
RETURNS jsonb
LANGUAGE sql
STABLE
SET search_path = money_kernel, public, pg_temp
AS $$
  SELECT CASE
    WHEN p_bundle_id IS NULL THEN NULL
    ELSE (
      SELECT jsonb_build_object(
        'bundle_id', cb.id,
        'location_code', cl.location_code,
        'location_name', cl.name,
        'currency_code', cb.currency_code,
        'amount', cb.amount
      )
      FROM money_kernel.cash_bundles cb
      JOIN money_kernel.cash_locations cl ON cl.id = cb.cash_location_id
      WHERE cb.id = p_bundle_id
    )
  END;
$$;

CREATE OR REPLACE FUNCTION public.get_profile_kernel_pay_detail_for_staff(
  p_tenant_id bigint,
  p_pays_id bigint
) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO public
AS $$
DECLARE
  v_books_id bigint;
  v_pay money_kernel.pays;
  v_from_pid bigint;
  v_to_pid bigint;
  v_allocs jsonb := '[]'::jsonb;
  v_paired_deposit jsonb := NULL;
BEGIN
  IF p_pays_id IS NULL OR p_pays_id <= 0 THEN
    RETURN jsonb_build_object('success', false, 'error', 'invalid pays_id');
  END IF;

  v_books_id := public.resolve_books_tenant_id(p_tenant_id);

  IF NOT (
    public.cashbook_staff_can_view(p_tenant_id)
    OR public.membership_has_module_action(v_books_id, 'payments', 'view')
    OR public.membership_has_module_action(p_tenant_id, 'payments', 'view')
  ) THEN
    RETURN jsonb_build_object('success', false, 'error', 'access denied');
  END IF;

  SELECT * INTO v_pay
    FROM money_kernel.pays py
   WHERE py.tenant_id = v_books_id
     AND py.id = p_pays_id;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'error', 'pay not found');
  END IF;

  v_from_pid := coalesce(
    v_pay.from_profile_id,
    public._kernel_bundle_owner_profile_id(v_pay.from_cash_bundle_id)
  );
  v_to_pid := coalesce(
    v_pay.to_profile_id,
    public._kernel_bundle_owner_profile_id(v_pay.to_cash_bundle_id),
    CASE
      WHEN v_pay.kind = 'payment' THEN (
        SELECT b.to_profile_id
          FROM money_kernel.bill_settlements bs
          JOIN money_kernel.bills b
            ON b.id = bs.bill_id AND b.tenant_id = v_pay.tenant_id
         WHERE bs.pays_id = v_pay.id
           AND bs.settlement_kind = 'pay'
         ORDER BY bs.id
         LIMIT 1
      )
      ELSE NULL
    END
  );

  SELECT coalesce(
    jsonb_agg(
      jsonb_build_object(
        'settlement_id', bs.id,
        'bill_id', bs.bill_id,
        'invoice_no', b.invoice_no,
        'amount', bs.allocated_amount
      )
      ORDER BY bs.id
    ),
    '[]'::jsonb
  )
  INTO v_allocs
  FROM money_kernel.bill_settlements bs
  JOIN money_kernel.bills b
    ON b.id = bs.bill_id AND b.tenant_id = v_pay.tenant_id
 WHERE bs.pays_id = v_pay.id
   AND bs.settlement_kind = 'pay';

  IF v_pay.kind = 'payment' AND nullif(btrim(coalesce(v_pay.idempotency_key, '')), '') IS NOT NULL THEN
    SELECT jsonb_build_object(
      'id', dep.id,
      'amount', dep.amount,
      'currency_code', coalesce(dep.currency_code, 'BDT'),
      'books_amount', dep.books_amount,
      'books_rate', dep.books_rate,
      'to_profile_id', dep.to_profile_id,
      'to_profile_name', (SELECT pr.name FROM public.profiles pr WHERE pr.id = dep.to_profile_id),
      'to_bundle', public._kernel_cash_bundle_detail_json(dep.to_cash_bundle_id),
      'to_balance_after', dep.to_balance_after,
      'method_code', dep.meta->>'method_code',
      'source', dep.meta->>'source'
    )
    INTO v_paired_deposit
    FROM money_kernel.pays dep
    WHERE dep.tenant_id = v_pay.tenant_id
      AND dep.kind = 'deposit'
      AND dep.idempotency_key = v_pay.idempotency_key || '-collect'
    ORDER BY dep.id DESC
    LIMIT 1;
  END IF;

  RETURN jsonb_build_object(
    'success', true,
    'spine', 'kernel',
    'id', v_pay.id,
    'kind', v_pay.kind,
    'status', v_pay.status,
    'payment_date', v_pay.payment_date,
    'created_at', v_pay.created_at,
    'amount', v_pay.amount,
    'books_amount', v_pay.books_amount,
    'currency_code', coalesce(v_pay.currency_code, 'BDT'),
    'books_rate', v_pay.books_rate,
    'exchange_rate', v_pay.exchange_rate,
    'from_profile_id', v_from_pid,
    'to_profile_id', v_to_pid,
    'from_profile_name', (SELECT pr.name FROM public.profiles pr WHERE pr.id = v_from_pid),
    'to_profile_name', (SELECT pr.name FROM public.profiles pr WHERE pr.id = v_to_pid),
    'from_bundle', public._kernel_cash_bundle_detail_json(v_pay.from_cash_bundle_id),
    'to_bundle', public._kernel_cash_bundle_detail_json(v_pay.to_cash_bundle_id),
    'from_balance_after', v_pay.from_balance_after,
    'to_balance_after', v_pay.to_balance_after,
    'meta', coalesce(v_pay.meta, '{}'::jsonb),
    'refs', coalesce(v_pay.refs, '{}'::jsonb),
    'reverted_at', v_pay.meta->>'reverted_at',
    'revert_reason', v_pay.meta->>'revert_reason',
    'is_reversal', (v_pay.refs ? 'reverses_pays_id'),
    'reverses_pays_id', nullif(v_pay.refs->>'reverses_pays_id', '')::bigint,
    'bank_name', (
      SELECT bb.name
      FROM public.bd_banks bb
      WHERE bb.id = nullif(v_pay.meta->>'bd_bank_id', '')::bigint
    ),
    'allocations', v_allocs,
    'paired_deposit', v_paired_deposit
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public._kernel_cash_bundle_detail_json(bigint)
  TO authenticated, service_role;

GRANT EXECUTE ON FUNCTION public.get_profile_kernel_pay_detail_for_staff(bigint, bigint)
  TO authenticated, service_role;

GRANT EXECUTE ON FUNCTION public._kernel_cashbook_money_profile_id(bigint, text, bigint)
  TO authenticated, service_role;

GRANT EXECUTE ON FUNCTION public.get_payment_profile_for_staff(
  bigint, text, bigint, text, integer, integer
) TO authenticated;

GRANT EXECUTE ON FUNCTION public.get_payment_profile_for_staff(
  bigint, text, bigint, text, integer, integer
) TO service_role;

GRANT EXECUTE ON FUNCTION public.list_profile_activity_for_staff(
  bigint, text, bigint, text, integer, text
) TO authenticated;

GRANT EXECUTE ON FUNCTION public.list_profile_activity_for_staff(
  bigint, text, bigint, text, integer, text
) TO service_role;

-- Payments desk: kernel pays for the books tenant (no public.pays shadow).
CREATE OR REPLACE FUNCTION public.list_kernel_pays_desk(
  p_tenant_id bigint,
  p_side text DEFAULT NULL,
  p_search text DEFAULT NULL,
  p_limit integer DEFAULT 50,
  p_offset integer DEFAULT 0
) RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO public
AS $$
DECLARE
  v_books_id bigint;
  v_lim integer;
  v_off integer;
  v_q text;
  v_total integer := 0;
  v_rows jsonb := '[]'::jsonb;
BEGIN
  v_books_id := public.resolve_books_tenant_id(p_tenant_id);

  IF NOT (
    public.cashbook_staff_can_view(p_tenant_id)
    OR public.membership_has_module_action(v_books_id, 'payments', 'view')
    OR public.membership_has_module_action(p_tenant_id, 'payments', 'view')
  ) THEN
    RETURN jsonb_build_object('success', false, 'error', 'access denied');
  END IF;

  v_lim := greatest(least(coalesce(p_limit, 50), 200), 1);
  v_off := greatest(coalesce(p_offset, 0), 0);
  v_q := nullif(btrim(coalesce(p_search, '')), '');

  SELECT count(*)::int
    INTO v_total
    FROM money_kernel.pays py
   WHERE py.tenant_id = v_books_id
     AND py.kind IN ('deposit', 'withdrawal', 'transfer', 'payment')
     AND (
       p_side IS NULL
       OR (p_side = 'in' AND py.kind = 'deposit')
       OR (p_side = 'out' AND py.kind IN ('withdrawal', 'payment', 'transfer'))
     )
     AND (
       v_q IS NULL
       OR py.id::text = v_q
       OR coalesce(py.meta->>'note', '') ILIKE '%' || v_q || '%'
       OR coalesce(py.meta->>'reference', '') ILIKE '%' || v_q || '%'
       OR EXISTS (
         SELECT 1
           FROM money_kernel.bill_settlements bs
           JOIN money_kernel.bills b
             ON b.id = bs.bill_id AND b.tenant_id = py.tenant_id
          WHERE bs.pays_id = py.id
            AND bs.settlement_kind = 'pay'
            AND coalesce(b.invoice_no, '') ILIKE '%' || v_q || '%'
       )
     );

  SELECT coalesce(jsonb_agg(row_data ORDER BY sort_id DESC), '[]'::jsonb)
    INTO v_rows
    FROM (
      SELECT
        public._kernel_profile_pay_row_json(
          py,
          coalesce(py.from_profile_id, py.to_profile_id)
        ) || jsonb_build_object(
          'related_invoice_no', (
            SELECT b.invoice_no
              FROM money_kernel.bill_settlements bs
              JOIN money_kernel.bills b
                ON b.id = bs.bill_id AND b.tenant_id = py.tenant_id
             WHERE bs.pays_id = py.id
               AND bs.settlement_kind = 'pay'
             ORDER BY bs.id
             LIMIT 1
          ),
          'perspective', 'tenant'
        ) AS row_data,
        py.id AS sort_id
      FROM money_kernel.pays py
     WHERE py.tenant_id = v_books_id
       AND py.kind IN ('deposit', 'withdrawal', 'transfer', 'payment')
       AND (
         p_side IS NULL
         OR (p_side = 'in' AND py.kind = 'deposit')
         OR (p_side = 'out' AND py.kind IN ('withdrawal', 'payment', 'transfer'))
       )
       AND (
         v_q IS NULL
         OR py.id::text = v_q
         OR coalesce(py.meta->>'note', '') ILIKE '%' || v_q || '%'
         OR coalesce(py.meta->>'reference', '') ILIKE '%' || v_q || '%'
         OR EXISTS (
           SELECT 1
             FROM money_kernel.bill_settlements bs
             JOIN money_kernel.bills b
               ON b.id = bs.bill_id AND b.tenant_id = py.tenant_id
            WHERE bs.pays_id = py.id
              AND bs.settlement_kind = 'pay'
              AND coalesce(b.invoice_no, '') ILIKE '%' || v_q || '%'
         )
       )
     ORDER BY py.id DESC
     LIMIT v_lim
     OFFSET v_off
    ) page;

  RETURN jsonb_build_object(
    'success', true,
    'total', coalesce(v_total, 0),
    'rows', coalesce(v_rows, '[]'::jsonb)
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public.list_kernel_pays_desk(bigint, text, text, integer, integer)
  TO authenticated, service_role;
