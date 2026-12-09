-- Drop leftover v1 permissive SELECT policies that bypassed can_read_money_kernel on cashbooks and cash_locations
DROP POLICY IF EXISTS mk_cashbook_accounts_select ON money_kernel.cashbooks;
DROP POLICY IF EXISTS mk_cashbook_points_select ON money_kernel.cash_locations;
