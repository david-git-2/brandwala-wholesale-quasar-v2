-- Default currency on money_kernel.cash_locations:
--   - 'main' and 'courier_bdt' default to 'BDT'
--   - Custom locations can declare default_currency_code (e.g. 'USD')
--   - _desk_profile_cashbook_leg_json exposes default_currency_code and picks the
--     location matching bill currency (preferring 'main' over 'courier_bdt' for BDT)

BEGIN;

SELECT plan(5);

CREATE TEMP TABLE cl_dc_ctx (
  tenant_id bigint,
  cust_prof_id bigint,
  cashbook_id bigint
);

DO $$
DECLARE
  v_ctx jsonb;
  v_tenant bigint;
  v_cust bigint;
  v_cb bigint;
BEGIN
  v_ctx := public._test_money_kernel_bootstrap();
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  v_cust := (v_ctx ->> 'customer_profile_id')::bigint;
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant);

  v_cb := public.fn_provision_kernel_cashbook_for_profile_row(v_tenant, v_cust);
  INSERT INTO cl_dc_ctx VALUES (v_tenant, v_cust, v_cb);
END;
$$;

-- 1. main has default_currency_code = 'BDT'
SELECT is(
  (
    SELECT cl.default_currency_code
      FROM cl_dc_ctx c
      JOIN money_kernel.cash_locations cl
        ON cl.cashbook_id = c.cashbook_id
       AND cl.location_code = 'main'
  ),
  'BDT',
  'default location main has default_currency_code = BDT'
);

-- 2. courier_bdt has default_currency_code = 'BDT'
SELECT is(
  (
    SELECT cl.default_currency_code
      FROM cl_dc_ctx c
      JOIN money_kernel.cash_locations cl
        ON cl.cashbook_id = c.cashbook_id
       AND cl.location_code = 'courier_bdt'
  ),
  'BDT',
  'default location courier_bdt has default_currency_code = BDT'
);

-- 3. Creating a custom location with default_currency_code = 'USD' persists it
DO $$
DECLARE
  c cl_dc_ctx;
BEGIN
  SELECT * INTO c FROM cl_dc_ctx;
  PERFORM public.rpc_create_cash_location(
    c.tenant_id,
    c.cust_prof_id,
    'US Bank',
    'usd_bank',
    'USD'
  );
END;
$$;

SELECT is(
  (
    SELECT cl.default_currency_code
      FROM cl_dc_ctx c
      JOIN money_kernel.cash_locations cl
        ON cl.cashbook_id = c.cashbook_id
       AND cl.location_code = 'usd_bank'
  ),
  'USD',
  'custom location usd_bank stores default_currency_code = USD'
);

-- 4. _desk_profile_cashbook_leg_json picks usd_bank USD bundle over main USD bundle
DO $$
DECLARE
  c cl_dc_ctx;
  v_main_usd bigint;
  v_usd_bank bigint;
  v_leg jsonb;
  v_default_pot bigint;
BEGIN
  SELECT * INTO c FROM cl_dc_ctx;
  v_main_usd := public.fn_provision_kernel_cashbook_currency(
    c.tenant_id, c.cust_prof_id, 'USD', 'main', 120
  );
  v_usd_bank := public.fn_provision_kernel_cashbook_currency(
    c.tenant_id, c.cust_prof_id, 'USD', 'usd_bank', 120
  );

  v_leg := public._desk_profile_cashbook_leg_json(c.tenant_id, c.cust_prof_id, 'USD');
  v_default_pot := (v_leg ->> 'default_pot_id')::bigint;

  IF v_default_pot IS DISTINCT FROM v_usd_bank THEN
    RAISE EXCEPTION 'expected USD default_pot_id=% (usd_bank), got % (main_usd=%)',
      v_usd_bank, v_default_pot, v_main_usd;
  END IF;
END;
$$;

SELECT pass('_desk_profile_cashbook_leg_json picks usd_bank bundle for USD bill');

-- 5. _desk_profile_cashbook_leg_json prefers main over courier_bdt for BDT bill
DO $$
DECLARE
  c cl_dc_ctx;
  v_main_bdt bigint;
  v_leg jsonb;
  v_default_pot bigint;
BEGIN
  SELECT * INTO c FROM cl_dc_ctx;
  SELECT cb.id INTO v_main_bdt
    FROM money_kernel.cash_bundles cb
    JOIN money_kernel.cash_locations cl ON cl.id = cb.cash_location_id
   WHERE cl.cashbook_id = c.cashbook_id
     AND cl.location_code = 'main'
     AND cb.currency_code = 'BDT'
     AND cb.closed_at IS NULL
   ORDER BY cb.id
   LIMIT 1;

  v_leg := public._desk_profile_cashbook_leg_json(c.tenant_id, c.cust_prof_id, 'BDT');
  v_default_pot := (v_leg ->> 'default_pot_id')::bigint;

  IF v_default_pot IS DISTINCT FROM v_main_bdt THEN
    RAISE EXCEPTION 'expected BDT default_pot_id=% (main), got %',
      v_main_bdt, v_default_pot;
  END IF;
END;
$$;

SELECT pass('_desk_profile_cashbook_leg_json prefers main over courier_bdt for BDT');

SELECT * FROM finish();
ROLLBACK;
