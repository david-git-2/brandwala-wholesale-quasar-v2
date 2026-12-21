-- Add 'edit' action to rpc_update_collection_log for active/unrealized collection logs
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

REVOKE ALL ON FUNCTION public.rpc_update_collection_log(bigint, text, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_update_collection_log(bigint, text, jsonb) TO authenticated, service_role;
