-- Task #127: lot amount is the only cash balance; cashbooks.available_balance was never updated.

ALTER TABLE money_kernel.cashbooks
  DROP COLUMN IF EXISTS available_balance;