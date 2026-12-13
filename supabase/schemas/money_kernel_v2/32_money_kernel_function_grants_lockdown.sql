-- Re-apply EXECUTE grants after late kernel functions are created (defaults grant PUBLIC).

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