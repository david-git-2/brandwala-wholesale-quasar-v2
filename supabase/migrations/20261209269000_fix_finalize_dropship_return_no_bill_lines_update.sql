-- Fix finalize_dropship_return: do not mutate immutable money_kernel.bill_lines after bill is issued.
DO $$
DECLARE
  v_def text;
BEGIN
  SELECT pg_get_functiondef('public.finalize_dropship_return(bigint,jsonb,numeric,boolean,text,text)'::regprocedure)
  INTO v_def;

  v_def := replace(
    v_def,
    'update money_kernel.bill_lines
          set meta = jsonb_set(
            coalesce(meta, ''{}''::jsonb),
            ''{return_quantity}'',
            to_jsonb(coalesce((meta->>''return_quantity'')::numeric, 0) + v_returned_qty),
            true
          )
          where id = v_invoice_item.id;',
    '-- return_quantity is tracked in global_return_items and shop_order_items'
  );

  EXECUTE v_def;
END $$;
