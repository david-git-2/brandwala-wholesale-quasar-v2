-- Outbox worker: marks processed_at; authenticated cannot drain or update rows.
BEGIN;

SELECT plan(3);

DO $$
DECLARE
  v_ctx jsonb;
  v_tenant bigint;
  v_cust bigint;
  v_ten_prof bigint;
  v_bill_id bigint;
  v_pending bigint;
  v_worker jsonb;
BEGIN
  v_ctx := public._test_money_kernel_bootstrap();
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  v_cust := (v_ctx ->> 'customer_profile_id')::bigint;
  v_ten_prof := (v_ctx ->> 'tenant_profile_id')::bigint;
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant);

  v_bill_id := (public.rpc_create_bill(jsonb_build_object(
    'tenant_id', v_tenant, 'kind', 'sales_invoice_wholesale',
    'from_profile_id', v_cust, 'to_profile_id', v_ten_prof, 'currency_code', 'BDT',
    'auto_issue', true,
    'lines', jsonb_build_array(jsonb_build_object(
      'item_kind', 'charge', 'description', 'outbox', 'quantity', 1, 'unit_price', 50
    ))
  )) ->> 'bill_id')::bigint;

  UPDATE money_kernel.bills
     SET paid_amount = 10,
         due_amount = 40,
         status = 'partial'
   WHERE id = v_bill_id;

  SELECT count(*)::bigint INTO v_pending
  FROM money_kernel.money_outbox
  WHERE bill_id = v_bill_id AND processed_at IS NULL;

  IF v_pending < 1 THEN
    RAISE EXCEPTION 'expected pending outbox rows for bill %', v_bill_id;
  END IF;

  PERFORM set_config('request.jwt.claims', '', true);
  v_worker := public.process_money_kernel_outbox_batch(200, v_tenant);
  IF coalesce((v_worker ->> 'success')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION 'worker failed: %', v_worker;
  END IF;
  IF coalesce((v_worker ->> 'processed')::int, 0) < 1 THEN
    RAISE EXCEPTION 'worker processed 0 rows';
  END IF;

  SELECT count(*)::bigint INTO v_pending
  FROM money_kernel.money_outbox
  WHERE bill_id = v_bill_id AND processed_at IS NULL;

  IF v_pending <> 0 THEN
    RAISE EXCEPTION 'bill % still has % unprocessed outbox rows', v_bill_id, v_pending;
  END IF;
END;
$$;

SELECT pass('process_money_kernel_outbox_batch marks pending rows processed');

DO $$
DECLARE
  v_denied jsonb;
BEGIN
  PERFORM public._test_pgtap_auth();
  v_denied := public.process_money_kernel_outbox_batch(5, NULL);
  IF coalesce((v_denied ->> 'success')::boolean, false) THEN
    RAISE EXCEPTION 'authenticated user must not drain outbox';
  END IF;
END;
$$;

SELECT pass('authenticated cannot call outbox worker');

DO $$
DECLARE
  v_id bigint;
BEGIN
  SELECT id INTO v_id
  FROM money_kernel.money_outbox
  ORDER BY id DESC
  LIMIT 1;

  PERFORM public._test_pgtap_auth();
  EXECUTE 'SET LOCAL ROLE authenticated';
  BEGIN
    UPDATE money_kernel.money_outbox
       SET processed_at = now()
     WHERE id = v_id;
    RAISE EXCEPTION 'authenticated UPDATE on money_outbox should fail';
  EXCEPTION
    WHEN insufficient_privilege THEN
      NULL;
    WHEN OTHERS THEN
      IF SQLERRM NOT LIKE '%permission denied%' THEN
        RAISE;
      END IF;
  END;
  EXECUTE 'RESET ROLE';
END;
$$;

SELECT pass('authenticated cannot UPDATE money_outbox');

SELECT * FROM finish();
ROLLBACK;