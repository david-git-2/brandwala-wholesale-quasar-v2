-- Drain money_kernel.money_outbox (service role worker; bill_events remain the audit log).

CREATE INDEX IF NOT EXISTS ix_money_outbox_unprocessed
  ON money_kernel.money_outbox (id)
  WHERE processed_at IS NULL;

CREATE OR REPLACE FUNCTION public.process_money_kernel_outbox_batch(
  p_limit integer DEFAULT 100,
  p_tenant_id bigint DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_limit integer;
  v_processed integer := 0;
  v_row money_kernel.money_outbox%rowtype;
  v_role text;
BEGIN
  v_role := nullif(current_setting('request.jwt.claim.role', true), '');

  IF v_role = 'service_role' THEN
    NULL;
  ELSIF auth.uid() IS NULL AND current_user IN ('postgres', 'supabase_admin') THEN
    NULL;
  ELSE
    RETURN jsonb_build_object('success', false, 'error', 'access denied');
  END IF;

  v_limit := greatest(least(coalesce(p_limit, 100), 500), 1);

  FOR v_row IN
    SELECT *
    FROM money_kernel.money_outbox mo
    WHERE mo.processed_at IS NULL
      AND (p_tenant_id IS NULL OR mo.tenant_id = p_tenant_id)
    ORDER BY mo.id
    LIMIT v_limit
    FOR UPDATE SKIP LOCKED
  LOOP
    -- No external subscribers yet: acknowledge so the queue does not grow forever.
    -- Integrations should read bill_events or subscribe before we add real delivery here.
    UPDATE money_kernel.money_outbox mo
    SET
      processed_at = now(),
      attempts = mo.attempts + 1
    WHERE mo.id = v_row.id;

    v_processed := v_processed + 1;
  END LOOP;

  RETURN jsonb_build_object(
    'success', true,
    'processed', v_processed
  );
END;
$$;

REVOKE ALL ON FUNCTION public.process_money_kernel_outbox_batch(integer, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.process_money_kernel_outbox_batch(integer, bigint) TO service_role;