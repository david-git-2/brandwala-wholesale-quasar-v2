DROP FUNCTION IF EXISTS public.create_pp_cargo_bill_from_shipment(bigint, bigint, numeric, text, text);
DROP FUNCTION IF EXISTS public.update_pp_cargo_bill_draft(bigint, bigint, numeric, text, text);

CREATE OR REPLACE FUNCTION "public"."get_pp_shipment"(
    "p_tenant_id" bigint,
    "p_shipment_id" bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_row  public.pp_shipment%ROWTYPE;
  v_base jsonb;
  v_bill money_kernel.bills%ROWTYPE;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_row
  FROM public.pp_shipment s
  WHERE s.id = p_shipment_id
    AND s.tenant_id = p_tenant_id
    AND s.deleted_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Shipment not found' USING ERRCODE = 'P0002';
  END IF;

  v_base := public._pp_shipment_to_json(v_row);

  IF v_row.cargo_bill_id IS NULL THEN
    RETURN v_base;
  END IF;

  SELECT * INTO v_bill
  FROM money_kernel.bills b
  WHERE b.id = v_row.cargo_bill_id
    AND b.tenant_id = p_tenant_id;

  IF NOT FOUND THEN
    RETURN v_base;
  END IF;

  RETURN v_base || jsonb_build_object(
    'cargo_bill_invoice_no', v_bill.invoice_no,
    'cargo_bill_status', v_bill.status,
    'cargo_bill_currency_code', v_bill.currency_code,
    'cargo_bill_total_amount', v_bill.total_amount,
    'cargo_bill_note', v_bill.note,
    'cargo_bill_date', v_bill.invoice_date,
    'cargo_bill_cargo_invoice_no', nullif(v_bill.meta->>'cargo_invoice_no', '')
  );
END;
$$;

CREATE OR REPLACE FUNCTION "public"."create_pp_cargo_bill_from_shipment"(
    "p_tenant_id" bigint,
    "p_shipment_id" bigint,
    "p_amount" numeric,
    "p_currency_code" "text",
    "p_note" "text" DEFAULT NULL::"text",
    "p_invoice_date" date DEFAULT NULL::date,
    "p_cargo_invoice_no" "text" DEFAULT NULL::"text"
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_ship            public.pp_shipment%ROWTYPE;
  v_cargo_group_id  bigint;
  v_to_profile      bigint;
  v_from_profile    bigint;
  v_currency        text;
  v_amount          numeric;
  v_payload         jsonb;
  v_result          jsonb;
  v_bill_id         bigint;
  v_idem            text;
  v_note            text;
  v_cargo_inv_no    text;
  v_meta            jsonb;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  v_amount := coalesce(p_amount, 0);
  IF v_amount <= 0 THEN
    RAISE EXCEPTION 'invalid_arguments: amount must be positive';
  END IF;

  v_currency := upper(btrim(coalesce(p_currency_code, 'GBP')));
  IF NOT EXISTS (SELECT 1 FROM public.global_currencies c WHERE c.code = v_currency) THEN
    RAISE EXCEPTION 'invalid_arguments: currency % not in global_currencies', v_currency;
  END IF;

  SELECT * INTO v_ship
  FROM public.pp_shipment s
  WHERE s.id = p_shipment_id
    AND s.tenant_id = p_tenant_id
    AND s.deleted_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Shipment not found' USING ERRCODE = 'P0002';
  END IF;

  IF v_ship.cargo_bill_id IS NOT NULL THEN
    RAISE EXCEPTION 'invalid_state: shipment % already has cargo bill %', p_shipment_id, v_ship.cargo_bill_id;
  END IF;

  v_cargo_group_id := v_ship.pp_cargo_group_id;
  IF v_cargo_group_id IS NULL THEN
    RAISE EXCEPTION 'invalid_state: shipment has no cargo group';
  END IF;

  SELECT g.profile_id INTO v_to_profile
  FROM public.pp_people_group g
  WHERE g.id = v_cargo_group_id
    AND g.tenant_id = p_tenant_id
    AND g.type = 'cargo'
    AND g.deleted_at IS NULL;

  IF v_to_profile IS NULL THEN
    RAISE EXCEPTION 'invalid_state: cargo group % has no profile', v_cargo_group_id;
  END IF;

  v_from_profile := public._shipment_cost_ap_ensure_public_from_profile(p_tenant_id);
  IF v_from_profile IS NULL THEN
    RAISE EXCEPTION 'invalid_state: tenant self profile missing';
  END IF;

  v_note := nullif(btrim(coalesce(p_note, '')), '');
  v_cargo_inv_no := nullif(btrim(coalesce(p_cargo_invoice_no, '')), '');
  v_idem := 'pp-cargo-ship-' || p_tenant_id::text || '-' || p_shipment_id::text;

  v_meta := jsonb_build_object(
    'pp_shipment_id', p_shipment_id,
    'shipment_code', v_ship.shipment_code,
    'pp_cargo_group_id', v_cargo_group_id
  );
  IF v_cargo_inv_no IS NOT NULL THEN
    v_meta := v_meta || jsonb_build_object('cargo_invoice_no', v_cargo_inv_no);
  END IF;

  v_payload := jsonb_build_object(
    'tenant_id', p_tenant_id,
    'kind', 'proxy_purchase_cargo',
    'currency_code', v_currency,
    'invoice_date', p_invoice_date,
    'from_profile_id', v_from_profile,
    'to_profile_id', v_to_profile,
    'counterparty_profile_id', v_to_profile,
    'source_type', 'proxy_purchase',
    'note', v_note,
    'idempotency_key', v_idem,
    'meta', v_meta,
    'lines', jsonb_build_array(
      jsonb_build_object(
        'item_kind', 'charge',
        'description', coalesce(v_ship.name, v_ship.shipment_code, 'Cargo'),
        'quantity', 1,
        'unit_price', round(v_amount, 2),
        'line_total', round(v_amount, 2),
        'source_entity', 'public.pp_shipment',
        'source_id', p_shipment_id::text,
        'meta', jsonb_build_object('pp_shipment_id', p_shipment_id)
      )
    )
  );

  v_result := public.rpc_create_bill(v_payload);
  v_bill_id := nullif(v_result->>'bill_id', '')::bigint;

  IF v_bill_id IS NULL THEN
    RAISE EXCEPTION 'create_bill_failed: missing bill_id';
  END IF;

  UPDATE public.pp_shipment s
  SET cargo_bill_id = v_bill_id,
      updated_at = now()
  WHERE s.id = p_shipment_id
    AND s.tenant_id = p_tenant_id;

  RETURN v_result || jsonb_build_object(
    'pp_shipment_id', p_shipment_id,
    'pp_cargo_group_id', v_cargo_group_id
  );
END;
$$;

ALTER FUNCTION "public"."create_pp_cargo_bill_from_shipment"(
  bigint, bigint, numeric, text, text, date, text
) OWNER TO "postgres";

GRANT EXECUTE ON FUNCTION "public"."create_pp_cargo_bill_from_shipment"(
  bigint, bigint, numeric, text, text, date, text
) TO "authenticated", "service_role";

CREATE OR REPLACE FUNCTION "public"."update_pp_cargo_bill_draft"(
    "p_tenant_id" bigint,
    "p_shipment_id" bigint,
    "p_amount" numeric,
    "p_currency_code" "text",
    "p_note" "text" DEFAULT NULL::"text",
    "p_invoice_date" date DEFAULT NULL::date,
    "p_cargo_invoice_no" "text" DEFAULT NULL::"text"
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_ship         public.pp_shipment%ROWTYPE;
  v_bill         money_kernel.bills%ROWTYPE;
  v_amount       numeric;
  v_currency     text;
  v_note         text;
  v_cargo_inv_no text;
  v_payload      jsonb;
  v_result       jsonb;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  v_amount := coalesce(p_amount, 0);
  IF v_amount <= 0 THEN
    RAISE EXCEPTION 'invalid_arguments: amount must be positive';
  END IF;

  v_currency := upper(btrim(coalesce(p_currency_code, 'GBP')));
  IF NOT EXISTS (SELECT 1 FROM public.global_currencies c WHERE c.code = v_currency) THEN
    RAISE EXCEPTION 'invalid_arguments: currency % not in global_currencies', v_currency;
  END IF;

  SELECT * INTO v_ship
  FROM public.pp_shipment s
  WHERE s.id = p_shipment_id
    AND s.tenant_id = p_tenant_id
    AND s.deleted_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Shipment not found' USING ERRCODE = 'P0002';
  END IF;

  IF v_ship.cargo_bill_id IS NULL THEN
    RAISE EXCEPTION 'invalid_state: shipment has no cargo bill';
  END IF;

  SELECT * INTO v_bill
  FROM money_kernel.bills b
  WHERE b.id = v_ship.cargo_bill_id
    AND b.tenant_id = p_tenant_id
    AND b.kind = 'proxy_purchase_cargo'
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: cargo bill %', v_ship.cargo_bill_id USING ERRCODE = 'P0002';
  END IF;

  IF v_bill.status <> 'draft' THEN
    RAISE EXCEPTION 'invalid_state: only draft bills can be updated (got %)', v_bill.status;
  END IF;

  v_note := nullif(btrim(coalesce(p_note, '')), '');
  v_cargo_inv_no := nullif(btrim(coalesce(p_cargo_invoice_no, '')), '');

  v_payload := jsonb_build_object(
    'currency_code', v_currency,
    'invoice_date', p_invoice_date,
    'note', v_note,
    'meta', jsonb_build_object('cargo_invoice_no', v_cargo_inv_no),
    'lines', jsonb_build_array(
      jsonb_build_object(
        'item_kind', 'charge',
        'description', coalesce(v_ship.name, v_ship.shipment_code, 'Cargo'),
        'quantity', 1,
        'unit_price', round(v_amount, 2),
        'line_total', round(v_amount, 2),
        'source_entity', 'public.pp_shipment',
        'source_id', p_shipment_id::text,
        'meta', jsonb_build_object('pp_shipment_id', p_shipment_id)
      )
    )
  );

  v_result := public.rpc_update_draft_bill_v2(p_tenant_id, v_ship.cargo_bill_id, v_payload);

  RETURN v_result || jsonb_build_object(
    'pp_shipment_id', p_shipment_id,
    'bill_id', v_ship.cargo_bill_id
  );
END;
$$;

ALTER FUNCTION "public"."update_pp_cargo_bill_draft"(
  bigint, bigint, numeric, text, text, date, text
) OWNER TO "postgres";

GRANT EXECUTE ON FUNCTION "public"."update_pp_cargo_bill_draft"(
  bigint, bigint, numeric, text, text, date, text
) TO "authenticated", "service_role";
