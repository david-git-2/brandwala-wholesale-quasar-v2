-- Re-apply default Parcel 1 after prod dump restore (batches with no parcel).

DO $$
DECLARE
  r record;
BEGIN
  FOR r IN
    SELECT b.tenant_id, b.id
    FROM public.pp_purchase_batches b
    WHERE b.deleted_at IS NULL
  LOOP
    PERFORM public._pp_ensure_default_parcel_for_batch(r.tenant_id, r.id);
  END LOOP;
END $$;
