-- rpc_deposit_batch: all lines or none; batch idempotency replays without double-credit.
BEGIN;

SELECT plan(5);

DO $$
DECLARE
  v_ctx jsonb;
  v_tenant bigint;
  v_cust bigint;
  v_lot bigint;
  v_bal_before numeric(18, 4);
  v_bal_after numeric(18, 4);
  v_res jsonb;
  v_rep jsonb;
  v_pay_count int;
BEGIN
  v_ctx := public._test_money_kernel_bootstrap();
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  v_cust := (v_ctx ->> 'customer_profile_id')::bigint;
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant);

  v_lot := public.fn_provision_kernel_cashbook_currency(v_tenant, v_cust, 'BDT', 'main', 1);

  SELECT coalesce(amount, 0) INTO v_bal_before
  FROM money_kernel.cash_bundles WHERE id = v_lot;

  v_res := public.rpc_deposit_batch(
    v_tenant,
    v_cust,
    jsonb_build_array(
      jsonb_build_object('amount', 50, 'meta', '{"method":"cash"}'::jsonb),
      jsonb_build_object('amount', 25, 'meta', '{"method":"bank"}'::jsonb)
    ),
    'mk-batch-dep-001',
    'BDT',
    v_lot,
    NULL,
    NULL
  );

  IF coalesce((v_res ->> 'posted_count')::int, 0) <> 2 THEN
    RAISE EXCEPTION 'expected 2 posted, got %', v_res;
  END IF;

  SELECT coalesce(amount, 0) INTO v_bal_after
  FROM money_kernel.cash_bundles WHERE id = v_lot;

  IF v_bal_after <> v_bal_before + 75 THEN
    RAISE EXCEPTION 'balance expected %, got %', v_bal_before + 75, v_bal_after;
  END IF;

  v_rep := public.rpc_deposit_batch(
    v_tenant,
    v_cust,
    jsonb_build_array(
      jsonb_build_object('amount', 50, 'meta', '{"method":"cash"}'::jsonb),
      jsonb_build_object('amount', 25, 'meta', '{"method":"bank"}'::jsonb)
    ),
    'mk-batch-dep-001',
    'BDT',
    v_lot,
    NULL,
    NULL
  );

  IF coalesce((v_rep ->> 'idempotent')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION 'replay should be idempotent';
  END IF;

  SELECT coalesce(amount, 0) INTO v_bal_after
  FROM money_kernel.cash_bundles WHERE id = v_lot;

  IF v_bal_after <> v_bal_before + 75 THEN
    RAISE EXCEPTION 'replay double-credited: balance %', v_bal_after;
  END IF;

  SELECT count(*)::int INTO v_pay_count
  FROM money_kernel.pays
  WHERE tenant_id = v_tenant AND idempotency_key LIKE 'mk-batch-dep-001:%';

  IF v_pay_count <> 2 THEN
    RAISE EXCEPTION 'expected 2 pays rows, got %', v_pay_count;
  END IF;

  BEGIN
    PERFORM public.rpc_deposit_batch(
      v_tenant,
      v_cust,
      jsonb_build_array(
        jsonb_build_object('amount', 10, 'meta', '{}'::jsonb),
        jsonb_build_object('amount', -1, 'meta', '{}'::jsonb)
      ),
      'mk-batch-dep-fail',
      'BDT',
      v_lot,
      NULL,
      NULL
    );
    RAISE EXCEPTION 'batch with invalid line should fail';
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;

  SELECT count(*)::int INTO v_pay_count
  FROM money_kernel.pays
  WHERE tenant_id = v_tenant AND idempotency_key LIKE 'mk-batch-dep-fail:%';

  IF v_pay_count <> 0 THEN
    RAISE EXCEPTION 'failed batch should post no lines, got % pays', v_pay_count;
  END IF;

  -- Partial batch: line 0 already posted, retry completes only line 1
  SELECT coalesce(amount, 0) INTO v_bal_before
  FROM money_kernel.cash_bundles WHERE id = v_lot;

  PERFORM public.rpc_deposit(
    v_tenant,
    v_cust,
    40,
    'BDT',
    v_lot,
    '{"method":"cash"}'::jsonb,
    'mk-batch-dep-partial:0',
    NULL,
    NULL
  );

  v_res := public.rpc_deposit_batch(
    v_tenant,
    v_cust,
    jsonb_build_array(
      jsonb_build_object('amount', 40, 'meta', '{"method":"cash"}'::jsonb),
      jsonb_build_object('amount', 60, 'meta', '{"method":"bank"}'::jsonb)
    ),
    'mk-batch-dep-partial',
    'BDT',
    v_lot,
    NULL,
    NULL
  );

  IF coalesce((v_res ->> 'posted_count')::int, 0) <> 2 THEN
    RAISE EXCEPTION 'partial retry expected posted_count 2, got %', v_res;
  END IF;

  IF coalesce((v_res -> 'deposits' -> 0 ->> 'idempotent')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION 'partial retry line 0 should be idempotent: %', v_res;
  END IF;

  IF coalesce((v_res -> 'deposits' -> 1 ->> 'idempotent')::boolean, true) IS NOT FALSE THEN
    RAISE EXCEPTION 'partial retry line 1 should be newly posted: %', v_res;
  END IF;

  SELECT coalesce(amount, 0) INTO v_bal_after
  FROM money_kernel.cash_bundles WHERE id = v_lot;

  IF v_bal_after <> v_bal_before + 100 THEN
    RAISE EXCEPTION 'partial retry balance expected %, got %', v_bal_before + 100, v_bal_after;
  END IF;

  SELECT count(*)::int INTO v_pay_count
  FROM money_kernel.pays
  WHERE tenant_id = v_tenant AND idempotency_key LIKE 'mk-batch-dep-partial:%';

  IF v_pay_count <> 2 THEN
    RAISE EXCEPTION 'partial retry expected 2 pays rows, got %', v_pay_count;
  END IF;

  v_rep := public.rpc_deposit_batch(
    v_tenant,
    v_cust,
    jsonb_build_array(
      jsonb_build_object('amount', 40, 'meta', '{"method":"cash"}'::jsonb),
      jsonb_build_object('amount', 60, 'meta', '{"method":"bank"}'::jsonb)
    ),
    'mk-batch-dep-partial',
    'BDT',
    v_lot,
    NULL,
    NULL
  );

  IF coalesce((v_rep ->> 'idempotent')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION 'completed partial batch replay should be idempotent';
  END IF;

  SELECT coalesce(amount, 0) INTO v_bal_after
  FROM money_kernel.cash_bundles WHERE id = v_lot;

  IF v_bal_after <> v_bal_before + 100 THEN
    RAISE EXCEPTION 'completed partial batch replay double-credited: balance %', v_bal_after;
  END IF;
END;
$$;

SELECT pass('rpc_deposit_batch posts multiple lines in one step');
SELECT pass('batch idempotency replay does not double-credit');
SELECT pass('invalid line rolls back entire batch');
SELECT pass('partial batch retry posts only missing lines');
SELECT pass('completed partial batch replay does not double-credit');

SELECT * FROM finish();
ROLLBACK;