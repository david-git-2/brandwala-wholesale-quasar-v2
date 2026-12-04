-- Drop the older 11-argument update_pp_ap_bill_draft overload (without p_request_nonce)
-- so PostgREST can unambiguously resolve the 12-argument overload.
DROP FUNCTION IF EXISTS "public"."update_pp_ap_bill_draft"(
  bigint,
  bigint,
  bigint[],
  "text",
  "text",
  date,
  jsonb,
  jsonb,
  numeric,
  numeric,
  numeric
);
