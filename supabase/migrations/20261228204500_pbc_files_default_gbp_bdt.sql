-- Default all existing product_based_costing_files to buy=GBP and sell=BDT.
-- New inserts without buy_currency_id / sell_currency_id already default to GBP / BDT
-- via trg_fn_pbc_files_stamp_currency_codes.
DO $$
DECLARE
  v_gbp_id bigint;
  v_bdt_id bigint;
BEGIN
  SELECT id INTO v_gbp_id FROM public.global_currencies WHERE code = 'GBP' LIMIT 1;
  SELECT id INTO v_bdt_id FROM public.global_currencies WHERE code = 'BDT' LIMIT 1;

  IF v_gbp_id IS NOT NULL AND v_bdt_id IS NOT NULL THEN
    UPDATE public.product_based_costing_files
       SET buy_currency_id = v_gbp_id,
           buy_currency_code = 'GBP',
           sell_currency_id = v_bdt_id,
           sell_currency_code = 'BDT'
     WHERE buy_currency_id IS DISTINCT FROM v_gbp_id
        OR buy_currency_code IS DISTINCT FROM 'GBP'
        OR sell_currency_id IS DISTINCT FROM v_bdt_id
        OR sell_currency_code IS DISTINCT FROM 'BDT';
  END IF;
END
$$;
