-- Money Kernel: Bill Bundles ("Staple" infrastructure)
-- Groups multiple money_kernel.bills rows into a single logical file with live aggregated totals.

CREATE TABLE IF NOT EXISTS money_kernel.bill_bundles (
  id                      bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  tenant_id               bigint NOT NULL REFERENCES public.tenants (id),
  bundle_no               text,
  bundle_kind             text NOT NULL DEFAULT 'general',
  title                   text,
  status                  text NOT NULL DEFAULT 'open'
    CONSTRAINT chk_bill_bundles_status CHECK (status IN ('open', 'closed', 'voided', 'rolled_over')),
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
  v_bundle          money_kernel.bill_bundles%ROWTYPE;
  v_bill            money_kernel.bills%ROWTYPE;
  v_bill_id         bigint;
  v_next_ord        integer;
  v_existing_bnd_no text;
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

  -- Lock target bills in ascending id order to serialize concurrent bundle stapling (MK-CONC-07)
  PERFORM 1
  FROM money_kernel.bills b
  WHERE b.tenant_id = p_tenant_id
    AND b.id = ANY(p_bill_ids)
  ORDER BY b.id
  FOR UPDATE;

  FOREACH v_bill_id IN ARRAY p_bill_ids
  LOOP
    SELECT * INTO v_bill
    FROM money_kernel.bills b
    WHERE b.id = v_bill_id AND b.tenant_id = p_tenant_id
    FOR UPDATE;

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

    SELECT bb2.bundle_no INTO v_existing_bnd_no
    FROM money_kernel.bill_bundle_items bi2
    JOIN money_kernel.bill_bundles bb2
      ON bb2.id = bi2.bundle_id
      AND bb2.tenant_id = bi2.tenant_id
    WHERE bi2.tenant_id = p_tenant_id
      AND bi2.bill_id = v_bill_id
      AND bb2.status NOT IN ('voided', 'rolled_over')
    LIMIT 1;

    IF v_existing_bnd_no IS NOT NULL THEN
      RAISE EXCEPTION 'invalid_state: bill % already belongs to active bundle %',
        v_bill_id, v_existing_bnd_no;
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

  IF p_status IS NOT NULL AND p_status NOT IN ('open', 'closed', 'voided', 'rolled_over') THEN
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
  PERFORM money_kernel.assert_kernel_money_read(p_tenant_id);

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
  PERFORM money_kernel.assert_kernel_money_read(p_tenant_id);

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

-- Roll over unpaid/partially paid bills (due_amount > 0) from an open/closed bundle into a target/new open bundle
CREATE OR REPLACE FUNCTION public.rpc_rollover_bill_bundle(
  p_tenant_id        bigint,
  p_bundle_id        bigint,
  p_target_bundle_id bigint DEFAULT NULL,
  p_title            text DEFAULT NULL,
  p_note             text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_bundle            money_kernel.bill_bundles%ROWTYPE;
  v_target            money_kernel.bill_bundles%ROWTYPE;
  v_rollover_bill_ids bigint[];
  v_target_res        jsonb;
  v_target_id         bigint;
BEGIN
  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  SELECT * INTO v_bundle
  FROM money_kernel.bill_bundles bb
  WHERE bb.id = p_bundle_id AND bb.tenant_id = p_tenant_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: bill bundle %', p_bundle_id USING ERRCODE = 'P0002';
  END IF;

  IF v_bundle.status NOT IN ('open', 'closed') THEN
    RAISE EXCEPTION 'invalid_state: bundle % is % (must be open or closed to roll over)', p_bundle_id, v_bundle.status;
  END IF;

  SELECT COALESCE(array_agg(b.id ORDER BY bi.sort_order ASC, b.id ASC), ARRAY[]::bigint[])
  INTO v_rollover_bill_ids
  FROM money_kernel.bill_bundle_items bi
  JOIN money_kernel.bills b
    ON b.id = bi.bill_id AND b.tenant_id = bi.tenant_id
  WHERE bi.tenant_id = p_tenant_id
    AND bi.bundle_id = p_bundle_id
    AND b.status <> 'voided'
    AND b.due_amount > 0;

  IF cardinality(v_rollover_bill_ids) = 0 THEN
    RAISE EXCEPTION 'invalid_state: bundle % has no unpaid or partially paid bills to roll over', p_bundle_id;
  END IF;

  UPDATE money_kernel.bill_bundles bb
  SET status = 'rolled_over',
      meta = COALESCE(bb.meta, '{}'::jsonb) || jsonb_build_object('rolled_over_at', now()),
      updated_at = now()
  WHERE bb.id = p_bundle_id AND bb.tenant_id = p_tenant_id;

  IF p_target_bundle_id IS NOT NULL THEN
    IF p_target_bundle_id = p_bundle_id THEN
      RAISE EXCEPTION 'invalid_arguments: target_bundle_id cannot equal source bundle_id';
    END IF;

    SELECT * INTO v_target
    FROM money_kernel.bill_bundles bb
    WHERE bb.id = p_target_bundle_id AND bb.tenant_id = p_tenant_id
    FOR UPDATE;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'not_found: target bill bundle %', p_target_bundle_id USING ERRCODE = 'P0002';
    END IF;

    IF v_target.status <> 'open' THEN
      RAISE EXCEPTION 'invalid_state: target bundle % is % (must be open)', p_target_bundle_id, v_target.status;
    END IF;

    v_target_res := public.rpc_add_bills_to_bundle(p_tenant_id, p_target_bundle_id, v_rollover_bill_ids);
    v_target_id := p_target_bundle_id;
  ELSE
    v_target_res := public.rpc_create_bill_bundle(
      p_tenant_id,
      v_bundle.bundle_kind,
      NULLIF(btrim(COALESCE(p_title, '')), ''),
      v_bundle.counterparty_profile_id,
      v_bundle.currency_code,
      v_rollover_bill_ids,
      p_note,
      jsonb_build_object(
        'rolled_over_from_bundle_id', v_bundle.id,
        'rolled_over_from_bundle_no', v_bundle.bundle_no
      )
    );
    v_target_id := (v_target_res->'bundle'->>'id')::bigint;
  END IF;

  UPDATE money_kernel.bill_bundles bb
  SET meta = COALESCE(bb.meta, '{}'::jsonb) || jsonb_build_object(
        'rolled_over_to_bundle_id', v_target_id,
        'rolled_over_to_bundle_no', v_target_res->'bundle'->>'bundle_no'
      ),
      updated_at = now()
  WHERE bb.id = p_bundle_id AND bb.tenant_id = p_tenant_id;

  RETURN jsonb_build_object(
    'source_bundle', public.rpc_get_bill_bundle(p_tenant_id, p_bundle_id),
    'target_bundle', public.rpc_get_bill_bundle(p_tenant_id, v_target_id),
    'rolled_over_bill_ids', to_jsonb(v_rollover_bill_ids)
  );
END;
$$;
