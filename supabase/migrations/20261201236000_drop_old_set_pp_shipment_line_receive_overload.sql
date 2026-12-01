-- Drop legacy set_pp_shipment_line_receive overloads so PostgREST/RPC named-arg calls are unambiguous

DROP FUNCTION IF EXISTS public.set_pp_shipment_line_receive(bigint, bigint, bigint, numeric, numeric, numeric);
DROP FUNCTION IF EXISTS public.set_pp_shipment_line_receive(bigint, bigint, bigint, numeric, numeric, numeric, numeric, numeric, text, numeric);
