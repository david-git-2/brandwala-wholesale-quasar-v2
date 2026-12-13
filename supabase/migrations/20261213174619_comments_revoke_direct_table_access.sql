-- Comments: block direct table access for anon/authenticated; RPC-only reads/writes.

DROP POLICY IF EXISTS "comments_select" ON "public"."comments";

REVOKE ALL ON TABLE "public"."comments" FROM PUBLIC, "anon", "authenticated";
GRANT ALL ON TABLE "public"."comments" TO "service_role";

REVOKE ALL ON SEQUENCE "public"."comments_id_seq" FROM PUBLIC, "anon", "authenticated";
GRANT ALL ON SEQUENCE "public"."comments_id_seq" TO "service_role";

REVOKE ALL ON FUNCTION "public"."list_comments"(bigint, text, text) FROM PUBLIC, "anon";
GRANT EXECUTE ON FUNCTION "public"."list_comments"(bigint, text, text) TO "authenticated";
GRANT EXECUTE ON FUNCTION "public"."list_comments"(bigint, text, text) TO "service_role";

REVOKE ALL ON FUNCTION "public"."add_comment"(bigint, text, text, text) FROM PUBLIC, "anon";
GRANT EXECUTE ON FUNCTION "public"."add_comment"(bigint, text, text, text) TO "authenticated";
GRANT EXECUTE ON FUNCTION "public"."add_comment"(bigint, text, text, text) TO "service_role";

REVOKE ALL ON FUNCTION "public"."soft_delete_comment"(bigint, bigint) FROM PUBLIC, "anon";
GRANT EXECUTE ON FUNCTION "public"."soft_delete_comment"(bigint, bigint) TO "authenticated";
GRANT EXECUTE ON FUNCTION "public"."soft_delete_comment"(bigint, bigint) TO "service_role";