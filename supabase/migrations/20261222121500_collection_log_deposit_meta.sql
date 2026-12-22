-- Migration: Populate standard deposit/payment meta keys (method_code, cheque_date,
-- instrument_date, bd_bank_id, paid_on, note) when realizing collection logs.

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

  IF v_has_allocations THEN
    v_dep_res := public.rpc_collect_and_pay_bills(
      v_tenant_id,
      v_target_profile_id,
      v_collected_amt,
      v_allocations,
      v_row.currency_code,
      NULL,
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
      NULL,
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
