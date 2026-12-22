-- Money spine v2 — Collection Log & Uncashed Cheque System
-- Spec: docs/features/collection_log/spec.md

-- ---------------------------------------------------------------------------
-- 1. Table & Indexes
-- ---------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS money_kernel.collection_logs (
  id                bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  tenant_id         bigint NOT NULL REFERENCES public.tenants (id),

  -- Entry classification
  entry_kind        text NOT NULL CHECK (entry_kind IN ('cheque', 'cash_reminder')),
  status            text NOT NULL,

  -- Party: either a customer profile or external contact
  profile_id        bigint REFERENCES public.profiles (id),
  external_name     text,
  external_phone    text,

  -- Amounts & currency
  currency_code     text NOT NULL DEFAULT 'BDT' REFERENCES public.global_currencies (code),
  expected_amount   numeric(18, 4) CHECK (expected_amount IS NULL OR expected_amount > 0),
  collected_amount  numeric(18, 4) CHECK (collected_amount IS NULL OR collected_amount > 0),

  -- Pending instrument fields (cheque, pay_order, beftn, deposit_slip)
  instrument_type   text CHECK (instrument_type IS NULL OR instrument_type IN ('cheque', 'pay_order', 'beftn', 'deposit_slip')),
  cheque_number     text,
  bank_name         text,
  cheque_date       date,
  submitted_at      timestamptz,

  -- Collection reminder fields
  reminder_action   text CHECK (reminder_action IS NULL OR reminder_action IN ('call', 'visit')),
  scheduled_date    date,
  assigned_to       uuid,
  collection_method text,

  -- Realization & Money Kernel linkage
  collected_at      timestamptz,
  collected_by      uuid,
  deposit_pays_id   bigint REFERENCES money_kernel.pays (id),
  payment_pays_id   bigint REFERENCES money_kernel.pays (id),
  idempotency_key   text,

  -- Lineage & attempt tracking (for partial remainders and call/visit attempts)
  parent_log_id     bigint REFERENCES money_kernel.collection_logs (id),
  attempt_count     integer NOT NULL DEFAULT 0,

  notes             text,
  meta              jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_by        uuid,
  created_at        timestamptz NOT NULL DEFAULT now(),
  updated_at        timestamptz NOT NULL DEFAULT now(),

  CONSTRAINT chk_collection_party CHECK (
    profile_id IS NOT NULL OR (external_name IS NOT NULL AND btrim(external_name) <> '')
  ),
  CONSTRAINT chk_collection_status CHECK (
    (entry_kind = 'cheque' AND status IN ('in_hand', 'submitted', 'cashed', 'bounced', 'cancelled'))
    OR
    (entry_kind = 'cash_reminder' AND status IN ('scheduled', 'rescheduled', 'not_fulfilled', 'collected', 'cancelled'))
  )
);

CREATE INDEX IF NOT EXISTS idx_collection_logs_tenant_scheduled
  ON money_kernel.collection_logs (tenant_id, scheduled_date)
  WHERE status IN ('scheduled', 'rescheduled');

CREATE INDEX IF NOT EXISTS idx_collection_logs_tenant_active_cheque_date
  ON money_kernel.collection_logs (tenant_id, cheque_date)
  WHERE entry_kind = 'cheque' AND status IN ('in_hand', 'submitted');

CREATE INDEX IF NOT EXISTS idx_collection_logs_tenant_collected_at
  ON money_kernel.collection_logs (tenant_id, collected_at DESC)
  WHERE collected_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_collection_logs_tenant_profile
  ON money_kernel.collection_logs (tenant_id, profile_id)
  WHERE profile_id IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS uq_collection_logs_idempotency
  ON money_kernel.collection_logs (tenant_id, idempotency_key)
  WHERE idempotency_key IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS uq_collection_logs_active_cheque
  ON money_kernel.collection_logs (tenant_id, lower(btrim(bank_name)), lower(btrim(cheque_number)))
  WHERE entry_kind = 'cheque'
    AND status IN ('in_hand', 'submitted')
    AND cheque_number IS NOT NULL
    AND bank_name IS NOT NULL;

-- ---------------------------------------------------------------------------
-- 2. RLS & Table Grants
-- ---------------------------------------------------------------------------

ALTER TABLE money_kernel.collection_logs ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS mk_collection_logs_select ON money_kernel.collection_logs;
CREATE POLICY mk_collection_logs_select ON money_kernel.collection_logs
  FOR SELECT TO authenticated
  USING (
    tenant_id = (SELECT public.auth_tenant_id())
    AND (SELECT money_kernel.can_read_money_kernel((SELECT public.auth_tenant_id())))
  );

REVOKE INSERT, UPDATE, DELETE ON money_kernel.collection_logs FROM PUBLIC, anon, authenticated;
GRANT SELECT ON money_kernel.collection_logs TO authenticated;
GRANT ALL ON money_kernel.collection_logs TO service_role;

-- ---------------------------------------------------------------------------
-- 3. Internal Helper: Lazy per-tenant "External Collections" profile
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION money_kernel.fn_ensure_external_collections_profile(
  p_tenant_id bigint
) RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_profile_id bigint;
BEGIN
  SELECT pr.id INTO v_profile_id
  FROM public.profiles pr
  WHERE pr.tenant_id = p_tenant_id
    AND pr.profile_type = 'customer'::public.profile_party_type
    AND pr.subject_id = 0
    AND pr.deleted_at IS NULL
  LIMIT 1;

  IF v_profile_id IS NULL THEN
    v_profile_id := public.upsert_profile_for_party(
      p_tenant_id,
      'customer'::public.profile_party_type,
      0,
      'External Collections',
      NULL,
      NULL,
      '+880',
      NULL,
      false,
      NULL,
      true,
      NULL
    );
  END IF;

  RETURN v_profile_id;
