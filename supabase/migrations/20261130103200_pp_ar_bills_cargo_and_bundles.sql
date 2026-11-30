-- Migration: Kernel Bill Bundles + Proxy Purchase AR Cargo Bill + AR Product Bill List/Billable RPCs

INSERT INTO money_kernel.bill_kind_registry
  (kind, numbering_prefix, required_meta, can_be_paid, description)
VALUES
  ('proxy_purchase_ar_cargo', 'AR-PC', '{weight_kg,cargo_rate_per_kg,books_exchange_rate,txn_currency_code}', true, 'Proxy purchase customer AR cargo bill')
ON CONFLICT (kind) DO NOTHING;

CREATE OR REPLACE FUNCTION public._desk_kernel_kind_invoice_type(p_kind text)
RETURNS text
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT CASE
    WHEN p_kind IN ('shipment_cost_ap', 'dropship_courier_ap', 'proxy_purchase_ap', 'proxy_purchase_cargo') THEN 'ap'
    WHEN p_kind IN ('proxy_purchase_ar', 'proxy_purchase_ar_cargo') THEN 'ar'
    WHEN p_kind = 'sales_invoice_wholesale' THEN 'wholesale'
    WHEN p_kind = 'sales_invoice_retail' THEN 'retail'
    WHEN p_kind = 'sales_invoice_dropship' THEN 'dropship'
    WHEN p_kind = 'dropship_courier_ar' THEN 'dropship'
    WHEN p_kind LIKE 'sales_invoice_%' THEN 'wholesale'
    WHEN p_kind IN ('credit_note', 'debit_note') THEN 'ar'
    ELSE 'ap'
  END;
$$;

-- Money Kernel: Bill Bundles ("Staple" infrastructure)
-- Groups multiple money_kernel.bills rows into a single logical file with live aggregated totals.

