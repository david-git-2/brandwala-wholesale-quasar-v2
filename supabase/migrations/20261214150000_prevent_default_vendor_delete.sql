-- Block deleting the system default vendor.

CREATE OR REPLACE FUNCTION public.prevent_default_vendor_delete()
RETURNS trigger
LANGUAGE plpgsql
AS $$
begin
  if coalesce(OLD.is_default, false) or upper(btrim(coalesce(OLD.code, ''))) = 'DEFAULT' then
    raise exception 'the default vendor cannot be deleted';
  end if;
  return OLD;
end;
$$;

DROP TRIGGER IF EXISTS trg_vendors_prevent_default_delete ON public.vendors;

CREATE TRIGGER trg_vendors_prevent_default_delete
BEFORE DELETE ON public.vendors
FOR EACH ROW
EXECUTE FUNCTION public.prevent_default_vendor_delete();
