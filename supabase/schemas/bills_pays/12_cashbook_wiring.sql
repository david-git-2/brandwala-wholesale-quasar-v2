-- BP15 + BP16 + BP21 cashbook wiring (source for migrations).

DO $$ BEGIN
  CREATE TYPE public.cashbook_account_class AS ENUM ('tenant_asset', 'profile_custody');
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

ALTER TABLE public.cashbook_accounts
  ADD COLUMN IF NOT EXISTS account_class public.cashbook_account_class;

UPDATE public.cashbook_accounts
SET account_class = 'tenant_asset'::public.cashbook_account_class
WHERE account_class IS NULL AND entity_type = 'tenant';

UPDATE public.cashbook_accounts
SET account_class = 'profile_custody'::public.cashbook_account_class
WHERE account_class IS NULL AND entity_type <> 'tenant';

ALTER TABLE public.cashbook_accounts
  ALTER COLUMN account_class SET DEFAULT 'profile_custody'::public.cashbook_account_class;

ALTER TABLE public.cashbook_accounts
  ALTER COLUMN account_class SET NOT NULL;

ALTER TABLE public.cashbook_accounts DROP CONSTRAINT IF EXISTS cashbook_accounts_class_entity_check;
ALTER TABLE public.cashbook_accounts ADD CONSTRAINT cashbook_accounts_class_entity_check CHECK (
  (account_class = 'tenant_asset'::public.cashbook_account_class AND entity_type = 'tenant')
  OR (account_class = 'profile_custody'::public.cashbook_account_class AND entity_type <> 'tenant')
);

CREATE OR REPLACE FUNCTION public.cashbook_staff_can_view(p_tenant_id bigint) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO public
    AS $$
  SELECT
    public.is_superadmin()
    OR public.membership_has_module_action(public.resolve_books_tenant_id(p_tenant_id), 'cashbook', 'view')
    OR public.membership_has_module_action(p_tenant_id, 'cashbook', 'view')
    OR public.membership_has_module_action(public.resolve_books_tenant_id(p_tenant_id), 'payments', 'view')
    OR public.membership_has_module_action(p_tenant_id, 'payments', 'view')
    OR public.user_can_manage_books_tenant(public.resolve_books_tenant_id(p_tenant_id));
$$;

CREATE OR REPLACE FUNCTION public._kernel_open_lot_sum(
  p_books_id bigint,
  p_profile_id bigint,
  p_currency_code text
) RETURNS numeric(18, 4)
LANGUAGE sql
STABLE
SET search_path TO public, money_kernel
AS $$
  SELECT coalesce(sum(cb.amount), 0)::numeric(18, 4)
  FROM money_kernel.cash_bundles cb
  JOIN money_kernel.cash_locations cl ON cl.id = cb.cash_location_id
  JOIN money_kernel.cashbooks a ON a.id = cl.cashbook_id
  WHERE p_profile_id IS NOT NULL
    AND a.tenant_id = p_books_id
    AND a.profile_id = p_profile_id
    AND cb.closed_at IS NULL
    AND cb.currency_code = upper(coalesce(nullif(btrim(p_currency_code), ''), 'BDT'));
$$;

