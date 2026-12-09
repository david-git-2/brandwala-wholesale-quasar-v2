-- Drop remaining update_pp_order_line_staff overload that still takes p_received_qty.

DROP FUNCTION IF EXISTS public.update_pp_order_line_staff(
  bigint, bigint, text, numeric, text, text, text, text,
  numeric, bigint, bigint, boolean, text, numeric, numeric, text
);
