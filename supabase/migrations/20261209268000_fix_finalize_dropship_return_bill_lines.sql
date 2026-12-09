-- Fix finalize_dropship_return: update money_kernel.bill_lines.meta instead of public.global_invoice_items view.
DO $$
DECLARE
  v_def text;
BEGIN
  SELECT pg_get_functiondef('public.finalize_dropship_return(bigint,jsonb,numeric,boolean,text,text)'::regprocedure)
  INTO v_def;

  v_def := replace(
    v_def,
    'update public.global_invoice_items
          set return_quantity = coalesce(return_quantity, 0) + v_returned_qty, updated_at = now()
          where id = v_invoice_item.id;',
    'update money_kernel.bill_lines
          set meta = jsonb_set(
            coalesce(meta, ''{}''::jsonb),
            ''{return_quantity}'',
            to_jsonb(coalesce((meta->>''return_quantity'')::numeric, 0) + v_returned_qty),
            true
          )
          where id = v_invoice_item.id;'
  );

  EXECUTE v_def;
END $$;
