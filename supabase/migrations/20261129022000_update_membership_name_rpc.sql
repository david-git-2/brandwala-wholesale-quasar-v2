-- Allow tenant owners (and superadmins / managers for non-admin roles) to update any member's display name
CREATE OR REPLACE FUNCTION "public"."update_membership_name"("p_membership_id" bigint, "p_name" text) RETURNS "public"."memberships"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
  v_member public.memberships;
begin
  select * into v_member from public.memberships where id = p_membership_id;
  if v_member.id is null then
    raise exception 'Membership not found';
  end if;

  if not (
    public.is_superadmin()
    or public.is_network_owner(v_member.tenant_id)
    or (
      public.is_tenant_manager(v_member.tenant_id)
      and v_member.role in ('staff', 'viewer', 'investor')
    )
  ) then
    raise exception 'Unauthorized';
  end if;

  update public.memberships
  set
    name = nullif(trim(coalesce(p_name, '')), ''),
    updated_at = now()
  where id = p_membership_id
  returning * into v_member;

  return v_member;
end;
$$;

ALTER FUNCTION "public"."update_membership_name"("p_membership_id" bigint, "p_name" text) OWNER TO "postgres";

GRANT ALL ON FUNCTION "public"."update_membership_name"("p_membership_id" bigint, "p_name" text) TO "anon";
GRANT ALL ON FUNCTION "public"."update_membership_name"("p_membership_id" bigint, "p_name" text) TO "authenticated";
GRANT ALL ON FUNCTION "public"."update_membership_name"("p_membership_id" bigint, "p_name" text) TO "service_role";
