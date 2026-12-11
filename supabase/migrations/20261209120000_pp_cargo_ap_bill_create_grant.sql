-- Cargo AP bill RPCs were missing EXECUTE for authenticated (create was never granted).

GRANT EXECUTE ON FUNCTION "public"."create_pp_cargo_bill_from_shipment"(bigint, bigint, numeric, text, text) TO authenticated, service_role;

GRANT EXECUTE ON FUNCTION "public"."update_pp_cargo_bill_draft"(bigint, bigint, numeric, text, text) TO authenticated, service_role;

GRANT EXECUTE ON FUNCTION "public"."delete_pp_cargo_bill_draft"(bigint, bigint) TO authenticated, service_role;