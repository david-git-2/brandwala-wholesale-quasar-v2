-- Unused shop dropship wallet RPCs (no Vue call sites; old ledger, not kernel lots).

DROP FUNCTION IF EXISTS public.get_my_dropship_wallet_summary();
DROP FUNCTION IF EXISTS public.list_my_dropship_wallet_ledger(integer, integer);
