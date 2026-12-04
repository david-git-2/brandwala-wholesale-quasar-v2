-- Drop the older 11-argument create_pp_ap_bill_from_lines overload so only
-- the 10-argument pp_purchase_batches version (with p_request_nonce) remains.
DROP FUNCTION IF EXISTS "public"."create_pp_ap_bill_from_lines"(
  bigint,
  bigint[],
  "text",
  "text",
  jsonb,
  jsonb,
  numeric,
  numeric,
  numeric,
  "text",
  bigint
);
