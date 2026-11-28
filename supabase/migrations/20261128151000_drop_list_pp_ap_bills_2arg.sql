-- PostgREST cannot disambiguate (bigint, integer) vs (bigint, integer, text default null).
DROP FUNCTION IF EXISTS public.list_pp_ap_bills(bigint, integer);