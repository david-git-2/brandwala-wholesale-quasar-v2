-- Keep product costing file status on the known workflow names.

UPDATE public.product_based_costing_files
SET status = CASE lower(btrim(status))
  WHEN 'placing_order' THEN 'procuring'
  WHEN 'packed' THEN 'dispatch'
  WHEN 'ready_for_shipment' THEN 'dispatch'
  WHEN 'invoicing' THEN 'delivered'
  WHEN 'completed' THEN 'closed'
  WHEN 'draft' THEN 'pending'
  ELSE 'pending'
END
WHERE status IS NOT NULL
  AND lower(btrim(status)) NOT IN (
    'pending', 'offered', 'confirmed', 'procuring',
    'dispatch', 'delivered', 'closed', 'cancelled'
  );

ALTER TABLE public.product_based_costing_files
  DROP CONSTRAINT IF EXISTS product_based_costing_files_status_check;

ALTER TABLE public.product_based_costing_files
  ADD CONSTRAINT product_based_costing_files_status_check
  CHECK (
    status IS NULL
    OR status = ANY (ARRAY[
      'pending', 'offered', 'confirmed', 'procuring',
      'dispatch', 'delivered', 'closed', 'cancelled'
    ]::text[])
  );

CREATE OR REPLACE FUNCTION public.staff_mark_pbc_packed(p_file_id bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
declare
  v_file record;
begin
  select * into v_file
  from public.product_based_costing_files
  where id = p_file_id;

  if not found then
    raise exception 'costing file not found: %', p_file_id;
  end if;

  if not public.is_tenant_staff(v_file.tenant_id) then
    raise exception 'access denied';
  end if;

  if public.normalize_pbc_procurement_status(v_file.status) <> 'procuring' then
    raise exception 'costing file must be procuring to mark packed';
  end if;

  update public.product_based_costing_files
  set
    status = 'dispatch',
    updated_at = now()
  where id = p_file_id;

  return jsonb_build_object(
    'success', true,
    'file_id', p_file_id,
    'status', 'dispatch'
  );
end;
$$;