END;
$$;

-- ---------------------------------------------------------------------------
-- 4. RPC: rpc_create_collection_log
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.rpc_create_collection_log(
  p_payload jsonb
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_tenant_id       bigint := (p_payload ->> 'tenant_id')::bigint;
  v_entry_kind      text   := btrim(coalesce(p_payload ->> 'entry_kind', ''));
  v_profile_id      bigint := NULLIF(p_payload ->> 'profile_id', '')::bigint;
  v_ext_name        text   := nullif(btrim(coalesce(p_payload ->> 'external_name', '')), '');
  v_ext_phone       text   := nullif(btrim(coalesce(p_payload ->> 'external_phone', '')), '');
  v_ccy             text   := upper(btrim(coalesce(nullif(p_payload ->> 'currency_code', ''), 'BDT')));
  v_expected_amt    numeric(18, 4) := NULLIF(p_payload ->> 'expected_amount', '')::numeric;
  v_instrument_type text   := nullif(btrim(coalesce(p_payload ->> 'instrument_type', '')), '');
  v_cheque_no       text   := nullif(btrim(coalesce(p_payload ->> 'cheque_number', '')), '');
  v_bank_name       text   := nullif(btrim(coalesce(p_payload ->> 'bank_name', '')), '');
  v_cheque_date     date   := NULLIF(p_payload ->> 'cheque_date', '')::date;
  v_reminder_action text   := nullif(btrim(coalesce(p_payload ->> 'reminder_action', '')), '');
  v_scheduled_date  date   := NULLIF(p_payload ->> 'scheduled_date', '')::date;
  v_assigned_to     uuid   := NULLIF(p_payload ->> 'assigned_to', '')::uuid;
  v_notes           text   := nullif(btrim(coalesce(p_payload ->> 'notes', '')), '');
  v_idem_key        text   := nullif(btrim(coalesce(p_payload ->> 'idempotency_key', '')), '');
  v_meta            jsonb  := coalesce(p_payload -> 'meta', '{}'::jsonb);
  v_status          text;
  v_existing        money_kernel.collection_logs;
  v_row             money_kernel.collection_logs;
BEGIN
  IF v_tenant_id IS NULL THEN
    RAISE EXCEPTION 'invalid_arguments: tenant_id is required';
  END IF;

  PERFORM public.assert_kernel_money_access(v_tenant_id, 'deposit');

  IF v_entry_kind NOT IN ('cheque', 'cash_reminder') THEN
    RAISE EXCEPTION 'invalid_arguments: entry_kind must be cheque or cash_reminder';
  END IF;

  IF v_idem_key IS NOT NULL THEN
    SELECT * INTO v_existing
    FROM money_kernel.collection_logs
    WHERE tenant_id = v_tenant_id AND idempotency_key = v_idem_key;
    IF FOUND THEN
      RETURN to_jsonb(v_existing) || jsonb_build_object('idempotent', true);
    END IF;
  END IF;

  IF v_profile_id IS NOT NULL THEN
    PERFORM public.money_kernel_assert_profile_in_tenant(v_tenant_id, v_profile_id);
  ELSIF v_ext_name IS NULL THEN
    RAISE EXCEPTION 'invalid_arguments: profile_id or non-empty external_name is required';
  END IF;

  IF v_expected_amt IS NOT NULL AND v_expected_amt <= 0 THEN
    RAISE EXCEPTION 'invalid_amount: expected_amount must be > 0';
  END IF;

  IF v_entry_kind = 'cheque' THEN
    IF v_instrument_type IS NULL OR v_instrument_type NOT IN ('cheque', 'pay_order', 'beftn', 'deposit_slip') THEN
      RAISE EXCEPTION 'invalid_arguments: valid instrument_type is required for cheque';
    END IF;
    IF v_cheque_no IS NULL THEN
      RAISE EXCEPTION 'invalid_arguments: cheque_number is required for cheque';
    END IF;
    IF v_bank_name IS NULL THEN
      RAISE EXCEPTION 'invalid_arguments: bank_name is required for cheque';
    END IF;
    IF v_cheque_date IS NULL THEN
      RAISE EXCEPTION 'invalid_arguments: cheque_date is required for cheque';
    END IF;
    IF v_expected_amt IS NULL THEN
      RAISE EXCEPTION 'invalid_arguments: expected_amount is required for cheque';
    END IF;
    v_status := 'in_hand';
  ELSE
    IF v_reminder_action IS NULL OR v_reminder_action NOT IN ('call', 'visit') THEN
      RAISE EXCEPTION 'invalid_arguments: reminder_action (call or visit) is required for cash_reminder';
    END IF;
    IF v_scheduled_date IS NULL THEN
      RAISE EXCEPTION 'invalid_arguments: scheduled_date is required for cash_reminder';
    END IF;
    v_status := 'scheduled';
  END IF;

  INSERT INTO money_kernel.collection_logs (
    tenant_id,
    entry_kind,
    status,
    profile_id,
    external_name,
    external_phone,
    currency_code,
    expected_amount,
    instrument_type,
    cheque_number,
    bank_name,
    cheque_date,
    reminder_action,
    scheduled_date,
    assigned_to,
    idempotency_key,
    notes,
    meta,
    created_by
  ) VALUES (
    v_tenant_id,
    v_entry_kind,
    v_status,
    v_profile_id,
    CASE WHEN v_profile_id IS NULL THEN v_ext_name ELSE NULL END,
    CASE WHEN v_profile_id IS NULL THEN v_ext_phone ELSE NULL END,
    v_ccy,
    v_expected_amt,
    CASE WHEN v_entry_kind = 'cheque' THEN v_instrument_type ELSE NULL END,
    CASE WHEN v_entry_kind = 'cheque' THEN v_cheque_no ELSE NULL END,
    CASE WHEN v_entry_kind = 'cheque' THEN v_bank_name ELSE NULL END,
    CASE WHEN v_entry_kind = 'cheque' THEN v_cheque_date ELSE NULL END,
    CASE WHEN v_entry_kind = 'cash_reminder' THEN v_reminder_action ELSE NULL END,
    CASE WHEN v_entry_kind = 'cash_reminder' THEN v_scheduled_date ELSE NULL END,
    v_assigned_to,
    v_idem_key,
    v_notes,
    v_meta,
    auth.uid()
  )
  RETURNING * INTO v_row;

  RETURN to_jsonb(v_row);
END;
$$;

-- ---------------------------------------------------------------------------
-- 5. RPC: rpc_update_collection_log
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.rpc_update_collection_log(
  p_id      bigint,
  p_action  text,
  p_payload jsonb DEFAULT '{}'::jsonb
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_row        money_kernel.collection_logs;
  v_action     text := btrim(coalesce(p_action, ''));
  v_payload    jsonb := coalesce(p_payload, '{}'::jsonb);
  v_note       text := nullif(btrim(coalesce(v_payload ->> 'note', v_payload ->> 'notes', '')), '');
  v_new_date   date := NULLIF(v_payload ->> 'scheduled_date', '')::date;
  v_pay_status text;
  v_attempts   jsonb;
  v_reopen_st  text;
BEGIN
  IF p_id IS NULL THEN
    RAISE EXCEPTION 'invalid_arguments: id is required';
  END IF;

  SELECT * INTO v_row
  FROM money_kernel.collection_logs
  WHERE id = p_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: collection_log %', p_id;
  END IF;

  PERFORM public.assert_kernel_money_access(
    v_row.tenant_id,
    CASE WHEN v_action = 'revert_realization' THEN 'void' ELSE 'deposit' END
  );

  IF v_action = 'submit_cheque' THEN
    IF v_row.entry_kind <> 'cheque' OR v_row.status <> 'in_hand' THEN
      RAISE EXCEPTION 'invalid_state: submit_cheque requires cheque in_hand (current: % / %)', v_row.entry_kind, v_row.status;
    END IF;

    UPDATE money_kernel.collection_logs
    SET status = 'submitted',
        submitted_at = coalesce(NULLIF(v_payload ->> 'submitted_at', '')::timestamptz, now()),
        notes = coalesce(v_note, notes),
        updated_at = now()
    WHERE id = p_id
    RETURNING * INTO v_row;

  ELSIF v_action = 'bounce_cheque' THEN
    IF v_row.entry_kind <> 'cheque' OR v_row.status NOT IN ('in_hand', 'submitted') THEN
      RAISE EXCEPTION 'invalid_state: bounce_cheque requires cheque in_hand or submitted (current: % / %)', v_row.entry_kind, v_row.status;
    END IF;

    v_attempts := coalesce(v_row.meta -> 'attempts', '[]'::jsonb) || jsonb_build_array(
      jsonb_build_object(
        'action', 'bounced',
        'at', now(),
        'by', auth.uid(),
        'note', v_note
      )
    );

    UPDATE money_kernel.collection_logs
    SET status = 'bounced',
        notes = coalesce(v_note, notes),
        meta = jsonb_set(coalesce(meta, '{}'::jsonb), '{attempts}', v_attempts, true),
        updated_at = now()
    WHERE id = p_id
    RETURNING * INTO v_row;

  ELSIF v_action = 'reschedule' THEN
    IF v_row.entry_kind <> 'cash_reminder' OR v_row.status NOT IN ('scheduled', 'rescheduled', 'not_fulfilled') THEN
      RAISE EXCEPTION 'invalid_state: reschedule requires active cash_reminder (current: % / %)', v_row.entry_kind, v_row.status;
    END IF;
    IF v_new_date IS NULL THEN
      RAISE EXCEPTION 'invalid_arguments: scheduled_date is required for reschedule';
    END IF;

    v_attempts := coalesce(v_row.meta -> 'attempts', '[]'::jsonb) || jsonb_build_array(
      jsonb_build_object(
        'action', 'rescheduled',
        'at', now(),
        'by', auth.uid(),
        'scheduled_date', v_new_date,
        'note', v_note
      )
    );

    UPDATE money_kernel.collection_logs
    SET status = 'rescheduled',
        scheduled_date = v_new_date,
        notes = coalesce(v_note, notes),
        meta = jsonb_set(coalesce(meta, '{}'::jsonb), '{attempts}', v_attempts, true),
        updated_at = now()
    WHERE id = p_id
    RETURNING * INTO v_row;

  ELSIF v_action = 'mark_not_fulfilled' THEN
    IF v_row.entry_kind <> 'cash_reminder' OR v_row.status NOT IN ('scheduled', 'rescheduled', 'not_fulfilled') THEN
      RAISE EXCEPTION 'invalid_state: mark_not_fulfilled requires active cash_reminder (current: % / %)', v_row.entry_kind, v_row.status;
    END IF;

    v_attempts := coalesce(v_row.meta -> 'attempts', '[]'::jsonb) || jsonb_build_array(
      jsonb_build_object(
        'action', 'not_fulfilled',
        'at', now(),
        'by', auth.uid(),
        'scheduled_date', coalesce(v_new_date, v_row.scheduled_date),
        'note', v_note
      )
    );

    UPDATE money_kernel.collection_logs
    SET status = 'not_fulfilled',
        attempt_count = attempt_count + 1,
        scheduled_date = coalesce(v_new_date, scheduled_date),
        notes = coalesce(v_note, notes),
        meta = jsonb_set(coalesce(meta, '{}'::jsonb), '{attempts}', v_attempts, true),
        updated_at = now()
    WHERE id = p_id
    RETURNING * INTO v_row;

  ELSIF v_action = 'cancel' THEN
    IF (v_row.entry_kind = 'cheque' AND v_row.status NOT IN ('in_hand', 'submitted'))
       OR (v_row.entry_kind = 'cash_reminder' AND v_row.status NOT IN ('scheduled', 'rescheduled', 'not_fulfilled')) THEN
      RAISE EXCEPTION 'invalid_state: cannot cancel log in status %', v_row.status;
    END IF;

    UPDATE money_kernel.collection_logs
    SET status = 'cancelled',
        notes = coalesce(v_note, notes),
        updated_at = now()
    WHERE id = p_id
    RETURNING * INTO v_row;

  ELSIF v_action = 'revert_realization' THEN
    IF v_row.status NOT IN ('cashed', 'collected') THEN
      RAISE EXCEPTION 'invalid_state: revert_realization requires cashed or collected status (current: %)', v_row.status;
    END IF;

    IF v_row.deposit_pays_id IS NOT NULL THEN
      SELECT status INTO v_pay_status
      FROM money_kernel.pays
      WHERE id = v_row.deposit_pays_id AND tenant_id = v_row.tenant_id;

      IF v_pay_status IS DISTINCT FROM 'voided' THEN
        RAISE EXCEPTION 'invalid_state: deposit_pays_id % must be voided before reverting realization', v_row.deposit_pays_id;
      END IF;
    END IF;

    v_attempts := coalesce(v_row.meta -> 'attempts', '[]'::jsonb) || jsonb_build_array(
      jsonb_build_object(
        'action', 'revert_realization',
        'at', now(),
        'by', auth.uid(),
        'voided_deposit_pays_id', v_row.deposit_pays_id,
        'voided_payment_pays_id', v_row.payment_pays_id,
        'note', v_note
      )
    );

    IF v_row.entry_kind = 'cheque' THEN
      v_reopen_st := CASE WHEN v_row.submitted_at IS NOT NULL THEN 'submitted' ELSE 'in_hand' END;
    ELSE
      v_reopen_st := 'scheduled';
    END IF;

    UPDATE money_kernel.collection_logs
    SET status = v_reopen_st,
        collected_amount = NULL,
        collected_at = NULL,
        collected_by = NULL,
        deposit_pays_id = NULL,
        payment_pays_id = NULL,
        notes = coalesce(v_note, notes),
        meta = jsonb_set(coalesce(meta, '{}'::jsonb), '{attempts}', v_attempts, true),
        updated_at = now()
    WHERE id = p_id
    RETURNING * INTO v_row;

  ELSIF v_action = 'edit' THEN
    IF (v_row.entry_kind = 'cheque' AND v_row.status NOT IN ('in_hand', 'submitted'))
       OR (v_row.entry_kind = 'cash_reminder' AND v_row.status NOT IN ('scheduled', 'rescheduled', 'not_fulfilled')) THEN
      RAISE EXCEPTION 'invalid_state: cannot edit log in status %', v_row.status;
    END IF;

    DECLARE
      v_edit_profile_id  bigint := CASE WHEN v_payload ? 'profile_id' THEN NULLIF(v_payload ->> 'profile_id', '')::bigint ELSE v_row.profile_id END;
      v_edit_ext_name    text   := CASE WHEN v_payload ? 'external_name' THEN nullif(btrim(coalesce(v_payload ->> 'external_name', '')), '') ELSE v_row.external_name END;
      v_edit_ext_phone   text   := CASE WHEN v_payload ? 'external_phone' THEN nullif(btrim(coalesce(v_payload ->> 'external_phone', '')), '') ELSE v_row.external_phone END;
      v_edit_expected    numeric(18, 4) := CASE WHEN v_payload ? 'expected_amount' THEN NULLIF(v_payload ->> 'expected_amount', '')::numeric ELSE v_row.expected_amount END;
      v_edit_inst_type   text   := CASE WHEN v_payload ? 'instrument_type' THEN nullif(btrim(coalesce(v_payload ->> 'instrument_type', '')), '') ELSE v_row.instrument_type END;
      v_edit_cheque_no   text   := CASE WHEN v_payload ? 'cheque_number' THEN nullif(btrim(coalesce(v_payload ->> 'cheque_number', '')), '') ELSE v_row.cheque_number END;
      v_edit_bank_name   text   := CASE WHEN v_payload ? 'bank_name' THEN nullif(btrim(coalesce(v_payload ->> 'bank_name', '')), '') ELSE v_row.bank_name END;
      v_edit_cheque_date date   := CASE WHEN v_payload ? 'cheque_date' THEN NULLIF(v_payload ->> 'cheque_date', '')::date ELSE v_row.cheque_date END;
      v_edit_rem_action  text   := CASE WHEN v_payload ? 'reminder_action' THEN nullif(btrim(coalesce(v_payload ->> 'reminder_action', '')), '') ELSE v_row.reminder_action END;
      v_edit_sched_date  date   := CASE WHEN v_payload ? 'scheduled_date' THEN NULLIF(v_payload ->> 'scheduled_date', '')::date ELSE v_row.scheduled_date END;
      v_edit_notes       text   := CASE WHEN v_payload ? 'notes' THEN nullif(btrim(coalesce(v_payload ->> 'notes', '')), '') ELSE v_row.notes END;
    BEGIN
      IF v_edit_profile_id IS NOT NULL THEN
        PERFORM public.money_kernel_assert_profile_in_tenant(v_row.tenant_id, v_edit_profile_id);
        v_edit_ext_name := NULL;
        v_edit_ext_phone := NULL;
      ELSIF v_edit_ext_name IS NULL THEN
        RAISE EXCEPTION 'invalid_arguments: profile_id or non-empty external_name is required';
      END IF;

      IF v_edit_expected IS NOT NULL AND v_edit_expected <= 0 THEN
        RAISE EXCEPTION 'invalid_amount: expected_amount must be > 0';
      END IF;

      IF v_row.entry_kind = 'cheque' THEN
        IF v_edit_inst_type IS NULL OR v_edit_inst_type NOT IN ('cheque', 'pay_order', 'beftn', 'deposit_slip') THEN
          RAISE EXCEPTION 'invalid_arguments: valid instrument_type is required for cheque';
        END IF;
        IF v_edit_cheque_no IS NULL THEN
          RAISE EXCEPTION 'invalid_arguments: cheque_number is required for cheque';
        END IF;
        IF v_edit_bank_name IS NULL THEN
          RAISE EXCEPTION 'invalid_arguments: bank_name is required for cheque';
        END IF;
        IF v_edit_cheque_date IS NULL THEN
          RAISE EXCEPTION 'invalid_arguments: cheque_date is required for cheque';
        END IF;
        IF v_edit_expected IS NULL THEN
          RAISE EXCEPTION 'invalid_arguments: expected_amount is required for cheque';
        END IF;
      ELSE
        IF v_edit_rem_action IS NULL OR v_edit_rem_action NOT IN ('call', 'visit') THEN
          RAISE EXCEPTION 'invalid_arguments: reminder_action (call or visit) is required for cash_reminder';
        END IF;
        IF v_edit_sched_date IS NULL THEN
          RAISE EXCEPTION 'invalid_arguments: scheduled_date is required for cash_reminder';
        END IF;
      END IF;

      UPDATE money_kernel.collection_logs
      SET profile_id = v_edit_profile_id,
          external_name = v_edit_ext_name,
          external_phone = v_edit_ext_phone,
          expected_amount = v_edit_expected,
          instrument_type = CASE WHEN entry_kind = 'cheque' THEN v_edit_inst_type ELSE NULL END,
          cheque_number = CASE WHEN entry_kind = 'cheque' THEN v_edit_cheque_no ELSE NULL END,
          bank_name = CASE WHEN entry_kind = 'cheque' THEN v_edit_bank_name ELSE NULL END,
          cheque_date = CASE WHEN entry_kind = 'cheque' THEN v_edit_cheque_date ELSE NULL END,
          reminder_action = CASE WHEN entry_kind = 'cash_reminder' THEN v_edit_rem_action ELSE NULL END,
          scheduled_date = CASE WHEN entry_kind = 'cash_reminder' THEN v_edit_sched_date ELSE NULL END,
          notes = v_edit_notes,
          updated_at = now()
      WHERE id = p_id
      RETURNING * INTO v_row;
    END;

  ELSE
    RAISE EXCEPTION 'invalid_arguments: unknown action %', p_action;
  END IF;

  RETURN to_jsonb(v_row);
END;
$$;

-- ---------------------------------------------------------------------------
-- 6. RPC: rpc_realize_collection_log
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.rpc_realize_collection_log(
  p_payload jsonb
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_tenant_id         bigint := (p_payload ->> 'tenant_id')::bigint;
  v_id                bigint := (p_payload ->> 'id')::bigint;
  v_collected_amt     numeric(18, 4) := NULLIF(p_payload ->> 'collected_amount', '')::numeric;
  v_collection_method text   := nullif(btrim(coalesce(p_payload ->> 'collection_method', '')), '');
  v_collected_at      timestamptz := coalesce(NULLIF(p_payload ->> 'collected_at', '')::timestamptz, now());
  v_allocations       jsonb  := p_payload -> 'allocations';
  v_has_allocations   boolean := v_allocations IS NOT NULL AND jsonb_typeof(v_allocations) = 'array' AND jsonb_array_length(v_allocations) > 0;
  v_create_remainder  boolean := coalesce((p_payload ->> 'create_remainder_reminder')::boolean, false);
  v_next_sched_date   date   := NULLIF(p_payload ->> 'next_scheduled_date', '')::date;
  v_note              text   := nullif(btrim(coalesce(p_payload ->> 'note', p_payload ->> 'notes', '')), '');
  v_idem_key          text   := nullif(btrim(coalesce(p_payload ->> 'idempotency_key', '')), '');
  v_row               money_kernel.collection_logs;
  v_target_profile_id bigint;
  v_bd_bank_id        bigint;
  v_method_code       text;
  v_meta              jsonb;
  v_dep_res           jsonb;
  v_deposit_pays_id   bigint;
  v_payment_pays_id   bigint;
  v_new_status        text;
  v_remainder         numeric(18, 4);
  v_child_id          bigint;
  v_deposit_idem      text;
  v_main_bdt_bundle_id bigint;
BEGIN
  IF v_tenant_id IS NULL OR v_id IS NULL THEN
    RAISE EXCEPTION 'invalid_arguments: tenant_id and id are required';
  END IF;

  PERFORM public.assert_kernel_money_access(v_tenant_id, 'deposit');

  SELECT * INTO v_row
  FROM money_kernel.collection_logs
  WHERE id = v_id AND tenant_id = v_tenant_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: collection_log % in tenant %', v_id, v_tenant_id;
  END IF;

  -- Idempotent replay if already realized with the same key
  IF v_idem_key IS NOT NULL
     AND v_row.status IN ('cashed', 'collected')
     AND (v_row.meta ->> 'realize_idempotency_key') = v_idem_key THEN
    RETURN to_jsonb(v_row) || jsonb_build_object('idempotent', true);
  END IF;

  IF (v_row.entry_kind = 'cheque' AND v_row.status NOT IN ('in_hand', 'submitted'))
     OR (v_row.entry_kind = 'cash_reminder' AND v_row.status NOT IN ('scheduled', 'rescheduled', 'not_fulfilled')) THEN
    RAISE EXCEPTION 'invalid_state: collection_log % cannot be realized from status %', v_id, v_row.status;
  END IF;

  IF v_collected_amt IS NULL AND v_row.entry_kind = 'cheque' THEN
    v_collected_amt := v_row.expected_amount;
  END IF;

  IF v_collected_amt IS NULL OR v_collected_amt <= 0 THEN
    RAISE EXCEPTION 'invalid_amount: collected_amount must be > 0';
  END IF;

  IF v_row.profile_id IS NOT NULL THEN
    PERFORM public.money_kernel_assert_profile_in_tenant(v_tenant_id, v_row.profile_id);
    v_target_profile_id := v_row.profile_id;
  ELSE
    IF v_has_allocations THEN
      RAISE EXCEPTION 'invalid_arguments: bill allocations are not supported for external collection logs';
    END IF;
    v_target_profile_id := money_kernel.fn_ensure_external_collections_profile(v_tenant_id);
  END IF;

  v_method_code := coalesce(
    v_collection_method,
    v_row.instrument_type,
    CASE WHEN v_row.entry_kind = 'cheque' THEN 'cheque' ELSE 'cash' END
  );

  IF v_row.bank_name IS NOT NULL THEN
    SELECT bb.id INTO v_bd_bank_id
    FROM public.bd_banks bb
    WHERE lower(btrim(bb.name)) = lower(btrim(v_row.bank_name))
    LIMIT 1;
  END IF;

  v_meta := jsonb_strip_nulls(jsonb_build_object(
    'collection_log_id', v_row.id,
    'entry_kind', v_row.entry_kind,
    'method_code', v_method_code,
    'collection_method', v_method_code,
    'instrument_type', v_row.instrument_type,
    'cheque_number', v_row.cheque_number,
    'cheque_date', v_row.cheque_date,
    'instrument_date', v_row.cheque_date,
    'bank_name', v_row.bank_name,
    'bd_bank_id', v_bd_bank_id,
    'paid_on', (v_collected_at AT TIME ZONE 'Asia/Dhaka')::date,
    'external_name', v_row.external_name,
    'external_phone', v_row.external_phone,
    'note', coalesce(v_note, v_row.notes),
    'notes', coalesce(v_note, v_row.notes)
  ));

  IF v_idem_key IS NOT NULL THEN
    v_deposit_idem := 'cl-realize-' || v_row.id || '-' || v_idem_key;
  ELSE
    v_deposit_idem := 'cl-realize-' || v_row.id || '-' || extract(epoch FROM clock_timestamp())::text;
  END IF;

  IF upper(btrim(coalesce(v_row.currency_code, 'BDT'))) = 'BDT' THEN
    v_main_bdt_bundle_id := public.fn_provision_kernel_cashbook_currency(
      v_tenant_id, v_target_profile_id, 'BDT', 'main', 1
    );
  END IF;

  IF v_has_allocations THEN
    v_dep_res := public.rpc_collect_and_pay_bills(
      v_tenant_id,
      v_target_profile_id,
      v_collected_amt,
      v_allocations,
      v_row.currency_code,
      v_main_bdt_bundle_id,
      NULL,
      NULL,
      v_meta,
      v_meta,
      v_deposit_idem
    );
    v_deposit_pays_id := (v_dep_res ->> 'deposit_pays_id')::bigint;
    v_payment_pays_id := (v_dep_res ->> 'pays_id')::bigint;
  ELSE
    v_dep_res := public.rpc_deposit(
      v_tenant_id,
      v_target_profile_id,
      v_collected_amt,
      v_row.currency_code,
      v_main_bdt_bundle_id,
      v_meta,
      v_deposit_idem,
      NULL,
      'main'
    );
    v_deposit_pays_id := (v_dep_res ->> 'pays_id')::bigint;
    v_payment_pays_id := NULL;
  END IF;

  v_new_status := CASE WHEN v_row.entry_kind = 'cheque' THEN 'cashed' ELSE 'collected' END;

  UPDATE money_kernel.collection_logs
  SET status = v_new_status,
      collected_amount = v_collected_amt,
      collection_method = coalesce(v_collection_method, collection_method, instrument_type),
      collected_at = v_collected_at,
      collected_by = auth.uid(),
      deposit_pays_id = v_deposit_pays_id,
      payment_pays_id = v_payment_pays_id,
      notes = coalesce(v_note, notes),
      meta = CASE
        WHEN v_idem_key IS NOT NULL THEN jsonb_set(coalesce(meta, '{}'::jsonb), '{realize_idempotency_key}', to_jsonb(v_idem_key), true)
        ELSE meta
      END,
      updated_at = now()
  WHERE id = v_row.id
  RETURNING * INTO v_row;

  -- Optional partial-payment remainder child reminder
  IF v_create_remainder
     AND v_row.entry_kind = 'cash_reminder'
     AND v_row.expected_amount IS NOT NULL THEN
    v_remainder := round(v_row.expected_amount - v_collected_amt, 4);
    IF v_remainder > 0 THEN
      INSERT INTO money_kernel.collection_logs (
        tenant_id,
        entry_kind,
        status,
        profile_id,
        external_name,
        external_phone,
        currency_code,
        expected_amount,
        reminder_action,
        scheduled_date,
        assigned_to,
        parent_log_id,
        notes,
        created_by
      ) VALUES (
        v_row.tenant_id,
        'cash_reminder',
        'scheduled',
        v_row.profile_id,
        v_row.external_name,
        v_row.external_phone,
        v_row.currency_code,
        v_remainder,
        coalesce(v_row.reminder_action, 'call'),
        coalesce(v_next_sched_date, CURRENT_DATE + 1),
        v_row.assigned_to,
        v_row.id,
        v_note,
        auth.uid()
      )
      RETURNING id INTO v_child_id;
    END IF;
  END IF;

  RETURN to_jsonb(v_row) || jsonb_strip_nulls(jsonb_build_object('remainder_log_id', v_child_id));
END;
$$;

-- ---------------------------------------------------------------------------
-- 7. RPC: rpc_daily_collection_log & rpc_list_collection_logs
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.rpc_daily_collection_log(
  p_tenant_id bigint,
  p_from_date date DEFAULT NULL,
  p_to_date   date DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_today date := money_kernel.fn_tenant_payment_date(p_tenant_id);
  v_from  date := coalesce(p_from_date, v_today);
  v_to    date := coalesce(p_to_date, v_from);
  v_tmp   date;
  v_items jsonb;
  v_total numeric(18, 4);
BEGIN
  PERFORM money_kernel.assert_kernel_money_read(p_tenant_id);

  IF v_from > v_to THEN
    v_tmp := v_from;
    v_from := v_to;
    v_to := v_tmp;
  END IF;

  SELECT
    coalesce(jsonb_agg(row_to_json(t) ORDER BY t.collected_at DESC, t.id DESC), '[]'::jsonb),
    coalesce(sum(t.collected_amount), 0)
  INTO v_items, v_total
  FROM (
    SELECT
      cl.id,
      cl.tenant_id,
      cl.entry_kind,
      cl.status,
      cl.profile_id,
      pr.name AS profile_name,
      pr.phone AS profile_phone,
      cl.external_name,
      cl.external_phone,
      cl.currency_code,
      cl.expected_amount,
      cl.collected_amount,
      cl.instrument_type,
      cl.cheque_number,
      cl.bank_name,
      cl.cheque_date,
      cl.reminder_action,
      cl.collection_method,
      cl.collected_at,
      cl.deposit_pays_id,
      cl.payment_pays_id,
      cl.notes
    FROM money_kernel.collection_logs cl
    LEFT JOIN public.profiles pr ON pr.id = cl.profile_id
    WHERE cl.tenant_id = p_tenant_id
      AND cl.status IN ('cashed', 'collected')
      AND cl.collected_at IS NOT NULL
      AND (cl.collected_at AT TIME ZONE 'Asia/Dhaka')::date BETWEEN v_from AND v_to
  ) t;

  RETURN jsonb_build_object(
    'from_date', v_from,
    'to_date', v_to,
    'total_collected', v_total,
    'items', v_items
  );
END;
$$;

DROP FUNCTION IF EXISTS public.rpc_list_collection_logs(bigint, text, text, date, date);
CREATE OR REPLACE FUNCTION public.rpc_list_collection_logs(
  p_tenant_id bigint,
  p_tab       text DEFAULT 'today_overdue',
  p_search    text DEFAULT NULL,
  p_from_date date DEFAULT NULL,
  p_to_date   date DEFAULT NULL,
  p_limit     integer DEFAULT 50,
  p_cursor    jsonb DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_today       date := money_kernel.fn_tenant_payment_date(p_tenant_id);
  v_tab         text := btrim(coalesce(p_tab, 'today_overdue'));
  v_search      text := nullif(btrim(coalesce(p_search, '')), '');
  v_from        date := p_from_date;
  v_to          date := coalesce(p_to_date, p_from_date);
  v_tmp         date;
  v_limit       integer := least(greatest(coalesce(p_limit, 50), 1), 200);
  v_cursor_date date := NULLIF(p_cursor ->> 'sort_date', '')::date;
  v_cursor_id   bigint := NULLIF(p_cursor ->> 'id', '')::bigint;
  v_items       jsonb;
  v_has_more    boolean := false;
  v_next_cursor jsonb := NULL;
  v_cnt         integer;
BEGIN
  PERFORM money_kernel.assert_kernel_money_read(p_tenant_id);

  IF v_from IS NOT NULL AND v_to IS NOT NULL AND v_from > v_to THEN
    v_tmp := v_from;
    v_from := v_to;
    v_to := v_tmp;
  END IF;

  WITH base AS (
    SELECT
      cl.id,
      cl.tenant_id,
      cl.entry_kind,
      cl.status,
      cl.profile_id,
      pr.name AS profile_name,
      pr.phone AS profile_phone,
      cl.external_name,
      cl.external_phone,
      cl.currency_code,
      cl.expected_amount,
      cl.collected_amount,
      cl.instrument_type,
      cl.cheque_number,
      cl.bank_name,
      cl.cheque_date,
      cl.submitted_at,
      cl.reminder_action,
      cl.scheduled_date,
      cl.assigned_to,
      cl.collection_method,
      cl.collected_at,
      cl.deposit_pays_id,
      cl.payment_pays_id,
      cl.parent_log_id,
      cl.attempt_count,
      cl.notes,
      cl.meta,
      cl.created_at,
      coalesce(cl.cheque_date, cl.scheduled_date, (cl.collected_at AT TIME ZONE 'Asia/Dhaka')::date, '9999-12-31'::date) AS sort_date
    FROM money_kernel.collection_logs cl
    LEFT JOIN public.profiles pr ON pr.id = cl.profile_id
    WHERE cl.tenant_id = p_tenant_id
      AND (
        (v_tab = 'today_overdue' AND (
          (cl.entry_kind = 'cheque' AND cl.status IN ('in_hand', 'submitted') AND cl.cheque_date <= v_today)
          OR
          (cl.entry_kind = 'cash_reminder' AND cl.status IN ('scheduled', 'rescheduled') AND cl.scheduled_date <= v_today)
        ))
        OR
        (v_tab = 'uncashed_cheques' AND cl.entry_kind = 'cheque' AND cl.status IN ('in_hand', 'submitted', 'bounced'))
        OR
        (v_tab = 'all' AND (
          v_from IS NULL
          OR coalesce(cl.cheque_date, cl.scheduled_date, (cl.collected_at AT TIME ZONE 'Asia/Dhaka')::date) BETWEEN v_from AND v_to
        ))
      )
      AND (
        v_search IS NULL
        OR pr.name ILIKE '%' || v_search || '%'
        OR cl.external_name ILIKE '%' || v_search || '%'
        OR cl.cheque_number ILIKE '%' || v_search || '%'
        OR cl.bank_name ILIKE '%' || v_search || '%'
      )
  ),
  paged AS (
    SELECT *
    FROM base b
    WHERE (
      v_cursor_date IS NULL
      OR v_cursor_id IS NULL
      OR b.sort_date > v_cursor_date
      OR (b.sort_date = v_cursor_date AND b.id < v_cursor_id)
    )
    ORDER BY b.sort_date ASC, b.id DESC
    LIMIT v_limit + 1
  ),
  trimmed AS (
    SELECT *
    FROM paged
    LIMIT v_limit
  )
  SELECT
    coalesce(jsonb_agg(row_to_json(t) ORDER BY t.sort_date ASC, t.id DESC), '[]'::jsonb),
    (SELECT count(*) FROM paged) > v_limit,
    (
      SELECT jsonb_build_object('sort_date', t2.sort_date, 'id', t2.id)
      FROM trimmed t2
      ORDER BY t2.sort_date DESC, t2.id ASC
      LIMIT 1
    )
  INTO v_items, v_has_more, v_next_cursor
  FROM trimmed t;

  IF NOT v_has_more THEN
    v_next_cursor := NULL;
  END IF;

  RETURN jsonb_build_object(
    'items', v_items,
    'has_more', v_has_more,
    'next_cursor', v_next_cursor
  );
END;
$$;

-- ---------------------------------------------------------------------------
-- 7b. RPC: rpc_collection_log_dashboard_summary
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.rpc_collection_log_dashboard_summary(
  p_tenant_id bigint
) RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_today     date := money_kernel.fn_tenant_payment_date(p_tenant_id);
  v_yesterday date := v_today - 1;
  v_tomorrow  date := v_today + 1;
  v_overdue   integer := 0;
  v_yest_cnt  integer := 0;
  v_today_cnt integer := 0;
  v_tom_cnt   integer := 0;
BEGIN
  PERFORM money_kernel.assert_kernel_money_read(p_tenant_id);

  WITH active_items AS (
    SELECT cl.cheque_date AS target_date
    FROM money_kernel.collection_logs cl
    WHERE cl.tenant_id = p_tenant_id
      AND cl.entry_kind = 'cheque'
      AND cl.status IN ('in_hand', 'submitted')
      AND cl.cheque_date IS NOT NULL
      AND cl.cheque_date <= v_tomorrow

    UNION ALL

    SELECT cl.scheduled_date AS target_date
    FROM money_kernel.collection_logs cl
    WHERE cl.tenant_id = p_tenant_id
      AND cl.entry_kind = 'cash_reminder'
      AND cl.status IN ('scheduled', 'rescheduled')
      AND cl.scheduled_date IS NOT NULL
      AND cl.scheduled_date <= v_tomorrow
  )
  SELECT
    count(*) FILTER (WHERE target_date <  v_yesterday)::integer,
    count(*) FILTER (WHERE target_date =  v_yesterday)::integer,
    count(*) FILTER (WHERE target_date =  v_today)::integer,
    count(*) FILTER (WHERE target_date =  v_tomorrow)::integer
  INTO v_overdue, v_yest_cnt, v_today_cnt, v_tom_cnt
  FROM active_items;

  RETURN jsonb_build_object(
    'as_of_date', v_today,
    'overdue',    coalesce(v_overdue, 0),
    'yesterday',  coalesce(v_yest_cnt, 0),
    'today',      coalesce(v_today_cnt, 0),
    'tomorrow',   coalesce(v_tom_cnt, 0)
  );
END;
$$;

-- ---------------------------------------------------------------------------
-- 8. Function Execute Grants Lockdown
-- ---------------------------------------------------------------------------

REVOKE ALL ON FUNCTION money_kernel.fn_ensure_external_collections_profile(bigint) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION money_kernel.fn_ensure_external_collections_profile(bigint) TO service_role;

DO $$
DECLARE
  r record;
BEGIN
  FOR r IN
    SELECT p.proname, pg_get_function_identity_arguments(p.oid) AS args
      FROM pg_proc p
      JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public'
       AND p.proname IN (
         'rpc_create_collection_log',
         'rpc_update_collection_log',
         'rpc_realize_collection_log',
         'rpc_daily_collection_log',
         'rpc_list_collection_logs',
         'rpc_collection_log_dashboard_summary'
       )
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%I(%s) FROM PUBLIC, anon', r.proname, r.args);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated, service_role', r.proname, r.args);
  END LOOP;
END;
$$;
