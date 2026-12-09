-- BP11: apply_settlement_to_bill + pay leftover kernel (T4-2 contract)
BEGIN;

SELECT plan(4);

SELECT has_function(
  'public',
  'apply_settlement_to_bill',
  ARRAY['bigint', 'bigint', 'text', 'bigint', 'numeric']
);

SELECT has_function(
  'public',
  '_kernel_apply_pay_leftover_to_bill',
  ARRAY['bigint', 'bigint', 'bigint', 'numeric', 'boolean']
);

SELECT has_function(
  'public',
  '_kernel_apply_custody_to_bill',
  ARRAY['bigint', 'bigint', 'numeric']
);

SELECT ok(
  (
    SELECT prosrc LIKE '%custody_entry%'
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.proname = 'apply_settlement_to_bill'
  ),
  'apply_settlement_to_bill has custody_entry branch'
);

SELECT finish();
ROLLBACK;
