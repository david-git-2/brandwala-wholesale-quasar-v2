-- Allow app-scope staff to create a requested purchase request on behalf of a customer group

ALTER TABLE public.pp_purchase_requests
  ALTER COLUMN created_by_member_id DROP NOT NULL;

CREATE OR REPLACE FUNCTION "public"."create_pp_purchase_request_staff"(
    "p_tenant_id" bigint,
    "p_customer_group_id" bigint,
    "p_bucket_instructions" jsonb DEFAULT '[]'::jsonb
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_group_name text;
  v_member_id bigint;
  v_number text;
  v_instructions jsonb;
  v_row public.pp_purchase_requests%ROWTYPE;
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  SELECT g.name INTO v_group_name
  FROM public.pp_people_group g
  WHERE g.id = p_customer_group_id
    AND g.tenant_id = p_tenant_id
    AND g.type = 'customer'
    AND g.deleted_at IS NULL;

  IF v_group_name IS NULL THEN
    RAISE EXCEPTION 'Customer group % not found', p_customer_group_id USING ERRCODE = '22023';
  END IF;

  SELECT m.id INTO v_member_id
  FROM public.pp_people_group_member m
  WHERE m.people_group_id = p_customer_group_id
    AND m.tenant_id = p_tenant_id
    AND m.is_active = true
    AND m.deleted_at IS NULL
  ORDER BY m.id ASC
  LIMIT 1;

  v_number := public.next_document_number(p_tenant_id, 'proxy_purchase_request');
  v_instructions := public._pp_normalize_bucket_instructions(p_bucket_instructions);

  INSERT INTO public.pp_purchase_requests (
    tenant_id, people_group_id, created_by_member_id, status, request_number, bucket_instructions
  ) VALUES (
    p_tenant_id, p_customer_group_id, v_member_id, 'requested', v_number, v_instructions
  )
  RETURNING * INTO v_row;

  RETURN jsonb_build_object(
    'id', v_row.id,
    'request_number', v_row.request_number,
    'status', v_row.status,
    'created_at', v_row.created_at,
    'updated_at', v_row.updated_at,
    'people_group_id', v_row.people_group_id,
    'people_group_name', v_group_name,
    'bucket_instructions', v_row.bucket_instructions,
    'line_count', 0
  );
END;
$$;

ALTER FUNCTION "public"."create_pp_purchase_request_staff"(bigint, bigint, jsonb) OWNER TO "postgres";
GRANT EXECUTE ON FUNCTION "public"."create_pp_purchase_request_staff"(bigint, bigint, jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION "public"."create_pp_purchase_request_staff"(bigint, bigint, jsonb) TO service_role;
