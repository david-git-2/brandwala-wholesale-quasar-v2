-- Freeze cargo, FX, profit, VAT, and offer mode after the offer is sent.

CREATE OR REPLACE FUNCTION public.trg_fn_pbc_files_lock_rates_after_offer()
RETURNS trigger
LANGUAGE plpgsql
AS $$
begin
  if lower(btrim(coalesce(OLD.status, ''))) in ('pending', 'cancelled', '') then
    return NEW;
  end if;

  if NEW.cargo_rate_kg_gbp is distinct from OLD.cargo_rate_kg_gbp
     or NEW.conversion_rate is distinct from OLD.conversion_rate
     or NEW.profit_rate is distinct from OLD.profit_rate
     or NEW.vat_rate is distinct from OLD.vat_rate
     or NEW.offer_pricing_mode is distinct from OLD.offer_pricing_mode
  then
    raise exception 'rates are locked after the offer is sent';
  end if;

  return NEW;
end;
$$;

DROP TRIGGER IF EXISTS trg_pbc_files_lock_rates_after_offer ON public.product_based_costing_files;

CREATE TRIGGER trg_pbc_files_lock_rates_after_offer
BEFORE UPDATE ON public.product_based_costing_files
FOR EACH ROW
EXECUTE FUNCTION public.trg_fn_pbc_files_lock_rates_after_offer();
