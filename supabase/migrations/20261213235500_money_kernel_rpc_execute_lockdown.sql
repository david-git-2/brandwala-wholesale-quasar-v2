-- Revoke default PUBLIC/anon EXECUTE on kernel money RPCs and schema helpers.

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA money_kernel FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION money_kernel.can_read_money_kernel(bigint) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION money_kernel.assert_kernel_money_read(bigint) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.assert_kernel_money_access(bigint, text, bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.assert_kernel_money_access(bigint, text, bigint) TO authenticated, service_role;

DO $$
DECLARE
  r record;
BEGIN
  FOR r IN
    SELECT p.proname, pg_get_function_identity_arguments(p.oid) AS args
      FROM pg_proc p
      JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public'
       AND (
         p.proname LIKE 'rpc\_%' ESCAPE '\'
         OR p.proname = 'list_money_kernel_currencies'
       )
       AND p.proname <> 'rpc_allocate_invoice_no'
  LOOP
    EXECUTE format(
      'REVOKE ALL ON FUNCTION public.%I(%s) FROM PUBLIC, anon',
      r.proname,
      r.args
    );
    EXECUTE format(
      'GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated, service_role',
      r.proname,
      r.args
    );
  END LOOP;
END;
$$;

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
         'rpc_deposit', 'rpc_deposit_batch', 'rpc_withdraw', 'rpc_transfer_same_profile', 'rpc_transfer_p2p',
         'rpc_pay_bills', 'rpc_pay_bill', 'rpc_collect_and_pay_bills',
         'rpc_apply_document_settlement',
         'rpc_void_document_settlement', 'rpc_void_pays', 'rpc_revert_pays', 'rpc_update_pays',
         'rpc_create_bill', 'rpc_update_draft_bill_v2',
         'rpc_issue_bill', 'rpc_void_bill', 'rpc_write_off_bill',
         'rpc_provision_cashbook_currency', 'rpc_provision_tenant_cashbook',
         'rpc_close_cash_bundle', 'rpc_list_profile_cashbook_bundles',
         'rpc_get_bill', 'rpc_query_bills', 'rpc_get_pot_balance', 'rpc_get_pot_balances',
         'rpc_profile_transactions', 'rpc_list_bill_kinds',
         'list_money_kernel_currencies',
         'rpc_create_bill_bundle', 'rpc_add_bills_to_bundle',
         'rpc_remove_bill_from_bundle', 'rpc_update_bill_bundle',
         'rpc_get_bill_bundle', 'rpc_list_bill_bundles',
         'rpc_rollover_bill_bundle'
       )
  LOOP
    EXECUTE format(
      'REVOKE ALL ON FUNCTION public.%I(%s) FROM PUBLIC, anon',
      r.proname,
      r.args
    );
    EXECUTE format(
      'GRANT EXECUTE ON FUNCTION public.%I(%s) TO authenticated, service_role',
      r.proname,
      r.args
    );
  END LOOP;
END;
$$;