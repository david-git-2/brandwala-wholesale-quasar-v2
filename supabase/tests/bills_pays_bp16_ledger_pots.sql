-- BP16-r: void/refund ledger legs tag cashbook pots
BEGIN;

SELECT plan(2);

SELECT ok(
  EXISTS (
    SELECT 1
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.proname = '_kernel_reverse_payment'
      AND p.prosrc LIKE '%commission%'
      AND p.prosrc LIKE '%cashbook_point_pot_id%'
  ),
  '_kernel_reverse_payment commission void includes pot metadata'
);

SELECT ok(
  EXISTS (
    SELECT 1
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.proname = '_kernel_reverse_payment'
      AND p.prosrc LIKE '%ap_payout%'
      AND p.prosrc LIKE '%cashbook_point_pot_id%'
  ),
  '_kernel_reverse_payment ap_payout void includes pot metadata'
);

SELECT finish();
ROLLBACK;