GRANT EXECUTE ON FUNCTION public._kernel_open_lot_sum(bigint, bigint, text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public."get_cashbook_account_balances"("p_tenant_id" bigint, "p_entity_type" text, "p_entity_id" bigint, "p_currency_code" text DEFAULT 'BDT'::text) RETURNS jsonb
    LANGUAGE "plpgsql" STABLE SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_result jsonb;
  v_books_id bigint;
  v_entity_id bigint;
  v_profile_id bigint;
  v_ccy text;
  v_lot numeric(18, 4);
BEGIN
  v_books_id := public.resolve_books_tenant_id(p_tenant_id);
  v_entity_id := p_entity_id;
  IF p_entity_type = 'tenant' THEN
    v_entity_id := v_books_id;
  END IF;

  v_profile_id := public._kernel_cashbook_money_profile_id(v_books_id, p_entity_type, p_entity_id);
  v_ccy := upper(coalesce(nullif(btrim(p_currency_code), ''), 'BDT'));
  v_lot := public._kernel_open_lot_sum(v_books_id, v_profile_id, v_ccy);

  SELECT jsonb_build_object(
    'tenant_id', v_books_id,
    'profile_id', v_profile_id,
    'entity_type', p_entity_type,
    'entity_id', v_entity_id,
    'currency_code', v_ccy,
    'available_balance', v_lot,
    'pending_balance', 0.0000,
    'locked_balance', 0.0000,
    'default_cashbook_point_id', w.default_cashbook_point_id,
    'default_cashbook_point_pot_id', w.default_cashbook_point_pot_id,
    'total_balance', v_lot,
    'account_class', coalesce(w.account_class::text, case when p_entity_type = 'tenant' then 'tenant_asset' else 'profile_custody' end)
  )
  INTO v_result
  FROM (SELECT 1) dummy
  LEFT JOIN public.cashbook_accounts w
    ON w.tenant_id = v_books_id
   AND (
     (v_profile_id IS NOT NULL AND w.profile_id = v_profile_id AND w.currency_code = v_ccy)
     OR (
       w.profile_id IS NULL
       AND w.entity_type = p_entity_type
       AND w.entity_id = v_entity_id
       AND w.currency_code = v_ccy
     )
   );

  RETURN v_result;
END;
$$;

CREATE OR REPLACE FUNCTION public."get_cashbook_detail_for_staff"("p_tenant_id" bigint, "p_entity_type" text, "p_entity_id" bigint, "p_currency_code" text DEFAULT 'BDT'::text) RETURNS jsonb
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

CREATE OR REPLACE FUNCTION public.list_cashbook_entities_for_staff(
  p_tenant_id bigint,
  p_entity_type text,
  p_search text DEFAULT NULL,
  p_limit integer DEFAULT 100,
  p_offset integer DEFAULT 0,
  p_currency_code text DEFAULT 'BDT'
)
RETURNS TABLE(
  entity_id bigint,
  entity_type text,
  name text,
  code text,
  caption text,
  available_balance numeric,
  pending_balance numeric,
  locked_balance numeric,
  total_balance numeric,
  source_uuid uuid,
  operating_tenant_id bigint,
  has_wallet_activity boolean
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO public
AS $$
DECLARE
  v_books_id bigint;
  v_search text;
  v_limit integer;
  v_offset integer;
  v_ccy text;
BEGIN
  IF p_entity_type NOT IN ('customer', 'vendor', 'courier', 'cargo_company', 'investor') THEN
    RAISE EXCEPTION 'Invalid entity_type %. Allowed: customer, vendor, courier, cargo_company, investor', p_entity_type;
  END IF;

  v_books_id := public.resolve_books_tenant_id(p_tenant_id);
  IF NOT public.cashbook_staff_can_view(p_tenant_id) THEN
    RETURN;
  END IF;

  v_search := nullif(trim(p_search), '');
  v_limit := greatest(least(coalesce(p_limit, 100), 500), 1);
  v_offset := greatest(coalesce(p_offset, 0), 0);
  v_ccy := upper(coalesce(nullif(btrim(p_currency_code), ''), 'BDT'));

  IF p_entity_type = 'customer' THEN
    RETURN QUERY
    SELECT
      pr.id,
      'customer'::text,
      CASE WHEN cg.name IS NOT NULL THEN cg.name || ' · ' || pr.name ELSE pr.name END,
      NULL::text,
      nullif(trim(concat_ws(' • ', pr.phone, pr.email)), ''),
      lots.amt,
      0.0000::numeric,
      0.0000::numeric,
      lots.amt,
      NULL::uuid,
      pr.operating_tenant_id,
      lots.amt > 0
    FROM public.profiles pr
    LEFT JOIN public.customer_groups cg ON cg.id = pr.customer_group_id
    CROSS JOIN LATERAL (
      SELECT public._kernel_open_lot_sum(v_books_id, pr.id, v_ccy) AS amt
    ) lots
    WHERE pr.profile_type = 'customer'::public.profile_party_type
      AND (
        pr.tenant_id = v_books_id
        OR pr.operating_tenant_id = v_books_id
        OR pr.operating_tenant_id IN (SELECT t.id FROM public.tenants t WHERE t.parent_id = v_books_id)
      )
      AND (
        v_search IS NULL
        OR pr.name ILIKE '%' || v_search || '%'
        OR coalesce(cg.name, '') ILIKE '%' || v_search || '%'
        OR coalesce(pr.phone, '') ILIKE '%' || v_search || '%'
        OR coalesce(pr.email, '') ILIKE '%' || v_search || '%'
      )
    ORDER BY 3 ASC, pr.id ASC
    LIMIT v_limit OFFSET v_offset;

  ELSIF p_entity_type = 'vendor' THEN
    RETURN QUERY
    SELECT
      v.id, 'vendor'::text, v.name, v.code,
      nullif(trim(concat_ws(' • ', v.phone, v.email)), ''),
      lots.amt, 0.0000::numeric, 0.0000::numeric, lots.amt,
      NULL::uuid, v.tenant_id, lots.amt > 0
    FROM public.vendors v
    CROSS JOIN LATERAL (
      SELECT public._kernel_open_lot_sum(
        v_books_id,
        public._kernel_cashbook_money_profile_id(v_books_id, 'vendor', v.id),
        v_ccy
      ) AS amt
    ) lots
    WHERE v.tenant_id = v_books_id
      AND (v_search IS NULL OR v.name ILIKE '%' || v_search || '%' OR coalesce(v.code, '') ILIKE '%' || v_search || '%')
    ORDER BY v.name ASC, v.id ASC
    LIMIT v_limit OFFSET v_offset;

  ELSIF p_entity_type = 'cargo_company' THEN
    RETURN QUERY
    SELECT
      c.id, 'cargo_company'::text, c.name, c.code,
      nullif(trim(concat_ws(' • ', c.phone, c.email)), ''),
      lots.amt, 0.0000::numeric, 0.0000::numeric, lots.amt,
      NULL::uuid, c.tenant_id, lots.amt > 0
    FROM public.cargo_companies c
    CROSS JOIN LATERAL (
      SELECT public._kernel_open_lot_sum(
        v_books_id,
        public._kernel_cashbook_money_profile_id(v_books_id, 'cargo_company', c.id),
        v_ccy
      ) AS amt
    ) lots
    WHERE c.tenant_id = v_books_id
      AND (v_search IS NULL OR c.name ILIKE '%' || v_search || '%' OR coalesce(c.code, '') ILIKE '%' || v_search || '%')
    ORDER BY c.name ASC, c.id ASC
    LIMIT v_limit OFFSET v_offset;

  ELSIF p_entity_type = 'courier' THEN
    RETURN QUERY
    SELECT
      cs.wallet_entity_id,
      'courier'::text,
      cs.name,
      upper(cs.code),
      coalesce(nullif(trim(cs.notes), ''), 'Courier service'),
      lots.amt, 0.0000::numeric, 0.0000::numeric, lots.amt,
      cs.id,
      coalesce(cs.tenant_id, v_books_id),
      lots.amt > 0
    FROM public.courier_services cs
    CROSS JOIN LATERAL (
      SELECT public._kernel_open_lot_sum(
        v_books_id,
        public._kernel_cashbook_money_profile_id(v_books_id, 'courier', cs.wallet_entity_id),
        v_ccy
      ) AS amt
    ) lots
    WHERE cs.is_active = true
      AND cs.wallet_entity_id IS NOT NULL
      AND (cs.tenant_id IS NULL OR cs.tenant_id = v_books_id
           OR cs.tenant_id IN (SELECT t.id FROM public.tenants t WHERE t.parent_id = v_books_id))
      AND (v_search IS NULL OR cs.name ILIKE '%' || v_search || '%' OR coalesce(cs.code, '') ILIKE '%' || v_search || '%')
    ORDER BY cs.name ASC, cs.wallet_entity_id ASC
    LIMIT v_limit OFFSET v_offset;

  ELSIF p_entity_type = 'investor' THEN
    RETURN QUERY
    SELECT
      i.id, 'investor'::text, i.name, NULL::text,
      nullif(trim(concat_ws(' • ', i.phone, i.email)), ''),
      lots.amt, 0.0000::numeric, 0.0000::numeric, lots.amt,
      NULL::uuid, i.tenant_id, lots.amt > 0
    FROM public.investors i
    CROSS JOIN LATERAL (
      SELECT public._kernel_open_lot_sum(
        v_books_id,
        public._kernel_cashbook_money_profile_id(v_books_id, 'investor', i.id),
        v_ccy
      ) AS amt
    ) lots
    WHERE i.tenant_id = v_books_id
      AND (v_search IS NULL OR i.name ILIKE '%' || v_search || '%')
    ORDER BY i.name ASC, i.id ASC
    LIMIT v_limit OFFSET v_offset;
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public."record_ledger_transaction"("p_tenant_id" bigint, "p_operating_tenant_id" bigint, "p_entity_type" text, "p_entity_id" bigint, "p_type" text, "p_amount" numeric, "p_currency_code" text DEFAULT 'BDT'::text, "p_exchange_rate" numeric DEFAULT 1.000000, "p_source_type" text DEFAULT 'adjustment'::text, "p_source_id" text DEFAULT NULL::text, "p_metadata" jsonb DEFAULT '{}'::jsonb, "p_target_bucket" text DEFAULT 'available'::text, "p_allow_overdraft" boolean DEFAULT false, "p_cashbook_point_id" bigint DEFAULT NULL::bigint) RETURNS jsonb
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_account_id bigint;
  v_avail numeric(18,4);
  v_pend numeric(18,4);
  v_lock numeric(18,4);
  v_base_amount numeric(18,4);
  v_new_balance numeric(18,4);
  v_ledger_entry jsonb;
  v_ledger_id uuid;
  v_entity_id bigint;
  v_point_ok boolean;
  v_pot_id bigint;
  v_pot_amt numeric(12, 2);
  v_profile_id bigint;
  v_account_class public.cashbook_account_class;
BEGIN
  IF p_amount <= 0 THEN
    RAISE EXCEPTION 'Transaction amount must be greater than zero.';
  END IF;

  IF p_type NOT IN ('credit', 'debit') THEN
    RAISE EXCEPTION 'Transaction type must be credit or debit.';
  END IF;

  IF p_target_bucket NOT IN ('available', 'pending', 'locked') THEN
    RAISE EXCEPTION 'Target bucket must be available, pending, or locked.';
  END IF;

  v_entity_id := p_entity_id;
  IF p_entity_type = 'tenant' AND v_entity_id IS DISTINCT FROM p_tenant_id THEN
    v_entity_id := p_tenant_id;
  END IF;

  v_profile_id := public._kernel_cashbook_money_profile_id(p_tenant_id, p_entity_type, p_entity_id);
  v_account_class := CASE
    WHEN p_entity_type = 'tenant' THEN 'tenant_asset'::public.cashbook_account_class
    ELSE 'profile_custody'::public.cashbook_account_class
  END;

  IF v_profile_id IS NOT NULL THEN
    PERFORM public.ensure_cashbook_account_for_profile(v_profile_id, coalesce(p_currency_code, 'BDT'));
  END IF;

  INSERT INTO public.cashbook_accounts (
    tenant_id, entity_type, entity_id, currency_code,
    available_balance, pending_balance, locked_balance, account_class, profile_id
  )
  VALUES (
    p_tenant_id, p_entity_type, v_entity_id,
    coalesce(p_currency_code, 'BDT'), 0.0000, 0.0000, 0.0000,
    v_account_class,
    v_profile_id
  )
  ON CONFLICT (tenant_id, entity_type, entity_id, currency_code)
  DO UPDATE SET
    profile_id = coalesce(public.cashbook_accounts.profile_id, excluded.profile_id),
    updated_at = now()
  RETURNING id, available_balance, pending_balance, locked_balance
  INTO v_account_id, v_avail, v_pend, v_lock;

  IF v_profile_id IS NOT NULL AND v_account_id IS NOT NULL THEN
    UPDATE public.cashbook_accounts ca
    SET profile_id = coalesce(ca.profile_id, v_profile_id)
    WHERE ca.id = v_account_id
      AND ca.profile_id IS NULL;
  END IF;

  IF p_cashbook_point_id IS NOT NULL THEN
    SELECT EXISTS (
      SELECT 1
      FROM public.cashbook_points cp
      WHERE cp.id = p_cashbook_point_id
        AND cp.tenant_id = p_tenant_id
        AND cp.cashbook_account_id = v_account_id
        AND cp.is_active = true
    ) INTO v_point_ok;
    IF NOT coalesce(v_point_ok, false) THEN
      RAISE EXCEPTION 'Invalid cashbook point for this account.';
    END IF;

    v_pot_id := public._kernel_ensure_cashbook_point_pot(
      p_tenant_id,
      p_cashbook_point_id,
      coalesce(p_currency_code, 'BDT')
    );
    PERFORM 1
    FROM public.cashbook_point_pots cpp
    WHERE cpp.id = v_pot_id
    FOR UPDATE;

    IF p_type = 'debit' THEN
      SELECT cpp.amount
      INTO v_pot_amt
      FROM public.cashbook_point_pots cpp
      WHERE cpp.id = v_pot_id;

      IF coalesce(v_pot_amt, 0) < p_amount THEN
        IF NOT coalesce(p_allow_overdraft, false) THEN
          RAISE EXCEPTION 'Insufficient cash in till (available: %, requested: %).',
            coalesce(v_pot_amt, 0), p_amount;
        END IF;
        v_pot_id := NULL;
      END IF;
    END IF;
  END IF;

  SELECT available_balance, pending_balance, locked_balance
  INTO v_avail, v_pend, v_lock
  FROM public.cashbook_accounts
  WHERE id = v_account_id
  FOR UPDATE;

  IF p_target_bucket = 'available' THEN
    IF p_type = 'credit' THEN
      v_avail := v_avail + p_amount;
    ELSE
      IF v_avail < p_amount AND NOT coalesce(p_allow_overdraft, false) THEN
        RAISE EXCEPTION 'Insufficient available balance (available: %, requested debit: %).',
          v_avail, p_amount;
      END IF;
      v_avail := v_avail - p_amount;
    END IF;
    v_new_balance := v_avail;
  ELSIF p_target_bucket = 'pending' THEN
    IF p_type = 'credit' THEN
      v_pend := v_pend + p_amount;
    ELSE
      v_pend := v_pend - p_amount;
    END IF;
    v_new_balance := v_pend;
  ELSIF p_target_bucket = 'locked' THEN
    IF p_type = 'credit' THEN
      v_lock := v_lock + p_amount;
    ELSE
      v_lock := v_lock - p_amount;
    END IF;
    v_new_balance := v_lock;
  END IF;

  UPDATE public.cashbook_accounts
  SET
    available_balance = v_avail,
    pending_balance = v_pend,
    locked_balance = v_lock,
    tenant_id = p_tenant_id,
    updated_at = now()
  WHERE id = v_account_id;

  v_base_amount := p_amount * coalesce(p_exchange_rate, 1.000000);

  INSERT INTO public.cashbook_entries (
    tenant_id,
    operating_tenant_id,
    entity_type,
    entity_id,
    type,
    amount,
    currency_code,
    exchange_rate,
    base_amount,
    balance_after,
    source_type,
    source_id,
    metadata,
    cashbook_point_id,
    cashbook_point_pot_id
  )
  VALUES (
    p_tenant_id,
    p_operating_tenant_id,
    p_entity_type,
    v_entity_id,
    p_type,
    p_amount,
    coalesce(p_currency_code, 'BDT'),
    coalesce(p_exchange_rate, 1.000000),
    v_base_amount,
    v_new_balance,
    coalesce(p_source_type, 'adjustment'),
    p_source_id,
    coalesce(p_metadata, '{}'::jsonb) || jsonb_build_object('target_bucket', p_target_bucket),
    p_cashbook_point_id,
    v_pot_id
  )
  RETURNING id INTO v_ledger_id;

  SELECT jsonb_build_object(
    'id', id,
    'tenant_id', tenant_id,
    'operating_tenant_id', operating_tenant_id,
    'entity_type', entity_type,
    'entity_id', entity_id,
    'type', type,
    'amount', amount,
    'currency_code', currency_code,
    'exchange_rate', exchange_rate,
    'base_amount', base_amount,
    'balance_after', balance_after,
    'source_type', source_type,
    'source_id', source_id,
    'metadata', metadata,
    'cashbook_point_id', cashbook_point_id,
    'created_at', created_at
  ) INTO v_ledger_entry
  FROM public.cashbook_entries
  WHERE id = v_ledger_id;

  RETURN v_ledger_entry;
END;
$$;


CREATE OR REPLACE FUNCTION public.list_books_exchange_rates(
  p_tenant_id bigint,
  p_quote_currency_code text DEFAULT NULL,
  p_limit integer DEFAULT 50
)
RETURNS TABLE (
  id bigint,
  base_currency_code text,
  quote_currency_code text,
  rate numeric,
  rate_date timestamptz
)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO public
AS $$
BEGIN
  IF p_tenant_id IS NULL THEN RAISE EXCEPTION 'tenant_id is required'; END IF;
  IF NOT public.cashbook_staff_can_view(p_tenant_id) THEN RAISE EXCEPTION 'not allowed'; END IF;
  RETURN QUERY
  SELECT DISTINCT ON (upper(r.quote_currency_code))
    r.id, r.base_currency_code, r.quote_currency_code, r.rate, r.rate_date
  FROM public.books_exchange_rates r
  WHERE r.tenant_id = public.resolve_books_tenant_id(p_tenant_id)
    AND (p_quote_currency_code IS NULL OR upper(r.quote_currency_code) = upper(p_quote_currency_code))
  ORDER BY upper(r.quote_currency_code), r.rate_date DESC, r.id DESC
  LIMIT greatest(1, least(coalesce(p_limit, 50), 200));
END;
$$;
GRANT EXECUTE ON FUNCTION public.list_books_exchange_rates(bigint, text, integer) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public."post_customer_receipt_with_allocations"("p_tenant_id" bigint, "p_profile_id" bigint, "p_received_on" date, "p_note" text DEFAULT NULL::text, "p_reference" text DEFAULT NULL::text, "p_source" text DEFAULT 'customer_cash'::text, "p_instruments" jsonb DEFAULT '[]'::jsonb, "p_allocations" jsonb DEFAULT '[]'::jsonb, "p_shop_order_id" bigint DEFAULT NULL::bigint, "p_settlement_currency_code" text DEFAULT 'BDT'::text, "p_foreign_amount" numeric DEFAULT NULL::numeric, "p_exchange_rate" numeric DEFAULT NULL::numeric, "p_credit_dropship_profit" boolean DEFAULT true, "p_idempotency_key" text DEFAULT NULL::text, "p_cashbook_point_id" bigint DEFAULT NULL::bigint, "p_cashbook_point_pot_id" bigint DEFAULT NULL::bigint, "p_source_currency_code" text DEFAULT NULL::text, "p_transaction_rate" numeric DEFAULT NULL::numeric, "p_from_profile_id" bigint DEFAULT NULL::bigint, "p_to_profile_id" bigint DEFAULT NULL::bigint, "p_description" text DEFAULT NULL::text) RETURNS public.pays
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
  v_parent_id bigint;
  v_source text := lower(trim(coalesce(p_source, 'customer_cash')));
  v_received_on date := coalesce(p_received_on, current_date);
  v_note text := nullif(trim(coalesce(p_note, '')), '');
  v_reference text := nullif(trim(coalesce(p_reference, '')), '');
  v_pay public.pays;
  v_line record;
  v_method_code text;
  v_line_amount numeric(12, 2);
  v_line_count int := 0;
  v_amount numeric(12, 2) := 0.00;
  v_header_method text;
  v_alloc jsonb;
  v_bill public.bills;
  v_bill_id bigint;
  v_alloc_amount numeric(12, 2);
  v_total_alloc numeric(12, 2) := 0.00;
  v_leftover numeric(12, 2);
  v_settle_currency text := 'BDT';
  v_foreign_amt numeric(12, 2);
  v_fx_rate numeric(15, 6) := 1.000000;
  v_cashbook_point_id bigint;
  v_pot_id bigint;
  v_source_currency text;
  v_transaction_rate numeric(15, 6) := 1.000000;
  v_base_currency text := 'BDT';
  v_source_amount numeric(12, 2);
  v_payment_face numeric(12, 2);
  v_ledger_amount numeric(12, 2);
  v_ledger_currency text;
  v_ledger_rate numeric(15, 6);
  v_bill_ids bigint[] := '{}';
  v_sid bigint;
  v_from_profile_id bigint;
  v_to_profile_id bigint;
  v_pay_description text;
  v_legacy_profile_id bigint;
begin
  if p_tenant_id is null then
    raise exception 'Tenant is required';
  end if;
  if p_profile_id is null then
    raise exception 'Profile is required';
  end if;
  if v_source not in ('customer_cash', 'bank', 'store_credit', 'courier_remittance') then
    raise exception 'Invalid receipt source: %', p_source;
  end if;
  if v_source = 'courier_remittance' and p_shop_order_id is null then
    raise exception 'Courier remittance requires a shop order';
  end if;

  v_parent_id := public.resolve_books_tenant_id(p_tenant_id);

  v_pay := public._kernel_claim_pay_idempotency(v_parent_id, p_idempotency_key);
  if v_pay.id is not null then
    return v_pay;
  end if;

  if not (
    coalesce(auth.role(), '') = 'service_role'
    or public.user_can_manage_books_tenant(v_parent_id)
    or public.membership_has_module_action(p_tenant_id, 'payments', 'collect_payment')
    or exists (
      select 1 from public.memberships m
      where m.tenant_id = p_tenant_id
        and lower(trim(m.email)) = public.current_user_email()
        and m.is_active = true
        and m.role in ('admin', 'staff')
    )
  ) then
    raise exception 'Permission denied: cannot record receipts for this tenant';
  end if;

  if not exists (
    select 1 from public.profiles pr
    where pr.id = p_profile_id and pr.tenant_id = v_parent_id
  ) then
    raise exception 'Profile % does not belong to these books', p_profile_id;
  end if;

  -- Instruments: validate and total (header amount = instrument sum).
  if coalesce(jsonb_typeof(p_instruments), 'null') = 'array' then
    for v_line in select value from jsonb_array_elements(p_instruments)
    loop
      v_line_amount := round(coalesce((v_line.value ->> 'amount')::numeric, 0.00), 2);
      if v_line_amount <= 0 then
        continue;
      end if;
      v_method_code := upper(trim(coalesce(v_line.value ->> 'payment_method_code', '')));
      v_amount := v_amount + v_line_amount;
      v_line_count := v_line_count + 1;
      if v_line_count = 1 then
        v_header_method := lower(v_method_code);
      else
        v_header_method := 'split';
      end if;
    end loop;
  end if;

  if v_source = 'store_credit' then
    if v_line_count > 0 then
      raise exception 'Store credit receipts take no instrument lines';
    end if;
    v_header_method := 'store_credit';
  elsif v_line_count = 0 then
    raise exception 'Enter at least one payment line';
  end if;

  if v_header_method is not null and v_header_method not in (
    'cash', 'bank', 'bank_transfer', 'mobile_banking', 'bkash', 'nagad', 'other', 'cheque', 'rocket',
    'upay', 'tap', 'card_pos', 'wire_transfer', 'paypal', 'stripe', 'letter_of_credit', 'cod', 'split',
    'store_credit'
  ) then
    v_header_method := 'other';
  end if;

  if v_source <> 'store_credit' then
    select n.settlement_currency_code, n.foreign_amount, n.exchange_rate, n.amount_bdt
    into v_settle_currency, v_foreign_amt, v_fx_rate, v_amount
    from public.normalize_pay_settlement_fx(
      v_amount,
      p_settlement_currency_code,
      p_foreign_amount,
      p_exchange_rate,
      public.resolve_tenant_base_currency_code(p_tenant_id)
    ) n;
  end if;


  v_base_currency := public.resolve_tenant_base_currency_code(p_tenant_id);

  v_cashbook_point_id := p_cashbook_point_id;
  if v_cashbook_point_id is null and coalesce(jsonb_typeof(p_instruments), 'null') = 'array' then
    for v_line in select value from jsonb_array_elements(p_instruments)
    loop
      if nullif(v_line.value ->> 'cashbook_point_id', '') is not null then
        v_cashbook_point_id := (v_line.value ->> 'cashbook_point_id')::bigint;
        exit;
      end if;
    end loop;
  end if;

  if v_source in ('customer_cash', 'bank', 'courier_remittance') then
    if v_cashbook_point_id is null then
      raise exception 'Choose a cash point for this receipt';
    end if;
    if not exists (
      select 1
      from public.cashbook_points cp
      join public.cashbook_accounts ca on ca.id = cp.cashbook_account_id
      where cp.id = v_cashbook_point_id
        and cp.is_active = true
        and ca.tenant_id = v_parent_id
        and ca.entity_type = 'tenant'
        and ca.entity_id = v_parent_id
    ) then
      raise exception 'Invalid cash point for this tenant';
    end if;
  end if;

  v_pot_id := p_cashbook_point_pot_id;
  v_source_currency := upper(trim(coalesce(p_source_currency_code, '')));
  if v_source_currency = '' and v_cashbook_point_id is not null then
    select upper(cpp.currency_code)
    into v_source_currency
    from public.cashbook_point_pots cpp
    where cpp.cashbook_point_id = v_cashbook_point_id
      and cpp.tenant_id = v_parent_id
    order by case when upper(cpp.currency_code) = v_base_currency then 0 else 1 end, cpp.id
    limit 1;
  end if;
  if v_pot_id is null and v_cashbook_point_id is not null and coalesce(v_source_currency, '') <> '' then
    v_pot_id := public._kernel_ensure_cashbook_point_pot(v_parent_id, v_cashbook_point_id, v_source_currency);
  end if;

  if upper(v_settle_currency) = coalesce(v_source_currency, v_base_currency) then
    v_transaction_rate := 1.000000;
  elsif v_source in ('customer_cash', 'bank', 'courier_remittance') then
    v_transaction_rate := coalesce(p_transaction_rate, 0);
    if v_transaction_rate <= 0 and coalesce(v_source_currency, v_base_currency) <> v_base_currency then
      raise exception 'transaction_rate required when pot currency differs from books currency';
    end if;
  end if;

  if upper(v_settle_currency) = v_base_currency then
    v_payment_face := v_amount;
  else
    v_payment_face := coalesce(v_foreign_amt, 0);
  end if;
  v_source_amount := round(v_payment_face * v_transaction_rate, 2);

  if coalesce(jsonb_typeof(p_allocations), 'null') = 'array' then
    select coalesce(array_agg(distinct x.bid order by x.bid), '{}'::bigint[])
    into v_bill_ids
    from (
      select coalesce(
        nullif(v_alloc_elem.value ->> 'bill_id', '')::bigint,
        nullif(v_alloc_elem.value ->> 'invoice_id', '')::bigint
      ) as bid
      from jsonb_array_elements(p_allocations) as v_alloc_elem(value)
    ) x
    where x.bid is not null;
  end if;

  perform public._kernel_lock_bills(v_bill_ids);

  for v_sid in
    select distinct b.ap_shipment_id
    from public.bills b
    where b.id = any(v_bill_ids)
      and b.ap_shipment_id is not null
    order by b.ap_shipment_id asc
  loop
    perform public._kernel_advisory_shipment_money_lock(v_sid);
  end loop;

  if v_cashbook_point_id is not null then
    perform public._kernel_lock_cashbook_point_pots(v_cashbook_point_id);
  end if;

  select e.from_profile_id, e.to_profile_id, e.description, e.legacy_profile_id
  into v_from_profile_id, v_to_profile_id, v_pay_description, v_legacy_profile_id
  from public._kernel_resolve_pay_profile_endpoints(
    v_parent_id,
    v_source,
    p_profile_id,
    p_from_profile_id,
    p_to_profile_id,
    p_description,
    v_note
  ) e;

  insert into public.pays (
    tenant_id, profile_id, from_profile_id, to_profile_id, description,
    source, amount, unallocated_amount,
    payment_date, method, reference, note, shop_order_id,
    settlement_currency_code, foreign_amount, exchange_rate, quote_currency_code,
    cashbook_point_id, source_currency_code, transaction_rate, source_amount, cashbook_point_pot_id
  ) values (
    v_parent_id, coalesce(v_legacy_profile_id, p_profile_id), v_from_profile_id, v_to_profile_id, nullif(v_pay_description, ''),
    v_source, v_amount, v_amount,
    v_received_on, v_header_method, v_reference, v_note, p_shop_order_id,
    v_settle_currency, v_foreign_amt, v_fx_rate, v_base_currency,
    v_cashbook_point_id, v_source_currency, v_transaction_rate, v_source_amount, v_pot_id
  ) returning * into v_pay;

  if v_line_count > 0 then
    perform public.insert_global_payment_instruments(v_pay.id, p_instruments);
  end if;

  update public.pay_instruments pi
  set cashbook_point_id = coalesce(pi.cashbook_point_id, v_cashbook_point_id)
  where pi.payment_id = v_pay.id;

  -- Allocations: open issued bills of this profile only.
  if coalesce(jsonb_typeof(p_allocations), 'null') = 'array' then
    for v_alloc in select value from jsonb_array_elements(p_allocations)
    loop
      v_bill_id := coalesce(nullif(v_alloc ->> 'bill_id', '')::bigint, nullif(v_alloc ->> 'invoice_id', '')::bigint);
      v_alloc_amount := round(coalesce((v_alloc ->> 'amount')::numeric, 0.00), 2);
      if v_bill_id is null or v_alloc_amount <= 0 then
        continue;
      end if;

      select * into v_bill from public.bills where id = v_bill_id for update;
      if v_bill.id is null then
        raise exception 'Bill % not found', v_bill_id;
      end if;
      if v_bill.tenant_id <> v_parent_id then
        raise exception 'Bill % belongs to other books', v_bill_id;
      end if;
      if v_bill.invoice_status <> 'issued'::public.global_invoice_status then
        raise exception 'Bill % is not issued', v_bill.invoice_no;
      end if;
      if v_bill.profile_id is distinct from p_profile_id then
        raise exception 'Bill % is billed to a different profile', v_bill.invoice_no;
      end if;
      if v_alloc_amount > coalesce(
        (public.get_bill_net_balances(v_bill_id)->>'open_books')::numeric,
        v_bill.due_amount,
        0.00
      ) then
        raise exception 'Allocation % exceeds bill % open balance', v_alloc_amount, v_bill.invoice_no;
      end if;

      perform public._kernel_record_pay_bill_settlement(
        v_parent_id,
        v_pay.id,
        v_bill_id,
        v_alloc_amount,
        false
      );

      v_total_alloc := v_total_alloc + v_alloc_amount;
    end loop;
  end if;

  if v_source = 'store_credit' then
    if v_total_alloc <= 0 then
      raise exception 'Store credit receipt needs at least one allocation';
    end if;
    v_amount := v_total_alloc;
  elsif v_total_alloc > v_amount then
    raise exception 'Allocations (%) exceed receipt amount (%)', v_total_alloc, v_amount;
  end if;

  v_leftover := v_amount - v_total_alloc;

  update public.pays
  set amount = v_amount, unallocated_amount = v_leftover
  where id = v_pay.id
  returning * into v_pay;

  if v_source in ('customer_cash', 'bank', 'courier_remittance') then
    if coalesce(v_source_currency, v_base_currency) = v_base_currency then
      v_ledger_amount := v_amount;
      v_ledger_currency := v_base_currency;
      v_ledger_rate := 1.000000;
    else
      v_ledger_amount := v_payment_face;
      v_ledger_currency := v_source_currency;
      v_ledger_rate := v_transaction_rate;
    end if;

    perform public.record_ledger_transaction(
      p_tenant_id => v_parent_id,
      p_operating_tenant_id => p_tenant_id,
      p_entity_type => 'tenant',
      p_entity_id => v_parent_id,
      p_type => 'credit',
      p_amount => v_ledger_amount,
      p_currency_code => v_ledger_currency,
      p_exchange_rate => v_ledger_rate,
      p_source_type => case when v_source = 'courier_remittance' then 'shop_order' else 'sales_invoice' end,
      p_source_id => case when v_source = 'courier_remittance' then p_shop_order_id::text else v_pay.id::text end,
      p_metadata => jsonb_build_object(
        'section', case when v_source = 'courier_remittance' then 'payment_received' else 'payments' end,
        'purpose', case
          when v_source = 'courier_remittance' then 'courier_remittance_received'
          else 'tenant_payment_received'
        end,
        'transaction_type', case
          when v_source = 'courier_remittance' then 'courier_remittance_received'
          else 'payment_received'
        end,
        'label', case when v_source = 'courier_remittance' then 'Courier remittance received' else 'Payment received' end,
        'payment_id', v_pay.id,
        'method', v_header_method,
        'instrument_count', v_line_count,
        'reference', v_reference,
        'shop_order_id', case when v_source = 'courier_remittance' then p_shop_order_id else null end,
        'settlement_currency_code', v_settle_currency,
        'foreign_amount', v_foreign_amt,
        'exchange_rate', v_fx_rate,
        'source_currency_code', v_source_currency,
        'transaction_rate', v_transaction_rate,
        'source_amount', v_source_amount,
        'cashbook_point_pot_id', v_pot_id
      ),
      p_cashbook_point_id => v_cashbook_point_id
    );
  elsif v_source = 'store_credit' then
    perform public.record_ledger_transaction(
      p_tenant_id => v_parent_id,
      p_operating_tenant_id => p_tenant_id,
      p_entity_type => 'customer',
      p_entity_id => p_profile_id,
      p_type => 'debit',
      p_amount => v_amount,
      p_currency_code => 'BDT',
      p_exchange_rate => 1.000000,
      p_source_type => 'sales_invoice',
      p_source_id => v_pay.id::text,
      p_allow_overdraft => false,
      p_metadata => jsonb_build_object(
        'section', 'payments',
        'purpose', 'apply_store_credit',
        'transaction_type', 'wallet_credit',
        'label', 'Applied store credit',
        'payment_id', v_pay.id
      )
    );
  end if;

  if v_leftover > 0 then
    if v_source = 'courier_remittance' then
      if coalesce(p_credit_dropship_profit, true) then
        perform public.credit_dropship_profit_from_courier_remittance(
          p_tenant_id,
          p_profile_id,
          p_shop_order_id,
          v_pay.id,
          v_leftover,
          v_reference,
          v_amount,
          v_total_alloc
        );
      end if;
    else
      perform public.record_ledger_transaction(
        p_tenant_id => v_parent_id,
        p_operating_tenant_id => p_tenant_id,
        p_entity_type => 'customer',
        p_entity_id => p_profile_id,
        p_type => 'credit',
        p_amount => v_leftover,
        p_currency_code => 'BDT',
        p_exchange_rate => 1.000000,
        p_source_type => 'sales_invoice',
        p_source_id => v_pay.id::text,
        p_metadata => jsonb_build_object(
          'section', 'payments',
          'purpose', 'store_credit',
          'payment_id', v_pay.id,
          'reference', v_reference
        )
      );
    end if;
  end if;

  return public._kernel_finalize_pay_idempotency(v_pay.id, v_parent_id, p_idempotency_key);
end;
$$;
