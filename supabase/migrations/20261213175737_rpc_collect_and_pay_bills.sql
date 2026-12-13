-- One-txn AR collect + allocate.

CREATE OR REPLACE FUNCTION public.rpc_collect_and_pay_bills(
  p_tenant_id         bigint,
  p_payer_profile_id  bigint,
  p_amount            numeric,
  p_allocations       jsonb,
  p_currency_code     text DEFAULT 'BDT',
  p_from_pot_id       bigint DEFAULT NULL,
  p_to_pot_id         bigint DEFAULT NULL,
  p_bundle_debits     jsonb DEFAULT NULL,
  p_meta              jsonb DEFAULT '{}'::jsonb,
  p_collect_meta      jsonb DEFAULT '{}'::jsonb,
  p_idempotency_key   text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_ccy          text;
  v_lot_id       bigint;
  v_deposit      jsonb;
  v_pay          jsonb;
  v_collect_key  text;
BEGIN
  PERFORM public.assert_kernel_money_access(p_tenant_id, 'deposit');

  v_ccy := upper(btrim(coalesce(p_currency_code, 'BDT')));
  v_lot_id := p_from_pot_id;
  IF v_lot_id IS NULL THEN
    v_lot_id := public.fn_provision_kernel_cashbook_currency(
      p_tenant_id, p_payer_profile_id, v_ccy, 'main', NULL
    );
  END IF;
  IF v_lot_id IS NULL THEN
    RAISE EXCEPTION 'not_found: customer cash bundle for %', v_ccy;
  END IF;

  IF p_idempotency_key IS NOT NULL THEN
    v_collect_key := p_idempotency_key || '-collect';
  END IF;

  v_deposit := public.rpc_deposit(
    p_tenant_id,
    p_payer_profile_id,
    p_amount,
    v_ccy,
    v_lot_id,
    coalesce(p_collect_meta, '{}'::jsonb),
    v_collect_key,
    NULL,
    NULL
  );

  v_lot_id := coalesce((v_deposit ->> 'cash_bundle_id')::bigint, v_lot_id);

  v_pay := public.rpc_pay_bills(
    p_tenant_id,
    p_payer_profile_id,
    v_lot_id,
    p_amount,
    p_allocations,
    p_to_pot_id,
    p_bundle_debits,
    coalesce(p_meta, '{}'::jsonb),
    p_idempotency_key
  );

  RETURN v_pay || jsonb_build_object(
    'deposit_pays_id', (v_deposit ->> 'pays_id')::bigint,
    'deposit_idempotent', coalesce((v_deposit ->> 'idempotent')::boolean, false),
    'cash_bundle_id', v_lot_id
  );
END;
$$;


GRANT EXECUTE ON FUNCTION public.rpc_collect_and_pay_bills(
  bigint, bigint, numeric, jsonb, text, bigint, bigint, jsonb, jsonb, jsonb, text
) TO authenticated, service_role;
