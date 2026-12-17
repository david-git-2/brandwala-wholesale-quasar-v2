DO $$
DECLARE
  r record;
BEGIN
  FOR r IN
    SELECT DISTINCT l.tenant_id, l.url, l.pp_customer_group_id
    FROM public.pp_order_lines l
    WHERE l.deleted_at IS NULL
  LOOP
    PERFORM public._pp_touch_store(r.tenant_id, r.url, r.pp_customer_group_id);
  END LOOP;
END $$;