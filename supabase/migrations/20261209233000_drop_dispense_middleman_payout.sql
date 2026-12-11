-- Drop public.dispense_middleman_payout_from_tenant which was dropped in
-- 20261030120000_phase1_partial_finish.sql (BP24) and accidentally re-created
-- by 20261105223000_tenant_id_phase8c_bills_profiles_vendors.sql.

DROP FUNCTION IF EXISTS public.dispense_middleman_payout_from_tenant(
  bigint,
  bigint,
  numeric,
  text,
  text,
  bigint,
  bigint
);
