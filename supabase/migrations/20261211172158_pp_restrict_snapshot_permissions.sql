-- Restrict execute permissions on proxy purchase billing snapshot refresh and internal stale-marking helpers.

REVOKE ALL ON FUNCTION "public"."_pp_mark_report_snapshot_stale"(bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION "public"."_pp_mark_report_snapshot_stale"(bigint) FROM "anon", "authenticated";
GRANT EXECUTE ON FUNCTION "public"."_pp_mark_report_snapshot_stale"(bigint) TO "service_role";

REVOKE ALL ON FUNCTION "public"."refresh_pp_billing_snapshots"(bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION "public"."refresh_pp_billing_snapshots"(bigint) FROM "anon";
GRANT EXECUTE ON FUNCTION "public"."refresh_pp_billing_snapshots"(bigint) TO "authenticated";
GRANT EXECUTE ON FUNCTION "public"."refresh_pp_billing_snapshots"(bigint) TO "service_role";
