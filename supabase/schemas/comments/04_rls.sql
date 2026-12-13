-- Comments kernel RLS

ALTER TABLE "public"."comments" ENABLE ROW LEVEL SECURITY;

-- No table policies for client roles: reads/writes go through SECURITY DEFINER RPCs only.

REVOKE ALL ON TABLE "public"."comments" FROM PUBLIC, "anon", "authenticated";
GRANT ALL ON TABLE "public"."comments" TO "service_role";

REVOKE ALL ON SEQUENCE "public"."comments_id_seq" FROM PUBLIC, "anon", "authenticated";
GRANT ALL ON SEQUENCE "public"."comments_id_seq" TO "service_role";

GRANT EXECUTE ON FUNCTION "public"."list_comments"("p_tenant_id" bigint, "p_entity_type" "text", "p_entity_id" "text") TO "authenticated";
GRANT EXECUTE ON FUNCTION "public"."list_comments"("p_tenant_id" bigint, "p_entity_type" "text", "p_entity_id" "text") TO "service_role";

GRANT EXECUTE ON FUNCTION "public"."add_comment"("p_tenant_id" bigint, "p_entity_type" "text", "p_entity_id" "text", "p_body" "text") TO "authenticated";
GRANT EXECUTE ON FUNCTION "public"."add_comment"("p_tenant_id" bigint, "p_entity_type" "text", "p_entity_id" "text", "p_body" "text") TO "service_role";

GRANT EXECUTE ON FUNCTION "public"."soft_delete_comment"("p_tenant_id" bigint, "p_comment_id" bigint) TO "authenticated";
GRANT EXECUTE ON FUNCTION "public"."soft_delete_comment"("p_tenant_id" bigint, "p_comment_id" bigint) TO "service_role";

REVOKE ALL ON FUNCTION "public"."list_comments"("p_tenant_id" bigint, "p_entity_type" "text", "p_entity_id" "text") FROM PUBLIC, "anon";
REVOKE ALL ON FUNCTION "public"."add_comment"("p_tenant_id" bigint, "p_entity_type" "text", "p_entity_id" "text", "p_body" "text") FROM PUBLIC, "anon";
REVOKE ALL ON FUNCTION "public"."soft_delete_comment"("p_tenant_id" bigint, "p_comment_id" bigint) FROM PUBLIC, "anon";

REVOKE ALL ON FUNCTION "public"."assert_comment_entity_allowed"("p_tenant_id" bigint, "p_entity_type" "text", "p_entity_id" "text") FROM PUBLIC, "anon", "authenticated";