CREATE TABLE IF NOT EXISTS money_kernel.bill_bundles (
  id                      bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  tenant_id               bigint NOT NULL REFERENCES public.tenants (id),
  bundle_no               text,
  bundle_kind             text NOT NULL DEFAULT 'general',
  title                   text,
  status                  text NOT NULL DEFAULT 'open'
    CHECK (status IN ('open', 'closed', 'voided')),
  counterparty_profile_id bigint,
  currency_code           text NOT NULL DEFAULT 'BDT' REFERENCES public.global_currencies (code),
  meta                    jsonb NOT NULL DEFAULT '{}'::jsonb,
  note                    text,
  created_by              uuid,
  created_at              timestamptz NOT NULL DEFAULT now(),
  updated_at              timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT chk_bill_bundles_meta_size CHECK (pg_column_size(meta) < 8192),
  CONSTRAINT uq_bill_bundles_tenant_id UNIQUE (tenant_id, id),
  CONSTRAINT fk_bill_bundles_counterparty
    FOREIGN KEY (tenant_id, counterparty_profile_id)
    REFERENCES public.profiles (tenant_id, id)
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_bill_bundles_bundle_no
  ON money_kernel.bill_bundles (tenant_id, bundle_no)
  WHERE bundle_no IS NOT NULL;

CREATE INDEX IF NOT EXISTS ix_bill_bundles_tenant_kind_status
  ON money_kernel.bill_bundles (tenant_id, bundle_kind, status);

CREATE INDEX IF NOT EXISTS ix_bill_bundles_counterparty
  ON money_kernel.bill_bundles (tenant_id, counterparty_profile_id)
  WHERE counterparty_profile_id IS NOT NULL;

CREATE TABLE IF NOT EXISTS money_kernel.bill_bundle_items (
  id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  tenant_id   bigint NOT NULL REFERENCES public.tenants (id),
  bundle_id   bigint NOT NULL,
  bill_id     bigint NOT NULL,
  sort_order  integer NOT NULL DEFAULT 0,
  note        text,
  created_at  timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT uq_bill_bundle_items_tenant_id UNIQUE (tenant_id, id),
  CONSTRAINT uq_bill_bundle_items_bundle_bill UNIQUE (tenant_id, bundle_id, bill_id),
  CONSTRAINT fk_bill_bundle_items_bundle
    FOREIGN KEY (tenant_id, bundle_id)
    REFERENCES money_kernel.bill_bundles (tenant_id, id) ON DELETE CASCADE,
  CONSTRAINT fk_bill_bundle_items_bill
    FOREIGN KEY (tenant_id, bill_id)
    REFERENCES money_kernel.bills (tenant_id, id) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS ix_bill_bundle_items_bill
  ON money_kernel.bill_bundle_items (tenant_id, bill_id);

-- Internal helper: allocate sequential bundle_no (BND-000001)
CREATE OR REPLACE FUNCTION money_kernel._allocate_bill_bundle_no(
  p_tenant_id bigint,
  p_prefix    text DEFAULT 'BND'
) RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_seq    bigint;
  v_prefix text := COALESCE(NULLIF(btrim(p_prefix), ''), 'BND');
BEGIN
  INSERT INTO money_kernel.invoice_no_counters (tenant_id, prefix, next_seq)
  VALUES (p_tenant_id, v_prefix, 2)
  ON CONFLICT (tenant_id, prefix) DO UPDATE
    SET next_seq = money_kernel.invoice_no_counters.next_seq + 1
  RETURNING next_seq - 1 INTO v_seq;

  RETURN v_prefix || '-' || lpad(v_seq::text, 6, '0');
END;
$$;

-- Create a bill bundle and optionally staple initial bills into it
CREATE OR REPLACE FUNCTION public.rpc_create_bill_bundle(
  p_tenant_id               bigint,
  p_bundle_kind             text DEFAULT 'general',
  p_title                   text DEFAULT NULL,
  p_counterparty_profile_id bigint DEFAULT NULL,
  p_currency_code           text DEFAULT 'BDT',
  p_bill_ids                bigint[] DEFAULT NULL,
  p_note                    text DEFAULT NULL,
  p_meta                    jsonb DEFAULT '{}'::jsonb
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_bundle_id  bigint;
  v_bundle_no  text;
  v_kind       text := COALESCE(NULLIF(btrim(p_bundle_kind), ''), 'general');
  v_ccy        text := upper(COALESCE(NULLIF(btrim(p_currency_code), ''), 'BDT'));
  v_title      text := NULLIF(btrim(COALESCE(p_title, '')), '');
  v_note       text := NULLIF(btrim(COALESCE(p_note, '')), '');
BEGIN
  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  IF NOT EXISTS (SELECT 1 FROM public.global_currencies c WHERE c.code = v_ccy) THEN
    RAISE EXCEPTION 'invalid_arguments: currency % not found', v_ccy;
  END IF;

  IF p_counterparty_profile_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.profiles pr
    WHERE pr.id = p_counterparty_profile_id AND pr.tenant_id = p_tenant_id
  ) THEN
    RAISE EXCEPTION 'invalid_arguments: counterparty profile % not found for tenant', p_counterparty_profile_id;
  END IF;

  v_bundle_no := money_kernel._allocate_bill_bundle_no(p_tenant_id, 'BND');

  INSERT INTO money_kernel.bill_bundles (
    tenant_id, bundle_no, bundle_kind, title, status,
    counterparty_profile_id, currency_code, meta, note, created_by
  ) VALUES (
    p_tenant_id, v_bundle_no, v_kind, COALESCE(v_title, v_bundle_no), 'open',
    p_counterparty_profile_id, v_ccy, COALESCE(p_meta, '{}'::jsonb), v_note, auth.uid()
  )
  RETURNING id INTO v_bundle_id;

  IF p_bill_ids IS NOT NULL AND cardinality(p_bill_ids) > 0 THEN
    PERFORM public.rpc_add_bills_to_bundle(p_tenant_id, v_bundle_id, p_bill_ids);
  END IF;

  RETURN public.rpc_get_bill_bundle(p_tenant_id, v_bundle_id);
END;
$$;

-- Staple one or more bills to an open bundle
CREATE OR REPLACE FUNCTION public.rpc_add_bills_to_bundle(
  p_tenant_id bigint,
  p_bundle_id bigint,
  p_bill_ids  bigint[]
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_bundle   money_kernel.bill_bundles%ROWTYPE;
  v_bill     money_kernel.bills%ROWTYPE;
  v_bill_id  bigint;
  v_next_ord integer;
BEGIN
  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  IF p_bill_ids IS NULL OR cardinality(p_bill_ids) = 0 THEN
    RAISE EXCEPTION 'invalid_arguments: at least one bill_id is required';
  END IF;

  SELECT * INTO v_bundle
  FROM money_kernel.bill_bundles bb
  WHERE bb.id = p_bundle_id AND bb.tenant_id = p_tenant_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: bill bundle %', p_bundle_id USING ERRCODE = 'P0002';
  END IF;

  IF v_bundle.status <> 'open' THEN
    RAISE EXCEPTION 'invalid_state: bundle % is % (must be open)', p_bundle_id, v_bundle.status;
  END IF;

  SELECT COALESCE(MAX(bi.sort_order), 0) INTO v_next_ord
  FROM money_kernel.bill_bundle_items bi
  WHERE bi.tenant_id = p_tenant_id AND bi.bundle_id = p_bundle_id;

  FOREACH v_bill_id IN ARRAY p_bill_ids
  LOOP
    SELECT * INTO v_bill
    FROM money_kernel.bills b
    WHERE b.id = v_bill_id AND b.tenant_id = p_tenant_id;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'not_found: bill %', v_bill_id USING ERRCODE = 'P0002';
    END IF;

    IF v_bill.status = 'voided' THEN
      RAISE EXCEPTION 'invalid_state: cannot staple voided bill %', v_bill_id;
    END IF;

    IF v_bundle.counterparty_profile_id IS NOT NULL
       AND v_bill.counterparty_profile_id IS DISTINCT FROM v_bundle.counterparty_profile_id THEN
      RAISE EXCEPTION 'invalid_arguments: bill % counterparty does not match bundle counterparty', v_bill_id;
    END IF;

    IF v_bill.currency_code IS DISTINCT FROM v_bundle.currency_code THEN
      RAISE EXCEPTION 'invalid_arguments: bill % currency (%) does not match bundle currency (%)',
        v_bill_id, v_bill.currency_code, v_bundle.currency_code;
    END IF;

    v_next_ord := v_next_ord + 1;
    INSERT INTO money_kernel.bill_bundle_items (tenant_id, bundle_id, bill_id, sort_order)
    VALUES (p_tenant_id, p_bundle_id, v_bill_id, v_next_ord)
    ON CONFLICT (tenant_id, bundle_id, bill_id) DO NOTHING;
  END LOOP;

  UPDATE money_kernel.bill_bundles
  SET updated_at = now()
  WHERE id = p_bundle_id AND tenant_id = p_tenant_id;

  RETURN public.rpc_get_bill_bundle(p_tenant_id, p_bundle_id);
END;
$$;

-- Unstaple a bill from an open bundle
CREATE OR REPLACE FUNCTION public.rpc_remove_bill_from_bundle(
  p_tenant_id bigint,
  p_bundle_id bigint,
  p_bill_id   bigint
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_bundle money_kernel.bill_bundles%ROWTYPE;
BEGIN
  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  SELECT * INTO v_bundle
  FROM money_kernel.bill_bundles bb
  WHERE bb.id = p_bundle_id AND bb.tenant_id = p_tenant_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: bill bundle %', p_bundle_id USING ERRCODE = 'P0002';
  END IF;

  IF v_bundle.status <> 'open' THEN
    RAISE EXCEPTION 'invalid_state: bundle % is % (must be open)', p_bundle_id, v_bundle.status;
  END IF;

  DELETE FROM money_kernel.bill_bundle_items bi
  WHERE bi.tenant_id = p_tenant_id
    AND bi.bundle_id = p_bundle_id
    AND bi.bill_id = p_bill_id;

  UPDATE money_kernel.bill_bundles
  SET updated_at = now()
  WHERE id = p_bundle_id AND tenant_id = p_tenant_id;

  RETURN public.rpc_get_bill_bundle(p_tenant_id, p_bundle_id);
END;
$$;

-- Update bundle title, status, note, or meta
CREATE OR REPLACE FUNCTION public.rpc_update_bill_bundle(
  p_tenant_id bigint,
  p_bundle_id bigint,
  p_title     text DEFAULT NULL,
  p_status    text DEFAULT NULL,
  p_note      text DEFAULT NULL,
  p_meta      jsonb DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_bundle money_kernel.bill_bundles%ROWTYPE;
BEGIN
  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  SELECT * INTO v_bundle
  FROM money_kernel.bill_bundles bb
  WHERE bb.id = p_bundle_id AND bb.tenant_id = p_tenant_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: bill bundle %', p_bundle_id USING ERRCODE = 'P0002';
  END IF;

  IF p_status IS NOT NULL AND p_status NOT IN ('open', 'closed', 'voided') THEN
    RAISE EXCEPTION 'invalid_arguments: invalid bundle status %', p_status;
  END IF;

  UPDATE money_kernel.bill_bundles bb
  SET title = COALESCE(NULLIF(btrim(p_title), ''), bb.title),
      status = COALESCE(p_status, bb.status),
      note = CASE WHEN p_note IS NOT NULL THEN NULLIF(btrim(p_note), '') ELSE bb.note END,
      meta = CASE WHEN p_meta IS NOT NULL THEN bb.meta || p_meta ELSE bb.meta END,
      updated_at = now()
  WHERE bb.id = p_bundle_id AND bb.tenant_id = p_tenant_id;

  RETURN public.rpc_get_bill_bundle(p_tenant_id, p_bundle_id);
END;
$$;

-- Get single bill bundle with live aggregated totals and stapled bills
CREATE OR REPLACE FUNCTION public.rpc_get_bill_bundle(
  p_tenant_id bigint,
  p_bundle_id bigint
) RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_bundle  money_kernel.bill_bundles%ROWTYPE;
  v_summary jsonb;
  v_bills   jsonb;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_bundle
  FROM money_kernel.bill_bundles bb
  WHERE bb.id = p_bundle_id AND bb.tenant_id = p_tenant_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: bill bundle %', p_bundle_id USING ERRCODE = 'P0002';
  END IF;

  SELECT jsonb_build_object(
    'bill_count', COUNT(*) FILTER (WHERE b.status <> 'voided'),
    'total_amount', COALESCE(SUM(b.total_amount) FILTER (WHERE b.status <> 'voided'), 0),
    'paid_amount', COALESCE(SUM(b.paid_amount) FILTER (WHERE b.status <> 'voided'), 0),
    'due_amount', COALESCE(SUM(b.due_amount) FILTER (WHERE b.status <> 'voided'), 0),
    'written_off_amount', COALESCE(SUM(b.written_off_amount) FILTER (WHERE b.status <> 'voided'), 0)
  )
  INTO v_summary
  FROM money_kernel.bill_bundle_items bi
  JOIN money_kernel.bills b
    ON b.id = bi.bill_id AND b.tenant_id = bi.tenant_id
  WHERE bi.tenant_id = p_tenant_id AND bi.bundle_id = p_bundle_id;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'bundle_item_id', bi.id,
        'sort_order', bi.sort_order,
        'bill_id', b.id,
        'kind', b.kind,
        'status', b.status,
        'invoice_no', b.invoice_no,
        'invoice_date', b.invoice_date,
        'currency_code', b.currency_code,
        'total_amount', b.total_amount,
        'paid_amount', b.paid_amount,
        'due_amount', b.due_amount,
        'written_off_amount', b.written_off_amount,
        'note', b.note,
        'meta', b.meta
      )
      ORDER BY bi.sort_order ASC, b.id ASC
    ),
    '[]'::jsonb
  )
  INTO v_bills
  FROM money_kernel.bill_bundle_items bi
  JOIN money_kernel.bills b
    ON b.id = bi.bill_id AND b.tenant_id = bi.tenant_id
  WHERE bi.tenant_id = p_tenant_id AND bi.bundle_id = p_bundle_id;

  RETURN jsonb_build_object(
    'bundle', jsonb_build_object(
      'id', v_bundle.id,
      'bundle_no', v_bundle.bundle_no,
      'bundle_kind', v_bundle.bundle_kind,
      'title', v_bundle.title,
      'status', v_bundle.status,
      'counterparty_profile_id', v_bundle.counterparty_profile_id,
      'currency_code', v_bundle.currency_code,
      'meta', v_bundle.meta,
      'note', v_bundle.note,
      'created_at', v_bundle.created_at,
      'updated_at', v_bundle.updated_at
    ),
    'summary', v_summary,
    'bills', v_bills
  );
END;
$$;

-- List bill bundles with live aggregated totals
CREATE OR REPLACE FUNCTION public.rpc_list_bill_bundles(
  p_tenant_id               bigint,
  p_bundle_kind             text DEFAULT NULL,
  p_counterparty_profile_id bigint DEFAULT NULL,
  p_status                  text DEFAULT NULL,
  p_limit                   integer DEFAULT 100
) RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_limit integer := greatest(1, least(COALESCE(p_limit, 100), 500));
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  RETURN (
    SELECT COALESCE(jsonb_agg(q.row_json ORDER BY q.id DESC), '[]'::jsonb)
    FROM (
      SELECT
        bb.id,
        jsonb_build_object(
          'id', bb.id,
          'bundle_no', bb.bundle_no,
          'bundle_kind', bb.bundle_kind,
          'title', bb.title,
          'status', bb.status,
          'counterparty_profile_id', bb.counterparty_profile_id,
          'currency_code', bb.currency_code,
          'meta', bb.meta,
          'note', bb.note,
          'created_at', bb.created_at,
          'updated_at', bb.updated_at,
          'bill_count', COALESCE(agg.bill_count, 0),
          'total_amount', COALESCE(agg.total_amount, 0),
          'paid_amount', COALESCE(agg.paid_amount, 0),
          'due_amount', COALESCE(agg.due_amount, 0),
          'written_off_amount', COALESCE(agg.written_off_amount, 0)
        ) AS row_json
      FROM money_kernel.bill_bundles bb
      LEFT JOIN LATERAL (
        SELECT
          COUNT(*) FILTER (WHERE b.status <> 'voided')::int AS bill_count,
          COALESCE(SUM(b.total_amount) FILTER (WHERE b.status <> 'voided'), 0) AS total_amount,
          COALESCE(SUM(b.paid_amount) FILTER (WHERE b.status <> 'voided'), 0) AS paid_amount,
          COALESCE(SUM(b.due_amount) FILTER (WHERE b.status <> 'voided'), 0) AS due_amount,
          COALESCE(SUM(b.written_off_amount) FILTER (WHERE b.status <> 'voided'), 0) AS written_off_amount
        FROM money_kernel.bill_bundle_items bi
        JOIN money_kernel.bills b
          ON b.id = bi.bill_id AND b.tenant_id = bi.tenant_id
        WHERE bi.tenant_id = bb.tenant_id AND bi.bundle_id = bb.id
      ) agg ON true
      WHERE bb.tenant_id = p_tenant_id
        AND (p_bundle_kind IS NULL OR bb.bundle_kind = p_bundle_kind)
        AND (p_counterparty_profile_id IS NULL OR bb.counterparty_profile_id = p_counterparty_profile_id)
        AND (p_status IS NULL OR bb.status = p_status)
        AND (p_status IS NOT NULL OR bb.status <> 'voided')
      ORDER BY bb.id DESC
      LIMIT v_limit
    ) q
  );
END;
$$;

ALTER TABLE money_kernel.bill_bundles ENABLE ROW LEVEL SECURITY;
ALTER TABLE money_kernel.bill_bundle_items ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS mk_bill_bundles_select ON money_kernel.bill_bundles;
CREATE POLICY mk_bill_bundles_select ON money_kernel.bill_bundles
  FOR SELECT TO authenticated
  USING (tenant_id = (SELECT public.auth_tenant_id()));

DROP POLICY IF EXISTS mk_bill_bundle_items_select ON money_kernel.bill_bundle_items;
CREATE POLICY mk_bill_bundle_items_select ON money_kernel.bill_bundle_items
  FOR SELECT TO authenticated
  USING (tenant_id = (SELECT public.auth_tenant_id()));

REVOKE INSERT, UPDATE, DELETE ON money_kernel.bill_bundles FROM authenticated;
REVOKE INSERT, UPDATE, DELETE ON money_kernel.bill_bundle_items FROM authenticated;
GRANT SELECT ON money_kernel.bill_bundles TO authenticated;
GRANT SELECT ON money_kernel.bill_bundle_items TO authenticated;
GRANT ALL ON money_kernel.bill_bundles TO service_role;
GRANT ALL ON money_kernel.bill_bundle_items TO service_role;

GRANT EXECUTE ON FUNCTION public.rpc_create_bill_bundle(bigint, text, text, bigint, text, bigint[], text, jsonb) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.rpc_add_bills_to_bundle(bigint, bigint, bigint[]) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.rpc_remove_bill_from_bundle(bigint, bigint, bigint) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.rpc_update_bill_bundle(bigint, bigint, text, text, text, jsonb) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.rpc_get_bill_bundle(bigint, bigint) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.rpc_list_bill_bundles(bigint, text, bigint, text, integer) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION "public"."list_pp_ar_bills"(
    "p_tenant_id" bigint,
    "p_customer_group_id" bigint DEFAULT NULL::bigint,
    "p_status_bucket" "text" DEFAULT NULL::"text",
    "p_kind" "text" DEFAULT 'proxy_purchase_ar'::"text",
    "p_limit" integer DEFAULT 100
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_limit integer;
  v_bucket text;
  v_kind text;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  v_limit := greatest(1, least(COALESCE(p_limit, 100), 500));
  v_bucket := nullif(lower(btrim(COALESCE(p_status_bucket, ''))), '');
  v_kind := nullif(lower(btrim(COALESCE(p_kind, 'proxy_purchase_ar'))), '');

  IF v_bucket IS NOT NULL AND v_bucket NOT IN ('draft', 'issued', 'paid') THEN
    RAISE EXCEPTION 'invalid_arguments: status_bucket must be draft, issued, paid, or null';
  END IF;

  IF v_kind IS NOT NULL AND v_kind NOT IN ('all', 'proxy_purchase_ar', 'proxy_purchase_ar_cargo') THEN
    RAISE EXCEPTION 'invalid_arguments: p_kind must be all, proxy_purchase_ar, or proxy_purchase_ar_cargo';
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
          'meta', b.meta,
          'counterparty_profile_id', b.counterparty_profile_id,
          'pp_customer_group_id', COALESCE(
            nullif(b.meta->>'pp_customer_group_id', '')::bigint,
            cg.id
          ),
          'customer_group_name', cg.name,
          'bundles', COALESCE(bnd.bundles, '[]'::jsonb),
          'created_at', b.created_at,
          'updated_at', b.updated_at
        ) AS row_json
      FROM money_kernel.bills b
      LEFT JOIN public.pp_people_group cg
        ON cg.tenant_id = b.tenant_id
        AND cg.type = 'customer'
        AND cg.deleted_at IS NULL
        AND (
          cg.id = nullif(b.meta->>'pp_customer_group_id', '')::bigint
          OR (
            nullif(b.meta->>'pp_customer_group_id', '') IS NULL
            AND cg.profile_id = b.counterparty_profile_id
          )
        )
      LEFT JOIN LATERAL (
        SELECT COALESCE(
          jsonb_agg(
            jsonb_build_object(
              'bundle_id', bb.id,
              'bundle_no', bb.bundle_no,
              'title', bb.title,
              'status', bb.status
            )
            ORDER BY bb.id DESC
          ),
          '[]'::jsonb
        ) AS bundles
        FROM money_kernel.bill_bundle_items bi
        JOIN money_kernel.bill_bundles bb
          ON bb.id = bi.bundle_id
          AND bb.tenant_id = bi.tenant_id
          AND bb.status <> 'voided'
        WHERE bi.tenant_id = b.tenant_id
          AND bi.bill_id = b.id
      ) bnd ON true
      WHERE b.tenant_id = p_tenant_id
        AND b.status <> 'voided'
        AND (
          (v_kind = 'all' AND b.kind IN ('proxy_purchase_ar', 'proxy_purchase_ar_cargo'))
          OR (v_kind <> 'all' AND b.kind = v_kind)
        )
        AND (
          p_customer_group_id IS NULL
          OR nullif(b.meta->>'pp_customer_group_id', '')::bigint = p_customer_group_id
          OR cg.id = p_customer_group_id
        )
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

CREATE OR REPLACE FUNCTION "public"."list_pp_ar_billable_lines"(
    "p_tenant_id" bigint,
    "p_customer_group_id" bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  IF p_customer_group_id IS NULL THEN
    RETURN '[]'::jsonb;
  END IF;

  RETURN (
    SELECT COALESCE(
      jsonb_agg(
        public._pp_order_line_to_json(l, ship.shipment_id, ship.shipment_status)
        || jsonb_build_object(
          'customer_group_name', cg.name,
          'supplier_group_name', sg.name,
          'request_number', req.request_number,
          'request_bucket_instructions', req.bucket_instructions,
          'ar_billable_qty', public._pp_order_line_ar_billable_qty(p_tenant_id, l.id)
        )
        ORDER BY l.id ASC
      ),
      '[]'::jsonb
    )
    FROM public.pp_order_lines l
    LEFT JOIN LATERAL (
      SELECT s.id AS shipment_id, s.status::text AS shipment_status
      FROM public.pp_shipment_line sl
      INNER JOIN public.pp_shipment s
        ON s.id = sl.shipment_id
        AND s.tenant_id = l.tenant_id
        AND s.deleted_at IS NULL
      WHERE sl.tenant_id = l.tenant_id
        AND sl.order_line_id = l.id
        AND sl.deleted_at IS NULL
      ORDER BY s.created_at DESC, s.id DESC
      LIMIT 1
    ) ship ON true
    LEFT JOIN public.pp_people_group cg ON cg.id = l.pp_customer_group_id AND cg.deleted_at IS NULL
    LEFT JOIN public.pp_people_group sg ON sg.id = l.pp_supplier_group_id AND sg.deleted_at IS NULL
    LEFT JOIN public.pp_purchase_requests req
      ON req.id = l.purchase_request_id
      AND req.tenant_id = p_tenant_id
      AND req.deleted_at IS NULL
    WHERE l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL
      AND l.pp_customer_group_id = p_customer_group_id
      AND public._pp_order_line_ar_billable_qty(p_tenant_id, l.id) > 0
  );
END;
$$;

CREATE OR REPLACE FUNCTION "public"."create_pp_ar_cargo_bill"(
    "p_tenant_id" bigint,
    "p_customer_group_id" bigint,
    "p_weight_kg" numeric,
    "p_cargo_rate_per_kg" numeric,
    "p_txn_currency_code" "text",
    "p_books_exchange_rate" numeric,
    "p_note" "text" DEFAULT NULL::"text",
    "p_invoice_date" "date" DEFAULT NULL::"date",
    "p_bundle_id" bigint DEFAULT NULL::bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_from_profile  bigint;
  v_to_profile    bigint;
  v_txn_ccy       text;
  v_weight        numeric;
  v_rate_per_kg   numeric;
  v_fx_rate       numeric;
  v_bdt_total     numeric;
  v_note          text;
  v_desc          text;
  v_payload       jsonb;
  v_result        jsonb;
  v_bill_id       bigint;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  v_weight := coalesce(p_weight_kg, 0);
  IF v_weight <= 0 THEN
    RAISE EXCEPTION 'invalid_arguments: weight_kg must be positive';
  END IF;

  v_rate_per_kg := coalesce(p_cargo_rate_per_kg, 0);
  IF v_rate_per_kg <= 0 THEN
    RAISE EXCEPTION 'invalid_arguments: cargo_rate_per_kg must be positive';
  END IF;

  v_txn_ccy := upper(btrim(coalesce(p_txn_currency_code, 'BDT')));
  IF NOT EXISTS (SELECT 1 FROM public.global_currencies c WHERE c.code = v_txn_ccy) THEN
    RAISE EXCEPTION 'invalid_arguments: currency % not in global_currencies', v_txn_ccy;
  END IF;

  v_fx_rate := CASE
    WHEN v_txn_ccy = 'BDT' THEN 1
    ELSE coalesce(p_books_exchange_rate, 0)
  END;
  IF v_fx_rate <= 0 THEN
    RAISE EXCEPTION 'invalid_arguments: books_exchange_rate must be positive';
  END IF;

  SELECT g.profile_id INTO v_from_profile
  FROM public.pp_people_group g
  WHERE g.id = p_customer_group_id
    AND g.tenant_id = p_tenant_id
    AND g.type = 'customer'
    AND g.deleted_at IS NULL;

  IF v_from_profile IS NULL THEN
    RAISE EXCEPTION 'invalid_state: customer group % has no profile', p_customer_group_id;
  END IF;

  v_to_profile := public._kernel_tenant_mirror_profile_id(p_tenant_id);
  IF v_to_profile IS NULL THEN
    RAISE EXCEPTION 'invalid_state: tenant self profile missing';
  END IF;

  v_bdt_total := round(v_weight * v_rate_per_kg * v_fx_rate, 2);
  v_note := nullif(btrim(coalesce(p_note, '')), '');
  v_desc := format(
    'AR Cargo (%s kg @ %s %s/kg × %s)',
    round(v_weight, 4),
    round(v_rate_per_kg, 4),
    v_txn_ccy,
    round(v_fx_rate, 4)
  );

  v_payload := jsonb_build_object(
    'tenant_id', p_tenant_id,
    'kind', 'proxy_purchase_ar_cargo',
    'currency_code', 'BDT',
    'invoice_date', COALESCE(p_invoice_date, CURRENT_DATE),
    'from_profile_id', v_from_profile,
    'to_profile_id', v_to_profile,
    'counterparty_profile_id', v_from_profile,
    'source_type', 'proxy_purchase',
    'note', v_note,
    'meta', jsonb_build_object(
      'pp_customer_group_id', p_customer_group_id,
      'weight_kg', v_weight,
      'cargo_rate_per_kg', v_rate_per_kg,
      'txn_currency_code', v_txn_ccy,
      'books_exchange_rate', v_fx_rate
    ),
    'lines', jsonb_build_array(
      jsonb_build_object(
        'item_kind', 'charge',
        'description', v_desc,
        'quantity', v_weight,
        'unit_price', round(v_rate_per_kg * v_fx_rate, 4),
        'line_total', v_bdt_total,
        'meta', jsonb_build_object(
          'weight_kg', v_weight,
          'cargo_rate_per_kg', v_rate_per_kg,
          'txn_currency_code', v_txn_ccy,
          'books_exchange_rate', v_fx_rate
        )
      )
    )
  );

  v_result := public.rpc_create_bill(v_payload);
  v_bill_id := nullif(v_result->>'bill_id', '')::bigint;

  IF v_bill_id IS NULL THEN
    RAISE EXCEPTION 'create_bill_failed: missing bill_id';
  END IF;

  IF p_bundle_id IS NOT NULL THEN
    PERFORM public.rpc_add_bills_to_bundle(p_tenant_id, p_bundle_id, ARRAY[v_bill_id]);
  END IF;

  RETURN v_result || jsonb_build_object(
    'pp_customer_group_id', p_customer_group_id,
    'weight_kg', v_weight,
    'cargo_rate_per_kg', v_rate_per_kg,
    'txn_currency_code', v_txn_ccy,
    'books_exchange_rate', v_fx_rate,
    'total_amount', v_bdt_total
  );
END;
$$;

CREATE OR REPLACE FUNCTION "public"."update_pp_ar_cargo_bill_draft"(
    "p_tenant_id" bigint,
    "p_bill_id" bigint,
    "p_weight_kg" numeric,
    "p_cargo_rate_per_kg" numeric,
    "p_txn_currency_code" "text",
    "p_books_exchange_rate" numeric,
    "p_note" "text" DEFAULT NULL::"text",
    "p_invoice_date" "date" DEFAULT NULL::"date"
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_bill          money_kernel.bills;
  v_txn_ccy       text;
  v_weight        numeric;
  v_rate_per_kg   numeric;
  v_fx_rate       numeric;
  v_bdt_total     numeric;
  v_note          text;
  v_desc          text;
  v_payload       jsonb;
  v_result        jsonb;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  SELECT * INTO v_bill
  FROM money_kernel.bills b
  WHERE b.id = p_bill_id
    AND b.tenant_id = p_tenant_id
    AND b.kind = 'proxy_purchase_ar_cargo'
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: proxy purchase AR cargo bill %', p_bill_id USING ERRCODE = 'P0002';
  END IF;

  IF v_bill.status <> 'draft' THEN
    RAISE EXCEPTION 'invalid_state: only draft bills can be updated (got %)', v_bill.status;
  END IF;

  v_weight := coalesce(p_weight_kg, 0);
  IF v_weight <= 0 THEN
    RAISE EXCEPTION 'invalid_arguments: weight_kg must be positive';
  END IF;

  v_rate_per_kg := coalesce(p_cargo_rate_per_kg, 0);
  IF v_rate_per_kg <= 0 THEN
    RAISE EXCEPTION 'invalid_arguments: cargo_rate_per_kg must be positive';
  END IF;

  v_txn_ccy := upper(btrim(coalesce(p_txn_currency_code, 'BDT')));
  IF NOT EXISTS (SELECT 1 FROM public.global_currencies c WHERE c.code = v_txn_ccy) THEN
    RAISE EXCEPTION 'invalid_arguments: currency % not in global_currencies', v_txn_ccy;
  END IF;

  v_fx_rate := CASE
    WHEN v_txn_ccy = 'BDT' THEN 1
    ELSE coalesce(p_books_exchange_rate, 0)
  END;
  IF v_fx_rate <= 0 THEN
    RAISE EXCEPTION 'invalid_arguments: books_exchange_rate must be positive';
  END IF;

  v_bdt_total := round(v_weight * v_rate_per_kg * v_fx_rate, 2);
  v_note := nullif(btrim(coalesce(p_note, '')), '');
  v_desc := format(
    'AR Cargo (%s kg @ %s %s/kg × %s)',
    round(v_weight, 4),
    round(v_rate_per_kg, 4),
    v_txn_ccy,
    round(v_fx_rate, 4)
  );

  v_payload := jsonb_build_object(
    'currency_code', 'BDT',
    'invoice_date', COALESCE(p_invoice_date, v_bill.invoice_date),
    'note', v_note,
    'meta', COALESCE(v_bill.meta, '{}'::jsonb) || jsonb_build_object(
      'weight_kg', v_weight,
      'cargo_rate_per_kg', v_rate_per_kg,
      'txn_currency_code', v_txn_ccy,
      'books_exchange_rate', v_fx_rate
    ),
    'lines', jsonb_build_array(
      jsonb_build_object(
        'item_kind', 'charge',
        'description', v_desc,
        'quantity', v_weight,
        'unit_price', round(v_rate_per_kg * v_fx_rate, 4),
        'line_total', v_bdt_total,
        'meta', jsonb_build_object(
          'weight_kg', v_weight,
          'cargo_rate_per_kg', v_rate_per_kg,
          'txn_currency_code', v_txn_ccy,
          'books_exchange_rate', v_fx_rate
        )
      )
    )
  );

  v_result := public.rpc_update_draft_bill_v2(p_tenant_id, p_bill_id, v_payload);

  RETURN v_result || jsonb_build_object(
    'weight_kg', v_weight,
    'cargo_rate_per_kg', v_rate_per_kg,
    'txn_currency_code', v_txn_ccy,
    'books_exchange_rate', v_fx_rate,
    'total_amount', v_bdt_total
  );
END;
$$;

CREATE OR REPLACE FUNCTION "public"."get_pp_ar_cargo_bill"(
    "p_tenant_id" bigint,
    "p_bill_id" bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_bill          money_kernel.bills;
  v_customer_id   bigint;
  v_customer_name text;
  v_bundles       jsonb;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_bill
  FROM money_kernel.bills b
  WHERE b.id = p_bill_id
    AND b.tenant_id = p_tenant_id
    AND b.kind = 'proxy_purchase_ar_cargo';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: proxy purchase AR cargo bill %', p_bill_id USING ERRCODE = 'P0002';
  END IF;

  v_customer_id := nullif(v_bill.meta->>'pp_customer_group_id', '')::bigint;

  SELECT g.name INTO v_customer_name
  FROM public.pp_people_group g
  WHERE g.tenant_id = p_tenant_id
    AND g.type = 'customer'
    AND g.deleted_at IS NULL
    AND (g.id = v_customer_id OR (v_customer_id IS NULL AND g.profile_id = v_bill.counterparty_profile_id))
  LIMIT 1;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'bundle_id', bb.id,
        'bundle_no', bb.bundle_no,
        'title', bb.title,
        'status', bb.status
      )
      ORDER BY bb.id DESC
    ),
    '[]'::jsonb
  )
  INTO v_bundles
  FROM money_kernel.bill_bundle_items bi
  JOIN money_kernel.bill_bundles bb
    ON bb.id = bi.bundle_id
    AND bb.tenant_id = bi.tenant_id
    AND bb.status <> 'voided'
  WHERE bi.tenant_id = p_tenant_id
    AND bi.bill_id = p_bill_id;

  RETURN jsonb_build_object(
    'bill', jsonb_build_object(
      'bill_id', v_bill.id,
      'kind', v_bill.kind,
      'status', v_bill.status,
      'invoice_no', v_bill.invoice_no,
      'invoice_date', v_bill.invoice_date,
      'currency_code', v_bill.currency_code,
      'total_amount', v_bill.total_amount,
      'paid_amount', v_bill.paid_amount,
      'due_amount', v_bill.due_amount,
      'note', v_bill.note,
      'meta', COALESCE(v_bill.meta, '{}'::jsonb),
      'counterparty_profile_id', v_bill.counterparty_profile_id,
      'pp_customer_group_id', v_customer_id,
      'customer_group_name', v_customer_name
    ),
    'bundles', v_bundles
  );
END;
$$;

GRANT EXECUTE ON FUNCTION "public"."list_pp_ar_bills"(bigint, bigint, text, text, integer) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION "public"."list_pp_ar_billable_lines"(bigint, bigint) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION "public"."create_pp_ar_cargo_bill"(bigint, bigint, numeric, numeric, text, numeric, text, date, bigint) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION "public"."update_pp_ar_cargo_bill_draft"(bigint, bigint, numeric, numeric, text, numeric, text, date) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION "public"."get_pp_ar_cargo_bill"(bigint, bigint) TO authenticated, service_role;
