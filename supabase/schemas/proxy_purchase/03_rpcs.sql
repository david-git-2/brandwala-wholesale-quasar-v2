-- Proxy purchase people group RPCs

CREATE OR REPLACE FUNCTION "public"."list_pp_people_groups"(
    "p_tenant_id" bigint,
    "p_type" "text"
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_type text := lower(trim(coalesce(p_type, '')));
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  IF v_type NOT IN ('customer', 'supplier', 'cargo') THEN
    RAISE EXCEPTION 'Invalid people group type: %', p_type USING ERRCODE = '22023';
  END IF;

  RETURN (
    SELECT COALESCE(
      jsonb_agg(
        jsonb_build_object(
          'id', g.id,
          'tenant_id', g.tenant_id,
          'name', g.name,
          'type', g.type,
          'profile_id', g.profile_id,
          'profit_rate', g.profit_rate,
          'member_count', (
            SELECT count(*)::bigint
            FROM public.pp_people_group_member m
            WHERE m.people_group_id = g.id
              AND m.deleted_at IS NULL
          ),
          'created_at', g.created_at
        )
        ORDER BY g.name ASC, g.id ASC
      ),
      '[]'::jsonb
    )
    FROM public.pp_people_group g
    WHERE g.tenant_id = p_tenant_id
      AND g.type = v_type
      AND g.deleted_at IS NULL
  );
END;
$$;

ALTER FUNCTION "public"."list_pp_people_groups"("p_tenant_id" bigint, "p_type" "text") OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."create_pp_people_group"(
    "p_tenant_id" bigint,
    "p_name" "text",
    "p_type" "text",
    "p_profit_rate" numeric DEFAULT 8
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_name text := trim(coalesce(p_name, ''));
  v_type text := lower(trim(coalesce(p_type, '')));
  v_profit_rate numeric := COALESCE(p_profit_rate, 8);
  v_row public.pp_people_group%ROWTYPE;
  v_ptype public.profile_party_type;
  v_profile_id bigint;
  v_group_id bigint;
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  IF length(v_name) = 0 THEN
    RAISE EXCEPTION 'Group name is required' USING ERRCODE = '22023';
  END IF;

  IF v_type NOT IN ('customer', 'supplier', 'cargo') THEN
    RAISE EXCEPTION 'Invalid people group type: %', p_type USING ERRCODE = '22023';
  END IF;

  IF v_profit_rate < 0 THEN
    RAISE EXCEPTION 'Profit rate must be zero or greater' USING ERRCODE = '22023';
  END IF;

  v_ptype := CASE v_type
    WHEN 'customer' THEN 'pp_customer'::public.profile_party_type
    WHEN 'supplier' THEN 'pp_supplier'::public.profile_party_type
    ELSE 'pp_cargo'::public.profile_party_type
  END;

  v_group_id := nextval('public.pp_people_group_id_seq'::regclass);

  v_profile_id := public.upsert_profile_for_party(
    p_tenant_id,
    v_ptype,
    v_group_id,
    v_name
  );
  IF v_profile_id IS NULL THEN
    RAISE EXCEPTION 'profile creation failed for people group %', v_group_id USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO public.pp_people_group (id, tenant_id, name, type, profile_id, profit_rate)
  VALUES (v_group_id, p_tenant_id, v_name, v_type, v_profile_id, v_profit_rate)
  RETURNING * INTO v_row;

  RETURN jsonb_build_object(
    'id', v_row.id,
    'tenant_id', v_row.tenant_id,
    'name', v_row.name,
    'type', v_row.type,
    'profile_id', v_row.profile_id,
    'profit_rate', v_row.profit_rate,
    'member_count', 0::bigint,
    'created_at', v_row.created_at
  );
END;
$$;

ALTER FUNCTION "public"."create_pp_people_group"("p_tenant_id" bigint, "p_name" "text", "p_type" "text", "p_profit_rate" numeric) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."update_pp_people_group_profit_rate"(
    "p_tenant_id" bigint,
    "p_people_group_id" bigint,
    "p_profit_rate" numeric
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_row public.pp_people_group%ROWTYPE;
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  IF p_profit_rate IS NULL OR p_profit_rate < 0 THEN
    RAISE EXCEPTION 'Profit rate must be zero or greater' USING ERRCODE = '22023';
  END IF;

  UPDATE public.pp_people_group
  SET profit_rate = p_profit_rate,
      updated_at = now()
  WHERE id = p_people_group_id
    AND tenant_id = p_tenant_id
    AND deleted_at IS NULL
  RETURNING * INTO v_row;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'People group % not found', p_people_group_id USING ERRCODE = 'P0002';
  END IF;

  RETURN jsonb_build_object(
    'id', v_row.id,
    'tenant_id', v_row.tenant_id,
    'name', v_row.name,
    'type', v_row.type,
    'profile_id', v_row.profile_id,
    'profit_rate', v_row.profit_rate,
    'member_count', (
      SELECT count(*)::bigint
      FROM public.pp_people_group_member m
      WHERE m.people_group_id = v_row.id
        AND m.deleted_at IS NULL
    ),
    'created_at', v_row.created_at
  );
END;
$$;

ALTER FUNCTION "public"."update_pp_people_group_profit_rate"("p_tenant_id" bigint, "p_people_group_id" bigint, "p_profit_rate" numeric) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."list_pp_people_group_members"(
    "p_tenant_id" bigint,
    "p_people_group_id" bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM public.pp_people_group g
    WHERE g.id = p_people_group_id
      AND g.tenant_id = p_tenant_id
      AND g.deleted_at IS NULL
  ) THEN
    RAISE EXCEPTION 'People group not found' USING ERRCODE = 'P0002';
  END IF;

  RETURN (
    SELECT COALESCE(
      jsonb_agg(
        jsonb_build_object(
          'id', m.id,
          'people_group_id', m.people_group_id,
          'name', m.name,
          'email', m.email,
          'role', m.role,
          'is_active', m.is_active,
          'created_at', m.created_at
        )
        ORDER BY m.name ASC, m.id ASC
      ),
      '[]'::jsonb
    )
    FROM public.pp_people_group_member m
    WHERE m.tenant_id = p_tenant_id
      AND m.people_group_id = p_people_group_id
      AND m.deleted_at IS NULL
  );
END;
$$;

ALTER FUNCTION "public"."list_pp_people_group_members"("p_tenant_id" bigint, "p_people_group_id" bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."create_pp_people_group_member"(
    "p_tenant_id" bigint,
    "p_people_group_id" bigint,
    "p_name" "text",
    "p_email" "text",
    "p_role" "text"
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_name text := trim(coalesce(p_name, ''));
  v_email text := lower(trim(coalesce(p_email, '')));
  v_role text := lower(trim(coalesce(p_role, '')));
  v_group public.pp_people_group%ROWTYPE;
  v_row public.pp_people_group_member%ROWTYPE;
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_group
  FROM public.pp_people_group g
  WHERE g.id = p_people_group_id
    AND g.tenant_id = p_tenant_id
    AND g.deleted_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'People group not found' USING ERRCODE = 'P0002';
  END IF;

  IF v_group.type = 'cargo' THEN
    RAISE EXCEPTION 'Cargo groups do not use portal members' USING ERRCODE = '22023';
  END IF;

  IF length(v_name) = 0 THEN
    RAISE EXCEPTION 'Member name is required' USING ERRCODE = '22023';
  END IF;

  IF length(v_email) = 0 THEN
    RAISE EXCEPTION 'Member email is required' USING ERRCODE = '22023';
  END IF;

  IF v_role NOT IN ('admin', 'staff') THEN
    RAISE EXCEPTION 'Invalid member role: %', p_role USING ERRCODE = '22023';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.pp_people_group_member m
    WHERE m.people_group_id = p_people_group_id
      AND lower(trim(m.email)) = v_email
      AND m.deleted_at IS NULL
  ) THEN
    RAISE EXCEPTION 'A member with this email already exists in the group' USING ERRCODE = '23505';
  END IF;

  INSERT INTO public.pp_people_group_member (
    tenant_id,
    people_group_id,
    name,
    email,
    role
  )
  VALUES (
    v_group.tenant_id,
    p_people_group_id,
    v_name,
    v_email,
    v_role
  )
  RETURNING * INTO v_row;

  RETURN jsonb_build_object(
    'id', v_row.id,
    'people_group_id', v_row.people_group_id,
    'name', v_row.name,
    'email', v_row.email,
    'role', v_row.role,
    'is_active', v_row.is_active,
    'created_at', v_row.created_at
  );
END;
$$;

ALTER FUNCTION "public"."create_pp_people_group_member"("p_tenant_id" bigint, "p_people_group_id" bigint, "p_name" "text", "p_email" "text", "p_role" "text") OWNER TO "postgres";

-- Proxy purchase shipment RPCs

CREATE OR REPLACE FUNCTION "public"."_pp_shipment_to_json"("s" "public"."pp_shipment")
RETURNS "jsonb"
    LANGUAGE "sql"
    IMMUTABLE
    AS $$
  SELECT jsonb_build_object(
    'id', s.id,
    'tenant_id', s.tenant_id,
    'name', s.name,
    'shipment_code', s.shipment_code,
    'status', s.status,
    'pp_cargo_group_id', s.pp_cargo_group_id,
    'cargo_bill_id', s.cargo_bill_id,
    'total_weight_kg', s.total_weight_kg,
    'created_at', s.created_at
  );
$$;

ALTER FUNCTION "public"."_pp_shipment_to_json"("public"."pp_shipment") OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_shipments_json"(
    "p_tenant_id" bigint,
    "p_line_id" bigint
) RETURNS "jsonb"
    LANGUAGE "sql"
    STABLE
    AS $$
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'shipment_id', s.id,
        'shipment_code', s.shipment_code,
        'name', s.name,
        'status', s.status,
        'qty', sl.qty,
        'cargo_received_qty', sl.cargo_received_qty,
        'local_received_qty', sl.local_received_qty,
        'local_damaged_qty', sl.local_damaged_qty
      )
      ORDER BY s.created_at DESC, s.id DESC
    ),
    '[]'::jsonb
  )
  FROM public.pp_shipment_line sl
  INNER JOIN public.pp_shipment s
    ON s.id = sl.shipment_id
    AND s.tenant_id = p_tenant_id
    AND s.deleted_at IS NULL
  WHERE sl.tenant_id = p_tenant_id
    AND sl.order_line_id = p_line_id
    AND sl.deleted_at IS NULL;
$$;

ALTER FUNCTION "public"."_pp_order_line_shipments_json"(bigint, bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_shipped_qty"(
    "p_tenant_id" bigint,
    "p_line_id" bigint
) RETURNS numeric
    LANGUAGE "sql"
    STABLE
    AS $$
  SELECT COALESCE(sum(sl.qty), 0)
  FROM public.pp_shipment_line sl
  WHERE sl.tenant_id = p_tenant_id
    AND sl.order_line_id = p_line_id
    AND sl.deleted_at IS NULL;
$$;

ALTER FUNCTION "public"."_pp_order_line_shipped_qty"(bigint, bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_allocatable_qty"(
    "p_tenant_id" bigint,
    "p_line_id" bigint
) RETURNS numeric
    LANGUAGE "sql"
    STABLE
    AS $$
  SELECT GREATEST(
    l.needed_qty
      - public._pp_order_line_batch_refund_sum(p_tenant_id, p_line_id)
      - public._pp_order_line_batch_lost_sum(p_tenant_id, p_line_id),
    0
  )
  FROM public.pp_order_lines l
  WHERE l.tenant_id = p_tenant_id
    AND l.id = p_line_id
    AND l.deleted_at IS NULL;
$$;

ALTER FUNCTION "public"."_pp_order_line_allocatable_qty"(bigint, bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_local_received_sum"(
    "p_tenant_id" bigint,
    "p_line_id" bigint
) RETURNS numeric
    LANGUAGE "sql"
    STABLE
    AS $$
  SELECT COALESCE(sum(sl.local_received_qty), 0)
  FROM public.pp_shipment_line sl
  INNER JOIN public.pp_shipment s
    ON s.id = sl.shipment_id
    AND s.tenant_id = p_tenant_id
    AND s.deleted_at IS NULL
    AND s.status <> 'cancelled'
  WHERE sl.tenant_id = p_tenant_id
    AND sl.order_line_id = p_line_id
    AND sl.deleted_at IS NULL;
$$;

ALTER FUNCTION "public"."_pp_order_line_local_received_sum"(bigint, bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_local_warehouse_qty"(
    "p_tenant_id" bigint,
    "p_line_id" bigint
) RETURNS numeric
    LANGUAGE "sql"
    STABLE
    AS $$
  SELECT COALESCE((
    SELECT sum(
      GREATEST(
        0,
        CASE
          WHEN s.status IN ('local_warehouse') THEN
            GREATEST(sl.local_received_qty, sl.cargo_received_qty, sl.qty)
              - sl.local_lost_qty - sl.local_damaged_qty
          ELSE GREATEST(0, sl.local_received_qty - sl.local_lost_qty)
        END
      )
    )
    FROM public.pp_shipment_line sl
    INNER JOIN public.pp_shipment s
      ON s.id = sl.shipment_id
      AND s.tenant_id = p_tenant_id
      AND s.deleted_at IS NULL
      AND s.status <> 'cancelled'
    WHERE sl.tenant_id = p_tenant_id
      AND sl.order_line_id = p_line_id
      AND sl.deleted_at IS NULL
  ), 0);
$$;

ALTER FUNCTION "public"."_pp_order_line_local_warehouse_qty"(bigint, bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_ap_billable_qty"(
    "p_tenant_id" bigint,
    "p_line_id" bigint
) RETURNS numeric
    LANGUAGE "sql"
    STABLE
    AS $$
  SELECT GREATEST(
    COALESCE(l.placed_qty, 0)
      - public._pp_order_line_batch_refund_sum(p_tenant_id, p_line_id)
      - public._pp_order_line_billed_qty(p_tenant_id, p_line_id, 'proxy_purchase_ap'),
    0
  )
  FROM public.pp_order_lines l
  WHERE l.tenant_id = p_tenant_id
    AND l.id = p_line_id
    AND l.deleted_at IS NULL;
$$;

ALTER FUNCTION "public"."_pp_order_line_ap_billable_qty"(bigint, bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_ar_billable_qty"(
    "p_tenant_id" bigint,
    "p_line_id" bigint
) RETURNS numeric
    LANGUAGE "sql"
    STABLE
    AS $$
  SELECT GREATEST(
    public._pp_order_line_local_warehouse_qty(p_tenant_id, p_line_id)
      - public._pp_order_line_billed_qty(p_tenant_id, p_line_id, 'proxy_purchase_ar'),
    0
  );
$$;

ALTER FUNCTION "public"."_pp_order_line_ar_billable_qty"(bigint, bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."pp_recompute_order_line_placement"(
    "p_tenant_id" bigint,
    "p_line_id" bigint
) RETURNS void
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_line public.pp_order_lines%ROWTYPE;
  v_needed numeric;
  v_refund numeric;
  v_uk_lost numeric;
  v_local numeric;
  v_damaged numeric;
  v_accounted numeric;
  v_has_open_flight boolean;
  v_has_in_flight boolean;
  v_has_cargo_warehouse boolean;
  v_placement text;
BEGIN
  SELECT * INTO v_line
  FROM public.pp_order_lines l
  WHERE l.id = p_line_id
    AND l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RETURN;
  END IF;

  v_local := public._pp_order_line_local_warehouse_qty(p_tenant_id, p_line_id);

  UPDATE public.pp_order_lines l
  SET local_warehouse_qty = v_local,
      updated_at = now()
  WHERE l.id = p_line_id
    AND l.tenant_id = p_tenant_id
    AND l.local_warehouse_qty IS DISTINCT FROM v_local;

  IF v_line.placement_status IN ('cancelled', 'draft', 'delivered')
     OR v_line.status IN ('draft', 'cancelled', 'done') THEN
    RETURN;
  END IF;

  v_needed := v_line.needed_qty;
  v_refund := public._pp_order_line_batch_refund_sum(p_tenant_id, p_line_id);
  v_uk_lost := public._pp_order_line_batch_lost_sum(p_tenant_id, p_line_id);

  SELECT COALESCE(sum(sl.local_damaged_qty), 0),
         COALESCE(bool_or(s.status IN ('draft', 'cargo_warehouse', 'in_flight')), false),
         COALESCE(bool_or(s.status = 'in_flight'), false),
         COALESCE(bool_or(s.status = 'cargo_warehouse'), false)
  INTO v_damaged, v_has_open_flight, v_has_in_flight, v_has_cargo_warehouse
  FROM public.pp_shipment_line sl
  INNER JOIN public.pp_shipment s
    ON s.id = sl.shipment_id
    AND s.tenant_id = p_tenant_id
    AND s.deleted_at IS NULL
    AND s.status <> 'cancelled'
  WHERE sl.tenant_id = p_tenant_id
    AND sl.order_line_id = p_line_id
    AND sl.deleted_at IS NULL;

  SELECT COALESCE(sum(
           CASE WHEN s.status IN ('cargo_warehouse', 'in_flight', 'local_warehouse')
             THEN GREATEST(0, sl.qty - sl.cargo_received_qty)
             ELSE 0
           END
         ), 0)
         + COALESCE(sum(
           CASE WHEN s.status = 'local_warehouse'
             THEN GREATEST(0, sl.cargo_received_qty - sl.local_received_qty - sl.local_damaged_qty)
             ELSE 0
           END
         ), 0)
  INTO v_accounted
  FROM public.pp_shipment_line sl
  INNER JOIN public.pp_shipment s
    ON s.id = sl.shipment_id
    AND s.tenant_id = p_tenant_id
    AND s.deleted_at IS NULL
    AND s.status <> 'cancelled'
  WHERE sl.tenant_id = p_tenant_id
    AND sl.order_line_id = p_line_id
    AND sl.deleted_at IS NULL;

  IF NOT v_has_open_flight
     AND v_refund + v_uk_lost + v_local + v_damaged + v_accounted >= v_needed THEN
    v_placement := 'local_warehouse';
  ELSIF v_has_in_flight
        AND v_line.placement_status IN ('added_to_cart', 'order_placed', 'cargo_warehouse', 'processing') THEN
    v_placement := 'in_flight';
  ELSIF v_has_cargo_warehouse
        AND v_line.placement_status IN ('added_to_cart', 'order_placed', 'processing') THEN
    v_placement := 'cargo_warehouse';
  ELSE
    v_placement := v_line.placement_status;
  END IF;

  IF v_placement IS DISTINCT FROM v_line.placement_status
     AND v_placement IN (
       'added_to_cart', 'order_placed', 'cargo_warehouse', 'in_flight',
       'local_warehouse', 'delivered', 'lost', 'processing'
     ) THEN
    UPDATE public.pp_order_lines l
    SET placement_status = v_placement,
        status = public.pp_derive_order_line_status_from_placement(v_placement),
        updated_at = now()
    WHERE l.id = p_line_id
      AND l.tenant_id = p_tenant_id;
  END IF;
END;
$$;

ALTER FUNCTION "public"."pp_recompute_order_line_placement"(bigint, bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_shipment_line_ar_billed_qty"(
    "p_tenant_id" bigint,
    "p_shipment_line_id" bigint
) RETURNS numeric
    LANGUAGE "sql"
    STABLE
    AS $$
  SELECT GREATEST(
    COALESCE((
      SELECT sum(bl.quantity)
      FROM money_kernel.bill_lines bl
      INNER JOIN money_kernel.bills b
        ON b.tenant_id = bl.tenant_id
        AND b.id = bl.bill_id
      WHERE bl.tenant_id = p_tenant_id
        AND bl.source_entity = 'public.pp_shipment_line'
        AND bl.source_id = p_shipment_line_id::text
        AND b.kind = 'proxy_purchase_ar'
        AND b.status <> 'voided'
    ), 0)
    - COALESCE((
      SELECT sum(bl.quantity)
      FROM money_kernel.bill_lines bl
      INNER JOIN money_kernel.bills b
        ON b.tenant_id = bl.tenant_id
        AND b.id = bl.bill_id
      INNER JOIN money_kernel.bills pb
        ON pb.tenant_id = b.tenant_id
        AND pb.id = b.parent_bill_id
      WHERE bl.tenant_id = p_tenant_id
        AND bl.source_entity = 'public.pp_shipment_line'
        AND bl.source_id = p_shipment_line_id::text
        AND b.kind = 'credit_note'
        AND b.status <> 'voided'
        AND pb.kind = 'proxy_purchase_ar'
    ), 0),
    0
  );
$$;

ALTER FUNCTION "public"."_pp_shipment_line_ar_billed_qty"(bigint, bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_billed_qty"(
    "p_tenant_id" bigint,
    "p_line_id" bigint,
    "p_kind" text
) RETURNS numeric
    LANGUAGE "sql"
    STABLE
    AS $$
  SELECT GREATEST(
    COALESCE((
      SELECT sum(bl.quantity)
      FROM money_kernel.bill_lines bl
      INNER JOIN money_kernel.bills b
        ON b.tenant_id = bl.tenant_id
        AND b.id = bl.bill_id
      WHERE bl.tenant_id = p_tenant_id
        AND b.kind = p_kind
        AND b.status <> 'voided'
        AND (
          (bl.source_entity = 'public.pp_order_lines' AND bl.source_id = p_line_id::text)
          OR (
            p_kind = 'proxy_purchase_ap'
            AND bl.source_entity = 'public.pp_purchase_batches'
            AND EXISTS (
              SELECT 1
              FROM public.pp_purchase_batches pb
              WHERE pb.tenant_id = p_tenant_id
                AND pb.id::text = bl.source_id
                AND pb.order_line_id = p_line_id
                AND pb.deleted_at IS NULL
            )
          )
          OR (
            p_kind = 'proxy_purchase_ar'
            AND bl.source_entity = 'public.pp_shipment_line'
            AND EXISTS (
              SELECT 1
              FROM public.pp_shipment_line sl
              WHERE sl.tenant_id = p_tenant_id
                AND sl.id::text = bl.source_id
                AND sl.order_line_id = p_line_id
                AND sl.deleted_at IS NULL
            )
          )
        )
    ), 0)
    - CASE
        WHEN p_kind = 'proxy_purchase_ar' THEN
          COALESCE((
            SELECT sum(bl.quantity)
            FROM money_kernel.bill_lines bl
            INNER JOIN money_kernel.bills b
              ON b.tenant_id = bl.tenant_id
              AND b.id = bl.bill_id
            INNER JOIN money_kernel.bills pb
              ON pb.tenant_id = b.tenant_id
              AND pb.id = b.parent_bill_id
            WHERE bl.tenant_id = p_tenant_id
              AND b.kind = 'credit_note'
              AND b.status <> 'voided'
              AND pb.kind = 'proxy_purchase_ar'
              AND (
                (bl.source_entity = 'public.pp_order_lines' AND bl.source_id = p_line_id::text)
                OR (
                  bl.source_entity = 'public.pp_shipment_line'
                  AND EXISTS (
                    SELECT 1
                    FROM public.pp_shipment_line sl
                    WHERE sl.tenant_id = p_tenant_id
                      AND sl.id::text = bl.source_id
                      AND sl.order_line_id = p_line_id
                      AND sl.deleted_at IS NULL
                  )
                )
              )
          ), 0)
        ELSE 0
      END,
    0
  );
$$;

ALTER FUNCTION "public"."_pp_order_line_billed_qty"(bigint, bigint, text) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_ar_qty_on_bill"(
    "p_tenant_id" bigint,
    "p_line_id" bigint,
    "p_bill_id" bigint
) RETURNS numeric
    LANGUAGE "sql"
    STABLE
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
  SELECT COALESCE(sum(bl.quantity), 0)
  FROM money_kernel.bill_lines bl
  INNER JOIN money_kernel.bills b
    ON b.tenant_id = bl.tenant_id
    AND b.id = bl.bill_id
  WHERE bl.tenant_id = p_tenant_id
    AND bl.bill_id = p_bill_id
    AND b.kind = 'proxy_purchase_ar'
    AND b.status <> 'voided'
    AND (
      (bl.source_entity = 'public.pp_order_lines' AND bl.source_id = p_line_id::text)
      OR (
        bl.source_entity = 'public.pp_shipment_line'
        AND EXISTS (
          SELECT 1
          FROM public.pp_shipment_line sl
          WHERE sl.tenant_id = p_tenant_id
            AND sl.id::text = bl.source_id
            AND sl.order_line_id = p_line_id
            AND sl.deleted_at IS NULL
        )
      )
      OR NULLIF(btrim(bl.meta->>'pp_order_line_id'), '')::bigint = p_line_id
    );
$$;

ALTER FUNCTION "public"."_pp_order_line_ar_qty_on_bill"(bigint, bigint, bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_ar_billable_qty_for_update"(
    "p_tenant_id" bigint,
    "p_line_id" bigint,
    "p_bill_id" bigint
) RETURNS numeric
    LANGUAGE "sql"
    STABLE
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
  SELECT GREATEST(
    public._pp_order_line_ar_billable_qty(p_tenant_id, p_line_id)
      + public._pp_order_line_ar_qty_on_bill(p_tenant_id, p_line_id, p_bill_id),
    0
  );
$$;

ALTER FUNCTION "public"."_pp_order_line_ar_billable_qty_for_update"(bigint, bigint, bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_ap_qty_on_bill"(
    "p_tenant_id" bigint,
    "p_line_id" bigint,
    "p_bill_id" bigint
) RETURNS numeric
    LANGUAGE "sql"
    STABLE
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
  SELECT COALESCE(sum(bl.quantity), 0)
  FROM money_kernel.bill_lines bl
  INNER JOIN money_kernel.bills b
    ON b.tenant_id = bl.tenant_id
    AND b.id = bl.bill_id
  WHERE bl.tenant_id = p_tenant_id
    AND bl.bill_id = p_bill_id
    AND b.kind = 'proxy_purchase_ap'
    AND b.status <> 'voided'
    AND (
      (bl.source_entity = 'public.pp_order_lines' AND bl.source_id = p_line_id::text)
      OR (
        bl.source_entity = 'public.pp_purchase_batches'
        AND EXISTS (
          SELECT 1
          FROM public.pp_purchase_batches pb
          WHERE pb.tenant_id = p_tenant_id
            AND pb.id::text = bl.source_id
            AND pb.order_line_id = p_line_id
            AND pb.deleted_at IS NULL
        )
      )
      OR NULLIF(btrim(bl.meta->>'pp_order_line_id'), '')::bigint = p_line_id
    );
$$;

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_ap_billable_qty_for_update"(
    "p_tenant_id" bigint,
    "p_line_id" bigint,
    "p_bill_id" bigint
) RETURNS numeric
    LANGUAGE "sql"
    STABLE
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
  SELECT GREATEST(
    public._pp_order_line_ap_billable_qty(p_tenant_id, p_line_id)
      + public._pp_order_line_ap_qty_on_bill(p_tenant_id, p_line_id, p_bill_id),
    0
  );
$$;

CREATE OR REPLACE FUNCTION "public"."list_pp_shipments"(
    "p_tenant_id" bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  RETURN (
    SELECT COALESCE(
      jsonb_agg(
        public._pp_shipment_to_json(s)
        ORDER BY s.created_at DESC, s.id DESC
      ),
      '[]'::jsonb
    )
    FROM public.pp_shipment s
    WHERE s.tenant_id = p_tenant_id
      AND s.deleted_at IS NULL
  );
END;
$$;

ALTER FUNCTION "public"."list_pp_shipments"("p_tenant_id" bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."get_pp_shipment"(
    "p_tenant_id" bigint,
    "p_shipment_id" bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_row public.pp_shipment%ROWTYPE;
  v_bill money_kernel.bills%ROWTYPE;
  v_base jsonb;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_row
  FROM public.pp_shipment s
  WHERE s.id = p_shipment_id
    AND s.tenant_id = p_tenant_id
    AND s.deleted_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Shipment not found' USING ERRCODE = 'P0002';
  END IF;

  v_base := public._pp_shipment_to_json(v_row);

  IF v_row.cargo_bill_id IS NULL THEN
    RETURN v_base;
  END IF;

  SELECT * INTO v_bill
  FROM money_kernel.bills b
  WHERE b.id = v_row.cargo_bill_id
    AND b.tenant_id = p_tenant_id;

  IF NOT FOUND THEN
    RETURN v_base;
  END IF;

  RETURN v_base || jsonb_build_object(
    'cargo_bill_invoice_no', v_bill.invoice_no,
    'cargo_bill_status', v_bill.status,
    'cargo_bill_currency_code', v_bill.currency_code,
    'cargo_bill_total_amount', v_bill.total_amount,
    'cargo_bill_note', v_bill.note,
    'cargo_bill_date', v_bill.invoice_date,
    'cargo_bill_cargo_invoice_no', nullif(v_bill.meta->>'cargo_invoice_no', '')
  );
END;
$$;

ALTER FUNCTION "public"."get_pp_shipment"(bigint, bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."set_pp_shipment_line_qty"(
    "p_tenant_id" bigint,
    "p_shipment_id" bigint,
    "p_order_line_id" bigint,
    "p_qty" numeric
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_cap numeric;
  v_other numeric;
  v_status text;
  v_row public.pp_shipment_line%ROWTYPE;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  SELECT sh.status INTO v_status
  FROM public.pp_shipment sh
  WHERE sh.id = p_shipment_id
    AND sh.tenant_id = p_tenant_id
    AND sh.deleted_at IS NULL;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Shipment not found' USING ERRCODE = 'P0002';
  END IF;

  IF v_status <> 'draft' THEN
    RAISE EXCEPTION 'Manifest lines are immutable once shipment is no longer in draft (status: %)', v_status USING ERRCODE = '22023';
  END IF;

  IF p_qty IS NULL OR p_qty <= 0 THEN
    UPDATE public.pp_shipment_line sl
    SET deleted_at = now(),
        updated_at = now()
    WHERE sl.tenant_id = p_tenant_id
      AND sl.shipment_id = p_shipment_id
      AND sl.order_line_id = p_order_line_id
      AND sl.deleted_at IS NULL;

    PERFORM public.pp_recompute_order_line_placement(p_tenant_id, p_order_line_id);

    RETURN jsonb_build_object(
      'shipment_id', p_shipment_id,
      'order_line_id', p_order_line_id,
      'qty', 0
    );
  END IF;

  PERFORM 1
  FROM public.pp_order_lines l
  WHERE l.id = p_order_line_id
    AND l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Order line % not found', p_order_line_id USING ERRCODE = 'P0002';
  END IF;

  v_cap := public._pp_order_line_allocatable_qty(p_tenant_id, p_order_line_id);

  SELECT COALESCE(sum(sl.qty), 0) INTO v_other
  FROM public.pp_shipment_line sl
  INNER JOIN public.pp_shipment s
    ON s.id = sl.shipment_id
    AND s.tenant_id = p_tenant_id
    AND s.deleted_at IS NULL
    AND s.status <> 'cancelled'
  WHERE sl.tenant_id = p_tenant_id
    AND sl.order_line_id = p_order_line_id
    AND sl.shipment_id IS DISTINCT FROM p_shipment_id
    AND sl.deleted_at IS NULL;

  IF v_other + p_qty > v_cap THEN
    RAISE EXCEPTION 'Line % would exceed allocatable qty %', p_order_line_id, v_cap USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_row
  FROM public.pp_shipment_line sl
  WHERE sl.tenant_id = p_tenant_id
    AND sl.shipment_id = p_shipment_id
    AND sl.order_line_id = p_order_line_id
    AND sl.deleted_at IS NULL
  FOR UPDATE;

  IF FOUND THEN
    UPDATE public.pp_shipment_line sl
    SET qty = p_qty,
        cargo_received_qty = LEAST(sl.cargo_received_qty, p_qty),
        local_received_qty = LEAST(sl.local_received_qty, LEAST(sl.cargo_received_qty, p_qty)),
        local_damaged_qty = LEAST(
          sl.local_damaged_qty,
          LEAST(sl.cargo_received_qty, p_qty) - LEAST(sl.local_received_qty, LEAST(sl.cargo_received_qty, p_qty))
        ),
        updated_at = now()
    WHERE sl.id = v_row.id;
  ELSE
    INSERT INTO public.pp_shipment_line (tenant_id, shipment_id, order_line_id, qty)
    VALUES (p_tenant_id, p_shipment_id, p_order_line_id, p_qty);
  END IF;

  PERFORM public.pp_recompute_order_line_placement(p_tenant_id, p_order_line_id);

  RETURN jsonb_build_object(
    'shipment_id', p_shipment_id,
    'order_line_id', p_order_line_id,
    'qty', p_qty
  );
END;
$$;

ALTER FUNCTION "public"."set_pp_shipment_line_qty"(bigint, bigint, bigint, numeric) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."set_pp_shipment_line_receive"(
    "p_tenant_id" bigint,
    "p_shipment_id" bigint,
    "p_order_line_id" bigint,
    "p_cargo_received_qty" numeric DEFAULT NULL::numeric,
    "p_local_received_qty" numeric DEFAULT NULL::numeric,
    "p_local_damaged_qty" numeric DEFAULT NULL::numeric
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_row public.pp_shipment_line%ROWTYPE;
  v_shipment_status text;
  v_cargo numeric;
  v_local numeric;
  v_damaged numeric;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_row
  FROM public.pp_shipment_line sl
  WHERE sl.tenant_id = p_tenant_id
    AND sl.shipment_id = p_shipment_id
    AND sl.order_line_id = p_order_line_id
    AND sl.deleted_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Shipment line allocation not found' USING ERRCODE = 'P0002';
  END IF;

  SELECT s.status INTO v_shipment_status
  FROM public.pp_shipment s
  WHERE s.id = p_shipment_id
    AND s.tenant_id = p_tenant_id
    AND s.deleted_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Shipment not found' USING ERRCODE = 'P0002';
  END IF;

  IF p_cargo_received_qty IS NOT NULL
     AND p_cargo_received_qty IS DISTINCT FROM v_row.cargo_received_qty
     AND v_shipment_status <> 'cargo_warehouse' THEN
    RAISE EXCEPTION 'Cargo received can only be edited in cargo_warehouse status' USING ERRCODE = '22023';
  END IF;

  IF ((p_local_received_qty IS NOT NULL AND p_local_received_qty IS DISTINCT FROM v_row.local_received_qty)
      OR (p_local_damaged_qty IS NOT NULL AND p_local_damaged_qty IS DISTINCT FROM v_row.local_damaged_qty))
     AND v_shipment_status <> 'local_warehouse' THEN
    RAISE EXCEPTION 'Local receive and damaged quantities can only be edited in local_warehouse status' USING ERRCODE = '22023';
  END IF;

  v_cargo := COALESCE(p_cargo_received_qty, v_row.cargo_received_qty);
  v_local := COALESCE(p_local_received_qty, v_row.local_received_qty);
  v_damaged := COALESCE(p_local_damaged_qty, v_row.local_damaged_qty);

  IF v_cargo < 0 OR v_local < 0 OR v_damaged < 0 THEN
    RAISE EXCEPTION 'Receive quantities cannot be negative' USING ERRCODE = '22023';
  END IF;

  IF v_cargo > v_row.qty OR v_local + v_damaged > v_cargo THEN
    RAISE EXCEPTION 'Receive quantities exceed allocation' USING ERRCODE = '22023';
  END IF;

  UPDATE public.pp_shipment_line sl
  SET cargo_received_qty = v_cargo,
      local_received_qty = v_local,
      local_damaged_qty = v_damaged,
      updated_at = now()
  WHERE sl.id = v_row.id;

  PERFORM public.pp_recompute_order_line_placement(p_tenant_id, p_order_line_id);

  RETURN jsonb_build_object(
    'shipment_id', p_shipment_id,
    'order_line_id', p_order_line_id,
    'cargo_received_qty', v_cargo,
    'local_received_qty', v_local,
    'local_damaged_qty', v_damaged
  );
END;
$$;

ALTER FUNCTION "public"."set_pp_shipment_line_receive"(
  bigint, bigint, bigint, numeric, numeric, numeric
) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."update_pp_shipment"(
    "p_tenant_id" bigint,
    "p_shipment_id" bigint,
    "p_name" "text" DEFAULT NULL::"text",
    "p_status" "text" DEFAULT NULL::"text",
    "p_pp_cargo_group_id" bigint DEFAULT NULL::bigint,
    "p_clear_cargo_group" boolean DEFAULT false,
    "p_total_weight_kg" numeric DEFAULT NULL::numeric
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_row public.pp_shipment%ROWTYPE;
  v_old_status text;
  v_new_status text;
  v_line_id bigint;
  v_receive_touched boolean := false;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  IF p_name IS NOT NULL AND length(trim(coalesce(p_name, ''))) = 0 THEN
    RAISE EXCEPTION 'Shipment name cannot be blank' USING ERRCODE = '22023';
  END IF;

  IF p_status IS NOT NULL AND p_status NOT IN (
    'draft', 'cargo_warehouse', 'in_flight', 'local_warehouse', 'cancelled'
  ) THEN
    RAISE EXCEPTION 'Invalid shipment status: % (cargo flight ends at local_warehouse)', p_status USING ERRCODE = '22023';
  END IF;

  IF p_pp_cargo_group_id IS NOT NULL THEN
    PERFORM 1
    FROM public.pp_people_group g
    WHERE g.id = p_pp_cargo_group_id
      AND g.tenant_id = p_tenant_id
      AND g.type = 'cargo'
      AND g.deleted_at IS NULL;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Invalid cargo group' USING ERRCODE = '22023';
    END IF;
  END IF;

  SELECT s.status INTO v_old_status
  FROM public.pp_shipment s
  WHERE s.id = p_shipment_id
    AND s.tenant_id = p_tenant_id
    AND s.deleted_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Shipment not found' USING ERRCODE = 'P0002';
  END IF;

  IF v_old_status = 'draft'
     AND p_status IS NOT NULL
     AND p_status IN ('in_flight', 'local_warehouse') THEN
    RAISE EXCEPTION 'Cannot skip cargo_warehouse from draft' USING ERRCODE = '22023';
  END IF;

  UPDATE public.pp_shipment s
  SET name = COALESCE(nullif(trim(p_name), ''), s.name),
      status = COALESCE(p_status, s.status),
      pp_cargo_group_id = CASE
        WHEN p_clear_cargo_group THEN NULL
        WHEN p_pp_cargo_group_id IS NOT NULL THEN p_pp_cargo_group_id
        ELSE s.pp_cargo_group_id
      END,
      total_weight_kg = COALESCE(p_total_weight_kg, s.total_weight_kg),
      updated_at = now()
  WHERE s.id = p_shipment_id
    AND s.tenant_id = p_tenant_id
    AND s.deleted_at IS NULL
  RETURNING * INTO v_row;

  v_new_status := v_row.status;

  IF v_new_status = 'cargo_warehouse'
     AND v_old_status IS DISTINCT FROM 'cargo_warehouse' THEN
    UPDATE public.pp_shipment_line sl
    SET cargo_received_qty = sl.qty,
        updated_at = now()
    WHERE sl.tenant_id = p_tenant_id
      AND sl.shipment_id = p_shipment_id
      AND sl.deleted_at IS NULL
      AND sl.cargo_received_qty = 0
      AND sl.qty > 0;
    IF FOUND THEN
      v_receive_touched := true;
    END IF;
  END IF;

  IF v_new_status = 'local_warehouse'
     AND v_old_status IS DISTINCT FROM 'local_warehouse' THEN
    UPDATE public.pp_shipment_line sl
    SET local_received_qty = sl.cargo_received_qty,
        updated_at = now()
    WHERE sl.tenant_id = p_tenant_id
      AND sl.shipment_id = p_shipment_id
      AND sl.deleted_at IS NULL
      AND sl.local_received_qty = 0
      AND sl.cargo_received_qty > 0;
    IF FOUND THEN
      v_receive_touched := true;
    END IF;
  END IF;

  IF v_receive_touched THEN
    FOR v_line_id IN
      SELECT DISTINCT sl.order_line_id
      FROM public.pp_shipment_line sl
      WHERE sl.tenant_id = p_tenant_id
        AND sl.shipment_id = p_shipment_id
        AND sl.deleted_at IS NULL
    LOOP
      PERFORM public.pp_recompute_order_line_placement(p_tenant_id, v_line_id);
    END LOOP;
  END IF;

  RETURN public._pp_shipment_to_json(v_row);
END;
$$;

ALTER FUNCTION "public"."update_pp_shipment"(
  bigint, bigint, text, text, bigint, boolean, numeric
) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."delete_pp_shipment"(
    "p_tenant_id" bigint,
    "p_shipment_id" bigint
) RETURNS "void"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'money_kernel', 'public', 'pg_temp'
    AS $$
DECLARE
  v_ship public.pp_shipment%ROWTYPE;
  v_bill money_kernel.bills%ROWTYPE;
  v_line_id bigint;
  v_affected_line_ids bigint[];
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_ship
  FROM public.pp_shipment s
  WHERE s.id = p_shipment_id
    AND s.tenant_id = p_tenant_id
    AND s.deleted_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Shipment not found' USING ERRCODE = 'P0002';
  END IF;

  IF v_ship.cargo_bill_id IS NOT NULL THEN
    SELECT * INTO v_bill
    FROM money_kernel.bills b
    WHERE b.id = v_ship.cargo_bill_id
      AND b.tenant_id = p_tenant_id
    FOR UPDATE;

    IF FOUND THEN
      IF v_bill.status IS DISTINCT FROM 'draft' THEN
        RAISE EXCEPTION 'Cannot delete shipment: connected cargo bill #% is % (only draft bills can be deleted)',
          v_ship.cargo_bill_id, v_bill.status USING ERRCODE = '22023';
      END IF;

      PERFORM money_kernel.fn_kernel_settlement_delete_allowed();
      DELETE FROM money_kernel.bill_lines
      WHERE bill_id = v_ship.cargo_bill_id
        AND tenant_id = p_tenant_id;
      DELETE FROM money_kernel.bills
      WHERE id = v_ship.cargo_bill_id
        AND tenant_id = p_tenant_id;
    END IF;
  END IF;

  SELECT array_agg(DISTINCT sl.order_line_id) INTO v_affected_line_ids
  FROM public.pp_shipment_line sl
  WHERE sl.tenant_id = p_tenant_id
    AND sl.shipment_id = p_shipment_id
    AND sl.deleted_at IS NULL;

  UPDATE public.pp_shipment_line sl
  SET deleted_at = now(),
      updated_at = now()
  WHERE sl.tenant_id = p_tenant_id
    AND sl.shipment_id = p_shipment_id
    AND sl.deleted_at IS NULL;

  UPDATE public.pp_shipment s
  SET deleted_at = now(),
      cargo_bill_id = NULL,
      updated_at = now()
  WHERE s.id = p_shipment_id
    AND s.tenant_id = p_tenant_id;

  IF v_affected_line_ids IS NOT NULL THEN
    FOREACH v_line_id IN ARRAY v_affected_line_ids LOOP
      PERFORM public.pp_recompute_order_line_placement(p_tenant_id, v_line_id);
    END LOOP;
  END IF;
END;
$$;

ALTER FUNCTION "public"."delete_pp_shipment"(bigint, bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."add_pp_shipment_lines"(
    "p_tenant_id" bigint,
    "p_shipment_id" bigint,
    "p_allocations" jsonb
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_item jsonb;
  v_line_id bigint;
  v_batch_id bigint;
  v_qty numeric;
  v_cap numeric;
  v_allocated numeric;
  v_line_supplier_id bigint;
  v_batch_supplier_id bigint;
  v_batch_line_id bigint;
  v_uk_ready numeric;
  v_status text;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  SELECT sh.status INTO v_status
  FROM public.pp_shipment sh
  WHERE sh.id = p_shipment_id
    AND sh.tenant_id = p_tenant_id
    AND sh.deleted_at IS NULL;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Shipment not found' USING ERRCODE = 'P0002';
  END IF;

  IF v_status <> 'draft' THEN
    RAISE EXCEPTION 'Manifest lines are immutable once shipment is no longer in draft (status: %)', v_status USING ERRCODE = '22023';
  END IF;

  IF p_allocations IS NULL OR jsonb_typeof(p_allocations) <> 'array' OR jsonb_array_length(p_allocations) = 0 THEN
    RAISE EXCEPTION 'At least one allocation required' USING ERRCODE = '22023';
  END IF;

  FOR v_item IN SELECT value FROM jsonb_array_elements(p_allocations)
  LOOP
    v_line_id := NULLIF(v_item->>'order_line_id', '')::bigint;
    v_batch_id := NULLIF(v_item->>'purchase_batch_id', '')::bigint;
    v_qty := NULLIF(v_item->>'qty', '')::numeric;

    IF v_line_id IS NULL OR v_qty IS NULL OR v_qty <= 0 THEN
      RAISE EXCEPTION 'Each allocation needs order_line_id and positive qty' USING ERRCODE = '22023';
    END IF;

    SELECT l.pp_supplier_group_id INTO v_line_supplier_id
    FROM public.pp_order_lines l
    WHERE l.id = v_line_id
      AND l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL
    FOR UPDATE;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Order line % not found', v_line_id USING ERRCODE = 'P0002';
    END IF;

    IF v_batch_id IS NOT NULL THEN
      SELECT b.order_line_id, b.pp_supplier_group_id
      INTO v_batch_line_id, v_batch_supplier_id
      FROM public.pp_purchase_batches b
      WHERE b.id = v_batch_id
        AND b.tenant_id = p_tenant_id
        AND b.deleted_at IS NULL
      FOR UPDATE;

      IF NOT FOUND THEN
        RAISE EXCEPTION 'Purchase batch % not found', v_batch_id USING ERRCODE = 'P0002';
      END IF;

      IF v_batch_line_id <> v_line_id THEN
        RAISE EXCEPTION 'Purchase batch % does not belong to order line %', v_batch_id, v_line_id USING ERRCODE = '22023';
      END IF;

      IF v_batch_supplier_id IS DISTINCT FROM v_line_supplier_id THEN
        RAISE EXCEPTION 'Supplier mismatch between purchase batch % and order line %', v_batch_id, v_line_id USING ERRCODE = '22023';
      END IF;

      v_uk_ready := public._pp_purchase_batch_uk_ready_qty(p_tenant_id, v_batch_id);
      IF v_qty > v_uk_ready THEN
        RAISE EXCEPTION 'Cannot allocate % from batch %: only % uk_ready_qty available', v_qty, v_batch_id, v_uk_ready
          USING ERRCODE = '22023';
      END IF;
    ELSE
      v_uk_ready := public._pp_order_line_uk_ready_qty(p_tenant_id, v_line_id);
      IF v_qty > v_uk_ready THEN
        RAISE EXCEPTION 'Cannot allocate % from line %: only % UK warehouse qty available', v_qty, v_line_id, v_uk_ready
          USING ERRCODE = '22023';
      END IF;
    END IF;

    v_cap := public._pp_order_line_allocatable_qty(p_tenant_id, v_line_id);

    SELECT COALESCE(SUM(sl.qty), 0) INTO v_allocated
    FROM public.pp_shipment_line sl
    INNER JOIN public.pp_shipment sh
      ON sh.id = sl.shipment_id
      AND sh.tenant_id = p_tenant_id
      AND sh.deleted_at IS NULL
      AND sh.status <> 'cancelled'
    WHERE sl.tenant_id = p_tenant_id
      AND sl.order_line_id = v_line_id
      AND sl.deleted_at IS NULL;

    IF v_allocated + v_qty > v_cap THEN
      RAISE EXCEPTION 'Line % would exceed allocatable qty %', v_line_id, v_cap USING ERRCODE = '22023';
    END IF;

    IF EXISTS (
      SELECT 1
      FROM public.pp_shipment_line sl
      WHERE sl.tenant_id = p_tenant_id
        AND sl.shipment_id = p_shipment_id
        AND sl.order_line_id = v_line_id
        AND sl.deleted_at IS NULL
    ) THEN
      UPDATE public.pp_shipment_line sl
      SET qty = sl.qty + v_qty,
          purchase_batch_id = COALESCE(sl.purchase_batch_id, v_batch_id),
          updated_at = now()
      WHERE sl.tenant_id = p_tenant_id
        AND sl.shipment_id = p_shipment_id
        AND sl.order_line_id = v_line_id
        AND sl.deleted_at IS NULL;
    ELSE
      INSERT INTO public.pp_shipment_line (tenant_id, shipment_id, order_line_id, purchase_batch_id, qty)
      VALUES (p_tenant_id, p_shipment_id, v_line_id, v_batch_id, v_qty);
    END IF;

    PERFORM public.pp_recompute_order_line_placement(p_tenant_id, v_line_id);
  END LOOP;

  RETURN public.get_pp_shipment(p_tenant_id, p_shipment_id);
END;
$$;

ALTER FUNCTION "public"."add_pp_shipment_lines"(bigint, bigint, jsonb) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."remove_pp_shipment_line"(
    "p_tenant_id" bigint,
    "p_shipment_id" bigint,
    "p_order_line_id" bigint,
    "p_qty" numeric DEFAULT NULL::numeric
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_row public.pp_shipment_line%ROWTYPE;
  v_next numeric;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_row
  FROM public.pp_shipment_line sl
  WHERE sl.tenant_id = p_tenant_id
    AND sl.shipment_id = p_shipment_id
    AND sl.order_line_id = p_order_line_id
    AND sl.deleted_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Shipment line allocation not found' USING ERRCODE = 'P0002';
  END IF;

  IF p_qty IS NULL OR p_qty >= v_row.qty THEN
    UPDATE public.pp_shipment_line sl
    SET deleted_at = now(),
        updated_at = now()
    WHERE sl.id = v_row.id;
  ELSE
    IF p_qty <= 0 THEN
      RAISE EXCEPTION 'Quantity must be positive' USING ERRCODE = '22023';
    END IF;
    v_next := v_row.qty - p_qty;
    UPDATE public.pp_shipment_line sl
    SET qty = v_next,
        cargo_received_qty = LEAST(sl.cargo_received_qty, v_next),
        local_received_qty = LEAST(sl.local_received_qty, LEAST(sl.cargo_received_qty, v_next)),
        updated_at = now()
    WHERE sl.id = v_row.id;
  END IF;

  PERFORM public.pp_recompute_order_line_placement(p_tenant_id, p_order_line_id);

  RETURN jsonb_build_object(
    'shipment_id', p_shipment_id,
    'order_line_id', p_order_line_id
  );
END;
$$;

ALTER FUNCTION "public"."remove_pp_shipment_line"(bigint, bigint, bigint, numeric) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."create_pp_shipment"(
    "p_tenant_id" bigint,
    "p_name" "text",
    "p_pp_cargo_group_id" bigint DEFAULT NULL::bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_name text := trim(coalesce(p_name, ''));
  v_code text;
  v_row public.pp_shipment%ROWTYPE;
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  IF length(v_name) = 0 THEN
    RAISE EXCEPTION 'Shipment name is required' USING ERRCODE = '22023';
  END IF;

  IF p_pp_cargo_group_id IS NOT NULL THEN
    PERFORM 1
    FROM public.pp_people_group g
    WHERE g.id = p_pp_cargo_group_id
      AND g.tenant_id = p_tenant_id
      AND g.type = 'cargo'
      AND g.deleted_at IS NULL;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Invalid cargo group' USING ERRCODE = '22023';
    END IF;
  END IF;

  v_code := public.next_document_number(p_tenant_id, 'proxy_shipment');

  INSERT INTO public.pp_shipment (tenant_id, name, shipment_code, status, pp_cargo_group_id)
  VALUES (p_tenant_id, v_name, v_code, 'draft', p_pp_cargo_group_id)
  RETURNING * INTO v_row;

  RETURN public._pp_shipment_to_json(v_row);
END;
$$;

ALTER FUNCTION "public"."create_pp_shipment"("p_tenant_id" bigint, "p_name" "text", "p_pp_cargo_group_id" bigint) OWNER TO "postgres";

-- Proxy portal login

CREATE OR REPLACE FUNCTION "public"."check_proxy_login_access"(
    "p_email" "text",
    "p_tenant_id" bigint DEFAULT NULL::bigint
) RETURNS TABLE(
    "has_match" boolean,
    "matched_role" "text",
    "member_id" bigint,
    "member_name" "text",
    "member_email" "text",
    "member_tenant_id" bigint,
    "people_group_id" bigint,
    "people_group_name" "text",
    "people_group_type" "text",
    "member_is_active" boolean,
    "people_group_is_active" boolean,
    "member_created_at" timestamp with time zone,
    "member_updated_at" timestamp with time zone
)
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_email text;
BEGIN
  v_email := public.current_user_email();

  IF v_email IS NULL OR length(v_email) = 0 THEN
    RETURN;
  END IF;
  IF p_email IS NOT NULL AND trim(p_email) <> '' AND lower(trim(p_email)) <> v_email THEN
    RAISE EXCEPTION 'email mismatch';
  END IF;

  RETURN QUERY
  SELECT
    true,
    m.role,
    m.id,
    coalesce(nullif(trim(m.name), ''), ''),
    lower(trim(m.email)),
    m.tenant_id,
    g.id,
    g.name,
    g.type,
    m.is_active,
    (g.is_active AND g.deleted_at IS NULL),
    m.created_at,
    m.updated_at
  FROM public.pp_people_group_member m
  INNER JOIN public.pp_people_group g
    ON g.id = m.people_group_id
  INNER JOIN public.tenants t
    ON t.id = m.tenant_id
  WHERE lower(trim(m.email)) = v_email
    AND m.is_active = true
    AND m.deleted_at IS NULL
    AND g.is_active = true
    AND g.deleted_at IS NULL
    AND t.is_active = true
    AND (p_tenant_id IS NULL OR m.tenant_id = p_tenant_id)
    AND EXISTS (
      SELECT 1
      FROM public.tenant_modules tm
      WHERE tm.tenant_id = m.tenant_id
        AND tm.module_key = 'proxy_purchase'
        AND tm.is_active = true
    )
  ORDER BY
    g.name ASC,
    g.id ASC,
    CASE m.role WHEN 'admin' THEN 1 WHEN 'staff' THEN 2 ELSE 99 END ASC,
    m.id ASC;
END;
$$;

ALTER FUNCTION "public"."check_proxy_login_access"("p_email" "text", "p_tenant_id" bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."get_proxy_bootstrap_context"(
    "p_email" "text" DEFAULT NULL::"text",
    "p_tenant_id" bigint DEFAULT NULL::bigint,
    "p_people_group_member_id" bigint DEFAULT NULL::bigint
) RETURNS TABLE(
    "member_id" bigint,
    "member_name" "text",
    "member_email" "text",
    "member_role" "text",
    "member_is_active" boolean,
    "people_group_id" bigint,
    "people_group_name" "text",
    "people_group_type" "text",
    "people_group_is_active" boolean,
    "tenant_id" bigint,
    "tenant_name" "text",
    "tenant_slug" "text",
    "tenant_is_active" boolean,
    "active_module_keys" "text"[],
    "effective_grants" "jsonb",
    "tenant_role_id" bigint,
    "is_admin" boolean,
    "permission_version" bigint
)
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_email text;
  v_perm_version bigint;
BEGIN
  v_email := public.current_user_email();

  IF v_email IS NULL OR length(v_email) = 0 OR p_tenant_id IS NULL OR p_people_group_member_id IS NULL THEN
    RETURN;
  END IF;
  IF p_email IS NOT NULL AND trim(p_email) <> '' AND lower(trim(p_email)) <> v_email THEN
    RAISE EXCEPTION 'email mismatch';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM public.tenant_modules tm
    WHERE tm.tenant_id = p_tenant_id
      AND tm.module_key = 'proxy_purchase'
      AND tm.is_active = true
  ) THEN
    RETURN;
  END IF;

  v_perm_version := public.get_tenant_permission_version(p_tenant_id);

  RETURN QUERY
  SELECT
    m.id,
    coalesce(nullif(trim(m.name), ''), ''),
    lower(trim(m.email)),
    m.role,
    m.is_active,
    g.id,
    g.name,
    g.type,
    (g.is_active AND g.deleted_at IS NULL),
    t.id,
    t.name,
    t.slug,
    t.is_active,
    ARRAY['proxy_purchase']::text[],
    CASE
      WHEN m.role = 'admin' THEN jsonb_build_array(
        jsonb_build_object('module_key', 'proxy_purchase', 'action', 'view'),
        jsonb_build_object('module_key', 'proxy_purchase', 'action', 'manage')
      )
      ELSE jsonb_build_array(
        jsonb_build_object('module_key', 'proxy_purchase', 'action', 'view')
      )
    END,
    NULL::bigint,
    (m.role = 'admin'),
    v_perm_version
  FROM public.pp_people_group_member m
  INNER JOIN public.pp_people_group g ON g.id = m.people_group_id
  INNER JOIN public.tenants t ON t.id = m.tenant_id
  WHERE m.id = p_people_group_member_id
    AND m.tenant_id = p_tenant_id
    AND lower(trim(m.email)) = v_email
    AND m.is_active = true
    AND m.deleted_at IS NULL
    AND g.is_active = true
    AND g.deleted_at IS NULL
    AND t.is_active = true
  LIMIT 1;
END;
$$;

ALTER FUNCTION "public"."get_proxy_bootstrap_context"("p_email" "text", "p_tenant_id" bigint, "p_people_group_member_id" bigint) OWNER TO "postgres";

-- Proxy customer purchase request (draft / post)

CREATE OR REPLACE FUNCTION "public"."_pp_resolve_proxy_customer_member"("p_tenant_id" bigint)
RETURNS TABLE("member_id" bigint, "people_group_id" bigint)
    LANGUAGE "sql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
  SELECT m.id, g.id
  FROM public.pp_people_group_member m
  INNER JOIN public.pp_people_group g ON g.id = m.people_group_id
  WHERE m.tenant_id = p_tenant_id
    AND lower(trim(m.email)) = lower(trim(public.current_user_email()))
    AND m.is_active = true
    AND m.deleted_at IS NULL
    AND g.type = 'customer'
    AND g.deleted_at IS NULL
  ORDER BY g.id ASC, m.id ASC
  LIMIT 1;
$$;

ALTER FUNCTION "public"."_pp_resolve_proxy_customer_member"("p_tenant_id" bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_resolve_proxy_supplier_member"(
    "p_tenant_id" bigint,
    "p_people_group_member_id" bigint DEFAULT NULL::bigint
) RETURNS TABLE("member_id" bigint, "people_group_id" bigint)
    LANGUAGE "sql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
  SELECT m.id, g.id
  FROM public.pp_people_group_member m
  INNER JOIN public.pp_people_group g ON g.id = m.people_group_id
  WHERE m.tenant_id = p_tenant_id
    AND lower(trim(m.email)) = lower(trim(public.current_user_email()))
    AND m.is_active = true
    AND m.deleted_at IS NULL
    AND g.type = 'supplier'
    AND g.deleted_at IS NULL
    AND (
      p_people_group_member_id IS NULL
      OR m.id = p_people_group_member_id
    )
  ORDER BY
    CASE WHEN p_people_group_member_id IS NOT NULL AND m.id = p_people_group_member_id THEN 0 ELSE 1 END,
    g.id ASC,
    m.id ASC
  LIMIT 1;
$$;

ALTER FUNCTION "public"."_pp_resolve_proxy_supplier_member"("p_tenant_id" bigint, "p_people_group_member_id" bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_assert_customer_request_access"(
    "p_tenant_id" bigint,
    "p_request_id" bigint
) RETURNS TABLE("member_id" bigint, "people_group_id" bigint, "request_status" "text")
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_member_id bigint;
  v_group_id bigint;
  v_req public.pp_purchase_requests%ROWTYPE;
BEGIN
  SELECT r.member_id, r.people_group_id
  INTO v_member_id, v_group_id
  FROM public._pp_resolve_proxy_customer_member(p_tenant_id) r
  LIMIT 1;

  IF v_member_id IS NULL THEN
    RAISE EXCEPTION 'Proxy customer membership required' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_req
  FROM public.pp_purchase_requests req
  WHERE req.id = p_request_id
    AND req.tenant_id = p_tenant_id
    AND req.deleted_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Purchase request not found' USING ERRCODE = 'P0002';
  END IF;

  IF v_req.people_group_id <> v_group_id THEN
    RAISE EXCEPTION 'Not allowed for this purchase request' USING ERRCODE = '42501';
  END IF;

  RETURN QUERY SELECT v_member_id, v_group_id, v_req.status;
END;
$$;

ALTER FUNCTION "public"."_pp_assert_customer_request_access"("p_tenant_id" bigint, "p_request_id" bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."create_pp_purchase_request_draft"("p_tenant_id" bigint)
RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_member_id bigint;
  v_group_id bigint;
  v_number text;
  v_row public.pp_purchase_requests%ROWTYPE;
BEGIN
  SELECT r.member_id, r.people_group_id INTO v_member_id, v_group_id
  FROM public._pp_resolve_proxy_customer_member(p_tenant_id) r
  LIMIT 1;

  IF v_member_id IS NULL THEN
    RAISE EXCEPTION 'Proxy customer membership required' USING ERRCODE = '42501';
  END IF;

  v_number := public.next_document_number(p_tenant_id, 'proxy_purchase_request');

  INSERT INTO public.pp_purchase_requests (
    tenant_id, people_group_id, created_by_member_id, status, request_number
  ) VALUES (
    p_tenant_id, v_group_id, v_member_id, 'draft', v_number
  )
  RETURNING * INTO v_row;

  RETURN jsonb_build_object(
    'id', v_row.id,
    'tenant_id', v_row.tenant_id,
    'people_group_id', v_row.people_group_id,
    'created_by_member_id', v_row.created_by_member_id,
    'status', v_row.status,
    'request_number', v_row.request_number,
    'bucket_instructions', v_row.bucket_instructions,
    'created_at', v_row.created_at,
    'updated_at', v_row.updated_at
  );
END;
$$;

ALTER FUNCTION "public"."create_pp_purchase_request_draft"("p_tenant_id" bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."get_pp_purchase_request"("p_tenant_id" bigint, "p_request_id" bigint)
RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_row public.pp_purchase_requests%ROWTYPE;
BEGIN
  PERFORM public._pp_assert_customer_request_access(p_tenant_id, p_request_id);

  SELECT * INTO v_row
  FROM public.pp_purchase_requests r
  WHERE r.id = p_request_id
    AND r.tenant_id = p_tenant_id
    AND r.deleted_at IS NULL;

  RETURN jsonb_build_object(
    'id', v_row.id,
    'tenant_id', v_row.tenant_id,
    'people_group_id', v_row.people_group_id,
    'created_by_member_id', v_row.created_by_member_id,
    'status', v_row.status,
    'request_number', v_row.request_number,
    'bucket_instructions', v_row.bucket_instructions,
    'created_at', v_row.created_at,
    'updated_at', v_row.updated_at
  );
END;
$$;

ALTER FUNCTION "public"."get_pp_purchase_request"("p_tenant_id" bigint, "p_request_id" bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."list_pp_purchase_requests_for_customer"("p_tenant_id" bigint)
RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_group_id bigint;
BEGIN
  SELECT r.people_group_id INTO v_group_id
  FROM public._pp_resolve_proxy_customer_member(p_tenant_id) r
  LIMIT 1;

  IF v_group_id IS NULL THEN
    RAISE EXCEPTION 'Proxy customer membership required' USING ERRCODE = '42501';
  END IF;

  RETURN (
    SELECT COALESCE(
      jsonb_agg(
        jsonb_build_object(
          'id', req.id,
          'request_number', req.request_number,
          'status', req.status,
          'progress_status', CASE
            WHEN req.status = 'draft' THEN 'draft'
            WHEN COALESCE(agg.line_count, 0) = 0 THEN 'requested'
            WHEN agg.cancelled_count = agg.line_count THEN 'cancelled'
            WHEN (agg.done_count + agg.cancelled_count) = agg.line_count AND agg.done_count > 0 THEN 'done'
            WHEN agg.processing_count > 0 OR agg.done_count > 0 OR agg.cancelled_count > 0 THEN 'processing'
            ELSE 'requested'
          END,
          'created_at', req.created_at,
          'updated_at', req.updated_at,
          'line_count', COALESCE(agg.line_count, 0),
          'line_summary', jsonb_build_object(
            'requested', COALESCE(agg.requested_count, 0),
            'processing', COALESCE(agg.processing_count, 0),
            'done', COALESCE(agg.done_count, 0),
            'cancelled', COALESCE(agg.cancelled_count, 0)
          ),
          'qty_summary', jsonb_build_object(
            'needed', COALESCE(agg.needed_qty, 0),
            'placed', COALESCE(agg.placed_qty, 0),
            'local_warehouse', COALESCE(agg.local_warehouse_qty, 0),
            'delivered', COALESCE(agg.delivered_qty, 0),
            'cancelled', COALESCE(agg.cancelled_qty, 0)
          )
        )
        ORDER BY req.created_at DESC, req.id DESC
      ),
      '[]'::jsonb
    )
    FROM public.pp_purchase_requests req
    LEFT JOIN LATERAL (
      SELECT
        count(*)::bigint AS line_count,
        count(*) FILTER (WHERE l.status IN ('draft', 'requested'))::bigint AS requested_count,
        count(*) FILTER (WHERE l.status = 'processing')::bigint AS processing_count,
        count(*) FILTER (WHERE l.status = 'done')::bigint AS done_count,
        count(*) FILTER (WHERE l.status = 'cancelled')::bigint AS cancelled_count,
        COALESCE(SUM(l.needed_qty), 0) AS needed_qty,
        COALESCE(SUM(COALESCE(l.placed_qty, 0)), 0) AS placed_qty,
        COALESCE(SUM(l.local_warehouse_qty), 0) AS local_warehouse_qty,
        COALESCE(SUM(l.delivered_qty), 0) AS delivered_qty,
        COALESCE(SUM(l.cancelled_qty), 0) AS cancelled_qty
      FROM public.pp_order_lines l
      WHERE l.tenant_id = p_tenant_id
        AND l.purchase_request_id = req.id
        AND l.deleted_at IS NULL
    ) agg ON true
    WHERE req.tenant_id = p_tenant_id
      AND req.people_group_id = v_group_id
      AND req.deleted_at IS NULL
  );
END;
$$;

ALTER FUNCTION "public"."list_pp_purchase_requests_for_customer"("p_tenant_id" bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."list_pp_purchase_requests_for_customer_page"(
    "p_tenant_id" bigint,
    "p_search" "text" DEFAULT NULL::"text",
    "p_status" "text" DEFAULT NULL::"text",
    "p_limit" integer DEFAULT 25,
    "p_cursor_created_at" timestamp with time zone DEFAULT NULL::timestamp with time zone,
    "p_cursor_id" bigint DEFAULT NULL::bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_group_id bigint;
  v_limit integer;
  v_search text;
  v_status text;
  v_data jsonb;
  v_fetched integer;
  v_has_more boolean := false;
  v_next_cursor jsonb := NULL;
BEGIN
  SELECT r.people_group_id INTO v_group_id
  FROM public._pp_resolve_proxy_customer_member(p_tenant_id) r
  LIMIT 1;

  IF v_group_id IS NULL THEN
    RAISE EXCEPTION 'Proxy customer membership required' USING ERRCODE = '42501';
  END IF;

  v_limit := greatest(1, least(COALESCE(p_limit, 25), 100));
  v_search := nullif(btrim(COALESCE(p_search, '')), '');
  v_status := nullif(lower(btrim(COALESCE(p_status, ''))), '');
  IF v_status = 'all' THEN
    v_status := NULL;
  END IF;

  IF v_status IS NOT NULL AND v_status NOT IN ('draft', 'requested', 'processing', 'done', 'cancelled') THEN
    RAISE EXCEPTION 'invalid_arguments: status must be draft, requested, processing, done, cancelled, or all';
  END IF;

  SELECT COALESCE(
    jsonb_agg(q.row_json ORDER BY q.created_at DESC, q.id DESC),
    '[]'::jsonb
  )
  INTO v_data
  FROM (
    SELECT
      computed.id,
      computed.created_at,
      computed.row_json
    FROM (
      SELECT
        req.id,
        req.created_at,
        CASE
          WHEN req.status = 'draft' THEN 'draft'
          WHEN COALESCE(agg.line_count, 0) = 0 THEN 'requested'
          WHEN agg.cancelled_count = agg.line_count THEN 'cancelled'
          WHEN (agg.done_count + agg.cancelled_count) = agg.line_count AND agg.done_count > 0 THEN 'done'
          WHEN agg.processing_count > 0 OR agg.done_count > 0 OR agg.cancelled_count > 0 THEN 'processing'
          ELSE 'requested'
        END AS progress_status,
        jsonb_build_object(
          'id', req.id,
          'request_number', req.request_number,
          'status', req.status,
          'progress_status', CASE
            WHEN req.status = 'draft' THEN 'draft'
            WHEN COALESCE(agg.line_count, 0) = 0 THEN 'requested'
            WHEN agg.cancelled_count = agg.line_count THEN 'cancelled'
            WHEN (agg.done_count + agg.cancelled_count) = agg.line_count AND agg.done_count > 0 THEN 'done'
            WHEN agg.processing_count > 0 OR agg.done_count > 0 OR agg.cancelled_count > 0 THEN 'processing'
            ELSE 'requested'
          END,
          'created_at', req.created_at,
          'updated_at', req.updated_at,
          'line_count', COALESCE(agg.line_count, 0),
          'line_summary', jsonb_build_object(
            'requested', COALESCE(agg.requested_count, 0),
            'processing', COALESCE(agg.processing_count, 0),
            'done', COALESCE(agg.done_count, 0),
            'cancelled', COALESCE(agg.cancelled_count, 0)
          ),
          'qty_summary', jsonb_build_object(
            'needed', COALESCE(agg.needed_qty, 0),
            'placed', COALESCE(agg.placed_qty, 0),
            'local_warehouse', COALESCE(agg.local_warehouse_qty, 0),
            'delivered', COALESCE(agg.delivered_qty, 0),
            'cancelled', COALESCE(agg.cancelled_qty, 0)
          )
        ) AS row_json
      FROM public.pp_purchase_requests req
      LEFT JOIN LATERAL (
        SELECT
          count(*)::bigint AS line_count,
          count(*) FILTER (WHERE l.status IN ('draft', 'requested'))::bigint AS requested_count,
          count(*) FILTER (WHERE l.status = 'processing')::bigint AS processing_count,
          count(*) FILTER (WHERE l.status = 'done')::bigint AS done_count,
          count(*) FILTER (WHERE l.status = 'cancelled')::bigint AS cancelled_count,
          COALESCE(SUM(l.needed_qty), 0) AS needed_qty,
          COALESCE(SUM(COALESCE(l.placed_qty, 0)), 0) AS placed_qty,
          COALESCE(SUM(l.local_warehouse_qty), 0) AS local_warehouse_qty,
          COALESCE(SUM(l.delivered_qty), 0) AS delivered_qty,
          COALESCE(SUM(l.cancelled_qty), 0) AS cancelled_qty
        FROM public.pp_order_lines l
        WHERE l.tenant_id = p_tenant_id
          AND l.purchase_request_id = req.id
          AND l.deleted_at IS NULL
      ) agg ON true
      WHERE req.tenant_id = p_tenant_id
        AND req.people_group_id = v_group_id
        AND req.deleted_at IS NULL
        AND (
          v_search IS NULL
          OR COALESCE(req.request_number, '') ILIKE '%' || v_search || '%'
          OR ('Request #' || req.id::text) ILIKE '%' || v_search || '%'
          OR EXISTS (
            SELECT 1
            FROM public.pp_order_lines l2
            WHERE l2.tenant_id = p_tenant_id
              AND l2.purchase_request_id = req.id
              AND l2.deleted_at IS NULL
              AND (
                l2.url ILIKE '%' || v_search || '%'
                OR COALESCE(l2.product_name, '') ILIKE '%' || v_search || '%'
              )
          )
        )
        AND (
          p_cursor_created_at IS NULL
          OR p_cursor_id IS NULL
          OR (req.created_at, req.id) < (p_cursor_created_at, p_cursor_id)
        )
    ) computed
    WHERE v_status IS NULL OR computed.progress_status = v_status
    ORDER BY computed.created_at DESC, computed.id DESC
    LIMIT v_limit + 1
  ) q;

  v_fetched := COALESCE(jsonb_array_length(v_data), 0);
  IF v_fetched > v_limit THEN
    v_has_more := true;
    v_data := COALESCE(
      (
        SELECT jsonb_agg(
          elem
          ORDER BY (elem->>'created_at')::timestamptz DESC, (elem->>'id')::bigint DESC
        )
        FROM (
          SELECT elem
          FROM jsonb_array_elements(v_data) AS elem
          LIMIT v_limit
        ) trimmed
      ),
      '[]'::jsonb
    );
  END IF;

  IF v_has_more AND COALESCE(jsonb_array_length(v_data), 0) > 0 THEN
    v_next_cursor := jsonb_build_object(
      'created_at', v_data->(jsonb_array_length(v_data) - 1)->>'created_at',
      'id', (v_data->(jsonb_array_length(v_data) - 1)->>'id')::bigint
    );
  END IF;

  RETURN jsonb_build_object(
    'data', v_data,
    'meta', jsonb_build_object(
      'has_more', v_has_more,
      'next_cursor', v_next_cursor
    )
  );
END;
$$;

ALTER FUNCTION "public"."list_pp_purchase_requests_for_customer_page"(
    bigint, text, text, integer, timestamp with time zone, bigint
) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."list_pp_purchase_requests"("p_tenant_id" bigint)
RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  RETURN (
    SELECT COALESCE(
      jsonb_agg(
        jsonb_build_object(
          'id', req.id,
          'request_number', req.request_number,
          'status', req.status,
          'progress_status', CASE
            WHEN req.status = 'draft' THEN 'draft'
            WHEN COALESCE(agg.line_count, 0) = 0 THEN 'requested'
            WHEN agg.cancelled_count = agg.line_count THEN 'cancelled'
            WHEN (agg.done_count + agg.cancelled_count) = agg.line_count AND agg.done_count > 0 THEN 'done'
            WHEN agg.processing_count > 0 OR agg.done_count > 0 OR agg.cancelled_count > 0 THEN 'processing'
            ELSE 'requested'
          END,
          'created_at', req.created_at,
          'updated_at', req.updated_at,
          'people_group_id', req.people_group_id,
          'people_group_name', g.name,
          'bucket_instructions', req.bucket_instructions,
          'line_count', COALESCE(agg.line_count, 0),
          'line_summary', jsonb_build_object(
            'requested', COALESCE(agg.requested_count, 0),
            'processing', COALESCE(agg.processing_count, 0),
            'done', COALESCE(agg.done_count, 0),
            'cancelled', COALESCE(agg.cancelled_count, 0)
          ),
          'store_hosts', to_jsonb(COALESCE(agg.store_hosts, '{}'::text[]))
        )
        ORDER BY req.created_at DESC, req.id DESC
      ),
      '[]'::jsonb
    )
    FROM public.pp_purchase_requests req
    INNER JOIN public.pp_people_group g ON g.id = req.people_group_id AND g.deleted_at IS NULL
    LEFT JOIN LATERAL (
      SELECT
        count(*)::bigint AS line_count,
        count(*) FILTER (WHERE l.status IN ('draft', 'requested'))::bigint AS requested_count,
        count(*) FILTER (WHERE l.status = 'processing')::bigint AS processing_count,
        count(*) FILTER (WHERE l.status = 'done')::bigint AS done_count,
        count(*) FILTER (WHERE l.status = 'cancelled')::bigint AS cancelled_count,
        COALESCE(
          array_agg(DISTINCT public._pp_order_line_url_host(l.url))
            FILTER (WHERE length(public._pp_order_line_url_host(l.url)) > 0),
          '{}'::text[]
        ) AS store_hosts
      FROM public.pp_order_lines l
      WHERE l.tenant_id = p_tenant_id
        AND l.purchase_request_id = req.id
        AND l.deleted_at IS NULL
    ) agg ON true
    WHERE req.tenant_id = p_tenant_id
      AND req.deleted_at IS NULL
      AND req.status = 'requested'
  );
END;
$$;

ALTER FUNCTION "public"."list_pp_purchase_requests"("p_tenant_id" bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION public.list_pp_purchase_requests_for_staff_page(
  p_tenant_id bigint,
  p_limit integer DEFAULT 25,
  p_cursor_created_at timestamp with time zone DEFAULT NULL,
  p_cursor_id bigint DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO public
AS $$
DECLARE
  v_limit integer;
  v_data jsonb;
  v_fetched integer;
  v_has_more boolean := false;
  v_next_cursor jsonb := NULL;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  v_limit := greatest(1, least(COALESCE(p_limit, 25), 100));

  SELECT COALESCE(
    jsonb_agg(page.row_json ORDER BY page.created_at DESC, page.id DESC),
    '[]'::jsonb
  )
  INTO v_data
  FROM (
    SELECT
      req.id,
      req.created_at,
      jsonb_build_object(
        'id', req.id,
        'request_number', req.request_number,
        'status', req.status,
        'progress_status', CASE
          WHEN req.status = 'draft' THEN 'draft'
          WHEN COALESCE(agg.line_count, 0) = 0 THEN 'requested'
          WHEN agg.cancelled_count = agg.line_count THEN 'cancelled'
          WHEN (agg.done_count + agg.cancelled_count) = agg.line_count AND agg.done_count > 0 THEN 'done'
          WHEN agg.processing_count > 0 OR agg.done_count > 0 OR agg.cancelled_count > 0 THEN 'processing'
          ELSE 'requested'
        END,
        'created_at', req.created_at,
        'updated_at', req.updated_at,
        'people_group_id', req.people_group_id,
        'people_group_name', g.name,
        'bucket_instructions', req.bucket_instructions,
        'line_count', COALESCE(agg.line_count, 0),
        'line_summary', jsonb_build_object(
          'requested', COALESCE(agg.requested_count, 0),
          'processing', COALESCE(agg.processing_count, 0),
          'done', COALESCE(agg.done_count, 0),
          'cancelled', COALESCE(agg.cancelled_count, 0)
        ),
        'store_hosts', to_jsonb(COALESCE(agg.store_hosts, '{}'::text[]))
      ) AS row_json
    FROM public.pp_purchase_requests req
    INNER JOIN public.pp_people_group g ON g.id = req.people_group_id AND g.deleted_at IS NULL
    LEFT JOIN LATERAL (
      SELECT
        count(*)::bigint AS line_count,
        count(*) FILTER (WHERE l.status IN ('draft', 'requested'))::bigint AS requested_count,
        count(*) FILTER (WHERE l.status = 'processing')::bigint AS processing_count,
        count(*) FILTER (WHERE l.status = 'done')::bigint AS done_count,
        count(*) FILTER (WHERE l.status = 'cancelled')::bigint AS cancelled_count,
        COALESCE(
          array_agg(DISTINCT public._pp_order_line_url_host(l.url))
            FILTER (WHERE length(public._pp_order_line_url_host(l.url)) > 0),
          '{}'::text[]
        ) AS store_hosts
      FROM public.pp_order_lines l
      WHERE l.tenant_id = p_tenant_id
        AND l.purchase_request_id = req.id
        AND l.deleted_at IS NULL
    ) agg ON true
    WHERE req.tenant_id = p_tenant_id
      AND req.deleted_at IS NULL
      AND req.status = 'requested'
      AND (
        p_cursor_created_at IS NULL
        OR p_cursor_id IS NULL
        OR (req.created_at, req.id) < (p_cursor_created_at, p_cursor_id)
      )
    ORDER BY req.created_at DESC, req.id DESC
    LIMIT v_limit + 1
  ) page;

  v_fetched := COALESCE(jsonb_array_length(v_data), 0);
  IF v_fetched > v_limit THEN
    v_has_more := true;
    v_data := COALESCE(
      (
        SELECT jsonb_agg(
          elem
          ORDER BY (elem->>'created_at')::timestamptz DESC, (elem->>'id')::bigint DESC
        )
        FROM (
          SELECT elem
          FROM jsonb_array_elements(v_data) AS elem
          LIMIT v_limit
        ) trimmed
      ),
      '[]'::jsonb
    );
  END IF;

  IF v_has_more AND COALESCE(jsonb_array_length(v_data), 0) > 0 THEN
    v_next_cursor := jsonb_build_object(
      'created_at', v_data->(jsonb_array_length(v_data) - 1)->>'created_at',
      'id', (v_data->(jsonb_array_length(v_data) - 1)->>'id')::bigint
    );
  END IF;

  RETURN jsonb_build_object(
    'data', v_data,
    'meta', jsonb_build_object(
      'has_more', v_has_more,
      'next_cursor', v_next_cursor
    )
  );
END;
$$;

ALTER FUNCTION public.list_pp_purchase_requests_for_staff_page(
  bigint, integer, timestamp with time zone, bigint
) OWNER TO postgres;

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

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_primary_shipment_meta"(
    "p_tenant_id" bigint,
    "p_line_id" bigint
) RETURNS TABLE("shipment_id" bigint, "shipment_status" "text")
    LANGUAGE "sql"
    STABLE
    AS $$
  SELECT s.id, s.status::text
  FROM public.pp_shipment_line sl
  INNER JOIN public.pp_shipment s
    ON s.id = sl.shipment_id
    AND s.tenant_id = p_tenant_id
    AND s.deleted_at IS NULL
  WHERE sl.tenant_id = p_tenant_id
    AND sl.order_line_id = p_line_id
    AND sl.deleted_at IS NULL
  ORDER BY s.created_at DESC, s.id DESC
  LIMIT 1;
$$;

ALTER FUNCTION "public"."_pp_order_line_primary_shipment_meta"(bigint, bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_normalize_tracking_urls"(
  "p_tracking_urls" "text"[] DEFAULT NULL::"text"[],
  "p_tracking_url" "text" DEFAULT NULL::"text"
) RETURNS "text"[]
    LANGUAGE "sql"
    IMMUTABLE
    AS $$
  SELECT COALESCE(
    (
      SELECT array_agg(v.val ORDER BY v.first_ord)
      FROM (
        SELECT
          btrim(u.val) AS val,
          min(u.ord) AS first_ord
        FROM unnest(
          CASE
            WHEN p_tracking_urls IS NOT NULL THEN p_tracking_urls
            WHEN p_tracking_url IS NOT NULL THEN ARRAY[p_tracking_url]
            ELSE '{}'::text[]
          END
        ) WITH ORDINALITY AS u(val, ord)
        WHERE u.val IS NOT NULL
          AND length(btrim(u.val)) > 0
        GROUP BY btrim(u.val)
      ) v
    ),
    '{}'::text[]
  );
$$;

ALTER FUNCTION "public"."_pp_normalize_tracking_urls"("text"[], "text") OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_to_json"(
    "l" "public"."pp_order_lines",
    "p_shipment_id" bigint DEFAULT NULL::bigint,
    "p_shipment_status" "text" DEFAULT NULL::"text"
) RETURNS "jsonb"
    LANGUAGE "sql"
    IMMUTABLE
    AS $$
  SELECT jsonb_build_object(
    'id', l.id,
    'purchase_request_id', l.purchase_request_id,
    'pp_customer_group_id', l.pp_customer_group_id,
    'url', l.url,
    'tracking_url', COALESCE(l.tracking_urls[1], l.tracking_url),
    'tracking_urls', to_jsonb(COALESCE(l.tracking_urls, '{}'::text[])),
    'tracking_id', COALESCE(l.tracking_ids[1], l.tracking_id),
    'tracking_ids', to_jsonb(COALESCE(l.tracking_ids, '{}'::text[])),
    'needed_qty', l.needed_qty,
    'cart_qty', l.cart_qty,
    'description', l.description,
    'product_name', l.product_name,
    'image_url', l.image_url,
    'unit_price', l.unit_price,
    'web_purchase_price', l.web_purchase_price,
    'currency_code', l.currency_code,
    'pp_supplier_group_id', l.pp_supplier_group_id,
    'shipment_id', p_shipment_id,
    'shipment_status', p_shipment_status,
    'is_added_to_cart', l.is_added_to_cart,
    'added_to_cart_at', l.added_to_cart_at,
    'placement_status', l.placement_status,
    'placed_qty', l.placed_qty,
    'origin_order_number', l.origin_order_number,
    'payment_ref', l.payment_ref,
    'in_flight_qty', l.in_flight_qty,
    'local_warehouse_qty', l.local_warehouse_qty,
    'delivered_qty', l.delivered_qty,
    'local_lost_qty', l.local_lost_qty,
    'local_damaged_qty', l.local_damaged_qty,
    'bill_id', l.bill_id,
    'ar_bill_id', l.ar_bill_id,
    'status', l.status,
    'created_at', l.created_at
  );
$$;

ALTER FUNCTION "public"."_pp_order_line_to_json"("public"."pp_order_lines", bigint, "text") OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_purchase_batches_json"(
    "p_tenant_id" bigint,
    "p_order_line_id" bigint
) RETURNS "jsonb"
    LANGUAGE "sql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', b.id,
        'origin_order_number', b.origin_order_number,
        'order_url', b.order_url,
        'placed_qty', b.placed_qty,
        'web_purchase_price', b.web_purchase_price,
        'currency_code', b.currency_code,
        'payment_ref', b.payment_ref,
        'tracking_urls', to_jsonb(COALESCE(b.tracking_urls, '{}'::text[])),
        'tracking_ids', to_jsonb(COALESCE(b.tracking_ids, '{}'::text[])),
        'uk_good_received', COALESCE((
          SELECT SUM(opi.received_qty)
          FROM public.pp_origin_parcel_items opi
          WHERE opi.purchase_batch_id = b.id
            AND opi.tenant_id = p_tenant_id
            AND opi.item_condition = 'good'
        ), 0),
        'uk_refund_qty', COALESCE(b.uk_refund_qty, 0),
        'uk_lost_qty', COALESCE(b.uk_lost_qty, 0),
        'store_delivery_charge', COALESCE(b.store_delivery_charge, 0),
        'store_tax_amount', COALESCE(b.store_tax_amount, 0),
        'store_other_fee', COALESCE(b.store_other_fee, 0),
        'has_issued_ap_bill', EXISTS (
          SELECT 1
          FROM money_kernel.bill_lines bl
          JOIN money_kernel.bills mb ON mb.id = bl.bill_id
          WHERE bl.source_entity IN ('public.pp_purchase_batches', 'pp_purchase_batches')
            AND bl.source_id = b.id::text
            AND mb.status NOT IN ('draft', 'void', 'cancelled')
        ),
        'ap_bill_invoice_no', (
          SELECT mb.invoice_no
          FROM money_kernel.bill_lines bl
          JOIN money_kernel.bills mb ON mb.id = bl.bill_id
          WHERE bl.source_entity IN ('public.pp_purchase_batches', 'pp_purchase_batches')
            AND bl.source_id = b.id::text
            AND mb.status NOT IN ('void', 'cancelled')
          ORDER BY mb.id DESC
          LIMIT 1
        ),
        'parcels', COALESCE((
          SELECT jsonb_agg(
            jsonb_build_object(
              'id', p.id,
              'tracking_number', p.tracking_number,
              'tracking_url', p.tracking_url,
              'status', CASE
                WHEN p.status = 'lost' THEN 'lost'
                WHEN EXISTS (
                  SELECT 1
                  FROM public.pp_origin_parcel_items opi
                  WHERE opi.parcel_id = p.id
                    AND opi.purchase_batch_id = b.id
                    AND opi.tenant_id = p_tenant_id
                    AND opi.received_qty > 0
                ) THEN 'received'
                WHEN p.status = 'received' AND NOT EXISTS (
                  SELECT 1
                  FROM public.pp_origin_parcel_items opi2
                  WHERE opi2.parcel_id = p.id
                    AND opi2.tenant_id = p_tenant_id
                ) THEN 'received'
                ELSE 'pending'
              END,
              'allocated_qty', COALESCE(a.allocated_qty, 0),
              'dispatched_at', p.dispatched_at,
              'estimated_arrival_at', p.estimated_arrival_at,
              'received_at', p.received_at,
              'received_qty', COALESCE((
                SELECT SUM(opi.received_qty)
                FROM public.pp_origin_parcel_items opi
                WHERE opi.parcel_id = p.id
                  AND opi.purchase_batch_id = b.id
                  AND opi.tenant_id = p_tenant_id
              ), 0)
            )
            ORDER BY p.id ASC
          )
          FROM public.pp_batch_parcel_alloc a
          INNER JOIN public.pp_origin_parcels p
            ON p.id = a.parcel_id
            AND p.tenant_id = p_tenant_id
          WHERE a.purchase_batch_id = b.id
            AND a.tenant_id = p_tenant_id
        ), '[]'::jsonb),
        'created_at', b.created_at
      )
      ORDER BY b.id ASC
    ),
    '[]'::jsonb
  )
  FROM public.pp_purchase_batches b
  WHERE b.tenant_id = p_tenant_id
    AND b.order_line_id = p_order_line_id
    AND b.deleted_at IS NULL;
$$;

ALTER FUNCTION "public"."_pp_order_line_purchase_batches_json"(bigint, bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."list_pp_order_lines_for_request"("p_tenant_id" bigint, "p_request_id" bigint)
RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
BEGIN
  PERFORM public._pp_assert_customer_request_access(p_tenant_id, p_request_id);

  RETURN (
    SELECT COALESCE(
      jsonb_agg(
        public._pp_order_line_to_json(l, ship.shipment_id, ship.shipment_status)
        ORDER BY l.created_at ASC, l.id ASC
      ),
      '[]'::jsonb
    )
    FROM public.pp_order_lines l
    LEFT JOIN LATERAL (
      SELECT s.id AS shipment_id, s.status::text AS shipment_status
      FROM public.pp_shipment_line sl
      INNER JOIN public.pp_shipment s
        ON s.id = sl.shipment_id
        AND s.tenant_id = l.tenant_id
        AND s.deleted_at IS NULL
      WHERE sl.tenant_id = l.tenant_id
        AND sl.order_line_id = l.id
        AND sl.deleted_at IS NULL
      ORDER BY s.created_at DESC, s.id DESC
      LIMIT 1
    ) ship ON true
    WHERE l.tenant_id = p_tenant_id
      AND l.purchase_request_id = p_request_id
      AND l.deleted_at IS NULL
  );
END;
$$;

ALTER FUNCTION "public"."list_pp_order_lines_for_request"("p_tenant_id" bigint, "p_request_id" bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."list_pp_order_lines_for_customer"("p_tenant_id" bigint)
RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_group_id bigint;
BEGIN
  SELECT r.people_group_id INTO v_group_id
  FROM public._pp_resolve_proxy_customer_member(p_tenant_id) r
  LIMIT 1;

  IF v_group_id IS NULL THEN
    RAISE EXCEPTION 'Proxy customer membership required' USING ERRCODE = '42501';
  END IF;

  RETURN (
    SELECT COALESCE(
      jsonb_agg(
        public._pp_order_line_to_json(l, ship.shipment_id, ship.shipment_status)
        ORDER BY l.created_at DESC, l.id DESC
      ),
      '[]'::jsonb
    )
    FROM public.pp_order_lines l
    LEFT JOIN LATERAL (
      SELECT s.id AS shipment_id, s.status::text AS shipment_status
      FROM public.pp_shipment_line sl
      INNER JOIN public.pp_shipment s
        ON s.id = sl.shipment_id
        AND s.tenant_id = l.tenant_id
        AND s.deleted_at IS NULL
      WHERE sl.tenant_id = l.tenant_id
        AND sl.order_line_id = l.id
        AND sl.deleted_at IS NULL
      ORDER BY s.created_at DESC, s.id DESC
      LIMIT 1
    ) ship ON true
    WHERE l.tenant_id = p_tenant_id
      AND l.pp_customer_group_id = v_group_id
      AND l.deleted_at IS NULL
  );
END;
$$;

ALTER FUNCTION "public"."list_pp_order_lines_for_customer"("p_tenant_id" bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."list_pp_order_lines_for_customer_page"(
    "p_tenant_id" bigint,
    "p_search" "text" DEFAULT NULL::"text",
    "p_status" "text" DEFAULT NULL::"text",
    "p_limit" integer DEFAULT 25,
    "p_cursor_created_at" timestamp with time zone DEFAULT NULL::timestamp with time zone,
    "p_cursor_id" bigint DEFAULT NULL::bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_group_id bigint;
  v_limit integer;
  v_search text;
  v_status text;
  v_data jsonb;
  v_fetched integer;
  v_has_more boolean := false;
  v_next_cursor jsonb := NULL;
BEGIN
  SELECT r.people_group_id INTO v_group_id
  FROM public._pp_resolve_proxy_customer_member(p_tenant_id) r
  LIMIT 1;

  IF v_group_id IS NULL THEN
    RAISE EXCEPTION 'Proxy customer membership required' USING ERRCODE = '42501';
  END IF;

  v_limit := greatest(1, least(COALESCE(p_limit, 25), 100));
  v_search := nullif(btrim(COALESCE(p_search, '')), '');
  v_status := nullif(lower(btrim(COALESCE(p_status, ''))), '');
  IF v_status = 'all' THEN
    v_status := NULL;
  END IF;

  IF v_status IS NOT NULL AND v_status NOT IN ('draft', 'requested', 'processing', 'done', 'cancelled') THEN
    RAISE EXCEPTION 'invalid_arguments: status must be draft, requested, processing, done, cancelled, or all';
  END IF;

  SELECT COALESCE(
    jsonb_agg(q.row_json ORDER BY q.created_at DESC, q.id DESC),
    '[]'::jsonb
  )
  INTO v_data
  FROM (
    SELECT
      l.id,
      l.created_at,
      public._pp_order_line_to_json(l, ship.shipment_id, ship.shipment_status) AS row_json
    FROM public.pp_order_lines l
    LEFT JOIN public.pp_purchase_requests req
      ON req.id = l.purchase_request_id
      AND req.tenant_id = l.tenant_id
      AND req.deleted_at IS NULL
    LEFT JOIN LATERAL (
      SELECT s.id AS shipment_id, s.status::text AS shipment_status
      FROM public.pp_shipment_line sl
      INNER JOIN public.pp_shipment s
        ON s.id = sl.shipment_id
        AND s.tenant_id = l.tenant_id
        AND s.deleted_at IS NULL
      WHERE sl.tenant_id = l.tenant_id
        AND sl.order_line_id = l.id
        AND sl.deleted_at IS NULL
      ORDER BY s.created_at DESC, s.id DESC
      LIMIT 1
    ) ship ON true
    WHERE l.tenant_id = p_tenant_id
      AND l.pp_customer_group_id = v_group_id
      AND l.deleted_at IS NULL
      AND (v_status IS NULL OR l.status = v_status)
      AND (
        v_search IS NULL
        OR l.url ILIKE '%' || v_search || '%'
        OR COALESCE(l.product_name, '') ILIKE '%' || v_search || '%'
        OR COALESCE(req.request_number, '') ILIKE '%' || v_search || '%'
        OR ('Request #' || l.purchase_request_id::text) ILIKE '%' || v_search || '%'
      )
      AND (
        p_cursor_created_at IS NULL
        OR p_cursor_id IS NULL
        OR (l.created_at, l.id) < (p_cursor_created_at, p_cursor_id)
      )
    ORDER BY l.created_at DESC, l.id DESC
    LIMIT v_limit + 1
  ) q;

  v_fetched := COALESCE(jsonb_array_length(v_data), 0);
  IF v_fetched > v_limit THEN
    v_has_more := true;
    v_data := COALESCE(
      (
        SELECT jsonb_agg(
          elem
          ORDER BY (elem->>'created_at')::timestamptz DESC, (elem->>'id')::bigint DESC
        )
        FROM (
          SELECT elem
          FROM jsonb_array_elements(v_data) AS elem
          LIMIT v_limit
        ) trimmed
      ),
      '[]'::jsonb
    );
  END IF;

  IF v_has_more AND COALESCE(jsonb_array_length(v_data), 0) > 0 THEN
    v_next_cursor := jsonb_build_object(
      'created_at', v_data->(jsonb_array_length(v_data) - 1)->>'created_at',
      'id', (v_data->(jsonb_array_length(v_data) - 1)->>'id')::bigint
    );
  END IF;

  RETURN jsonb_build_object(
    'data', v_data,
    'meta', jsonb_build_object(
      'has_more', v_has_more,
      'next_cursor', v_next_cursor
    )
  );
END;
$$;

ALTER FUNCTION "public"."list_pp_order_lines_for_customer_page"(
    bigint, text, text, integer, timestamp with time zone, bigint
) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."list_pp_order_lines_for_supplier"(
    "p_tenant_id" bigint,
    "p_people_group_member_id" bigint DEFAULT NULL::bigint,
    "p_exclude_placement_statuses" "text"[] DEFAULT NULL::"text"[],
    "p_placement_statuses" "text"[] DEFAULT NULL::"text"[],
    "p_only_ordered" boolean DEFAULT false
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_group_id bigint;
BEGIN
  SELECT r.people_group_id INTO v_group_id
  FROM public._pp_resolve_proxy_supplier_member(p_tenant_id, p_people_group_member_id) r
  LIMIT 1;

  IF v_group_id IS NULL THEN
    RAISE EXCEPTION 'Proxy supplier membership required' USING ERRCODE = '42501';
  END IF;

  RETURN (
    SELECT COALESCE(
      jsonb_agg(
        public._pp_order_line_to_json(l, ship.shipment_id, ship.shipment_status)
        || jsonb_build_object(
          'customer_group_name', cg.name,
          'supplier_group_name', sg.name,
          'request_number', req.request_number,
          'request_bucket_instructions', req.bucket_instructions,
          'purchase_batches', public._pp_order_line_purchase_batches_json(p_tenant_id, l.id)
        )
        ORDER BY l.created_at DESC, l.id DESC
      ),
      '[]'::jsonb
    )
    FROM public.pp_order_lines l
    LEFT JOIN LATERAL (
      SELECT s.id AS shipment_id, s.status::text AS shipment_status
      FROM public.pp_shipment_line sl
      INNER JOIN public.pp_shipment s
        ON s.id = sl.shipment_id
        AND s.tenant_id = l.tenant_id
        AND s.deleted_at IS NULL
      WHERE sl.tenant_id = l.tenant_id
        AND sl.order_line_id = l.id
        AND sl.deleted_at IS NULL
      ORDER BY s.created_at DESC, s.id DESC
      LIMIT 1
    ) ship ON true
    LEFT JOIN public.pp_people_group cg ON cg.id = l.pp_customer_group_id AND cg.deleted_at IS NULL
    LEFT JOIN public.pp_people_group sg ON sg.id = l.pp_supplier_group_id AND sg.deleted_at IS NULL
    LEFT JOIN public.pp_purchase_requests req
      ON req.id = l.purchase_request_id
      AND req.tenant_id = p_tenant_id
      AND req.deleted_at IS NULL
    WHERE l.tenant_id = p_tenant_id
      AND l.pp_supplier_group_id IS NOT NULL
      AND l.pp_supplier_group_id = v_group_id
      AND l.deleted_at IS NULL
      AND (
        p_exclude_placement_statuses IS NULL
        OR cardinality(p_exclude_placement_statuses) = 0
        OR NOT (l.placement_status = ANY (p_exclude_placement_statuses))
      )
      AND (
        p_placement_statuses IS NULL
        OR cardinality(p_placement_statuses) = 0
        OR l.placement_status = ANY (p_placement_statuses)
      )
      AND (
        p_only_ordered IS NOT TRUE
        OR COALESCE(l.placed_qty, 0) > 0
        OR EXISTS (
          SELECT 1
          FROM public.pp_purchase_batches b
          WHERE b.tenant_id = p_tenant_id
            AND b.order_line_id = l.id
            AND b.deleted_at IS NULL
            AND b.placed_qty > 0
        )
      )
  );
END;
$$;

ALTER FUNCTION "public"."list_pp_order_lines_for_supplier"(
  "p_tenant_id" bigint, "p_people_group_member_id" bigint,
  "p_exclude_placement_statuses" "text"[], "p_placement_statuses" "text"[],
  "p_only_ordered" boolean
) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."list_pp_order_lines_for_supplier_page"(
    "p_tenant_id" bigint,
    "p_people_group_member_id" bigint DEFAULT NULL::bigint,
    "p_exclude_placement_statuses" "text"[] DEFAULT NULL::"text"[],
    "p_placement_statuses" "text"[] DEFAULT NULL::"text"[],
    "p_only_ordered" boolean DEFAULT false,
    "p_limit" integer DEFAULT 25,
    "p_cursor_created_at" timestamp with time zone DEFAULT NULL::timestamp with time zone,
    "p_cursor_id" bigint DEFAULT NULL::bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_group_id bigint;
  v_limit integer;
  v_data jsonb;
  v_fetched integer;
  v_has_more boolean := false;
  v_next_cursor jsonb := NULL;
BEGIN
  SELECT r.people_group_id INTO v_group_id
  FROM public._pp_resolve_proxy_supplier_member(p_tenant_id, p_people_group_member_id) r
  LIMIT 1;

  IF v_group_id IS NULL THEN
    RAISE EXCEPTION 'Proxy supplier membership required' USING ERRCODE = '42501';
  END IF;

  v_limit := greatest(1, least(COALESCE(p_limit, 25), 100));

  SELECT COALESCE(
    jsonb_agg(q.row_json ORDER BY q.created_at DESC, q.id DESC),
    '[]'::jsonb
  )
  INTO v_data
  FROM (
    SELECT
      l.id,
      l.created_at,
      public._pp_order_line_to_json(l, ship.shipment_id, ship.shipment_status)
      || jsonb_build_object(
        'customer_group_name', cg.name,
        'supplier_group_name', sg.name,
        'request_number', req.request_number,
        'request_bucket_instructions', req.bucket_instructions,
        'purchase_batches', public._pp_order_line_purchase_batches_json(p_tenant_id, l.id)
      ) AS row_json
    FROM public.pp_order_lines l
    LEFT JOIN LATERAL (
      SELECT s.id AS shipment_id, s.status::text AS shipment_status
      FROM public.pp_shipment_line sl
      INNER JOIN public.pp_shipment s
        ON s.id = sl.shipment_id
        AND s.tenant_id = l.tenant_id
        AND s.deleted_at IS NULL
      WHERE sl.tenant_id = l.tenant_id
        AND sl.order_line_id = l.id
        AND sl.deleted_at IS NULL
      ORDER BY s.created_at DESC, s.id DESC
      LIMIT 1
    ) ship ON true
    LEFT JOIN public.pp_people_group cg ON cg.id = l.pp_customer_group_id AND cg.deleted_at IS NULL
    LEFT JOIN public.pp_people_group sg ON sg.id = l.pp_supplier_group_id AND sg.deleted_at IS NULL
    LEFT JOIN public.pp_purchase_requests req
      ON req.id = l.purchase_request_id
      AND req.tenant_id = p_tenant_id
      AND req.deleted_at IS NULL
    WHERE l.tenant_id = p_tenant_id
      AND l.pp_supplier_group_id IS NOT NULL
      AND l.pp_supplier_group_id = v_group_id
      AND l.deleted_at IS NULL
      AND (
        p_exclude_placement_statuses IS NULL
        OR cardinality(p_exclude_placement_statuses) = 0
        OR NOT (l.placement_status = ANY (p_exclude_placement_statuses))
      )
      AND (
        p_placement_statuses IS NULL
        OR cardinality(p_placement_statuses) = 0
        OR l.placement_status = ANY (p_placement_statuses)
      )
      AND (
        p_only_ordered IS NOT TRUE
        OR COALESCE(l.placed_qty, 0) > 0
        OR EXISTS (
          SELECT 1
          FROM public.pp_purchase_batches b
          WHERE b.tenant_id = p_tenant_id
            AND b.order_line_id = l.id
            AND b.deleted_at IS NULL
            AND b.placed_qty > 0
        )
      )
      AND (
        p_cursor_created_at IS NULL
        OR p_cursor_id IS NULL
        OR (l.created_at, l.id) < (p_cursor_created_at, p_cursor_id)
      )
    ORDER BY l.created_at DESC, l.id DESC
    LIMIT v_limit + 1
  ) q;

  v_fetched := COALESCE(jsonb_array_length(v_data), 0);
  IF v_fetched > v_limit THEN
    v_has_more := true;
    v_data := COALESCE(
      (
        SELECT jsonb_agg(
          elem
          ORDER BY (elem->>'created_at')::timestamptz DESC, (elem->>'id')::bigint DESC
        )
        FROM (
          SELECT elem
          FROM jsonb_array_elements(v_data) AS elem
          LIMIT v_limit
        ) trimmed
      ),
      '[]'::jsonb
    );
  END IF;

  IF v_has_more AND COALESCE(jsonb_array_length(v_data), 0) > 0 THEN
    v_next_cursor := jsonb_build_object(
      'created_at', v_data->(jsonb_array_length(v_data) - 1)->>'created_at',
      'id', (v_data->(jsonb_array_length(v_data) - 1)->>'id')::bigint
    );
  END IF;

  RETURN jsonb_build_object(
    'data', v_data,
    'meta', jsonb_build_object(
      'has_more', v_has_more,
      'next_cursor', v_next_cursor
    )
  );
END;
$$;

ALTER FUNCTION "public"."list_pp_order_lines_for_supplier_page"(
  "p_tenant_id" bigint, "p_people_group_member_id" bigint,
  "p_exclude_placement_statuses" "text"[], "p_placement_statuses" "text"[],
  "p_only_ordered" boolean, integer, timestamp with time zone, bigint
) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_url_host"("p_url" "text")
RETURNS "text"
    LANGUAGE "sql"
    IMMUTABLE
    AS $$
  SELECT CASE
    WHEN length(trim(coalesce(p_url, ''))) = 0 THEN ''
    ELSE lower(
      split_part(
        regexp_replace(
          CASE
            WHEN trim(p_url) ~* '^https?://' THEN trim(p_url)
            ELSE 'https://' || trim(p_url)
          END,
          '^https?://(?:www\.)?',
          '',
          'i'
        ),
        '/',
        1
      )
    )
  END;
$$;

ALTER FUNCTION "public"."_pp_order_line_url_host"("p_url" "text") OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_touch_store"(
    "p_tenant_id" bigint,
    "p_url" "text",
    "p_customer_group_id" bigint
) RETURNS "void"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_code text := public._pp_order_line_url_host(p_url);
BEGIN
  IF length(v_code) = 0 OR p_customer_group_id IS NULL THEN
    RETURN;
  END IF;

  INSERT INTO public.pp_stores (tenant_id, store_code, customer_group_ids)
  VALUES (p_tenant_id, v_code, ARRAY[p_customer_group_id])
  ON CONFLICT ("tenant_id", "store_code") DO UPDATE
  SET
    customer_group_ids = CASE
      WHEN p_customer_group_id = ANY(pp_stores.customer_group_ids) THEN pp_stores.customer_group_ids
      ELSE pp_stores.customer_group_ids || p_customer_group_id
    END,
    updated_at = now();
END;
$$;

ALTER FUNCTION "public"."_pp_touch_store"(bigint, text, bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."list_pp_stores"(
    "p_tenant_id" bigint,
    "p_customer_group_id" bigint DEFAULT NULL::bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  RETURN (
    SELECT COALESCE(
      jsonb_agg(
        jsonb_build_object(
          'store_code', s.store_code
        )
        ORDER BY s.store_code
      ),
      '[]'::jsonb
    )
    FROM public.pp_stores s
    WHERE s.tenant_id = p_tenant_id
      AND (
        p_customer_group_id IS NULL
        OR p_customer_group_id = ANY (s.customer_group_ids)
      )
  );
END;
$$;

ALTER FUNCTION "public"."list_pp_stores"(bigint, bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_linked_bills_json"(
    "p_tenant_id" bigint,
    "p_line_id" bigint,
    "p_kind" "text"
) RETURNS "jsonb"
    LANGUAGE "sql"
    STABLE
    AS $$
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'bill_id', x.bill_id,
        'invoice_no', x.invoice_no,
        'status', x.status
      )
      ORDER BY x.created_at DESC, x.bill_id DESC
    ),
    '[]'::jsonb
  )
  FROM (
    SELECT DISTINCT ON (b.id)
      b.id AS bill_id,
      b.invoice_no,
      b.status,
      b.created_at
    FROM money_kernel.bill_lines bl
    INNER JOIN money_kernel.bills b
      ON b.tenant_id = bl.tenant_id
      AND b.id = bl.bill_id
    WHERE bl.tenant_id = p_tenant_id
      AND b.kind = p_kind
      AND b.status <> 'voided'
      AND (
        (bl.source_entity = 'public.pp_order_lines' AND bl.source_id = p_line_id::text)
        OR (
          p_kind = 'proxy_purchase_ap'
          AND bl.source_entity = 'public.pp_purchase_batches'
          AND EXISTS (
            SELECT 1
            FROM public.pp_purchase_batches pb
            WHERE pb.tenant_id = p_tenant_id
              AND pb.id::text = bl.source_id
              AND pb.order_line_id = p_line_id
              AND pb.deleted_at IS NULL
          )
        )
        OR (
          p_kind = 'proxy_purchase_ar'
          AND bl.source_entity = 'public.pp_shipment_line'
          AND EXISTS (
            SELECT 1
            FROM public.pp_shipment_line sl
            WHERE sl.tenant_id = p_tenant_id
              AND sl.id::text = bl.source_id
              AND sl.order_line_id = p_line_id
              AND sl.deleted_at IS NULL
          )
        )
      )
    ORDER BY b.id, b.created_at DESC
  ) x;
$$;

ALTER FUNCTION "public"."_pp_order_line_linked_bills_json"(bigint, bigint, text) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_active_cargo_shipped_qty"(
    "p_tenant_id" bigint,
    "p_line_id" bigint
) RETURNS numeric
    LANGUAGE "sql"
    STABLE
    AS $$
  SELECT COALESCE(
    sum(GREATEST(0, sl.qty - COALESCE(sl.returned_to_uk_qty, 0))),
    0
  )
  FROM public.pp_shipment_line sl
  INNER JOIN public.pp_shipment s
    ON s.id = sl.shipment_id
    AND s.tenant_id = p_tenant_id
    AND s.deleted_at IS NULL
    AND s.status <> 'cancelled'
  WHERE sl.tenant_id = p_tenant_id
    AND sl.order_line_id = p_line_id
    AND sl.deleted_at IS NULL;
$$;

ALTER FUNCTION "public"."_pp_order_line_active_cargo_shipped_qty"(bigint, bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_uk_good_qty"(
    "p_tenant_id" bigint,
    "p_line_id" bigint
) RETURNS numeric
    LANGUAGE "sql"
    STABLE
    AS $$
  SELECT COALESCE(sum(opi.received_qty), 0)
  FROM public.pp_origin_parcel_items opi
  INNER JOIN public.pp_purchase_batches b
    ON b.id = opi.purchase_batch_id
    AND b.tenant_id = p_tenant_id
    AND b.order_line_id = p_line_id
    AND b.deleted_at IS NULL
  WHERE opi.tenant_id = p_tenant_id
    AND opi.item_condition = 'good';
$$;

ALTER FUNCTION "public"."_pp_order_line_uk_good_qty"(bigint, bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_batch_refund_sum"(
    "p_tenant_id" bigint,
    "p_line_id" bigint
) RETURNS numeric
    LANGUAGE "sql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
  SELECT COALESCE(SUM(b.uk_refund_qty), 0)
  FROM public.pp_purchase_batches b
  WHERE b.tenant_id = p_tenant_id
    AND b.order_line_id = p_line_id
    AND b.deleted_at IS NULL;
$$;

ALTER FUNCTION "public"."_pp_order_line_batch_refund_sum"(bigint, bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_batch_lost_sum"(
    "p_tenant_id" bigint,
    "p_line_id" bigint
) RETURNS numeric
    LANGUAGE "sql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
  SELECT COALESCE(SUM(b.uk_lost_qty), 0)
  FROM public.pp_purchase_batches b
  WHERE b.tenant_id = p_tenant_id
    AND b.order_line_id = p_line_id
    AND b.deleted_at IS NULL;
$$;

ALTER FUNCTION "public"."_pp_order_line_batch_lost_sum"(bigint, bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_uk_ready_qty"(
    "p_tenant_id" bigint,
    "p_line_id" bigint
) RETURNS numeric
    LANGUAGE "sql"
    STABLE
    AS $$
  SELECT GREATEST(
    0,
    public._pp_order_line_uk_good_qty(p_tenant_id, p_line_id)
      - public._pp_order_line_active_cargo_shipped_qty(p_tenant_id, p_line_id)
  );
$$;

ALTER FUNCTION "public"."_pp_order_line_uk_ready_qty"(bigint, bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_matches_stage"(
    "p_tenant_id" bigint,
    "l" "public"."pp_order_lines",
    "p_stage" "text"
) RETURNS boolean
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_placed_sum numeric := 0;
  v_uk_good numeric := 0;
  v_uk_refund numeric := 0;
  v_uk_lost numeric := 0;
  v_open_complaint numeric := 0;
  v_uk_pending numeric := 0;
  v_unplaced_open numeric := 0;
BEGIN
  CASE p_stage
    WHEN 'unassigned_supplier' THEN
      RETURN l.pp_supplier_group_id IS NULL;
    WHEN 'in_cart' THEN
      RETURN COALESCE(l.cart_qty, 0) > 0
        AND COALESCE(l.placed_qty, 0) < l.needed_qty;
    WHEN 'in_flight' THEN
      RETURN EXISTS (
        SELECT 1
        FROM public.pp_shipment_line sl
        INNER JOIN public.pp_shipment s
          ON s.id = sl.shipment_id
          AND s.tenant_id = p_tenant_id
          AND s.deleted_at IS NULL
          AND s.status = 'in_flight'
        WHERE sl.tenant_id = p_tenant_id
          AND sl.order_line_id = l.id
          AND sl.deleted_at IS NULL
          AND GREATEST(0, sl.qty - sl.local_received_qty - sl.local_lost_qty - sl.local_damaged_qty) > 0
      );
    WHEN 'local_warehouse' THEN
      RETURN public._pp_order_line_local_warehouse_qty(p_tenant_id, l.id) > 0;
    WHEN 'delivered' THEN
      RETURN COALESCE(l.delivered_qty, 0) > 0;
    WHEN 'cancelled' THEN
      RETURN COALESCE(l.cancelled_qty, 0) > 0 OR l.status = 'cancelled';
    WHEN 'uk_ready' THEN
      RETURN public._pp_order_line_uk_ready_qty(p_tenant_id, l.id) > 0;
    ELSE
      NULL;
  END CASE;

  SELECT
    COALESCE(sum(b.placed_qty), 0),
    COALESCE(sum(b.uk_refund_qty), 0),
    COALESCE(sum(b.uk_lost_qty), 0)
  INTO v_placed_sum, v_uk_refund, v_uk_lost
  FROM public.pp_purchase_batches b
  WHERE b.tenant_id = p_tenant_id
    AND b.order_line_id = l.id
    AND b.deleted_at IS NULL;

  IF v_placed_sum = 0 THEN
    v_placed_sum := COALESCE(l.placed_qty, 0);
  END IF;

  v_uk_good := public._pp_order_line_uk_good_qty(p_tenant_id, l.id);

  SELECT COALESCE(sum(c.qty), 0) INTO v_open_complaint
  FROM public.pp_uk_complaints c
  INNER JOIN public.pp_purchase_batches b
    ON b.id = c.purchase_batch_id
    AND b.tenant_id = p_tenant_id
    AND b.order_line_id = l.id
    AND b.deleted_at IS NULL
  WHERE c.tenant_id = p_tenant_id
    AND c.status = 'open';

  v_uk_pending := GREATEST(0, v_placed_sum - v_uk_good - v_open_complaint - v_uk_refund - v_uk_lost);
  v_unplaced_open := GREATEST(0, l.needed_qty - v_placed_sum - COALESCE(l.cancelled_qty, 0));

  CASE p_stage
    WHEN 'unplaced' THEN RETURN v_unplaced_open > 0;
    WHEN 'uk_pending' THEN RETURN v_uk_pending > 0;
    WHEN 'open_complaint' THEN RETURN v_open_complaint > 0;
    WHEN 'no_parcel' THEN
      RETURN EXISTS (
        SELECT 1
        FROM public.pp_purchase_batches b
        WHERE b.tenant_id = p_tenant_id
          AND b.order_line_id = l.id
          AND b.deleted_at IS NULL
      )
      AND EXISTS (
        SELECT 1
        FROM public.pp_purchase_batches b
        WHERE b.tenant_id = p_tenant_id
          AND b.order_line_id = l.id
          AND b.deleted_at IS NULL
          AND NOT EXISTS (
            SELECT 1
            FROM public.pp_batch_parcel_alloc a
            WHERE a.tenant_id = p_tenant_id
              AND a.purchase_batch_id = b.id
          )
      );
    WHEN 'refunded_lost' THEN
      RETURN v_uk_refund > 0
        OR v_uk_lost > 0
        OR COALESCE(l.local_lost_qty, 0) > 0
        OR COALESCE(l.local_damaged_qty, 0) > 0;
    ELSE
      RETURN false;
  END CASE;
END;
$$;

ALTER FUNCTION "public"."_pp_order_line_matches_stage"(bigint, "public"."pp_order_lines", text) OWNER TO "postgres";

DROP FUNCTION IF EXISTS "public"."list_pp_order_lines"(
  bigint,
  bigint,
  bigint,
  bigint,
  bigint,
  text[],
  text[],
  boolean,
  boolean
);

CREATE OR REPLACE FUNCTION "public"."list_pp_order_lines"(
    "p_tenant_id" bigint,
    "p_pp_customer_group_id" bigint DEFAULT NULL::bigint,
    "p_pp_supplier_group_id" bigint DEFAULT NULL::bigint,
    "p_shipment_id" bigint DEFAULT NULL::bigint,
    "p_purchase_request_id" bigint DEFAULT NULL::bigint,
    "p_placement_statuses" "text"[] DEFAULT NULL::"text"[],
    "p_url_hosts" "text"[] DEFAULT NULL::"text"[],
    "p_unbilled_ap" boolean DEFAULT NULL::boolean,
    "p_unbilled_ar" boolean DEFAULT NULL::boolean,
    "p_stages" "text"[] DEFAULT NULL::"text"[],
    "p_statuses" "text"[] DEFAULT NULL::"text"[]
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  RETURN (
    SELECT COALESCE(
      jsonb_agg(
        public._pp_order_line_to_json(l, ship.shipment_id, ship.shipment_status)
        || jsonb_build_object(
          'customer_group_name', cg.name,
          'supplier_group_name', sg.name,
          'request_number', req.request_number,
          'request_bucket_instructions', req.bucket_instructions,
          'invoice_no', b.invoice_no,
          'ar_invoice_no', arb.invoice_no,
          'ap_bills', public._pp_order_line_linked_bills_json(p_tenant_id, l.id, 'proxy_purchase_ap'),
          'ar_bills', public._pp_order_line_linked_bills_json(p_tenant_id, l.id, 'proxy_purchase_ar'),
          'shipment_allocations', public._pp_order_line_shipments_json(p_tenant_id, l.id),
          'shipped_qty', public._pp_order_line_shipped_qty(p_tenant_id, l.id),
          'uk_ready_qty', public._pp_order_line_uk_ready_qty(p_tenant_id, l.id),
          'ap_billed_qty', public._pp_order_line_billed_qty(p_tenant_id, l.id, 'proxy_purchase_ap'),
          'ar_billed_qty', public._pp_order_line_billed_qty(p_tenant_id, l.id, 'proxy_purchase_ar'),
          'purchase_batches', public._pp_order_line_purchase_batches_json(p_tenant_id, l.id)
        )
        ORDER BY l.created_at DESC, l.id DESC
      ),
      '[]'::jsonb
    )
    FROM public.pp_order_lines l
    LEFT JOIN LATERAL (
      SELECT s.id AS shipment_id, s.status::text AS shipment_status
      FROM public.pp_shipment_line sl
      INNER JOIN public.pp_shipment s
        ON s.id = sl.shipment_id
        AND s.tenant_id = l.tenant_id
        AND s.deleted_at IS NULL
      WHERE sl.tenant_id = l.tenant_id
        AND sl.order_line_id = l.id
        AND sl.deleted_at IS NULL
      ORDER BY s.created_at DESC, s.id DESC
      LIMIT 1
    ) ship ON true
    LEFT JOIN public.pp_people_group cg ON cg.id = l.pp_customer_group_id AND cg.deleted_at IS NULL
    LEFT JOIN public.pp_people_group sg ON sg.id = l.pp_supplier_group_id AND sg.deleted_at IS NULL
    LEFT JOIN public.pp_purchase_requests req
      ON req.id = l.purchase_request_id
      AND req.tenant_id = p_tenant_id
      AND req.deleted_at IS NULL
    LEFT JOIN money_kernel.bills b
      ON b.id = l.bill_id
      AND b.tenant_id = p_tenant_id
    LEFT JOIN money_kernel.bills arb
      ON arb.id = l.ar_bill_id
      AND arb.tenant_id = p_tenant_id
    WHERE l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL
      AND (p_pp_customer_group_id IS NULL OR l.pp_customer_group_id = p_pp_customer_group_id)
      AND (p_pp_supplier_group_id IS NULL OR l.pp_supplier_group_id = p_pp_supplier_group_id)
      AND (
        p_shipment_id IS NULL
        OR EXISTS (
          SELECT 1
          FROM public.pp_shipment_line slf
          WHERE slf.tenant_id = p_tenant_id
            AND slf.order_line_id = l.id
            AND slf.shipment_id = p_shipment_id
            AND slf.deleted_at IS NULL
        )
      )
      AND (p_purchase_request_id IS NULL OR l.purchase_request_id = p_purchase_request_id)
      AND (
        p_placement_statuses IS NULL
        OR cardinality(p_placement_statuses) = 0
        OR l.placement_status = ANY(p_placement_statuses)
      )
      AND (
        p_url_hosts IS NULL
        OR cardinality(p_url_hosts) = 0
        OR public._pp_order_line_url_host(l.url) = ANY(p_url_hosts)
      )
      AND (
        p_unbilled_ap IS NOT TRUE
        OR public._pp_order_line_ap_billable_qty(p_tenant_id, l.id) > 0
      )
      AND (
        p_unbilled_ar IS NOT TRUE
        OR public._pp_order_line_ar_billable_qty(p_tenant_id, l.id) > 0
      )
      AND (
        p_stages IS NULL
        OR cardinality(p_stages) = 0
        OR EXISTS (
          SELECT 1
          FROM unnest(p_stages) AS st(stage)
          WHERE public._pp_order_line_matches_stage(p_tenant_id, l, st.stage)
        )
      )
      AND (
        p_statuses IS NULL
        OR cardinality(p_statuses) = 0
        OR l.status = ANY (p_statuses)
      )
  );
END;
$$;

ALTER FUNCTION "public"."list_pp_order_lines"(
  "p_tenant_id" bigint,
  "p_pp_customer_group_id" bigint,
  "p_pp_supplier_group_id" bigint,
  "p_shipment_id" bigint,
  "p_purchase_request_id" bigint,
  "p_placement_statuses" "text"[],
  "p_url_hosts" "text"[],
  "p_unbilled_ap" boolean,
  "p_unbilled_ar" boolean,
  "p_stages" "text"[],
  "p_statuses" "text"[]
) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."list_pp_order_lines_page"(
    "p_tenant_id" bigint,
    "p_pp_customer_group_id" bigint DEFAULT NULL::bigint,
    "p_pp_supplier_group_id" bigint DEFAULT NULL::bigint,
    "p_shipment_id" bigint DEFAULT NULL::bigint,
    "p_purchase_request_id" bigint DEFAULT NULL::bigint,
    "p_placement_statuses" "text"[] DEFAULT NULL::"text"[],
    "p_url_hosts" "text"[] DEFAULT NULL::"text"[],
    "p_unbilled_ap" boolean DEFAULT NULL::boolean,
    "p_unbilled_ar" boolean DEFAULT NULL::boolean,
    "p_stages" "text"[] DEFAULT NULL::"text"[],
    "p_statuses" "text"[] DEFAULT NULL::"text"[],
    "p_limit" integer DEFAULT 25,
    "p_cursor_created_at" timestamp with time zone DEFAULT NULL::timestamp with time zone,
    "p_cursor_id" bigint DEFAULT NULL::bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_limit integer;
  v_data jsonb;
  v_fetched integer;
  v_has_more boolean := false;
  v_next_cursor jsonb := NULL;
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  v_limit := greatest(1, least(COALESCE(p_limit, 25), 100));

  SELECT COALESCE(
    jsonb_agg(q.row_json ORDER BY q.created_at DESC, q.id DESC),
    '[]'::jsonb
  )
  INTO v_data
  FROM (
    SELECT
      l.id,
      l.created_at,
      public._pp_order_line_to_json(l, ship.shipment_id, ship.shipment_status)
      || jsonb_build_object(
        'customer_group_name', cg.name,
        'supplier_group_name', sg.name,
        'request_number', req.request_number,
        'request_bucket_instructions', req.bucket_instructions,
        'invoice_no', b.invoice_no,
        'ar_invoice_no', arb.invoice_no,
        'ap_bills', public._pp_order_line_linked_bills_json(p_tenant_id, l.id, 'proxy_purchase_ap'),
        'ar_bills', public._pp_order_line_linked_bills_json(p_tenant_id, l.id, 'proxy_purchase_ar'),
        'shipment_allocations', public._pp_order_line_shipments_json(p_tenant_id, l.id),
        'shipped_qty', public._pp_order_line_shipped_qty(p_tenant_id, l.id),
        'uk_ready_qty', public._pp_order_line_uk_ready_qty(p_tenant_id, l.id),
        'ap_billed_qty', public._pp_order_line_billed_qty(p_tenant_id, l.id, 'proxy_purchase_ap'),
        'ar_billed_qty', public._pp_order_line_billed_qty(p_tenant_id, l.id, 'proxy_purchase_ar'),
        'purchase_batches', public._pp_order_line_purchase_batches_json(p_tenant_id, l.id)
      ) AS row_json
    FROM public.pp_order_lines l
    LEFT JOIN LATERAL (
      SELECT s.id AS shipment_id, s.status::text AS shipment_status
      FROM public.pp_shipment_line sl
      INNER JOIN public.pp_shipment s
        ON s.id = sl.shipment_id
        AND s.tenant_id = l.tenant_id
        AND s.deleted_at IS NULL
      WHERE sl.tenant_id = l.tenant_id
        AND sl.order_line_id = l.id
        AND sl.deleted_at IS NULL
      ORDER BY s.created_at DESC, s.id DESC
      LIMIT 1
    ) ship ON true
    LEFT JOIN public.pp_people_group cg ON cg.id = l.pp_customer_group_id AND cg.deleted_at IS NULL
    LEFT JOIN public.pp_people_group sg ON sg.id = l.pp_supplier_group_id AND sg.deleted_at IS NULL
    LEFT JOIN public.pp_purchase_requests req
      ON req.id = l.purchase_request_id
      AND req.tenant_id = p_tenant_id
      AND req.deleted_at IS NULL
    LEFT JOIN money_kernel.bills b
      ON b.id = l.bill_id
      AND b.tenant_id = p_tenant_id
    LEFT JOIN money_kernel.bills arb
      ON arb.id = l.ar_bill_id
      AND arb.tenant_id = p_tenant_id
    WHERE l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL
      AND (p_pp_customer_group_id IS NULL OR l.pp_customer_group_id = p_pp_customer_group_id)
      AND (p_pp_supplier_group_id IS NULL OR l.pp_supplier_group_id = p_pp_supplier_group_id)
      AND (
        p_shipment_id IS NULL
        OR EXISTS (
          SELECT 1
          FROM public.pp_shipment_line slf
          WHERE slf.tenant_id = p_tenant_id
            AND slf.order_line_id = l.id
            AND slf.shipment_id = p_shipment_id
            AND slf.deleted_at IS NULL
        )
      )
      AND (p_purchase_request_id IS NULL OR l.purchase_request_id = p_purchase_request_id)
      AND (
        p_placement_statuses IS NULL
        OR cardinality(p_placement_statuses) = 0
        OR l.placement_status = ANY(p_placement_statuses)
      )
      AND (
        p_url_hosts IS NULL
        OR cardinality(p_url_hosts) = 0
        OR public._pp_order_line_url_host(l.url) = ANY(p_url_hosts)
      )
      AND (
        p_unbilled_ap IS NOT TRUE
        OR public._pp_order_line_ap_billable_qty(p_tenant_id, l.id) > 0
      )
      AND (
        p_unbilled_ar IS NOT TRUE
        OR public._pp_order_line_ar_billable_qty(p_tenant_id, l.id) > 0
      )
      AND (
        p_stages IS NULL
        OR cardinality(p_stages) = 0
        OR EXISTS (
          SELECT 1
          FROM unnest(p_stages) AS st(stage)
          WHERE public._pp_order_line_matches_stage(p_tenant_id, l, st.stage)
        )
      )
      AND (
        p_statuses IS NULL
        OR cardinality(p_statuses) = 0
        OR l.status = ANY (p_statuses)
      )
      AND (
        p_cursor_created_at IS NULL
        OR p_cursor_id IS NULL
        OR (l.created_at, l.id) < (p_cursor_created_at, p_cursor_id)
      )
    ORDER BY l.created_at DESC, l.id DESC
    LIMIT v_limit + 1
  ) q;

  v_fetched := COALESCE(jsonb_array_length(v_data), 0);
  IF v_fetched > v_limit THEN
    v_has_more := true;
    v_data := COALESCE(
      (
        SELECT jsonb_agg(
          elem
          ORDER BY (elem->>'created_at')::timestamptz DESC, (elem->>'id')::bigint DESC
        )
        FROM (
          SELECT elem
          FROM jsonb_array_elements(v_data) AS elem
          LIMIT v_limit
        ) trimmed
      ),
      '[]'::jsonb
    );
  END IF;

  IF v_has_more AND COALESCE(jsonb_array_length(v_data), 0) > 0 THEN
    v_next_cursor := jsonb_build_object(
      'created_at', v_data->(jsonb_array_length(v_data) - 1)->>'created_at',
      'id', (v_data->(jsonb_array_length(v_data) - 1)->>'id')::bigint
    );
  END IF;

  RETURN jsonb_build_object(
    'data', v_data,
    'meta', jsonb_build_object(
      'has_more', v_has_more,
      'next_cursor', v_next_cursor
    )
  );
END;
$$;

ALTER FUNCTION "public"."list_pp_order_lines_page"(
  "p_tenant_id" bigint,
  "p_pp_customer_group_id" bigint,
  "p_pp_supplier_group_id" bigint,
  "p_shipment_id" bigint,
  "p_purchase_request_id" bigint,
  "p_placement_statuses" "text"[],
  "p_url_hosts" "text"[],
  "p_unbilled_ap" boolean,
  "p_unbilled_ar" boolean,
  "p_stages" "text"[],
  "p_statuses" "text"[],
  integer,
  timestamp with time zone,
  bigint
) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."list_pp_order_lines_staff_filter_options"("p_tenant_id" bigint)
RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  RETURN jsonb_build_object(
    'url_hosts', (
      SELECT COALESCE(
        jsonb_agg(host ORDER BY host),
        '[]'::jsonb
      )
      FROM (
        SELECT DISTINCT public._pp_order_line_url_host(l.url) AS host
        FROM public.pp_order_lines l
        WHERE l.tenant_id = p_tenant_id
          AND l.deleted_at IS NULL
          AND length(public._pp_order_line_url_host(l.url)) > 0
      ) hosts
    ),
    'placement_statuses', (
      SELECT COALESCE(
        jsonb_agg(ps.placement_status ORDER BY ps.placement_status),
        '[]'::jsonb
      )
      FROM (
        SELECT DISTINCT l.placement_status
        FROM public.pp_order_lines l
        WHERE l.tenant_id = p_tenant_id
          AND l.deleted_at IS NULL
      ) ps
    ),
    'customer_groups', (
      SELECT COALESCE(
        jsonb_agg(
          jsonb_build_object('id', g.id, 'name', g.name)
          ORDER BY g.name, g.id
        ),
        '[]'::jsonb
      )
      FROM (
        SELECT DISTINCT l.pp_customer_group_id AS id
        FROM public.pp_order_lines l
        WHERE l.tenant_id = p_tenant_id
          AND l.deleted_at IS NULL
          AND l.pp_customer_group_id IS NOT NULL
      ) cids
      INNER JOIN public.pp_people_group g ON g.id = cids.id AND g.deleted_at IS NULL
    ),
    'supplier_groups', (
      SELECT COALESCE(
        jsonb_agg(
          jsonb_build_object('id', g.id, 'name', g.name)
          ORDER BY g.name, g.id
        ),
        '[]'::jsonb
      )
      FROM (
        SELECT DISTINCT l.pp_supplier_group_id AS id
        FROM public.pp_order_lines l
        WHERE l.tenant_id = p_tenant_id
          AND l.deleted_at IS NULL
          AND l.pp_supplier_group_id IS NOT NULL
      ) sids
      INNER JOIN public.pp_people_group g ON g.id = sids.id AND g.deleted_at IS NULL
    ),
    'shipments', (
      SELECT COALESCE(
        jsonb_agg(
          jsonb_build_object(
            'id', sh.id,
            'name', sh.name,
            'shipment_code', sh.shipment_code
          )
          ORDER BY sh.created_at DESC, sh.id DESC
        ),
        '[]'::jsonb
      )
      FROM (
        SELECT DISTINCT sl.shipment_id AS id
        FROM public.pp_shipment_line sl
        WHERE sl.tenant_id = p_tenant_id
          AND sl.deleted_at IS NULL
      ) shids
      INNER JOIN public.pp_shipment sh
        ON sh.id = shids.id
        AND sh.tenant_id = p_tenant_id
        AND sh.deleted_at IS NULL
    ),
    'purchase_requests', (
      SELECT COALESCE(
        jsonb_agg(
          jsonb_build_object(
            'id', req.id,
            'request_number', req.request_number,
            'people_group_name', g.name
          )
          ORDER BY req.created_at DESC, req.id DESC
        ),
        '[]'::jsonb
      )
      FROM (
        SELECT DISTINCT l.purchase_request_id AS id
        FROM public.pp_order_lines l
        WHERE l.tenant_id = p_tenant_id
          AND l.deleted_at IS NULL
          AND l.purchase_request_id IS NOT NULL
      ) rids
      INNER JOIN public.pp_purchase_requests req
        ON req.id = rids.id
        AND req.tenant_id = p_tenant_id
        AND req.deleted_at IS NULL
      LEFT JOIN public.pp_people_group g
        ON g.id = req.people_group_id
        AND g.deleted_at IS NULL
    )
  );
END;
$$;

ALTER FUNCTION "public"."list_pp_order_lines_staff_filter_options"("p_tenant_id" bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."add_pp_order_line"(
    "p_tenant_id" bigint,
    "p_request_id" bigint,
    "p_url" "text",
    "p_needed_qty" numeric,
    "p_description" "text" DEFAULT NULL::"text"
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_status text;
  v_group_id bigint;
  v_url text := trim(coalesce(p_url, ''));
  v_desc text := nullif(trim(coalesce(p_description, '')), '');
  v_qty numeric := p_needed_qty;
  v_row public.pp_order_lines%ROWTYPE;
BEGIN
  SELECT a.request_status, a.people_group_id INTO v_status, v_group_id
  FROM public._pp_assert_customer_request_access(p_tenant_id, p_request_id) a
  LIMIT 1;

  IF v_status <> 'draft' THEN
    RAISE EXCEPTION 'Only draft requests can be edited' USING ERRCODE = '22023';
  END IF;

  IF length(v_url) = 0 THEN
    RAISE EXCEPTION 'URL is required' USING ERRCODE = '22023';
  END IF;

  IF v_qty IS NULL OR v_qty <= 0 THEN
    RAISE EXCEPTION 'Quantity must be positive' USING ERRCODE = '22023';
  END IF;

  INSERT INTO public.pp_order_lines (
    tenant_id,
    purchase_request_id,
    pp_customer_group_id,
    url,
    needed_qty,
    description,
    status,
    placement_status
  ) VALUES (
    p_tenant_id, p_request_id, v_group_id, v_url, v_qty, v_desc, 'draft', 'none'
  )
  RETURNING * INTO v_row;

  RETURN public._pp_order_line_to_json(v_row, NULL::bigint, NULL::text);
END;
$$;

ALTER FUNCTION "public"."add_pp_order_line"("p_tenant_id" bigint, "p_request_id" bigint, "p_url" "text", "p_needed_qty" numeric, "p_description" "text") OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."update_pp_order_line"(
    "p_tenant_id" bigint,
    "p_request_id" bigint,
    "p_line_id" bigint,
    "p_url" "text",
    "p_needed_qty" numeric,
    "p_description" "text" DEFAULT NULL::"text"
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_status text;
  v_url text := trim(coalesce(p_url, ''));
  v_desc text := nullif(trim(coalesce(p_description, '')), '');
  v_qty numeric := p_needed_qty;
  v_row public.pp_order_lines%ROWTYPE;
BEGIN
  SELECT a.request_status INTO v_status
  FROM public._pp_assert_customer_request_access(p_tenant_id, p_request_id) a
  LIMIT 1;

  IF v_status <> 'draft' THEN
    RAISE EXCEPTION 'Only draft requests can be edited' USING ERRCODE = '22023';
  END IF;

  IF length(v_url) = 0 THEN
    RAISE EXCEPTION 'URL is required' USING ERRCODE = '22023';
  END IF;

  IF v_qty IS NULL OR v_qty <= 0 THEN
    RAISE EXCEPTION 'Quantity must be positive' USING ERRCODE = '22023';
  END IF;

  UPDATE public.pp_order_lines l
  SET url = v_url,
      needed_qty = v_qty,
      description = v_desc,
      updated_at = now()
  WHERE l.id = p_line_id
    AND l.tenant_id = p_tenant_id
    AND l.purchase_request_id = p_request_id
    AND l.deleted_at IS NULL
  RETURNING * INTO v_row;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Order line not found' USING ERRCODE = 'P0002';
  END IF;

  RETURN public._pp_order_line_to_json(v_row, NULL::bigint, NULL::text);
END;
$$;

ALTER FUNCTION "public"."update_pp_order_line"("p_tenant_id" bigint, "p_request_id" bigint, "p_line_id" bigint, "p_url" "text", "p_needed_qty" numeric, "p_description" "text") OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."delete_pp_order_line"(
    "p_tenant_id" bigint,
    "p_request_id" bigint,
    "p_line_id" bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_status text;
BEGIN
  SELECT a.request_status INTO v_status
  FROM public._pp_assert_customer_request_access(p_tenant_id, p_request_id) a
  LIMIT 1;

  IF v_status <> 'draft' THEN
    RAISE EXCEPTION 'Only draft requests can be edited' USING ERRCODE = '22023';
  END IF;

  UPDATE public.pp_order_lines l
  SET deleted_at = now(),
      updated_at = now()
  WHERE l.id = p_line_id
    AND l.tenant_id = p_tenant_id
    AND l.purchase_request_id = p_request_id
    AND l.deleted_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Order line not found' USING ERRCODE = 'P0002';
  END IF;

  RETURN jsonb_build_object('id', p_line_id, 'deleted', true);
END;
$$;

ALTER FUNCTION "public"."delete_pp_order_line"("p_tenant_id" bigint, "p_request_id" bigint, "p_line_id" bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."pp_derive_order_line_status_from_placement"("p_placement" "text") RETURNS "text"
    LANGUAGE "sql"
    IMMUTABLE
    AS $$
  SELECT CASE lower(trim(coalesce(p_placement, '')))
    WHEN 'draft' THEN 'draft'
    WHEN 'requested' THEN 'requested'
    WHEN 'none' THEN 'requested'
    WHEN 'processing' THEN 'processing'
    WHEN 'cancelled' THEN 'cancelled'
    WHEN 'delivered' THEN 'done'
    WHEN 'added_to_cart' THEN 'processing'
    WHEN 'order_placed' THEN 'processing'
    WHEN 'cargo_warehouse' THEN 'processing'
    WHEN 'in_flight' THEN 'processing'
    WHEN 'local_warehouse' THEN 'processing'
    WHEN 'lost' THEN 'processing'
    ELSE 'requested'
  END;
$$;

ALTER FUNCTION "public"."pp_derive_order_line_status_from_placement"("p_placement" "text") OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."update_pp_order_line_staff"(
    "p_tenant_id" bigint,
    "p_line_id" bigint,
    "p_url" "text" DEFAULT NULL::"text",
    "p_needed_qty" numeric DEFAULT NULL::numeric,
    "p_tracking_url" "text" DEFAULT NULL::"text",
    "p_description" "text" DEFAULT NULL::"text",
    "p_product_name" "text" DEFAULT NULL::"text",
    "p_image_url" "text" DEFAULT NULL::"text",
    "p_unit_price" numeric DEFAULT NULL::numeric,
    "p_pp_supplier_group_id" bigint DEFAULT NULL::bigint,
    "p_is_added_to_cart" boolean DEFAULT NULL::boolean,
    "p_placement_status" "text" DEFAULT NULL::"text",
    "p_placed_qty" numeric DEFAULT NULL::numeric,
    "p_currency_code" "text" DEFAULT NULL::"text",
    "p_tracking_urls" "text"[] DEFAULT NULL::"text"[],
    "p_origin_order_number" "text" DEFAULT NULL::"text",
    "p_cart_qty" numeric DEFAULT NULL::numeric,
    "p_in_flight_qty" numeric DEFAULT NULL::numeric,
    "p_local_warehouse_qty" numeric DEFAULT NULL::numeric,
    "p_delivered_qty" numeric DEFAULT NULL::numeric,
    "p_local_lost_qty" numeric DEFAULT NULL::numeric,
    "p_local_damaged_qty" numeric DEFAULT NULL::numeric,
    "p_tracking_id" "text" DEFAULT NULL::"text",
    "p_tracking_ids" "text"[] DEFAULT NULL::"text"[],
    "p_patch_fields" "text"[] DEFAULT NULL::"text"[]
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_is_partial boolean := (p_patch_fields IS NOT NULL);
  v_url text := trim(coalesce(p_url, ''));
  v_has_tracking boolean := (p_tracking_urls IS NOT NULL OR p_tracking_url IS NOT NULL);
  v_tracking_urls text[] := CASE
    WHEN v_has_tracking THEN public._pp_normalize_tracking_urls(p_tracking_urls, p_tracking_url)
    ELSE '{}'::text[]
  END;
  v_has_tracking_ids boolean := (p_tracking_ids IS NOT NULL OR p_tracking_id IS NOT NULL);
  v_tracking_ids text[] := CASE
    WHEN v_has_tracking_ids THEN public._pp_normalize_tracking_urls(p_tracking_ids, p_tracking_id)
    ELSE '{}'::text[]
  END;
  v_desc text := nullif(trim(coalesce(p_description, '')), '');
  v_product_name text := nullif(trim(coalesce(p_product_name, '')), '');
  v_image_url text := nullif(trim(coalesce(p_image_url, '')), '');
  v_qty numeric;
  v_row public.pp_order_lines%ROWTYPE;
  v_shipment_id bigint;
  v_shipment_status text;
  v_placement text := lower(trim(coalesce(p_placement_status, '')));
  v_final_placement text;
  v_not_in_cart boolean;
  v_currency text;
  v_uk_refund numeric;
  v_uk_lost numeric;
  v_uk_good numeric;
  v_cart_qty numeric;
  v_placed_qty numeric;
  v_in_flight_qty numeric;
  v_local_wh_qty numeric;
  v_delivered_qty numeric;
  v_local_lost_qty numeric;
  v_local_damaged_qty numeric;
  v_has_batches boolean := false;
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  IF (NOT v_is_partial OR 'url' = ANY(p_patch_fields)) AND length(v_url) = 0 THEN
    RAISE EXCEPTION 'URL is required' USING ERRCODE = '22023';
  END IF;

  IF (NOT v_is_partial OR 'needed_qty' = ANY(p_patch_fields)) AND (p_needed_qty IS NULL OR p_needed_qty <= 0) THEN
    RAISE EXCEPTION 'Quantity must be positive' USING ERRCODE = '22023';
  END IF;

  IF COALESCE(p_cart_qty, 0) < 0
     OR COALESCE(p_in_flight_qty, 0) < 0
     OR COALESCE(p_local_warehouse_qty, 0) < 0
     OR COALESCE(p_delivered_qty, 0) < 0
     OR COALESCE(p_local_lost_qty, 0) < 0
     OR COALESCE(p_local_damaged_qty, 0) < 0 THEN
    RAISE EXCEPTION 'Quantities cannot be negative' USING ERRCODE = '22023';
  END IF;

  IF p_currency_code IS NOT NULL THEN
    v_currency := upper(btrim(p_currency_code));
    IF length(v_currency) = 0 THEN
      RAISE EXCEPTION 'Currency code cannot be blank' USING ERRCODE = '22023';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM public.global_currencies c WHERE c.code = v_currency) THEN
      RAISE EXCEPTION 'Invalid currency code: %', v_currency USING ERRCODE = '22023';
    END IF;
  END IF;

  IF v_placement <> '' AND v_placement NOT IN (
    'none', 'draft', 'requested', 'processing', 'cancelled',
    'added_to_cart', 'order_placed', 'cargo_warehouse',
    'in_flight', 'local_warehouse', 'delivered', 'lost'
  ) THEN
    RAISE EXCEPTION 'Invalid placement status: %', p_placement_status USING ERRCODE = '22023';
  END IF;

  IF p_pp_supplier_group_id IS NOT NULL THEN
    PERFORM 1
    FROM public.pp_people_group g
    WHERE g.id = p_pp_supplier_group_id
      AND g.tenant_id = p_tenant_id
      AND g.type = 'supplier'
      AND g.deleted_at IS NULL;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Invalid supplier group' USING ERRCODE = '22023';
    END IF;
  END IF;

  SELECT * INTO v_row
  FROM public.pp_order_lines l
  WHERE l.id = p_line_id
    AND l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Order line not found' USING ERRCODE = 'P0002';
  END IF;

  SELECT EXISTS (
    SELECT 1
    FROM public.pp_purchase_batches b
    WHERE b.tenant_id = p_tenant_id
      AND b.order_line_id = p_line_id
      AND b.deleted_at IS NULL
  ) INTO v_has_batches;

  v_qty := CASE
    WHEN NOT v_is_partial OR 'needed_qty' = ANY(p_patch_fields) THEN p_needed_qty
    ELSE v_row.needed_qty
  END;
  v_placed_qty := CASE
    WHEN v_has_batches THEN v_row.placed_qty
    WHEN NOT v_is_partial OR 'placed_qty' = ANY(p_patch_fields) THEN p_placed_qty
    ELSE v_row.placed_qty
  END;
  v_uk_refund := public._pp_order_line_batch_refund_sum(p_tenant_id, p_line_id);
  v_uk_lost := public._pp_order_line_batch_lost_sum(p_tenant_id, p_line_id);
  v_uk_good := public._pp_order_line_uk_good_sum(p_tenant_id, p_line_id);
  v_cart_qty := COALESCE(p_cart_qty, v_row.cart_qty);
  v_in_flight_qty := COALESCE(p_in_flight_qty, v_row.in_flight_qty);
  v_local_wh_qty := COALESCE(p_local_warehouse_qty, v_row.local_warehouse_qty);
  v_delivered_qty := COALESCE(p_delivered_qty, v_row.delivered_qty);
  v_local_lost_qty := COALESCE(p_local_lost_qty, v_row.local_lost_qty);
  v_local_damaged_qty := COALESCE(p_local_damaged_qty, v_row.local_damaged_qty);

  IF v_placement IN ('cancelled', 'draft') THEN
    v_final_placement := v_placement;
  ELSE
    v_final_placement := public._pp_derive_placement_from_quantities(
      CASE WHEN v_placement = '' THEN v_row.placement_status ELSE v_placement END,
      v_row.status,
      v_qty,
      v_cart_qty,
      v_placed_qty,
      v_uk_good,
      v_uk_refund,
      v_uk_lost,
      v_in_flight_qty,
      v_local_wh_qty,
      v_delivered_qty,
      v_local_lost_qty,
      v_local_damaged_qty
    );
  END IF;

  v_not_in_cart := v_final_placement IN ('none', 'draft', 'requested', 'processing', 'cancelled') AND v_cart_qty <= 0;

  UPDATE public.pp_order_lines l
  SET url = CASE WHEN NOT v_is_partial OR 'url' = ANY(p_patch_fields) THEN v_url ELSE l.url END,
      tracking_urls = CASE
        WHEN v_has_batches THEN l.tracking_urls
        WHEN v_has_tracking THEN v_tracking_urls
        ELSE l.tracking_urls
      END,
      tracking_url = CASE
        WHEN v_has_batches THEN l.tracking_url
        WHEN v_has_tracking THEN v_tracking_urls[1]
        ELSE l.tracking_url
      END,
      tracking_ids = CASE
        WHEN v_has_batches THEN l.tracking_ids
        WHEN v_has_tracking_ids THEN v_tracking_ids
        ELSE l.tracking_ids
      END,
      tracking_id = CASE
        WHEN v_has_batches THEN l.tracking_id
        WHEN v_has_tracking_ids THEN v_tracking_ids[1]
        ELSE l.tracking_id
      END,
      origin_order_number = CASE
        WHEN v_has_batches THEN l.origin_order_number
        WHEN p_origin_order_number IS NULL THEN l.origin_order_number
        ELSE nullif(trim(p_origin_order_number), '')
      END,
      needed_qty = v_qty,
      description = CASE WHEN NOT v_is_partial OR 'description' = ANY(p_patch_fields) THEN v_desc ELSE l.description END,
      product_name = CASE WHEN NOT v_is_partial OR 'product_name' = ANY(p_patch_fields) THEN v_product_name ELSE l.product_name END,
      image_url = CASE WHEN NOT v_is_partial OR 'image_url' = ANY(p_patch_fields) THEN v_image_url ELSE l.image_url END,
      unit_price = CASE WHEN NOT v_is_partial OR 'unit_price' = ANY(p_patch_fields) THEN p_unit_price ELSE l.unit_price END,
      pp_supplier_group_id = CASE
        WHEN NOT v_is_partial OR 'pp_supplier_group_id' = ANY(p_patch_fields) THEN p_pp_supplier_group_id
        ELSE l.pp_supplier_group_id
      END,
      placement_status = v_final_placement,
      is_added_to_cart = CASE
        WHEN v_cart_qty > 0 THEN true
        WHEN v_placement <> '' THEN NOT v_not_in_cart
        ELSE coalesce(p_is_added_to_cart, l.is_added_to_cart)
      END,
      added_to_cart_at = CASE
        WHEN v_not_in_cart THEN NULL
        WHEN NOT l.is_added_to_cart THEN now()
        ELSE l.added_to_cart_at
      END,
      placed_qty = v_placed_qty,
      cart_qty = v_cart_qty,
      in_flight_qty = v_in_flight_qty,
      local_warehouse_qty = v_local_wh_qty,
      delivered_qty = v_delivered_qty,
      local_lost_qty = v_local_lost_qty,
      local_damaged_qty = v_local_damaged_qty,
      currency_code = CASE
        WHEN NOT v_is_partial OR 'currency_code' = ANY(p_patch_fields) THEN
          CASE WHEN p_currency_code IS NULL THEN l.currency_code ELSE v_currency END
        ELSE l.currency_code
      END,
      status = public.pp_derive_order_line_status_from_placement(v_final_placement),
      updated_at = now()
  WHERE l.id = p_line_id
    AND l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
  RETURNING * INTO v_row;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Order line not found' USING ERRCODE = 'P0002';
  END IF;

  IF NOT v_has_batches THEN
    IF v_has_tracking OR v_has_tracking_ids THEN
      PERFORM public._pp_sync_order_line_tracking_ids(
        p_tenant_id,
        p_line_id,
        CASE
          WHEN cardinality(v_row.tracking_ids) > 0 THEN v_row.tracking_ids
          ELSE v_row.tracking_urls
        END
      );
    END IF;

    IF v_row.placement_status = 'order_placed'
      AND v_row.pp_supplier_group_id IS NOT NULL
      AND v_row.origin_order_number IS NOT NULL
      AND COALESCE(v_row.placed_qty, 0) > 0 THEN
      PERFORM public._pp_upsert_purchase_batch(
        p_tenant_id,
        v_row.id,
        v_row.pp_supplier_group_id,
        v_row.origin_order_number,
        v_row.payment_ref,
        v_row.currency_code,
        v_row.placed_qty,
        v_row.web_purchase_price
      );
    END IF;
  ELSE
    PERFORM public._pp_sync_order_line_from_batches(p_tenant_id, p_line_id);
  END IF;

  PERFORM public.pp_recompute_order_line_placement(p_tenant_id, p_line_id);

  SELECT * INTO v_row
  FROM public.pp_order_lines l
  WHERE l.id = p_line_id;

  SELECT m.shipment_id, m.shipment_status
  INTO v_shipment_id, v_shipment_status
  FROM public._pp_order_line_primary_shipment_meta(p_tenant_id, p_line_id) m;

  RETURN public._pp_order_line_to_json(v_row, v_shipment_id, v_shipment_status);
END;
$$;

ALTER FUNCTION "public"."update_pp_order_line_staff"(
  bigint, bigint, text, numeric, text, text, text, text,
  numeric, bigint, boolean, text, numeric, text, text[], text,
  numeric, numeric, numeric, numeric, numeric, numeric, text, text[], text[]
) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION public.update_pp_order_line_supplier(
  p_tenant_id bigint,
  p_people_group_member_id bigint,
  p_line_id bigint,
  p_placed_qty numeric DEFAULT NULL,
  p_placement_status text DEFAULT NULL,
  p_origin_order_number text DEFAULT NULL,
  p_payment_ref text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $$
DECLARE
  v_group_id bigint;
  v_row public.pp_order_lines%ROWTYPE;
  v_placement text := lower(trim(coalesce(p_placement_status, '')));
  v_next_placement text;
  v_not_in_cart boolean;
  v_shipment_id bigint;
  v_shipment_status text;
  v_origin text;
  v_payment text;
BEGIN
  SELECT r.people_group_id INTO v_group_id
  FROM public._pp_resolve_proxy_supplier_member(p_tenant_id, p_people_group_member_id) r
  LIMIT 1;

  IF v_group_id IS NULL THEN
    RAISE EXCEPTION 'Proxy supplier membership required' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_row
  FROM public.pp_order_lines l
  WHERE l.id = p_line_id AND l.tenant_id = p_tenant_id AND l.deleted_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Order line not found' USING ERRCODE = 'P0002';
  END IF;

  IF v_row.pp_supplier_group_id IS DISTINCT FROM v_group_id THEN
    RAISE EXCEPTION 'Not allowed for this order line' USING ERRCODE = '42501';
  END IF;

  IF p_placed_qty IS NOT NULL AND p_placed_qty < 0 THEN
    RAISE EXCEPTION 'Placed quantity cannot be negative' USING ERRCODE = '22023';
  END IF;

  v_next_placement := v_row.placement_status;

  IF p_placement_status IS NOT NULL AND v_placement <> '' THEN
    IF v_placement NOT IN ('added_to_cart', 'order_placed') THEN
      RAISE EXCEPTION 'Invalid placement status: %', p_placement_status USING ERRCODE = '22023';
    END IF;
    IF v_placement = 'order_placed' AND v_row.placement_status <> 'added_to_cart' THEN
      IF v_row.placement_status <> 'order_placed' THEN
        RAISE EXCEPTION 'Placement can only advance from added to cart to order placed' USING ERRCODE = '22023';
      END IF;
    END IF;
    IF v_placement = 'added_to_cart' AND v_row.placement_status = 'order_placed' THEN
      RAISE EXCEPTION 'Cannot revert placement to added to cart' USING ERRCODE = '22023';
    END IF;
    IF v_row.placement_status NOT IN ('added_to_cart', 'order_placed')
      AND v_placement <> lower(v_row.placement_status) THEN
      RAISE EXCEPTION 'Placement cannot be changed at this stage' USING ERRCODE = '22023';
    END IF;
    v_next_placement := v_placement;
  END IF;

  IF p_placed_qty IS NOT NULL AND v_next_placement NOT IN ('added_to_cart', 'order_placed') THEN
    RAISE EXCEPTION 'Placed quantity cannot be updated at this stage' USING ERRCODE = '22023';
  END IF;

  v_not_in_cart := v_next_placement IN ('none', 'draft', 'requested', 'processing', 'cancelled');
  v_origin := nullif(trim(coalesce(p_origin_order_number, '')), '');
  v_payment := nullif(trim(coalesce(p_payment_ref, '')), '');

  IF v_next_placement = 'order_placed' THEN
    IF v_origin IS NULL THEN
      v_origin := nullif(trim(coalesce(v_row.origin_order_number, '')), '');
    END IF;
    IF v_payment IS NULL THEN
      v_payment := nullif(trim(coalesce(v_row.payment_ref, '')), '');
    END IF;
    IF v_origin IS NULL OR v_payment IS NULL THEN
      RAISE EXCEPTION 'Order number and payment reference are required when placing' USING ERRCODE = '22023';
    END IF;
  END IF;

  UPDATE public.pp_order_lines l
  SET placed_qty = CASE WHEN p_placed_qty IS NULL THEN l.placed_qty ELSE p_placed_qty END,
      placement_status = v_next_placement,
      origin_order_number = CASE WHEN p_origin_order_number IS NOT NULL THEN v_origin ELSE l.origin_order_number END,
      payment_ref = CASE WHEN p_payment_ref IS NOT NULL THEN v_payment ELSE l.payment_ref END,
      is_added_to_cart = NOT v_not_in_cart,
      added_to_cart_at = CASE
        WHEN v_not_in_cart THEN NULL
        WHEN NOT l.is_added_to_cart THEN now()
        ELSE l.added_to_cart_at
      END,
      status = public.pp_derive_order_line_status_from_placement(v_next_placement),
      updated_at = now()
  WHERE l.id = p_line_id AND l.tenant_id = p_tenant_id AND l.deleted_at IS NULL
  RETURNING * INTO v_row;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Order line not found' USING ERRCODE = 'P0002';
  END IF;

  IF v_next_placement = 'order_placed' AND v_row.pp_supplier_group_id IS NOT NULL
     AND v_row.origin_order_number IS NOT NULL AND COALESCE(v_row.placed_qty, 0) > 0 THEN
    PERFORM public._pp_upsert_purchase_batch(
      p_tenant_id, v_row.id, v_row.pp_supplier_group_id, v_row.origin_order_number,
      v_row.payment_ref, v_row.currency_code, v_row.placed_qty, v_row.web_purchase_price
    );
  END IF;

  PERFORM public.pp_recompute_order_line_placement(p_tenant_id, p_line_id);
  SELECT * INTO v_row FROM public.pp_order_lines l WHERE l.id = p_line_id;

  SELECT m.shipment_id, m.shipment_status
  INTO v_shipment_id, v_shipment_status
  FROM public._pp_order_line_primary_shipment_meta(p_tenant_id, p_line_id) m;

  RETURN public._pp_order_line_to_json(v_row, v_shipment_id, v_shipment_status);
END;
$$;

CREATE OR REPLACE FUNCTION "public"."bulk_place_pp_order_lines_supplier"(
    "p_tenant_id" bigint,
    "p_people_group_member_id" bigint,
    "p_line_ids" bigint[],
    "p_origin_order_number" "text",
    "p_payment_ref" "text",
    "p_placed_qty" numeric DEFAULT NULL::numeric
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_group_id bigint;
  v_line public.pp_order_lines%ROWTYPE;
  v_url_host text;
  v_origin text := nullif(trim(coalesce(p_origin_order_number, '')), '');
  v_payment text := nullif(trim(coalesce(p_payment_ref, '')), '');
  v_seen int := 0;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  IF p_line_ids IS NULL OR cardinality(p_line_ids) = 0 THEN
    RAISE EXCEPTION 'At least one line id required' USING ERRCODE = '22023';
  END IF;

  IF v_origin IS NULL OR v_payment IS NULL THEN
    RAISE EXCEPTION 'Order number and payment reference are required' USING ERRCODE = '22023';
  END IF;

  IF p_placed_qty IS NOT NULL AND p_placed_qty < 0 THEN
    RAISE EXCEPTION 'Placed quantity cannot be negative' USING ERRCODE = '22023';
  END IF;

  SELECT r.people_group_id INTO v_group_id
  FROM public._pp_resolve_proxy_supplier_member(p_tenant_id, p_people_group_member_id) r
  LIMIT 1;

  IF v_group_id IS NULL THEN
    RAISE EXCEPTION 'Proxy supplier membership required' USING ERRCODE = '42501';
  END IF;

  v_url_host := NULL;

  FOR v_line IN
    SELECT l.*
    FROM public.pp_order_lines l
    WHERE l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL
      AND l.id = ANY(p_line_ids)
    ORDER BY l.id
    FOR UPDATE
  LOOP
    v_seen := v_seen + 1;

    IF v_line.pp_supplier_group_id IS DISTINCT FROM v_group_id THEN
      RAISE EXCEPTION 'Not allowed for line %', v_line.id USING ERRCODE = '42501';
    END IF;

    IF v_line.placement_status NOT IN ('added_to_cart', 'order_placed') THEN
      RAISE EXCEPTION 'Line % must be in cart before place', v_line.id USING ERRCODE = '22023';
    END IF;

    IF v_url_host IS NULL THEN
      v_url_host := public._pp_order_line_url_host(v_line.url);
    ELSIF v_url_host IS DISTINCT FROM public._pp_order_line_url_host(v_line.url) THEN
      RAISE EXCEPTION 'All lines must share the same store URL host' USING ERRCODE = '22023';
    END IF;
  END LOOP;

  IF v_seen <> cardinality(p_line_ids) THEN
    RAISE EXCEPTION 'One or more line ids not found' USING ERRCODE = 'P0002';
  END IF;

  UPDATE public.pp_order_lines l
  SET placement_status = 'order_placed',
      origin_order_number = v_origin,
      payment_ref = v_payment,
      placed_qty = CASE
        WHEN p_placed_qty IS NOT NULL THEN p_placed_qty
        ELSE COALESCE(l.placed_qty, l.needed_qty)
      END,
      is_added_to_cart = true,
      added_to_cart_at = COALESCE(l.added_to_cart_at, now()),
      status = public.pp_derive_order_line_status_from_placement('order_placed'),
      updated_at = now()
  WHERE l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
    AND l.id = ANY(p_line_ids);

  RETURN jsonb_build_object(
    'updated_count', v_seen,
    'line_ids', to_jsonb(p_line_ids),
    'store_host', v_url_host
  );
END;
$$;

ALTER FUNCTION "public"."bulk_place_pp_order_lines_supplier"(
  bigint, bigint, bigint[], text, text, numeric
) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION public.add_pp_order_line_staff(
  p_tenant_id bigint,
  p_request_id bigint,
  p_url text,
  p_needed_qty numeric,
  p_tracking_url text DEFAULT NULL,
  p_description text DEFAULT NULL,
  p_product_name text DEFAULT NULL,
  p_image_url text DEFAULT NULL,
  p_unit_price numeric DEFAULT NULL,
  p_pp_supplier_group_id bigint DEFAULT NULL,
  p_is_added_to_cart boolean DEFAULT NULL,
  p_placement_status text DEFAULT NULL,
  p_placed_qty numeric DEFAULT NULL,
  p_tracking_urls text[] DEFAULT NULL,
  p_origin_order_number text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $$
DECLARE
  v_req public.pp_purchase_requests%ROWTYPE;
  v_url text := trim(coalesce(p_url, ''));
  v_tracking_urls text[] := public._pp_normalize_tracking_urls(p_tracking_urls, p_tracking_url);
  v_desc text := nullif(trim(coalesce(p_description, '')), '');
  v_product_name text := nullif(trim(coalesce(p_product_name, '')), '');
  v_image_url text := nullif(trim(coalesce(p_image_url, '')), '');
  v_qty numeric := p_needed_qty;
  v_origin text := nullif(trim(coalesce(p_origin_order_number, '')), '');
  v_placement text := lower(trim(coalesce(p_placement_status, '')));
  v_final_placement text;
  v_not_in_cart boolean;
  v_in_cart boolean;
  v_line_status text;
  v_row public.pp_order_lines%ROWTYPE;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;
  IF length(v_url) = 0 THEN
    RAISE EXCEPTION 'URL is required' USING ERRCODE = '22023';
  END IF;
  IF v_qty IS NULL OR v_qty <= 0 THEN
    RAISE EXCEPTION 'Quantity must be positive' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO v_req FROM public.pp_purchase_requests r
  WHERE r.id = p_request_id AND r.tenant_id = p_tenant_id AND r.deleted_at IS NULL;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Purchase request not found' USING ERRCODE = 'P0002';
  END IF;
  IF v_placement <> '' AND v_placement NOT IN (
    'none', 'draft', 'requested', 'processing', 'cancelled',
    'added_to_cart', 'order_placed', 'cargo_warehouse',
    'in_flight', 'local_warehouse', 'delivered', 'lost'
  ) THEN
    RAISE EXCEPTION 'Invalid placement status: %', p_placement_status USING ERRCODE = '22023';
  END IF;
  IF v_placement IN ('cancelled', 'draft') THEN
    v_final_placement := v_placement;
  ELSE
    v_final_placement := public._pp_derive_placement_from_quantities(
      CASE WHEN v_placement = '' THEN 'none' ELSE v_placement END,
      'active', v_qty, 0, coalesce(p_placed_qty, 0), 0, 0, 0, 0, 0, 0, 0, 0
    );
  END IF;
  v_not_in_cart := v_final_placement IN ('none', 'draft', 'requested', 'processing', 'cancelled');
  v_in_cart := CASE WHEN p_is_added_to_cart IS NOT NULL THEN p_is_added_to_cart ELSE NOT v_not_in_cart END;
  v_line_status := public.pp_derive_order_line_status_from_placement(v_final_placement);
  INSERT INTO public.pp_order_lines (
    tenant_id, purchase_request_id, pp_customer_group_id, url, tracking_url, tracking_urls,
    origin_order_number, needed_qty, description, product_name, image_url, unit_price,
    pp_supplier_group_id, placement_status, is_added_to_cart, added_to_cart_at, placed_qty, status
  ) VALUES (
    p_tenant_id, p_request_id, v_req.people_group_id, v_url, v_tracking_urls[1], v_tracking_urls,
    v_origin, v_qty, v_desc, v_product_name, v_image_url, p_unit_price,
    p_pp_supplier_group_id, v_final_placement, v_in_cart,
    CASE WHEN v_in_cart THEN now() ELSE NULL END, p_placed_qty, v_line_status
  ) RETURNING * INTO v_row;
  RETURN public._pp_order_line_to_json(v_row, NULL::bigint, NULL::text);
END;
$$;

CREATE OR REPLACE FUNCTION "public"."delete_pp_order_line_staff"(
    "p_tenant_id" bigint,
    "p_line_id" bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  UPDATE public.pp_order_lines l
  SET deleted_at = now(),
      updated_at = now()
  WHERE l.id = p_line_id
    AND l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Order line not found' USING ERRCODE = 'P0002';
  END IF;

  RETURN jsonb_build_object('id', p_line_id, 'deleted', true);
END;
$$;

ALTER FUNCTION "public"."delete_pp_order_line_staff"("p_tenant_id" bigint, "p_line_id" bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION public.bulk_update_pp_order_lines_staff(
  p_tenant_id bigint,
  p_line_ids bigint[],
  p_patch jsonb
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $$
DECLARE
  v_line_id bigint;
  v_line public.pp_order_lines%ROWTYPE;
  v_placement text;
  v_supplier bigint;
  v_placed numeric;
  v_cart boolean;
  v_currency text;
  v_updated integer := 0;
  v_supplier_id_text text;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;
  IF p_line_ids IS NULL OR cardinality(p_line_ids) = 0 THEN
    RETURN jsonb_build_object('updated_count', 0);
  END IF;
  IF p_patch IS NULL OR p_patch = '{}'::jsonb THEN
    RAISE EXCEPTION 'Bulk patch is required' USING ERRCODE = '22023';
  END IF;
  IF p_patch ? 'placement_status' THEN
    v_placement := lower(trim(coalesce(p_patch->>'placement_status', '')));
    IF v_placement = '' OR v_placement NOT IN (
      'none', 'draft', 'requested', 'processing', 'cancelled',
      'added_to_cart', 'order_placed', 'cargo_warehouse',
      'in_flight', 'local_warehouse', 'delivered', 'lost'
    ) THEN
      RAISE EXCEPTION 'Invalid placement status: %', p_patch->>'placement_status' USING ERRCODE = '22023';
    END IF;
    IF v_placement IN ('cargo_warehouse', 'in_flight', 'local_warehouse', 'delivered', 'lost') THEN
      RAISE EXCEPTION 'Transit fulfillment is derived from shipments' USING ERRCODE = '22023';
    END IF;
  END IF;
  IF p_patch ? 'currency_code' THEN
    v_currency := upper(btrim(p_patch->>'currency_code'));
    IF length(v_currency) = 0 THEN
      RAISE EXCEPTION 'Currency code cannot be blank' USING ERRCODE = '22023';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM public.global_currencies c WHERE c.code = v_currency) THEN
      RAISE EXCEPTION 'Invalid currency code: %', v_currency USING ERRCODE = '22023';
    END IF;
  END IF;
  IF p_patch ? 'pp_supplier_group_id' THEN
    IF jsonb_typeof(p_patch->'pp_supplier_group_id') <> 'null' THEN
      v_supplier_id_text := nullif(trim(p_patch->>'pp_supplier_group_id'), '');
      v_supplier := v_supplier_id_text::bigint;
      PERFORM 1 FROM public.pp_people_group g
      WHERE g.id = v_supplier AND g.tenant_id = p_tenant_id AND g.type = 'supplier' AND g.deleted_at IS NULL;
      IF NOT FOUND THEN
        RAISE EXCEPTION 'Invalid supplier group' USING ERRCODE = '22023';
      END IF;
    END IF;
  END IF;

  FOREACH v_line_id IN ARRAY p_line_ids LOOP
    SELECT * INTO v_line FROM public.pp_order_lines l
    WHERE l.id = v_line_id AND l.tenant_id = p_tenant_id AND l.deleted_at IS NULL;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Order line % not found', v_line_id USING ERRCODE = 'P0002';
    END IF;
    v_placement := CASE WHEN p_patch ? 'placement_status' THEN lower(trim(p_patch->>'placement_status')) ELSE '' END;
    v_supplier := CASE
      WHEN NOT (p_patch ? 'pp_supplier_group_id') THEN v_line.pp_supplier_group_id
      WHEN jsonb_typeof(p_patch->'pp_supplier_group_id') = 'null' THEN NULL::bigint
      ELSE nullif(trim(p_patch->>'pp_supplier_group_id'), '')::bigint
    END;
    v_placed := v_line.placed_qty;
    IF coalesce((p_patch->>'set_placed_qty_from_needed')::boolean, false) THEN
      v_placed := v_line.needed_qty;
    END IF;
    v_cart := CASE WHEN p_patch ? 'placement_status' THEN NULL::boolean ELSE v_line.is_added_to_cart END;
    v_currency := CASE WHEN p_patch ? 'currency_code' THEN upper(btrim(p_patch->>'currency_code')) ELSE NULL::text END;

    PERFORM public.update_pp_order_line_staff(
      p_tenant_id, v_line_id, v_line.url, v_line.needed_qty, v_line.tracking_url,
      v_line.description, v_line.product_name, v_line.image_url, v_line.unit_price,
      v_supplier, v_cart, v_placement, v_placed, v_currency
    );
    v_updated := v_updated + 1;
  END LOOP;
  RETURN jsonb_build_object('updated_count', v_updated);
END;
$$;

CREATE OR REPLACE FUNCTION "public"."_pp_normalize_bucket_instructions"("p_payload" "jsonb")
RETURNS "jsonb"
    LANGUAGE "plpgsql"
    IMMUTABLE
    AS $$
DECLARE
  v_item jsonb;
  v_store text;
  v_desc text;
  v_map jsonb := '{}'::jsonb;
BEGIN
  IF p_payload IS NULL OR jsonb_typeof(p_payload) <> 'array' THEN
    RETURN '[]'::jsonb;
  END IF;

  FOR v_item IN SELECT value FROM jsonb_array_elements(p_payload)
  LOOP
    IF jsonb_typeof(v_item) <> 'object' THEN
      CONTINUE;
    END IF;

    v_store := lower(trim(coalesce(v_item ->> 'store', '')));
    v_desc := trim(coalesce(v_item ->> 'description', ''));

    IF v_store = '' OR v_desc = '' THEN
      CONTINUE;
    END IF;

    IF v_store <> 'general'
      AND NOT (v_store ~ '^[a-z0-9]([a-z0-9.-]*[a-z0-9])?$')
    THEN
      CONTINUE;
    END IF;

    v_map := v_map || jsonb_build_object(v_store, v_desc);
  END LOOP;

  RETURN COALESCE(
    (
      SELECT jsonb_agg(
        jsonb_build_object('store', key, 'description', value)
        ORDER BY
          CASE WHEN key = 'general' THEN 0 ELSE 1 END,
          key
      )
      FROM jsonb_each_text(v_map)
    ),
    '[]'::jsonb
  );
END;
$$;

ALTER FUNCTION "public"."_pp_normalize_bucket_instructions"("p_payload" "jsonb") OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."update_pp_purchase_request_instructions"(
    "p_tenant_id" bigint,
    "p_request_id" bigint,
    "p_bucket_instructions" "jsonb"
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_status text;
  v_row public.pp_purchase_requests%ROWTYPE;
  v_instructions jsonb;
BEGIN
  SELECT a.request_status INTO v_status
  FROM public._pp_assert_customer_request_access(p_tenant_id, p_request_id) a
  LIMIT 1;

  IF v_status <> 'draft' THEN
    RAISE EXCEPTION 'Only draft requests can be edited' USING ERRCODE = '22023';
  END IF;

  v_instructions := public._pp_normalize_bucket_instructions(p_bucket_instructions);

  UPDATE public.pp_purchase_requests r
  SET bucket_instructions = v_instructions,
      updated_at = now()
  WHERE r.id = p_request_id
    AND r.tenant_id = p_tenant_id
    AND r.deleted_at IS NULL
  RETURNING * INTO v_row;

  RETURN jsonb_build_object(
    'id', v_row.id,
    'bucket_instructions', v_row.bucket_instructions,
    'status', v_row.status,
    'updated_at', v_row.updated_at
  );
END;
$$;

ALTER FUNCTION "public"."update_pp_purchase_request_instructions"("p_tenant_id" bigint, "p_request_id" bigint, "p_bucket_instructions" "jsonb") OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."post_pp_purchase_request"("p_tenant_id" bigint, "p_request_id" bigint)
RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_status text;
  v_line_count bigint;
  v_number text;
  v_row public.pp_purchase_requests%ROWTYPE;
BEGIN
  SELECT a.request_status INTO v_status
  FROM public._pp_assert_customer_request_access(p_tenant_id, p_request_id) a
  LIMIT 1;

  IF v_status <> 'draft' THEN
    RAISE EXCEPTION 'Request is already posted' USING ERRCODE = '22023';
  END IF;

  SELECT count(*)::bigint INTO v_line_count
  FROM public.pp_order_lines l
  WHERE l.tenant_id = p_tenant_id
    AND l.purchase_request_id = p_request_id
    AND l.deleted_at IS NULL;

  IF v_line_count < 1 THEN
    RAISE EXCEPTION 'Add at least one item before posting' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_row
  FROM public.pp_purchase_requests r
  WHERE r.id = p_request_id
    AND r.tenant_id = p_tenant_id
    AND r.deleted_at IS NULL;

  IF v_row.id IS NULL THEN
    RAISE EXCEPTION 'Purchase request not found' USING ERRCODE = '22023';
  END IF;

  v_number := NULLIF(TRIM(BOTH FROM v_row.request_number), '');
  IF v_number IS NULL THEN
    v_number := public.next_document_number(p_tenant_id, 'proxy_purchase_request');
  END IF;

  UPDATE public.pp_purchase_requests r
  SET status = 'requested',
      request_number = v_number,
      updated_at = now()
  WHERE r.id = p_request_id
    AND r.tenant_id = p_tenant_id
    AND r.deleted_at IS NULL
  RETURNING * INTO v_row;

  UPDATE public.pp_order_lines l
  SET status = 'requested',
      updated_at = now()
  WHERE l.tenant_id = p_tenant_id
    AND l.purchase_request_id = p_request_id
    AND l.deleted_at IS NULL
    AND l.status = 'draft';

  RETURN jsonb_build_object(
    'id', v_row.id,
    'status', v_row.status,
    'request_number', v_row.request_number,
    'bucket_instructions', v_row.bucket_instructions,
    'updated_at', v_row.updated_at
  );
END;
$$;

ALTER FUNCTION "public"."post_pp_purchase_request"("p_tenant_id" bigint, "p_request_id" bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."delete_pp_purchase_request_draft"(
    "p_tenant_id" bigint,
    "p_request_id" bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_status text;
BEGIN
  SELECT a.request_status INTO v_status
  FROM public._pp_assert_customer_request_access(p_tenant_id, p_request_id) a
  LIMIT 1;

  IF v_status <> 'draft' THEN
    RAISE EXCEPTION 'Only draft requests can be deleted' USING ERRCODE = '22023';
  END IF;

  UPDATE public.pp_order_lines l
  SET deleted_at = now(),
      updated_at = now()
  WHERE l.tenant_id = p_tenant_id
    AND l.purchase_request_id = p_request_id
    AND l.deleted_at IS NULL;

  UPDATE public.pp_purchase_requests r
  SET deleted_at = now(),
      updated_at = now()
  WHERE r.id = p_request_id
    AND r.tenant_id = p_tenant_id
    AND r.deleted_at IS NULL
    AND r.status = 'draft';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Purchase request not found' USING ERRCODE = 'P0002';
  END IF;

  RETURN jsonb_build_object('id', p_request_id, 'deleted', true);
END;
$$;

ALTER FUNCTION "public"."delete_pp_purchase_request_draft"("p_tenant_id" bigint, "p_request_id" bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."get_pp_order_lines_by_ids"(
    "p_tenant_id" bigint,
    "p_line_ids" bigint[]
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  IF p_line_ids IS NULL OR cardinality(p_line_ids) = 0 THEN
    RETURN '[]'::jsonb;
  END IF;

  RETURN (
    SELECT COALESCE(
      jsonb_agg(
        public._pp_order_line_to_json(l, ship.shipment_id, ship.shipment_status)
        || jsonb_build_object(
          'customer_group_name', cg.name,
          'supplier_group_name', sg.name,
          'request_number', req.request_number,
          'request_bucket_instructions', req.bucket_instructions
        )
        ORDER BY l.id ASC
      ),
      '[]'::jsonb
    )
    FROM public.pp_order_lines l
    LEFT JOIN LATERAL (
      SELECT s.id AS shipment_id, s.status::text AS shipment_status
      FROM public.pp_shipment_line sl
      INNER JOIN public.pp_shipment s
        ON s.id = sl.shipment_id
        AND s.tenant_id = l.tenant_id
        AND s.deleted_at IS NULL
      WHERE sl.tenant_id = l.tenant_id
        AND sl.order_line_id = l.id
        AND sl.deleted_at IS NULL
      ORDER BY s.created_at DESC, s.id DESC
      LIMIT 1
    ) ship ON true
    LEFT JOIN public.pp_people_group cg ON cg.id = l.pp_customer_group_id AND cg.deleted_at IS NULL
    LEFT JOIN public.pp_people_group sg ON sg.id = l.pp_supplier_group_id AND sg.deleted_at IS NULL
    LEFT JOIN public.pp_purchase_requests req
      ON req.id = l.purchase_request_id
      AND req.tenant_id = p_tenant_id
      AND req.deleted_at IS NULL
    WHERE l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL
      AND l.id = ANY(p_line_ids)
  );
END;
$$;

ALTER FUNCTION "public"."get_pp_order_lines_by_ids"("p_tenant_id" bigint, "p_line_ids" bigint[]) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_ap_bills_extras_summary"(
    "p_tenant_id" bigint,
    "p_customer_group_id" bigint,
    "p_line_ids" bigint[],
    "p_exclude_ar_bill_id" bigint DEFAULT NULL::bigint
) RETURNS "jsonb"
    LANGUAGE "sql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
  WITH target_ap_bills AS (
    SELECT DISTINCT b.id, b.invoice_no, b.status, b.currency_code, b.meta, b.created_at
    FROM money_kernel.bill_lines bl
    INNER JOIN money_kernel.bills b
      ON b.tenant_id = bl.tenant_id
      AND b.id = bl.bill_id
    WHERE bl.tenant_id = p_tenant_id
      AND bl.source_entity = 'public.pp_order_lines'
      AND bl.source_id = ANY(SELECT x::text FROM unnest(COALESCE(p_line_ids, ARRAY[]::bigint[])) AS x)
      AND b.kind = 'proxy_purchase_ap'
      AND b.status <> 'voided'
  ),
  ap_fees AS (
    SELECT
      bl.bill_id,
      COALESCE(SUM(bl.line_total) FILTER (WHERE bl.meta->>'kind' = 'store_shipping_fee'), 0) AS shipping_fee,
      COALESCE(SUM(bl.line_total) FILTER (WHERE bl.meta->>'kind' = 'store_tax_fee'), 0) AS tax_fee,
      COALESCE(SUM(bl.line_total) FILTER (WHERE bl.meta->>'kind' = 'store_other_fee'), 0) AS other_fee
    FROM money_kernel.bill_lines bl
    INNER JOIN target_ap_bills t ON t.id = bl.bill_id
    WHERE bl.tenant_id = p_tenant_id
    GROUP BY bl.bill_id
  ),
  ap_customers AS (
    SELECT
      bl.bill_id,
      COUNT(DISTINCT l.pp_customer_group_id)::int AS customer_count
    FROM money_kernel.bill_lines bl
    INNER JOIN target_ap_bills t ON t.id = bl.bill_id
    INNER JOIN public.pp_order_lines l
      ON l.tenant_id = bl.tenant_id
      AND l.id::text = bl.source_id
      AND l.deleted_at IS NULL
    WHERE bl.tenant_id = p_tenant_id
      AND bl.source_entity = 'public.pp_order_lines'
    GROUP BY bl.bill_id
  ),
  ar_billed AS (
    SELECT
      (alloc->>'ap_bill_id')::bigint AS ap_bill_id,
      COALESCE(SUM((alloc->>'amount')::numeric) FILTER (WHERE arbl.meta->>'kind' = 'store_shipping_fee'), 0) AS billed_shipping_fee,
      COALESCE(SUM((alloc->>'amount')::numeric) FILTER (WHERE arbl.meta->>'kind' = 'store_tax_fee'), 0) AS billed_tax_fee,
      COALESCE(SUM((alloc->>'amount')::numeric) FILTER (WHERE arbl.meta->>'kind' = 'store_other_fee'), 0) AS billed_other_fee
    FROM money_kernel.bills arb
    INNER JOIN money_kernel.bill_lines arbl
      ON arbl.tenant_id = arb.tenant_id
      AND arbl.bill_id = arb.id
    CROSS JOIN LATERAL jsonb_array_elements(COALESCE(arbl.meta->'ap_bill_allocations', '[]'::jsonb)) AS alloc
    WHERE arb.tenant_id = p_tenant_id
      AND arb.kind = 'proxy_purchase_ar'
      AND arb.status <> 'voided'
      AND (p_exclude_ar_bill_id IS NULL OR arb.id <> p_exclude_ar_bill_id)
      AND (p_customer_group_id IS NULL OR NULLIF(arb.meta->>'pp_customer_group_id', '')::bigint = p_customer_group_id)
      AND arbl.meta->>'kind' IN ('store_shipping_fee', 'store_tax_fee', 'store_other_fee')
      AND NULLIF(alloc->>'ap_bill_id', '') IS NOT NULL
    GROUP BY (alloc->>'ap_bill_id')::bigint
  ),
  target_group_key AS (
    SELECT
      COALESCE(p_customer_group_id, l.pp_customer_group_id)::text
        || '::' || COALESCE(NULLIF(btrim(public._pp_order_line_url_host(l.url)), ''), 'unknown')
        || '::' || COALESCE(NULLIF(btrim(l.origin_order_number), ''), 'NO_ORDER') AS group_key
    FROM public.pp_order_lines l
    WHERE l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL
      AND l.id = ANY(COALESCE(p_line_ids, ARRAY[]::bigint[]))
    ORDER BY l.id ASC
    LIMIT 1
  ),
  group_ar_count AS (
    SELECT COUNT(*)::int AS cnt
    FROM money_kernel.bills arb
    CROSS JOIN target_group_key gk
    WHERE arb.tenant_id = p_tenant_id
      AND arb.kind = 'proxy_purchase_ar'
      AND arb.status <> 'voided'
      AND (p_exclude_ar_bill_id IS NULL OR arb.id <> p_exclude_ar_bill_id)
      AND arb.meta->>'pp_ar_bill_group_key' = gk.group_key
  )
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'ap_bill_id', t.id,
        'invoice_no', t.invoice_no,
        'status', t.status,
        'currency_code', t.currency_code,
        'store_host', t.meta->>'pp_store_host',
        'customer_count', COALESCE(c.customer_count, 1),
        'existing_group_ar_bill_count', COALESCE((SELECT cnt FROM group_ar_count), 0),
        'shipping_fee', COALESCE(f.shipping_fee, 0),
        'tax_fee', COALESCE(f.tax_fee, 0),
        'other_fee', COALESCE(f.other_fee, 0),
        'billed_shipping_fee', COALESCE(b.billed_shipping_fee, 0),
        'billed_tax_fee', COALESCE(b.billed_tax_fee, 0),
        'billed_other_fee', COALESCE(b.billed_other_fee, 0),
        'remaining_shipping_fee', GREATEST(0, COALESCE(f.shipping_fee, 0) - COALESCE(b.billed_shipping_fee, 0)),
        'remaining_tax_fee', GREATEST(0, COALESCE(f.tax_fee, 0) - COALESCE(b.billed_tax_fee, 0)),
        'remaining_other_fee', GREATEST(0, COALESCE(f.other_fee, 0) - COALESCE(b.billed_other_fee, 0))
      )
      ORDER BY t.created_at ASC, t.id ASC
    ),
    '[]'::jsonb
  )
  FROM target_ap_bills t
  LEFT JOIN ap_fees f ON f.bill_id = t.id
  LEFT JOIN ap_customers c ON c.bill_id = t.id
  LEFT JOIN ar_billed b ON b.ap_bill_id = t.id;
$$;

ALTER FUNCTION "public"."_pp_ap_bills_extras_summary"(bigint, bigint, bigint[], bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."get_pp_ar_ap_extras_summary"(
    "p_tenant_id" bigint,
    "p_customer_group_id" bigint,
    "p_line_ids" bigint[],
    "p_exclude_ar_bill_id" bigint DEFAULT NULL::bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  RETURN public._pp_ap_bills_extras_summary(
    p_tenant_id,
    p_customer_group_id,
    p_line_ids,
    p_exclude_ar_bill_id
  );
END;
$$;

ALTER FUNCTION "public"."get_pp_ar_ap_extras_summary"(bigint, bigint, bigint[], bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."create_pp_ap_bill_from_lines"(
    "p_tenant_id" bigint,
    "p_line_ids" bigint[],
    "p_currency_code" "text",
    "p_note" "text" DEFAULT NULL::"text",
    "p_quantities" jsonb DEFAULT NULL::jsonb,
    "p_web_purchase_prices" jsonb DEFAULT NULL::jsonb,
    "p_shipping_fee" numeric DEFAULT 0,
    "p_tax_fee" numeric DEFAULT 0,
    "p_other_fee" numeric DEFAULT 0,
    "p_request_nonce" uuid DEFAULT NULL::uuid
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_line               public.pp_order_lines%ROWTYPE;
  v_batch              public.pp_purchase_batches%ROWTYPE;
  v_supplier_id        bigint;
  v_url_host           text;
  v_origin_order       text;
  v_from_profile       bigint;
  v_to_profile         bigint;
  v_requested_currency text;
  v_line_currency      text;
  v_curr               text;
  v_currency           text;
  v_lines_json         jsonb := '[]'::jsonb;
  v_avail              numeric;
  v_qty                numeric;
  v_web_price     numeric;
  v_price         numeric;
  v_shipping_fee  numeric;
  v_tax_fee       numeric;
  v_other_fee     numeric;
  v_line_total    numeric;
  v_desc          text;
  v_note          text;
  v_payload       jsonb;
  v_result        jsonb;
  v_bill_id       bigint;
  v_idem          text;
  v_seen          int := 0;
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  IF p_line_ids IS NULL OR cardinality(p_line_ids) = 0 THEN
    RAISE EXCEPTION 'invalid_arguments: at least one line id required';
  END IF;

  v_shipping_fee := COALESCE(p_shipping_fee, 0);
  IF v_shipping_fee < 0 THEN
    RAISE EXCEPTION 'invalid_arguments: shipping fee cannot be negative';
  END IF;

  v_tax_fee := COALESCE(p_tax_fee, 0);
  IF v_tax_fee < 0 THEN
    RAISE EXCEPTION 'invalid_arguments: tax fee cannot be negative';
  END IF;

  v_other_fee := COALESCE(p_other_fee, 0);
  IF v_other_fee < 0 THEN
    RAISE EXCEPTION 'invalid_arguments: other fee cannot be negative';
  END IF;

  v_requested_currency := NULLIF(upper(btrim(COALESCE(p_currency_code, ''))), '');
  v_line_currency := NULL;

  v_supplier_id := NULL;
  v_url_host := NULL;

  FOR v_line IN
    SELECT l.*
    FROM public.pp_order_lines l
    WHERE l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL
      AND l.id = ANY(p_line_ids)
    ORDER BY l.id
    FOR UPDATE
  LOOP
    v_seen := v_seen + 1;

    IF v_line.pp_supplier_group_id IS NULL THEN
      RAISE EXCEPTION 'invalid_state: line % has no supplier group', v_line.id;
    END IF;

    IF v_supplier_id IS NULL THEN
      v_supplier_id := v_line.pp_supplier_group_id;
    ELSIF v_supplier_id IS DISTINCT FROM v_line.pp_supplier_group_id THEN
      RAISE EXCEPTION 'invalid_arguments: all lines must share the same supplier group';
    END IF;

    IF v_url_host IS NULL THEN
      v_url_host := public._pp_order_line_url_host(v_line.url);
    ELSIF v_url_host IS DISTINCT FROM public._pp_order_line_url_host(v_line.url) THEN
      RAISE EXCEPTION 'invalid_arguments: all lines must share the same store URL host';
    END IF;

    v_origin_order := NULLIF(btrim(COALESCE(v_line.origin_order_number, '')), '');
    SELECT * INTO v_batch
    FROM public.pp_purchase_batches b
    WHERE b.tenant_id = p_tenant_id
      AND b.order_line_id = v_line.id
      AND b.deleted_at IS NULL
      AND (v_origin_order IS NULL OR b.origin_order_number = v_origin_order)
    ORDER BY b.id DESC
    LIMIT 1;
    v_origin_order := COALESCE(
      v_origin_order,
      NULLIF(btrim(COALESCE(v_batch.origin_order_number, '')), '')
    );

    v_curr := NULLIF(
      upper(btrim(COALESCE(NULLIF(btrim(COALESCE(v_batch.currency_code, '')), ''), NULLIF(btrim(COALESCE(v_line.currency_code, '')), ''), ''))),
      ''
    );
    IF v_curr IS NULL THEN
      RAISE EXCEPTION 'invalid_state: line % has no currency_code', v_line.id;
    END IF;
    IF v_line_currency IS NULL THEN
      v_line_currency := v_curr;
    ELSIF v_line_currency IS DISTINCT FROM v_curr THEN
      RAISE EXCEPTION 'invalid_arguments: all lines must share the same currency_code';
    END IF;

    v_avail := public._pp_order_line_ap_billable_qty(p_tenant_id, v_line.id);
    IF v_avail IS NULL OR v_avail <= 0 THEN
      RAISE EXCEPTION 'invalid_state: line % has no remaining billable quantity', v_line.id;
    END IF;

    v_qty := COALESCE(
      NULLIF((p_quantities->>v_line.id::text)::numeric, NULL),
      v_avail
    );
    IF v_qty IS NULL OR v_qty <= 0 THEN
      RAISE EXCEPTION 'invalid_state: line % has no remaining billable quantity', v_line.id;
    END IF;
    IF v_qty > v_avail THEN
      RAISE EXCEPTION 'invalid_state: requested qty (%) exceeds ap_billable_qty (%) for line %',
        v_qty, v_avail, v_line.id;
    END IF;

    v_web_price := NULLIF((p_web_purchase_prices->>v_line.id::text)::numeric, NULL);
    IF v_web_price IS NOT NULL AND v_web_price < 0 THEN
      RAISE EXCEPTION 'invalid_arguments: web_purchase_price cannot be negative for line %', v_line.id;
    END IF;

    v_price := COALESCE(v_web_price, v_batch.web_purchase_price);
    IF v_price IS NULL OR v_price <= 0 THEN
      RAISE EXCEPTION 'invalid_state: line % has no checkout web_purchase_price on a purchase batch', v_line.id;
    END IF;

    v_line_total := round(v_qty * v_price, 2);
    v_desc := COALESCE(
      NULLIF(btrim(v_line.product_name), ''),
      NULLIF(btrim(v_line.description), ''),
      NULLIF(btrim(v_line.url), ''),
      'Proxy purchase line'
    );

    v_lines_json := v_lines_json || jsonb_build_array(
      jsonb_build_object(
        'item_kind', 'charge',
        'description', v_desc,
        'quantity', v_qty,
        'unit_price', v_price,
        'line_total', v_line_total,
        'source_entity', CASE WHEN v_batch.id IS NOT NULL THEN 'public.pp_purchase_batches' ELSE 'public.pp_order_lines' END,
        'source_id', COALESCE(v_batch.id, v_line.id)::text,
        'meta', jsonb_build_object(
          'pp_order_line_id', v_line.id,
          'pp_purchase_batch_id', v_batch.id,
          'origin_order_number', v_origin_order,
          'url', v_line.url
        )
      )
    );
  END LOOP;

  IF v_seen <> cardinality(p_line_ids) THEN
    RAISE EXCEPTION 'invalid_arguments: one or more line ids not found';
  END IF;

  IF v_requested_currency IS NOT NULL AND v_requested_currency IS DISTINCT FROM v_line_currency THEN
    RAISE EXCEPTION 'invalid_arguments: bill currency % does not match order line currency %',
      v_requested_currency, v_line_currency;
  END IF;

  v_currency := v_line_currency;
  IF NOT EXISTS (SELECT 1 FROM public.global_currencies c WHERE c.code = v_currency) THEN
    RAISE EXCEPTION 'invalid_arguments: currency % not in global_currencies', v_currency;
  END IF;

  v_lines_json := v_lines_json || public._pp_ap_store_extra_lines_json(
    v_shipping_fee,
    v_tax_fee,
    v_other_fee,
    v_url_host
  );

  SELECT g.profile_id INTO v_to_profile
  FROM public.pp_people_group g
  WHERE g.id = v_supplier_id
    AND g.tenant_id = p_tenant_id
    AND g.deleted_at IS NULL
    AND g.type = 'supplier';

  IF v_to_profile IS NULL THEN
    RAISE EXCEPTION 'invalid_state: supplier group % has no profile', v_supplier_id;
  END IF;

  v_from_profile := public._shipment_cost_ap_ensure_public_from_profile(p_tenant_id);
  IF v_from_profile IS NULL THEN
    RAISE EXCEPTION 'invalid_state: tenant self profile missing';
  END IF;

  v_note := COALESCE(
    NULLIF(btrim(p_note), ''),
    NULLIF(btrim(v_url_host), '')
  )::text;

  v_idem := 'pp-ap-lines-' || p_tenant_id::text || '-'
    || COALESCE(p_request_nonce, gen_random_uuid())::text;

  v_payload := jsonb_build_object(
    'tenant_id', p_tenant_id,
    'kind', 'proxy_purchase_ap',
    'currency_code', v_currency,
    'from_profile_id', v_from_profile,
    'to_profile_id', v_to_profile,
    'counterparty_profile_id', v_to_profile,
    'source_type', 'proxy_purchase',
    'note', v_note,
    'idempotency_key', v_idem,
    'meta', jsonb_build_object(
      'pp_supplier_group_id', v_supplier_id,
      'pp_store_host', v_url_host,
      'pp_origin_order_number', v_origin_order
    ),
    'lines', v_lines_json
  );

  v_result := public.rpc_create_bill(v_payload);
  v_bill_id := NULLIF(v_result->>'bill_id', '')::bigint;

  IF v_bill_id IS NULL THEN
    RAISE EXCEPTION 'create_bill_failed: missing bill_id';
  END IF;

  UPDATE public.pp_order_lines l
  SET placed_qty = COALESCE(
        l.placed_qty,
        NULLIF((p_quantities->>l.id::text)::numeric, NULL),
        l.needed_qty
      ),
      bill_id = v_bill_id,
      updated_at = now()
  WHERE l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
    AND l.id = ANY(p_line_ids);

  RETURN v_result || jsonb_build_object(
    'currency_code', v_currency,
    'line_ids', to_jsonb(p_line_ids),
    'pp_supplier_group_id', v_supplier_id,
    'store_host', v_url_host,
    'origin_order_number', v_origin_order
  );
END;
$$;

ALTER FUNCTION "public"."create_pp_ap_bill_from_lines"(
  "p_tenant_id" bigint,
  "p_line_ids" bigint[],
  "p_currency_code" "text",
  "p_note" "text",
  "p_quantities" jsonb,
  "p_web_purchase_prices" jsonb,
  "p_shipping_fee" numeric,
  "p_tax_fee" numeric,
  "p_other_fee" numeric,
  "p_request_nonce" uuid
) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_ap_store_extra_lines_json"(
    "p_shipping_fee" numeric,
    "p_tax_fee" numeric,
    "p_other_fee" numeric,
    "p_store_host" "text"
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    IMMUTABLE
    AS $$
DECLARE
  v_out jsonb := '[]'::jsonb;
  v_items jsonb;
  v_item jsonb;
BEGIN
  v_items := jsonb_build_array(
    jsonb_build_object('amount', COALESCE(p_shipping_fee, 0), 'desc', 'Store shipping fee', 'kind', 'store_shipping_fee'),
    jsonb_build_object('amount', COALESCE(p_tax_fee, 0), 'desc', 'Store tax / VAT', 'kind', 'store_tax_fee'),
    jsonb_build_object('amount', COALESCE(p_other_fee, 0), 'desc', 'Store other fee', 'kind', 'store_other_fee')
  );

  FOR v_item IN SELECT * FROM jsonb_array_elements(v_items)
  LOOP
    IF (v_item->>'amount')::numeric > 0 THEN
      v_out := v_out || jsonb_build_array(
        jsonb_build_object(
          'item_kind', 'charge',
          'description', v_item->>'desc',
          'quantity', 1,
          'unit_price', round((v_item->>'amount')::numeric, 2),
          'line_total', round((v_item->>'amount')::numeric, 2),
          'meta', jsonb_build_object(
            'kind', v_item->>'kind',
            'pp_store_host', p_store_host
          )
        )
      );
    END IF;
  END LOOP;

  RETURN v_out;
END;
$$;

ALTER FUNCTION "public"."_pp_ap_store_extra_lines_json"(numeric, numeric, numeric, text) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_ar_store_extra_lines_json"(
    "p_shipping_fee" numeric,
    "p_tax_fee" numeric,
    "p_other_fee" numeric,
    "p_txn_ccy" "text",
    "p_profit_pct" numeric,
    "p_apply_profit_on_fees" boolean,
    "p_books_exchange_rate" numeric,
    "p_ap_fee_allocations" jsonb DEFAULT NULL::jsonb
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    IMMUTABLE
    AS $$
DECLARE
  v_out jsonb := '[]'::jsonb;
  v_items jsonb;
  v_item jsonb;
  v_src_amt numeric;
  v_eff_profit numeric;
  v_billed_src numeric;
  v_unit_bdt numeric;
  v_line_total numeric;
  v_alloc_key text;
  v_allocs jsonb;
BEGIN
  v_eff_profit := CASE WHEN COALESCE(p_apply_profit_on_fees, false) THEN COALESCE(p_profit_pct, 0) ELSE 0 END;

  v_items := jsonb_build_array(
    jsonb_build_object('amount', COALESCE(p_shipping_fee, 0), 'desc', 'Store shipping fee', 'kind', 'store_shipping_fee', 'alloc_key', 'shipping_fee'),
    jsonb_build_object('amount', COALESCE(p_tax_fee, 0), 'desc', 'Store tax / VAT', 'kind', 'store_tax_fee', 'alloc_key', 'tax_fee'),
    jsonb_build_object('amount', COALESCE(p_other_fee, 0), 'desc', 'Store other fee', 'kind', 'store_other_fee', 'alloc_key', 'other_fee')
  );

  FOR v_item IN SELECT * FROM jsonb_array_elements(v_items)
  LOOP
    v_src_amt := (v_item->>'amount')::numeric;
    IF v_src_amt > 0 THEN
      v_billed_src := round(v_src_amt * (1 + v_eff_profit / 100), 4);
      v_unit_bdt := round(v_billed_src * p_books_exchange_rate, 4);
      v_line_total := round(v_unit_bdt, 0);
      v_alloc_key := v_item->>'alloc_key';

      SELECT COALESCE(
        jsonb_agg(
          jsonb_build_object(
            'ap_bill_id', (a->>'ap_bill_id')::bigint,
            'amount', round((a->>v_alloc_key)::numeric, 4)
          )
        ),
        '[]'::jsonb
      )
      INTO v_allocs
      FROM jsonb_array_elements(COALESCE(p_ap_fee_allocations, '[]'::jsonb)) AS a
      WHERE NULLIF(a->>'ap_bill_id', '') IS NOT NULL
        AND COALESCE((a->>v_alloc_key)::numeric, 0) > 0;

      v_out := v_out || jsonb_build_array(
        jsonb_build_object(
          'item_kind', 'charge',
          'description', v_item->>'desc',
          'quantity', 1,
          'unit_price', v_unit_bdt,
          'line_total', v_line_total,
          'meta', jsonb_build_object(
            'kind', v_item->>'kind',
            'source_currency', p_txn_ccy,
            'source_amount', round(v_src_amt, 4),
            'apply_profit_pct', COALESCE(p_apply_profit_on_fees, false),
            'profit_pct', v_eff_profit,
            'books_exchange_rate', p_books_exchange_rate,
            'ap_bill_allocations', COALESCE(v_allocs, '[]'::jsonb)
          )
        )
      );
    END IF;
  END LOOP;

  RETURN v_out;
END;
$$;

ALTER FUNCTION "public"."_pp_ar_store_extra_lines_json"(numeric, numeric, numeric, text, numeric, boolean, numeric, jsonb) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."create_pp_ar_bill_from_lines"(
    "p_tenant_id" bigint,
    "p_line_ids" bigint[],
    "p_profit_pct" numeric,
    "p_books_exchange_rate" numeric,
    "p_note" "text" DEFAULT NULL::"text",
    "p_quantities" jsonb DEFAULT NULL::jsonb,
    "p_shipping_fee" numeric DEFAULT 0,
    "p_tax_fee" numeric DEFAULT 0,
    "p_other_fee" numeric DEFAULT 0,
    "p_apply_profit_on_fees" boolean DEFAULT false,
    "p_ap_fee_allocations" jsonb DEFAULT NULL::jsonb,
    "p_request_nonce" uuid DEFAULT NULL::uuid
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_line            public.pp_order_lines%ROWTYPE;
  v_sl              record;
  v_customer_id     bigint;
  v_txn_ccy         text;
  v_from_profile    bigint;
  v_to_profile      bigint;
  v_customer_prof   bigint;
  v_profit          numeric;
  v_rate            numeric;
  v_shipping_fee    numeric;
  v_tax_fee         numeric;
  v_other_fee       numeric;
  v_lines_json      jsonb := '[]'::jsonb;
  v_avail           numeric;
  v_qty             numeric;
  v_rem             numeric;
  v_take_qty        numeric;
  v_source_price    numeric;
  v_billed_src      numeric;
  v_unit_bdt        numeric;
  v_line_total      numeric;
  v_desc            text;
  v_note            text;
  v_payload         jsonb;
  v_result          jsonb;
  v_bill_id         bigint;
  v_idem            text;
  v_seen            int := 0;
  v_store_host      text;
  v_line_host       text;
  v_order_no        text;
  v_line_order_no   text;
  v_group_key       text;
  v_has_charges     boolean;
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  IF p_line_ids IS NULL OR cardinality(p_line_ids) = 0 THEN
    RAISE EXCEPTION 'invalid_arguments: at least one line id required';
  END IF;

  v_shipping_fee := COALESCE(p_shipping_fee, 0);
  IF v_shipping_fee < 0 THEN
    RAISE EXCEPTION 'invalid_arguments: shipping fee cannot be negative';
  END IF;

  v_tax_fee := COALESCE(p_tax_fee, 0);
  IF v_tax_fee < 0 THEN
    RAISE EXCEPTION 'invalid_arguments: tax fee cannot be negative';
  END IF;

  v_other_fee := COALESCE(p_other_fee, 0);
  IF v_other_fee < 0 THEN
    RAISE EXCEPTION 'invalid_arguments: other fee cannot be negative';
  END IF;

  v_profit := p_profit_pct;
  IF v_profit < 0 OR v_profit > 1000 THEN
    RAISE EXCEPTION 'invalid_arguments: profit_pct out of range';
  END IF;

  v_rate := p_books_exchange_rate;
  IF v_rate IS NOT NULL AND v_rate <= 0 THEN
    RAISE EXCEPTION 'invalid_arguments: books_exchange_rate must be positive';
  END IF;

  v_customer_id := NULL;
  v_txn_ccy := NULL;
  v_store_host := NULL;
  v_order_no := NULL;

  FOR v_line IN
    SELECT l.*
    FROM public.pp_order_lines l
    WHERE l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL
      AND l.id = ANY(p_line_ids)
    ORDER BY l.id
    FOR UPDATE
  LOOP
    v_seen := v_seen + 1;

    v_avail := public._pp_order_line_ar_billable_qty(p_tenant_id, v_line.id);
    IF v_avail <= 0 THEN
      RAISE EXCEPTION 'invalid_state: line % has no local warehouse quantity available to bill', v_line.id;
    END IF;

    IF v_customer_id IS NULL THEN
      v_customer_id := v_line.pp_customer_group_id;
      IF v_profit IS NULL THEN
        SELECT COALESCE(g.profit_rate, 0) INTO v_profit
        FROM public.pp_people_group g
        WHERE g.id = v_customer_id AND g.tenant_id = p_tenant_id AND g.deleted_at IS NULL;
        v_profit := COALESCE(v_profit, 0);
      END IF;
    ELSIF v_customer_id IS DISTINCT FROM v_line.pp_customer_group_id THEN
      RAISE EXCEPTION 'invalid_arguments: all lines must share the same customer group';
    END IF;

    v_line_host := COALESCE(NULLIF(btrim(public._pp_order_line_url_host(v_line.url)), ''), 'unknown');
    v_line_order_no := COALESCE(NULLIF(btrim(v_line.origin_order_number), ''), 'NO_ORDER');

    IF v_store_host IS NULL THEN
      v_store_host := v_line_host;
    ELSIF v_store_host IS DISTINCT FROM v_line_host THEN
      RAISE EXCEPTION 'invalid_arguments: all lines must share the same store';
    END IF;

    IF v_order_no IS NULL THEN
      v_order_no := v_line_order_no;
    ELSIF v_order_no IS DISTINCT FROM v_line_order_no THEN
      RAISE EXCEPTION 'invalid_arguments: all lines must share the same store order number';
    END IF;

    IF v_line.currency_code IS NULL OR btrim(v_line.currency_code) = '' THEN
      RAISE EXCEPTION 'invalid_state: line % has no currency_code', v_line.id;
    END IF;

    IF v_txn_ccy IS NULL THEN
      v_txn_ccy := upper(btrim(v_line.currency_code));
    ELSIF v_txn_ccy IS DISTINCT FROM upper(btrim(v_line.currency_code)) THEN
      RAISE EXCEPTION 'invalid_arguments: all lines must share the same currency';
    END IF;

    v_qty := COALESCE(
      NULLIF((p_quantities->>v_line.id::text)::numeric, NULL),
      v_avail
    );
    IF v_qty IS NULL OR v_qty <= 0 THEN
      RAISE EXCEPTION 'invalid_state: line % has no remaining billable quantity', v_line.id;
    END IF;
    IF v_qty > v_avail THEN
      RAISE EXCEPTION 'invalid_state: requested qty (%) exceeds ar_billable_qty (%) for line %',
        v_qty, v_avail, v_line.id;
    END IF;

    v_source_price := coalesce(v_line.unit_price, 0);
    IF v_source_price <= 0 THEN
      RAISE EXCEPTION 'invalid_state: line % has no unit price', v_line.id;
    END IF;

    IF upper(v_txn_ccy) = 'BDT' THEN
      v_rate := 1;
    ELSIF v_rate IS NULL OR v_rate <= 0 THEN
      RAISE EXCEPTION 'invalid_arguments: books_exchange_rate is required and must be positive for % lines', v_txn_ccy;
    END IF;

    v_billed_src := round(v_source_price * (1 + v_profit / 100), 4);
    v_unit_bdt := round(v_billed_src * v_rate, 4);

    v_desc := coalesce(
      nullif(btrim(v_line.product_name), ''),
      nullif(btrim(v_line.description), ''),
      nullif(btrim(v_line.url), ''),
      'Proxy purchase line'
    );

    v_rem := v_qty;
    FOR v_sl IN
      SELECT x.shipment_line_id, x.shipment_id, x.sl_avail
      FROM (
        SELECT
          sl.id AS shipment_line_id,
          sl.shipment_id,
          s.created_at,
          GREATEST(
            0,
            CASE
              WHEN s.status IN ('local_warehouse') THEN
                GREATEST(sl.local_received_qty, sl.cargo_received_qty, sl.qty)
                  - sl.local_lost_qty - sl.local_damaged_qty
              ELSE sl.local_received_qty - sl.local_lost_qty
            END
            - public._pp_shipment_line_ar_billed_qty(p_tenant_id, sl.id)
          ) AS sl_avail
        FROM public.pp_shipment_line sl
        INNER JOIN public.pp_shipment s
          ON s.id = sl.shipment_id
          AND s.tenant_id = p_tenant_id
          AND s.deleted_at IS NULL
          AND s.status <> 'cancelled'
        WHERE sl.tenant_id = p_tenant_id
          AND sl.order_line_id = v_line.id
          AND sl.deleted_at IS NULL
      ) x
      WHERE x.sl_avail > 0
      ORDER BY x.created_at ASC, x.shipment_line_id ASC
    LOOP
      EXIT WHEN v_rem <= 0;
      v_take_qty := LEAST(v_rem, v_sl.sl_avail);
      v_line_total := round(v_unit_bdt * v_take_qty, 0);

      v_lines_json := v_lines_json || jsonb_build_array(
        jsonb_build_object(
          'item_kind', 'charge',
          'description', v_desc,
          'quantity', v_take_qty,
          'unit_price', v_unit_bdt,
          'line_total', v_line_total,
          'source_entity', 'public.pp_shipment_line',
          'source_id', v_sl.shipment_line_id::text,
          'meta', jsonb_build_object(
            'pp_order_line_id', v_line.id,
            'pp_shipment_line_id', v_sl.shipment_line_id,
            'pp_shipment_id', v_sl.shipment_id,
            'url', v_line.url,
            'source_unit_price', v_source_price,
            'source_currency', v_txn_ccy,
            'billed_unit_source', v_billed_src,
            'profit_pct', v_profit,
            'books_exchange_rate', v_rate
          )
        )
      );

      v_rem := v_rem - v_take_qty;
    END LOOP;

    IF v_rem > 0 THEN
      v_line_total := round(v_unit_bdt * v_rem, 0);
      v_lines_json := v_lines_json || jsonb_build_array(
        jsonb_build_object(
          'item_kind', 'charge',
          'description', v_desc,
          'quantity', v_rem,
          'unit_price', v_unit_bdt,
          'line_total', v_line_total,
          'source_entity', 'public.pp_order_lines',
          'source_id', v_line.id::text,
          'meta', jsonb_build_object(
            'pp_order_line_id', v_line.id,
            'url', v_line.url,
            'source_unit_price', v_source_price,
            'source_currency', v_txn_ccy,
            'billed_unit_source', v_billed_src,
            'profit_pct', v_profit,
            'books_exchange_rate', v_rate
          )
        )
      );
    END IF;
  END LOOP;

  IF v_seen <> cardinality(p_line_ids) THEN
    RAISE EXCEPTION 'invalid_arguments: one or more line ids not found';
  END IF;

  IF upper(v_txn_ccy) = 'BDT' AND v_rate <> 1 THEN
    v_rate := 1;
  END IF;

  v_lines_json := v_lines_json || public._pp_ar_store_extra_lines_json(
    v_shipping_fee,
    v_tax_fee,
    v_other_fee,
    v_txn_ccy,
    v_profit,
    p_apply_profit_on_fees,
    v_rate,
    p_ap_fee_allocations
  );

  SELECT g.profile_id INTO v_from_profile
  FROM public.pp_people_group g
  WHERE g.id = v_customer_id
    AND g.tenant_id = p_tenant_id
    AND g.deleted_at IS NULL
    AND g.type = 'customer';

  IF v_from_profile IS NULL THEN
    RAISE EXCEPTION 'invalid_state: customer group % has no profile', v_customer_id;
  END IF;

  v_to_profile := public._kernel_tenant_mirror_profile_id(p_tenant_id);
  IF v_to_profile IS NULL THEN
    RAISE EXCEPTION 'invalid_state: tenant self profile missing';
  END IF;

  v_customer_prof := v_from_profile;

  v_note := nullif(btrim(coalesce(p_note, '')), '');
  v_group_key := v_customer_id::text || '::' || COALESCE(v_store_host, 'unknown') || '::' || COALESCE(v_order_no, 'NO_ORDER');
  v_has_charges := (v_shipping_fee > 0 OR v_tax_fee > 0 OR v_other_fee > 0);

  v_idem := 'pp-ar-lines-' || p_tenant_id::text || '-'
    || COALESCE(p_request_nonce, gen_random_uuid())::text;

  v_payload := jsonb_build_object(
    'tenant_id', p_tenant_id,
    'kind', 'proxy_purchase_ar',
    'currency_code', 'BDT',
    'from_profile_id', v_from_profile,
    'to_profile_id', v_to_profile,
    'counterparty_profile_id', v_customer_prof,
    'source_type', 'proxy_purchase',
    'note', v_note,
    'idempotency_key', v_idem,
    'meta', jsonb_build_object(
      'profit_pct', v_profit,
      'books_exchange_rate', v_rate,
      'txn_currency_code', v_txn_ccy,
      'pp_customer_group_id', v_customer_id,
      'apply_profit_on_fees', COALESCE(p_apply_profit_on_fees, false),
      'pp_store_host', v_store_host,
      'pp_origin_order_number', v_order_no,
      'pp_ar_bill_group_key', v_group_key,
      'pp_is_group_charges_bill', v_has_charges
    ),
    'lines', v_lines_json
  );

  v_result := public.rpc_create_bill(v_payload);
  v_bill_id := nullif(v_result->>'bill_id', '')::bigint;

  IF v_bill_id IS NULL THEN
    RAISE EXCEPTION 'create_bill_failed: missing bill_id';
  END IF;

  RETURN v_result || jsonb_build_object(
    'line_ids', to_jsonb(p_line_ids),
    'pp_customer_group_id', v_customer_id,
    'profit_pct', v_profit,
    'books_exchange_rate', v_rate,
    'txn_currency_code', v_txn_ccy
  );
END;
$$;

ALTER FUNCTION "public"."create_pp_ar_bill_from_lines"(
  "p_tenant_id" bigint,
  "p_line_ids" bigint[],
  "p_profit_pct" numeric,
  "p_books_exchange_rate" numeric,
  "p_note" text,
  "p_quantities" jsonb,
  "p_shipping_fee" numeric,
  "p_tax_fee" numeric,
  "p_other_fee" numeric,
  "p_apply_profit_on_fees" boolean,
  "p_ap_fee_allocations" jsonb,
  "p_request_nonce" uuid
) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."create_pp_cargo_bill_from_shipment"(
    "p_tenant_id" bigint,
    "p_shipment_id" bigint,
    "p_amount" numeric,
    "p_currency_code" "text",
    "p_note" "text" DEFAULT NULL::"text",
    "p_invoice_date" date DEFAULT NULL::date,
    "p_cargo_invoice_no" "text" DEFAULT NULL::"text"
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_ship            public.pp_shipment%ROWTYPE;
  v_cargo_group_id  bigint;
  v_to_profile      bigint;
  v_from_profile    bigint;
  v_currency        text;
  v_amount          numeric;
  v_payload         jsonb;
  v_result          jsonb;
  v_bill_id         bigint;
  v_idem            text;
  v_note            text;
  v_cargo_inv_no    text;
  v_meta            jsonb;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  v_amount := coalesce(p_amount, 0);
  IF v_amount <= 0 THEN
    RAISE EXCEPTION 'invalid_arguments: amount must be positive';
  END IF;

  v_currency := upper(btrim(coalesce(p_currency_code, 'GBP')));
  IF NOT EXISTS (SELECT 1 FROM public.global_currencies c WHERE c.code = v_currency) THEN
    RAISE EXCEPTION 'invalid_arguments: currency % not in global_currencies', v_currency;
  END IF;

  SELECT * INTO v_ship
  FROM public.pp_shipment s
  WHERE s.id = p_shipment_id
    AND s.tenant_id = p_tenant_id
    AND s.deleted_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Shipment not found' USING ERRCODE = 'P0002';
  END IF;

  IF v_ship.cargo_bill_id IS NOT NULL THEN
    RAISE EXCEPTION 'invalid_state: shipment % already has cargo bill %', p_shipment_id, v_ship.cargo_bill_id;
  END IF;

  v_cargo_group_id := v_ship.pp_cargo_group_id;
  IF v_cargo_group_id IS NULL THEN
    RAISE EXCEPTION 'invalid_state: shipment has no cargo group';
  END IF;

  SELECT g.profile_id INTO v_to_profile
  FROM public.pp_people_group g
  WHERE g.id = v_cargo_group_id
    AND g.tenant_id = p_tenant_id
    AND g.type = 'cargo'
    AND g.deleted_at IS NULL;

  IF v_to_profile IS NULL THEN
    RAISE EXCEPTION 'invalid_state: cargo group % has no profile', v_cargo_group_id;
  END IF;

  v_from_profile := public._shipment_cost_ap_ensure_public_from_profile(p_tenant_id);
  IF v_from_profile IS NULL THEN
    RAISE EXCEPTION 'invalid_state: tenant self profile missing';
  END IF;

  v_note := nullif(btrim(coalesce(p_note, '')), '');
  v_cargo_inv_no := nullif(btrim(coalesce(p_cargo_invoice_no, '')), '');
  v_idem := 'pp-cargo-ship-' || p_tenant_id::text || '-' || p_shipment_id::text;

  v_meta := jsonb_build_object(
    'pp_shipment_id', p_shipment_id,
    'shipment_code', v_ship.shipment_code,
    'pp_cargo_group_id', v_cargo_group_id
  );
  IF v_cargo_inv_no IS NOT NULL THEN
    v_meta := v_meta || jsonb_build_object('cargo_invoice_no', v_cargo_inv_no);
  END IF;

  v_payload := jsonb_build_object(
    'tenant_id', p_tenant_id,
    'kind', 'proxy_purchase_cargo',
    'currency_code', v_currency,
    'invoice_date', p_invoice_date,
    'from_profile_id', v_from_profile,
    'to_profile_id', v_to_profile,
    'counterparty_profile_id', v_to_profile,
    'source_type', 'proxy_purchase',
    'note', v_note,
    'idempotency_key', v_idem,
    'meta', v_meta,
    'lines', jsonb_build_array(
      jsonb_build_object(
        'item_kind', 'charge',
        'description', coalesce(v_ship.name, v_ship.shipment_code, 'Cargo'),
        'quantity', 1,
        'unit_price', round(v_amount, 2),
        'line_total', round(v_amount, 2),
        'source_entity', 'public.pp_shipment',
        'source_id', p_shipment_id::text,
        'meta', jsonb_build_object('pp_shipment_id', p_shipment_id)
      )
    )
  );

  v_result := public.rpc_create_bill(v_payload);
  v_bill_id := nullif(v_result->>'bill_id', '')::bigint;

  IF v_bill_id IS NULL THEN
    RAISE EXCEPTION 'create_bill_failed: missing bill_id';
  END IF;

  UPDATE public.pp_shipment s
  SET cargo_bill_id = v_bill_id,
      updated_at = now()
  WHERE s.id = p_shipment_id
    AND s.tenant_id = p_tenant_id;

  RETURN v_result || jsonb_build_object(
    'pp_shipment_id', p_shipment_id,
    'pp_cargo_group_id', v_cargo_group_id
  );
END;
$$;

ALTER FUNCTION "public"."create_pp_cargo_bill_from_shipment"(
  bigint, bigint, numeric, text, text, date, text
) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."update_pp_cargo_bill_draft"(
    "p_tenant_id" bigint,
    "p_shipment_id" bigint,
    "p_amount" numeric,
    "p_currency_code" "text",
    "p_note" "text" DEFAULT NULL::"text",
    "p_invoice_date" date DEFAULT NULL::date,
    "p_cargo_invoice_no" "text" DEFAULT NULL::"text"
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_ship         public.pp_shipment%ROWTYPE;
  v_bill         money_kernel.bills%ROWTYPE;
  v_amount       numeric;
  v_currency     text;
  v_note         text;
  v_cargo_inv_no text;
  v_payload      jsonb;
  v_result       jsonb;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  v_amount := coalesce(p_amount, 0);
  IF v_amount <= 0 THEN
    RAISE EXCEPTION 'invalid_arguments: amount must be positive';
  END IF;

  v_currency := upper(btrim(coalesce(p_currency_code, 'GBP')));
  IF NOT EXISTS (SELECT 1 FROM public.global_currencies c WHERE c.code = v_currency) THEN
    RAISE EXCEPTION 'invalid_arguments: currency % not in global_currencies', v_currency;
  END IF;

  SELECT * INTO v_ship
  FROM public.pp_shipment s
  WHERE s.id = p_shipment_id
    AND s.tenant_id = p_tenant_id
    AND s.deleted_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Shipment not found' USING ERRCODE = 'P0002';
  END IF;

  IF v_ship.cargo_bill_id IS NULL THEN
    RAISE EXCEPTION 'invalid_state: shipment has no cargo bill';
  END IF;

  SELECT * INTO v_bill
  FROM money_kernel.bills b
  WHERE b.id = v_ship.cargo_bill_id
    AND b.tenant_id = p_tenant_id
    AND b.kind = 'proxy_purchase_cargo'
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: cargo bill %', v_ship.cargo_bill_id USING ERRCODE = 'P0002';
  END IF;

  IF v_bill.status <> 'draft' THEN
    RAISE EXCEPTION 'invalid_state: only draft bills can be updated (got %)', v_bill.status;
  END IF;

  v_note := nullif(btrim(coalesce(p_note, '')), '');
  v_cargo_inv_no := nullif(btrim(coalesce(p_cargo_invoice_no, '')), '');

  v_payload := jsonb_build_object(
    'currency_code', v_currency,
    'invoice_date', p_invoice_date,
    'note', v_note,
    'meta', jsonb_build_object('cargo_invoice_no', v_cargo_inv_no),
    'lines', jsonb_build_array(
      jsonb_build_object(
        'item_kind', 'charge',
        'description', coalesce(v_ship.name, v_ship.shipment_code, 'Cargo'),
        'quantity', 1,
        'unit_price', round(v_amount, 2),
        'line_total', round(v_amount, 2),
        'source_entity', 'public.pp_shipment',
        'source_id', p_shipment_id::text,
        'meta', jsonb_build_object('pp_shipment_id', p_shipment_id)
      )
    )
  );

  v_result := public.rpc_update_draft_bill_v2(p_tenant_id, v_ship.cargo_bill_id, v_payload);

  RETURN v_result || jsonb_build_object(
    'pp_shipment_id', p_shipment_id,
    'bill_id', v_ship.cargo_bill_id
  );
END;
$$;

ALTER FUNCTION "public"."update_pp_cargo_bill_draft"(
  bigint, bigint, numeric, text, text, date, text
) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."delete_pp_cargo_bill_draft"(
    "p_tenant_id" bigint,
    "p_shipment_id" bigint
) RETURNS "void"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_ship public.pp_shipment%ROWTYPE;
  v_bill money_kernel.bills%ROWTYPE;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  SELECT * INTO v_ship
  FROM public.pp_shipment s
  WHERE s.id = p_shipment_id
    AND s.tenant_id = p_tenant_id
    AND s.deleted_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Shipment not found' USING ERRCODE = 'P0002';
  END IF;

  IF v_ship.cargo_bill_id IS NULL THEN
    RAISE EXCEPTION 'invalid_state: shipment has no cargo bill';
  END IF;

  SELECT * INTO v_bill
  FROM money_kernel.bills b
  WHERE b.id = v_ship.cargo_bill_id
    AND b.tenant_id = p_tenant_id
    AND b.kind = 'proxy_purchase_cargo'
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: cargo bill %', v_ship.cargo_bill_id USING ERRCODE = 'P0002';
  END IF;

  IF v_bill.status IS DISTINCT FROM 'draft' THEN
    RAISE EXCEPTION 'invalid_state: only draft bills can be deleted (got %)', v_bill.status;
  END IF;

  PERFORM money_kernel.fn_kernel_settlement_delete_allowed();
  DELETE FROM money_kernel.bill_lines
  WHERE bill_id = v_ship.cargo_bill_id
    AND tenant_id = p_tenant_id;
  DELETE FROM money_kernel.bills
  WHERE id = v_ship.cargo_bill_id
    AND tenant_id = p_tenant_id;

  UPDATE public.pp_shipment s
  SET cargo_bill_id = NULL,
      updated_at = now()
  WHERE s.id = p_shipment_id
    AND s.tenant_id = p_tenant_id;
END;
$$;

ALTER FUNCTION "public"."delete_pp_cargo_bill_draft"(bigint, bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."delete_pp_ap_bill_draft"(
    "p_tenant_id" bigint,
    "p_bill_id" bigint
) RETURNS "void"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_bill money_kernel.bills%ROWTYPE;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  SELECT * INTO v_bill
  FROM money_kernel.bills b
  WHERE b.id = p_bill_id
    AND b.tenant_id = p_tenant_id
    AND b.kind = 'proxy_purchase_ap'
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: proxy purchase AP bill %', p_bill_id USING ERRCODE = 'P0002';
  END IF;

  IF v_bill.status IS DISTINCT FROM 'draft' THEN
    RAISE EXCEPTION 'invalid_state: only draft bills can be deleted (got %)', v_bill.status;
  END IF;

  UPDATE public.pp_order_lines l
  SET bill_id = NULL,
      updated_at = now()
  WHERE l.tenant_id = p_tenant_id
    AND l.bill_id = p_bill_id;

  DELETE FROM public.pp_report_ap_bill_snapshot s
  WHERE s.tenant_id = p_tenant_id
    AND s.ap_bill_id = p_bill_id;

  PERFORM money_kernel.fn_kernel_settlement_delete_allowed();
  DELETE FROM money_kernel.bill_lines
  WHERE bill_id = p_bill_id
    AND tenant_id = p_tenant_id;
  DELETE FROM money_kernel.bills
  WHERE id = p_bill_id
    AND tenant_id = p_tenant_id;
END;
$$;

ALTER FUNCTION "public"."delete_pp_ap_bill_draft"(bigint, bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."list_pp_ap_bills"(
    "p_tenant_id" bigint,
    "p_limit" integer DEFAULT 100,
    "p_status_bucket" "text" DEFAULT NULL::"text",
    "p_side" "text" DEFAULT 'all'::"text"
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_limit integer;
  v_bucket text;
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  v_limit := greatest(1, least(COALESCE(p_limit, 100), 500));
  v_bucket := nullif(lower(btrim(COALESCE(p_status_bucket, ''))), '');

  IF v_bucket IS NOT NULL AND v_bucket NOT IN ('draft', 'issued', 'paid') THEN
    RAISE EXCEPTION 'invalid_arguments: status_bucket must be draft, issued, paid, or null';
  END IF;

  IF lower(btrim(coalesce(p_side, 'all'))) NOT IN ('all', 'ap', 'ar', 'cargo') THEN
    RAISE EXCEPTION 'invalid_arguments: p_side must be all, ap, ar, or cargo';
  END IF;

  RETURN (
    SELECT COALESCE(jsonb_agg(q.row_json ORDER BY q.bill_id DESC), '[]'::jsonb)
    FROM (
      SELECT
        b.id AS bill_id,
        jsonb_build_object(
          'bill_id', b.id,
          'kind', b.kind,
          'status', b.status,
          'invoice_no', b.invoice_no,
          'invoice_date', b.invoice_date,
          'currency_code', b.currency_code,
          'total_amount', b.total_amount,
          'paid_amount', b.paid_amount,
          'due_amount', b.due_amount,
          'note', b.note,
          'store_host', b.meta->>'pp_store_host',
          'created_at', b.created_at,
          'updated_at', b.updated_at
        ) AS row_json
      FROM money_kernel.bills b
      WHERE b.tenant_id = p_tenant_id
        AND (
          (
            lower(btrim(coalesce(p_side, 'all'))) = 'all'
            AND b.kind IN ('proxy_purchase_ap', 'proxy_purchase_ar', 'proxy_purchase_cargo')
          )
          OR (
            lower(btrim(coalesce(p_side, 'all'))) = 'ap'
            AND b.kind = 'proxy_purchase_ap'
          )
          OR (
            lower(btrim(coalesce(p_side, 'all'))) = 'ar'
            AND b.kind = 'proxy_purchase_ar'
          )
          OR (
            lower(btrim(coalesce(p_side, 'all'))) = 'cargo'
            AND b.kind = 'proxy_purchase_cargo'
          )
        )
        AND b.status <> 'voided'
        AND (
          v_bucket IS NULL
          OR (v_bucket = 'draft' AND b.status = 'draft')
          OR (v_bucket = 'issued' AND b.status IN ('issued', 'partial'))
          OR (v_bucket = 'paid' AND b.status IN ('paid', 'written_off'))
        )
      ORDER BY b.id DESC
      LIMIT v_limit
    ) q
  );
END;
$$;

ALTER FUNCTION "public"."list_pp_ap_bills"(
  "p_tenant_id" bigint,
  "p_limit" integer,
  "p_status_bucket" text,
  "p_side" text
) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."get_pp_ap_bill"(
    "p_tenant_id" bigint,
    "p_bill_id" bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_bill          money_kernel.bills;
  v_supplier_id   bigint;
  v_url_host      text;
  v_lines         jsonb;
  v_candidates    jsonb;
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_bill
  FROM money_kernel.bills b
  WHERE b.id = p_bill_id
    AND b.tenant_id = p_tenant_id
    AND b.kind = 'proxy_purchase_ap';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: proxy purchase bill %', p_bill_id USING ERRCODE = 'P0002';
  END IF;

  SELECT COALESCE(
    jsonb_agg(
      public._pp_order_line_to_json(l, ship.shipment_id, ship.shipment_status)
      || jsonb_build_object(
        'customer_group_name', cg.name,
        'supplier_group_name', sg.name,
        'request_number', req.request_number,
        'request_bucket_instructions', req.bucket_instructions,
        'invoice_no', b2.invoice_no
      )
      ORDER BY l.id ASC
    ),
    '[]'::jsonb
  )
  INTO v_lines
  FROM public.pp_order_lines l
  LEFT JOIN LATERAL (
    SELECT s.id AS shipment_id, s.status::text AS shipment_status
    FROM public.pp_shipment_line sl
    INNER JOIN public.pp_shipment s
      ON s.id = sl.shipment_id
      AND s.tenant_id = l.tenant_id
      AND s.deleted_at IS NULL
    WHERE sl.tenant_id = l.tenant_id
      AND sl.order_line_id = l.id
      AND sl.deleted_at IS NULL
    ORDER BY s.created_at DESC, s.id DESC
    LIMIT 1
  ) ship ON true
  LEFT JOIN public.pp_people_group cg ON cg.id = l.pp_customer_group_id AND cg.deleted_at IS NULL
  LEFT JOIN public.pp_people_group sg ON sg.id = l.pp_supplier_group_id AND sg.deleted_at IS NULL
  LEFT JOIN public.pp_purchase_requests req
    ON req.id = l.purchase_request_id
    AND req.tenant_id = p_tenant_id
    AND req.deleted_at IS NULL
  LEFT JOIN money_kernel.bills b2
    ON b2.id = l.bill_id
    AND b2.tenant_id = p_tenant_id
  WHERE l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
    AND l.bill_id = p_bill_id;

  SELECT l.pp_supplier_group_id, public._pp_order_line_url_host(l.url)
  INTO v_supplier_id, v_url_host
  FROM public.pp_order_lines l
  WHERE l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
    AND l.bill_id = p_bill_id
  ORDER BY l.id
  LIMIT 1;

  IF v_supplier_id IS NOT NULL AND v_url_host IS NOT NULL THEN
    SELECT COALESCE(
      jsonb_agg(
        public._pp_order_line_to_json(l, ship.shipment_id, ship.shipment_status)
        || jsonb_build_object(
          'customer_group_name', cg.name,
          'supplier_group_name', sg.name,
          'request_number', req.request_number,
          'request_bucket_instructions', req.bucket_instructions,
          'invoice_no', NULL
        )
        ORDER BY l.id ASC
      ),
      '[]'::jsonb
    )
    INTO v_candidates
    FROM public.pp_order_lines l
    LEFT JOIN LATERAL (
      SELECT s.id AS shipment_id, s.status::text AS shipment_status
      FROM public.pp_shipment_line sl
      INNER JOIN public.pp_shipment s
        ON s.id = sl.shipment_id
        AND s.tenant_id = l.tenant_id
        AND s.deleted_at IS NULL
      WHERE sl.tenant_id = l.tenant_id
        AND sl.order_line_id = l.id
        AND sl.deleted_at IS NULL
      ORDER BY s.created_at DESC, s.id DESC
      LIMIT 1
    ) ship ON true
    LEFT JOIN public.pp_people_group cg ON cg.id = l.pp_customer_group_id AND cg.deleted_at IS NULL
    LEFT JOIN public.pp_people_group sg ON sg.id = l.pp_supplier_group_id AND sg.deleted_at IS NULL
    LEFT JOIN public.pp_purchase_requests req
      ON req.id = l.purchase_request_id
      AND req.tenant_id = p_tenant_id
      AND req.deleted_at IS NULL
    WHERE l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL
      AND public._pp_order_line_ap_billable_qty(p_tenant_id, l.id) > 0
      AND (l.bill_id IS NULL OR l.bill_id = p_bill_id)
      AND l.pp_supplier_group_id = v_supplier_id
      AND public._pp_order_line_url_host(l.url) = v_url_host;
  ELSE
    v_candidates := '[]'::jsonb;
  END IF;

  RETURN jsonb_build_object(
    'bill', jsonb_build_object(
      'bill_id', v_bill.id,
      'kind', v_bill.kind,
      'invoice_no', v_bill.invoice_no,
      'status', v_bill.status,
      'currency_code', v_bill.currency_code,
      'note', v_bill.note,
      'invoice_date', v_bill.invoice_date,
      'due_date', v_bill.due_date,
      'total_amount', v_bill.total_amount,
      'due_amount', v_bill.due_amount,
      'store_host', v_bill.meta->>'pp_store_host',
      'pp_supplier_group_id', NULLIF(v_bill.meta->>'pp_supplier_group_id', '')::bigint,
      'shipping_fee', COALESCE((
        SELECT SUM(bl.line_total)
        FROM money_kernel.bill_lines bl
        WHERE bl.bill_id = v_bill.id
          AND bl.meta->>'kind' = 'store_shipping_fee'
      ), 0),
      'tax_fee', COALESCE((
        SELECT SUM(bl.line_total)
        FROM money_kernel.bill_lines bl
        WHERE bl.bill_id = v_bill.id
          AND bl.meta->>'kind' = 'store_tax_fee'
      ), 0),
      'other_fee', COALESCE((
        SELECT SUM(bl.line_total)
        FROM money_kernel.bill_lines bl
        WHERE bl.bill_id = v_bill.id
          AND bl.meta->>'kind' = 'store_other_fee'
      ), 0)
    ),
    'lines', v_lines,
    'candidates', v_candidates
  );
END;
$$;

ALTER FUNCTION "public"."get_pp_ap_bill"("p_tenant_id" bigint, "p_bill_id" bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."update_pp_ap_bill_draft"(
    "p_tenant_id" bigint,
    "p_bill_id" bigint,
    "p_line_ids" bigint[],
    "p_currency_code" "text",
    "p_note" "text" DEFAULT NULL::"text",
    "p_invoice_date" "date" DEFAULT NULL::"date",
    "p_quantities" jsonb DEFAULT NULL::jsonb,
    "p_web_purchase_prices" jsonb DEFAULT NULL::jsonb,
    "p_shipping_fee" numeric DEFAULT 0,
    "p_tax_fee" numeric DEFAULT 0,
    "p_other_fee" numeric DEFAULT 0,
    "p_request_nonce" uuid DEFAULT NULL::uuid
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_bill               money_kernel.bills;
  v_line               public.pp_order_lines%ROWTYPE;
  v_batch              public.pp_purchase_batches%ROWTYPE;
  v_supplier_id        bigint;
  v_url_host           text;
  v_origin_order       text;
  v_requested_currency text;
  v_line_currency      text;
  v_curr               text;
  v_currency           text;
  v_lines_json         jsonb := '[]'::jsonb;
  v_avail              numeric;
  v_qty                numeric;
  v_web_price     numeric;
  v_price         numeric;
  v_shipping_fee  numeric;
  v_tax_fee       numeric;
  v_other_fee     numeric;
  v_line_total    numeric;
  v_desc          text;
  v_note          text;
  v_payload       jsonb;
  v_result        jsonb;
  v_seen          int := 0;
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  IF p_line_ids IS NULL OR cardinality(p_line_ids) = 0 THEN
    RAISE EXCEPTION 'invalid_arguments: at least one line id required';
  END IF;

  v_shipping_fee := COALESCE(p_shipping_fee, 0);
  IF v_shipping_fee < 0 THEN
    RAISE EXCEPTION 'invalid_arguments: shipping fee cannot be negative';
  END IF;

  v_tax_fee := COALESCE(p_tax_fee, 0);
  IF v_tax_fee < 0 THEN
    RAISE EXCEPTION 'invalid_arguments: tax fee cannot be negative';
  END IF;

  v_other_fee := COALESCE(p_other_fee, 0);
  IF v_other_fee < 0 THEN
    RAISE EXCEPTION 'invalid_arguments: other fee cannot be negative';
  END IF;

  SELECT * INTO v_bill
  FROM money_kernel.bills b
  WHERE b.id = p_bill_id
    AND b.tenant_id = p_tenant_id
    AND b.kind = 'proxy_purchase_ap'
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: proxy purchase bill %', p_bill_id USING ERRCODE = 'P0002';
  END IF;

  IF v_bill.status <> 'draft' THEN
    RAISE EXCEPTION 'invalid_state: only draft bills can be updated (got %)', v_bill.status;
  END IF;

  v_requested_currency := NULLIF(upper(btrim(COALESCE(p_currency_code, ''))), '');
  v_line_currency := NULL;

  v_supplier_id := NULL;
  v_url_host := NULL;

  FOR v_line IN
    SELECT l.*
    FROM public.pp_order_lines l
    WHERE l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL
      AND l.id = ANY(p_line_ids)
    ORDER BY l.id
    FOR UPDATE
  LOOP
    v_seen := v_seen + 1;

    IF v_line.bill_id IS NOT NULL AND v_line.bill_id IS DISTINCT FROM p_bill_id THEN
      RAISE EXCEPTION 'invalid_state: line % already has bill %', v_line.id, v_line.bill_id;
    END IF;

    IF v_line.pp_supplier_group_id IS NULL THEN
      RAISE EXCEPTION 'invalid_state: line % has no supplier group', v_line.id;
    END IF;

    IF v_supplier_id IS NULL THEN
      v_supplier_id := v_line.pp_supplier_group_id;
    ELSIF v_supplier_id IS DISTINCT FROM v_line.pp_supplier_group_id THEN
      RAISE EXCEPTION 'invalid_arguments: all lines must share the same supplier group';
    END IF;

    IF v_url_host IS NULL THEN
      v_url_host := public._pp_order_line_url_host(v_line.url);
    ELSIF v_url_host IS DISTINCT FROM public._pp_order_line_url_host(v_line.url) THEN
      RAISE EXCEPTION 'invalid_arguments: all lines must share the same store URL host';
    END IF;

    v_origin_order := NULLIF(btrim(COALESCE(v_line.origin_order_number, '')), '');
    SELECT * INTO v_batch
    FROM public.pp_purchase_batches b
    WHERE b.tenant_id = p_tenant_id
      AND b.order_line_id = v_line.id
      AND b.deleted_at IS NULL
      AND (v_origin_order IS NULL OR b.origin_order_number = v_origin_order)
    ORDER BY b.id DESC
    LIMIT 1;
    v_origin_order := COALESCE(
      v_origin_order,
      NULLIF(btrim(COALESCE(v_batch.origin_order_number, '')), '')
    );

    v_curr := NULLIF(
      upper(btrim(COALESCE(NULLIF(btrim(COALESCE(v_batch.currency_code, '')), ''), NULLIF(btrim(COALESCE(v_line.currency_code, '')), ''), ''))),
      ''
    );
    IF v_curr IS NULL THEN
      RAISE EXCEPTION 'invalid_state: line % has no currency_code', v_line.id;
    END IF;
    IF v_line_currency IS NULL THEN
      v_line_currency := v_curr;
    ELSIF v_line_currency IS DISTINCT FROM v_curr THEN
      RAISE EXCEPTION 'invalid_arguments: all lines must share the same currency_code';
    END IF;

    v_avail := public._pp_order_line_ap_billable_qty_for_update(p_tenant_id, v_line.id, p_bill_id);
    IF v_avail IS NULL OR v_avail <= 0 THEN
      RAISE EXCEPTION 'invalid_state: line % has no remaining billable quantity', v_line.id;
    END IF;

    v_qty := COALESCE(
      NULLIF((p_quantities->>v_line.id::text)::numeric, NULL),
      v_avail
    );
    IF v_qty IS NULL OR v_qty <= 0 THEN
      RAISE EXCEPTION 'invalid_state: line % has no remaining billable quantity', v_line.id;
    END IF;
    IF v_qty > v_avail THEN
      RAISE EXCEPTION 'invalid_state: requested qty (%) exceeds ap_billable_qty (%) for line %',
        v_qty, v_avail, v_line.id;
    END IF;

    v_web_price := NULLIF((p_web_purchase_prices->>v_line.id::text)::numeric, NULL);
    IF v_web_price IS NOT NULL AND v_web_price < 0 THEN
      RAISE EXCEPTION 'invalid_arguments: web_purchase_price cannot be negative for line %', v_line.id;
    END IF;

    v_price := COALESCE(v_web_price, v_batch.web_purchase_price);
    IF v_price IS NULL OR v_price <= 0 THEN
      RAISE EXCEPTION 'invalid_state: line % has no checkout web_purchase_price on a purchase batch', v_line.id;
    END IF;

    v_line_total := round(v_qty * v_price, 2);
    v_desc := COALESCE(
      NULLIF(btrim(v_line.product_name), ''),
      NULLIF(btrim(v_line.description), ''),
      NULLIF(btrim(v_line.url), ''),
      'Proxy purchase line'
    );

    v_lines_json := v_lines_json || jsonb_build_array(
      jsonb_build_object(
        'item_kind', 'charge',
        'description', v_desc,
        'quantity', v_qty,
        'unit_price', v_price,
        'line_total', v_line_total,
        'source_entity', CASE WHEN v_batch.id IS NOT NULL THEN 'public.pp_purchase_batches' ELSE 'public.pp_order_lines' END,
        'source_id', COALESCE(v_batch.id, v_line.id)::text,
        'meta', jsonb_build_object(
          'pp_order_line_id', v_line.id,
          'pp_purchase_batch_id', v_batch.id,
          'origin_order_number', v_origin_order,
          'url', v_line.url
        )
      )
    );
  END LOOP;

  IF v_seen <> cardinality(p_line_ids) THEN
    RAISE EXCEPTION 'invalid_arguments: one or more line ids not found';
  END IF;

  IF v_requested_currency IS NOT NULL AND v_requested_currency IS DISTINCT FROM v_line_currency THEN
    RAISE EXCEPTION 'invalid_arguments: bill currency % does not match order line currency %',
      v_requested_currency, v_line_currency;
  END IF;

  v_currency := v_line_currency;
  IF NOT EXISTS (SELECT 1 FROM public.global_currencies c WHERE c.code = v_currency) THEN
    RAISE EXCEPTION 'invalid_arguments: currency % not in global_currencies', v_currency;
  END IF;

  v_lines_json := v_lines_json || public._pp_ap_store_extra_lines_json(
    v_shipping_fee,
    v_tax_fee,
    v_other_fee,
    v_url_host
  );

  UPDATE public.pp_order_lines l
  SET placed_qty = COALESCE(
        l.placed_qty,
        NULLIF((p_quantities->>l.id::text)::numeric, NULL),
        l.needed_qty
      ),
      bill_id = p_bill_id,
      updated_at = now()
  WHERE l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
    AND l.id = ANY(p_line_ids);

  v_note := COALESCE(
    NULLIF(btrim(p_note), ''),
    v_bill.note,
    NULLIF(btrim(v_url_host), '')
  )::text;

  v_payload := jsonb_build_object(
    'currency_code', v_currency,
    'note', v_note,
    'invoice_date', COALESCE(p_invoice_date, v_bill.invoice_date),
    'meta', COALESCE(v_bill.meta, '{}'::jsonb) || jsonb_build_object(
      'pp_supplier_group_id', v_supplier_id,
      'pp_store_host', v_url_host,
      'pp_origin_order_number', v_origin_order
    ),
    'lines', v_lines_json
  );

  v_result := public.rpc_update_draft_bill_v2(p_tenant_id, p_bill_id, v_payload);

  RETURN v_result || jsonb_build_object(
    'currency_code', v_currency,
    'line_ids', to_jsonb(p_line_ids),
    'pp_supplier_group_id', v_supplier_id,
    'store_host', v_url_host,
    'origin_order_number', v_origin_order
  );
END;
$$;

ALTER FUNCTION "public"."update_pp_ap_bill_draft"(
  "p_tenant_id" bigint,
  "p_bill_id" bigint,
  "p_line_ids" bigint[],
  "p_currency_code" text,
  "p_note" text,
  "p_invoice_date" date,
  "p_quantities" jsonb,
  "p_web_purchase_prices" jsonb,
  "p_shipping_fee" numeric,
  "p_tax_fee" numeric,
  "p_other_fee" numeric,
  "p_request_nonce" uuid
) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."get_pp_ar_bill"(
    "p_tenant_id" bigint,
    "p_bill_id" bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_bill          money_kernel.bills;
  v_customer_id   bigint;
  v_txn_ccy       text;
  v_lines         jsonb;
  v_candidates    jsonb;
  v_meta          jsonb;
  v_bill_line_ids bigint[];
  v_rate          numeric;
  v_shipping_fee  numeric;
  v_tax_fee       numeric;
  v_other_fee     numeric;
  v_extras_summary jsonb;
BEGIN
  IF NOT "public"."has_active_tenant_membership"("p_tenant_id") THEN
    RAISE EXCEPTION 'Not allowed for tenant %', "p_tenant_id" USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_bill
  FROM money_kernel.bills b
  WHERE b.id = p_bill_id
    AND b.tenant_id = p_tenant_id
    AND b.kind IN ('proxy_purchase_ar', 'proxy_purchase_ar_cargo');

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: proxy purchase bill %', p_bill_id USING ERRCODE = 'P0002';
  END IF;

  v_meta := COALESCE(v_bill.meta, '{}'::jsonb);

  WITH bill_order_lines AS (
    SELECT
      COALESCE(
        NULLIF(bl.meta->>'pp_order_line_id', '')::bigint,
        sl.order_line_id,
        CASE WHEN bl.source_entity = 'public.pp_order_lines' THEN NULLIF(bl.source_id, '')::bigint ELSE NULL END
      ) AS order_line_id,
      SUM(bl.quantity) AS billed_qty
    FROM money_kernel.bill_lines bl
    LEFT JOIN public.pp_shipment_line sl
      ON bl.source_entity = 'public.pp_shipment_line'
      AND sl.id::text = bl.source_id
      AND sl.tenant_id = p_tenant_id
      AND sl.deleted_at IS NULL
    WHERE bl.tenant_id = p_tenant_id
      AND bl.bill_id = p_bill_id
      AND bl.source_entity IN ('public.pp_shipment_line', 'public.pp_order_lines')
    GROUP BY 1
  )
  SELECT
    COALESCE(
      jsonb_agg(
        public._pp_order_line_to_json(l, ship.shipment_id, ship.shipment_status)
        || jsonb_build_object(
          'customer_group_name', cg.name,
          'supplier_group_name', sg.name,
          'request_number', req.request_number,
          'request_bucket_instructions', req.bucket_instructions,
          'ar_invoice_no', v_bill.invoice_no,
          'billed_qty', bol.billed_qty,
          'ar_billed_qty', public._pp_order_line_billed_qty(p_tenant_id, l.id, 'proxy_purchase_ar'),
          'shipment_allocations', public._pp_order_line_shipments_json(p_tenant_id, l.id),
          'purchase_batches', public._pp_order_line_purchase_batches_json(p_tenant_id, l.id),
          'ar_billable_qty', public._pp_order_line_ar_billable_qty(p_tenant_id, l.id)
        )
        ORDER BY l.id ASC
      ),
      '[]'::jsonb
    ),
    COALESCE(array_agg(l.id ORDER BY l.id ASC), ARRAY[]::bigint[])
  INTO v_lines, v_bill_line_ids
  FROM bill_order_lines bol
  INNER JOIN public.pp_order_lines l
    ON l.id = bol.order_line_id
    AND l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
  LEFT JOIN LATERAL (
    SELECT s.id AS shipment_id, s.status::text AS shipment_status
    FROM public.pp_shipment_line sl
    INNER JOIN public.pp_shipment s
      ON s.id = sl.shipment_id
      AND s.tenant_id = l.tenant_id
      AND s.deleted_at IS NULL
    WHERE sl.tenant_id = l.tenant_id
      AND sl.order_line_id = l.id
      AND sl.deleted_at IS NULL
    ORDER BY s.created_at DESC, s.id DESC
    LIMIT 1
  ) ship ON true
  LEFT JOIN public.pp_people_group cg ON cg.id = l.pp_customer_group_id AND cg.deleted_at IS NULL
  LEFT JOIN public.pp_people_group sg ON sg.id = l.pp_supplier_group_id AND sg.deleted_at IS NULL
  LEFT JOIN public.pp_purchase_requests req
    ON req.id = l.purchase_request_id
    AND req.tenant_id = p_tenant_id
    AND req.deleted_at IS NULL;

  SELECT l.pp_customer_group_id, upper(btrim(l.currency_code))
  INTO v_customer_id, v_txn_ccy
  FROM public.pp_order_lines l
  WHERE l.tenant_id = p_tenant_id
    AND l.deleted_at IS NULL
    AND l.id = ANY(v_bill_line_ids)
  ORDER BY l.id
  LIMIT 1;

  IF v_customer_id IS NULL THEN
    v_customer_id := nullif(v_meta->>'pp_customer_group_id', '')::bigint;
  END IF;
  IF v_txn_ccy IS NULL OR btrim(v_txn_ccy) = '' THEN
    v_txn_ccy := upper(btrim(v_meta->>'txn_currency_code'));
  END IF;

  IF v_bill.kind = 'proxy_purchase_ar' AND v_customer_id IS NOT NULL AND v_txn_ccy IS NOT NULL AND btrim(v_txn_ccy) <> '' THEN
    SELECT COALESCE(
      jsonb_agg(
        public._pp_order_line_to_json(l, ship.shipment_id, ship.shipment_status)
        || jsonb_build_object(
          'customer_group_name', cg.name,
          'supplier_group_name', sg.name,
          'request_number', req.request_number,
          'request_bucket_instructions', req.bucket_instructions,
          'ar_invoice_no', NULL,
          'shipment_allocations', public._pp_order_line_shipments_json(p_tenant_id, l.id),
          'purchase_batches', public._pp_order_line_purchase_batches_json(p_tenant_id, l.id),
          'ar_billed_qty', public._pp_order_line_billed_qty(p_tenant_id, l.id, 'proxy_purchase_ar'),
          'ar_billable_qty', public._pp_order_line_ar_billable_qty(p_tenant_id, l.id)
        )
        ORDER BY l.id ASC
      ),
      '[]'::jsonb
    )
    INTO v_candidates
    FROM public.pp_order_lines l
    LEFT JOIN LATERAL (
      SELECT s.id AS shipment_id, s.status::text AS shipment_status
      FROM public.pp_shipment_line sl
      INNER JOIN public.pp_shipment s
        ON s.id = sl.shipment_id
        AND s.tenant_id = l.tenant_id
        AND s.deleted_at IS NULL
      WHERE sl.tenant_id = l.tenant_id
        AND sl.order_line_id = l.id
        AND sl.deleted_at IS NULL
      ORDER BY s.created_at DESC, s.id DESC
      LIMIT 1
    ) ship ON true
    LEFT JOIN public.pp_people_group cg ON cg.id = l.pp_customer_group_id AND cg.deleted_at IS NULL
    LEFT JOIN public.pp_people_group sg ON sg.id = l.pp_supplier_group_id AND sg.deleted_at IS NULL
    LEFT JOIN public.pp_purchase_requests req
      ON req.id = l.purchase_request_id
      AND req.tenant_id = p_tenant_id
      AND req.deleted_at IS NULL
    WHERE l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL
      AND public._pp_order_line_ar_billable_qty(p_tenant_id, l.id) > 0
      AND l.pp_customer_group_id = v_customer_id
      AND upper(btrim(l.currency_code)) = v_txn_ccy;
  ELSE
    v_candidates := '[]'::jsonb;
  END IF;

  v_rate := COALESCE(NULLIF(v_meta->>'books_exchange_rate', '')::numeric, 1);

  SELECT
    COALESCE(SUM(COALESCE(NULLIF(bl.meta->>'source_amount', '')::numeric, CASE WHEN v_rate > 0 THEN bl.line_total / v_rate ELSE 0 END)) FILTER (WHERE bl.meta->>'kind' = 'store_shipping_fee'), 0),
    COALESCE(SUM(COALESCE(NULLIF(bl.meta->>'source_amount', '')::numeric, CASE WHEN v_rate > 0 THEN bl.line_total / v_rate ELSE 0 END)) FILTER (WHERE bl.meta->>'kind' = 'store_tax_fee'), 0),
    COALESCE(SUM(COALESCE(NULLIF(bl.meta->>'source_amount', '')::numeric, CASE WHEN v_rate > 0 THEN bl.line_total / v_rate ELSE 0 END)) FILTER (WHERE bl.meta->>'kind' = 'store_other_fee'), 0)
  INTO v_shipping_fee, v_tax_fee, v_other_fee
  FROM money_kernel.bill_lines bl
  WHERE bl.tenant_id = p_tenant_id
    AND bl.bill_id = v_bill.id;

  v_extras_summary := public._pp_ap_bills_extras_summary(
    p_tenant_id,
    v_customer_id,
    v_bill_line_ids,
    p_bill_id
  );

  RETURN jsonb_build_object(
    'bill', jsonb_build_object(
      'bill_id', v_bill.id,
      'kind', v_bill.kind,
      'invoice_no', v_bill.invoice_no,
      'status', v_bill.status,
      'currency_code', v_bill.currency_code,
      'note', v_bill.note,
      'invoice_date', v_bill.invoice_date,
      'due_date', v_bill.due_date,
      'total_amount', v_bill.total_amount,
      'paid_amount', v_bill.paid_amount,
      'due_amount', v_bill.due_amount,
      'profit_pct', (v_meta->>'profit_pct')::numeric,
      'weight_kg', (v_meta->>'weight_kg')::numeric,
      'cargo_rate_per_kg', (v_meta->>'cargo_rate_per_kg')::numeric,
      'books_exchange_rate', (v_meta->>'books_exchange_rate')::numeric,
      'txn_currency_code', v_meta->>'txn_currency_code',
      'shipping_fee', v_shipping_fee,
      'tax_fee', v_tax_fee,
      'other_fee', v_other_fee,
      'apply_profit_on_fees', COALESCE((v_meta->>'apply_profit_on_fees')::boolean, false),
      'pp_store_host', v_meta->>'pp_store_host',
      'pp_origin_order_number', v_meta->>'pp_origin_order_number',
      'pp_ar_bill_group_key', v_meta->>'pp_ar_bill_group_key',
      'pp_is_group_charges_bill', COALESCE((v_meta->>'pp_is_group_charges_bill')::boolean, false)
    ),
    'lines', v_lines,
    'candidates', v_candidates,
    'ap_extras_summary', v_extras_summary,
    'bill_lines', (
      SELECT COALESCE(
        jsonb_agg(
          jsonb_build_object(
            'bill_line_id', bl.id,
            'description', bl.description,
            'quantity', bl.quantity,
            'unit_price', bl.unit_price,
            'line_total', bl.line_total,
            'source_entity', bl.source_entity,
            'source_id', bl.source_id,
            'credited_qty', COALESCE(cred.credited_qty, 0),
            'remaining_qty', GREATEST(0, bl.quantity - COALESCE(cred.credited_qty, 0))
          )
          ORDER BY bl.id ASC
        ),
        '[]'::jsonb
      )
      FROM money_kernel.bill_lines bl
      LEFT JOIN LATERAL (
        SELECT COALESCE(SUM(cbl.quantity), 0) AS credited_qty
        FROM money_kernel.bill_lines cbl
        INNER JOIN money_kernel.bills cb
          ON cb.tenant_id = cbl.tenant_id
          AND cb.id = cbl.bill_id
        WHERE cb.tenant_id = p_tenant_id
          AND cb.parent_bill_id = v_bill.id
          AND cb.kind = 'credit_note'
          AND cb.status <> 'voided'
          AND (
            NULLIF(cbl.meta->>'parent_bill_line_id', '')::bigint = bl.id
            OR (
              NULLIF(cbl.meta->>'parent_bill_line_id', '') IS NULL
              AND bl.source_entity IS NOT NULL
              AND cbl.source_entity = bl.source_entity
              AND cbl.source_id = bl.source_id
            )
          )
      ) cred ON true
      WHERE bl.tenant_id = p_tenant_id
        AND bl.bill_id = v_bill.id
    ),
    'credit_notes', (
      SELECT COALESCE(
        jsonb_agg(
          jsonb_build_object(
            'bill_id', cn.id,
            'parent_bill_id', cn.parent_bill_id,
            'invoice_no', cn.invoice_no,
            'status', cn.status,
            'currency_code', cn.currency_code,
            'total_amount', cn.total_amount,
            'due_amount', cn.due_amount,
            'note', cn.note,
            'created_at', cn.created_at
          )
          ORDER BY cn.id DESC
        ),
        '[]'::jsonb
      )
      FROM money_kernel.bills cn
      WHERE cn.tenant_id = p_tenant_id
        AND cn.parent_bill_id = v_bill.id
        AND cn.kind = 'credit_note'
        AND cn.status <> 'voided'
    )
  );
END;
$$;

ALTER FUNCTION "public"."get_pp_ar_bill"("p_tenant_id" bigint, "p_bill_id" bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION public.update_pp_ar_bill_draft(
  p_tenant_id bigint,
  p_bill_id bigint,
  p_line_ids bigint[],
  p_profit_pct numeric,
  p_books_exchange_rate numeric,
  p_note text DEFAULT NULL,
  p_invoice_date date DEFAULT NULL,
  p_quantities jsonb DEFAULT NULL,
  p_shipping_fee numeric DEFAULT 0,
  p_tax_fee numeric DEFAULT 0,
  p_other_fee numeric DEFAULT 0,
  p_apply_profit_on_fees boolean DEFAULT false,
  p_ap_fee_allocations jsonb DEFAULT NULL,
  p_request_nonce uuid DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public, money_kernel, pg_temp
AS $$
DECLARE
  v_bill money_kernel.bills;
  v_line public.pp_order_lines%ROWTYPE;
  v_customer_id bigint;
  v_txn_ccy text;
  v_profit numeric;
  v_rate numeric;
  v_shipping_fee numeric;
  v_tax_fee numeric;
  v_other_fee numeric;
  v_lines_json jsonb := '[]'::jsonb;
  v_qty numeric;
  v_source_price numeric;
  v_billed_src numeric;
  v_unit_bdt numeric;
  v_line_total numeric;
  v_desc text;
  v_note text;
  v_payload jsonb;
  v_result jsonb;
  v_seen int := 0;
  v_avail numeric;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;
  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');
  IF p_line_ids IS NULL OR cardinality(p_line_ids) = 0 THEN
    RAISE EXCEPTION 'invalid_arguments: at least one line id required';
  END IF;
  v_shipping_fee := COALESCE(p_shipping_fee, 0);
  v_tax_fee := COALESCE(p_tax_fee, 0);
  v_other_fee := COALESCE(p_other_fee, 0);
  v_profit := p_profit_pct;
  v_rate := coalesce(p_books_exchange_rate, 1);
  SELECT * INTO v_bill FROM money_kernel.bills b
  WHERE b.id = p_bill_id AND b.tenant_id = p_tenant_id AND b.kind = 'proxy_purchase_ar' FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: proxy purchase bill %', p_bill_id USING ERRCODE = 'P0002';
  END IF;
  IF v_bill.status <> 'draft' THEN
    RAISE EXCEPTION 'invalid_state: only draft bills can be updated (got %)', v_bill.status;
  END IF;
  FOR v_line IN
    SELECT l.* FROM public.pp_order_lines l
    WHERE l.tenant_id = p_tenant_id AND l.deleted_at IS NULL AND l.id = ANY(p_line_ids)
    ORDER BY l.id FOR UPDATE
  LOOP
    v_seen := v_seen + 1;
    v_avail := public._pp_order_line_ar_billable_qty_for_update(p_tenant_id, v_line.id, p_bill_id);
    IF v_avail <= 0 THEN
      RAISE EXCEPTION 'invalid_state: line % has no local received quantity to bill', v_line.id;
    END IF;
    IF v_customer_id IS NULL THEN v_customer_id := v_line.pp_customer_group_id;
    ELSIF v_customer_id IS DISTINCT FROM v_line.pp_customer_group_id THEN
      RAISE EXCEPTION 'invalid_arguments: all lines must share the same customer group';
    END IF;
    IF v_txn_ccy IS NULL THEN v_txn_ccy := upper(btrim(v_line.currency_code));
    ELSIF v_txn_ccy IS DISTINCT FROM upper(btrim(v_line.currency_code)) THEN
      RAISE EXCEPTION 'invalid_arguments: all lines must share the same currency';
    END IF;
    v_qty := COALESCE(
      NULLIF((p_quantities->>v_line.id::text)::numeric, NULL),
      v_avail
    );
    IF v_qty IS NULL OR v_qty <= 0 THEN
      RAISE EXCEPTION 'invalid_state: line % has no remaining billable quantity', v_line.id;
    END IF;
    IF v_qty > v_avail THEN
      RAISE EXCEPTION 'invalid_state: requested qty (%) exceeds ar_billable_qty (%) for line %',
        v_qty, v_avail, v_line.id;
    END IF;
    v_source_price := coalesce(v_line.unit_price, 0);
    v_billed_src := round(v_source_price * (1 + v_profit / 100), 4);
    v_unit_bdt := round(v_billed_src * v_rate, 4);
    v_line_total := round(v_unit_bdt * v_qty, 0);
    v_desc := coalesce(nullif(btrim(v_line.product_name), ''), nullif(btrim(v_line.description), ''), nullif(btrim(v_line.url), ''), 'Proxy purchase line');
    v_lines_json := v_lines_json || jsonb_build_array(jsonb_build_object(
      'item_kind', 'charge', 'description', v_desc, 'quantity', v_qty,
      'unit_price', v_unit_bdt, 'line_total', v_line_total,
      'source_entity', 'public.pp_order_lines', 'source_id', v_line.id::text,
      'meta', jsonb_build_object('pp_order_line_id', v_line.id, 'url', v_line.url,
        'source_unit_price', v_source_price, 'source_currency', v_txn_ccy,
        'billed_unit_source', v_billed_src, 'profit_pct', v_profit, 'books_exchange_rate', v_rate)
    ));
  END LOOP;
  IF v_seen <> cardinality(p_line_ids) THEN
    RAISE EXCEPTION 'invalid_arguments: one or more line ids not found';
  END IF;
  v_lines_json := v_lines_json || public._pp_ar_store_extra_lines_json(
    v_shipping_fee, v_tax_fee, v_other_fee, v_txn_ccy, v_profit, p_apply_profit_on_fees, v_rate, p_ap_fee_allocations
  );
  v_note := nullif(btrim(coalesce(p_note, '')), '');
  v_payload := jsonb_build_object(
    'currency_code', 'BDT', 'note', COALESCE(v_note, v_bill.note),
    'invoice_date', COALESCE(p_invoice_date, v_bill.invoice_date),
    'meta', COALESCE(v_bill.meta, '{}'::jsonb) || jsonb_build_object(
      'profit_pct', v_profit, 'books_exchange_rate', v_rate, 'txn_currency_code', v_txn_ccy,
      'pp_customer_group_id', v_customer_id, 'apply_profit_on_fees', COALESCE(p_apply_profit_on_fees, false)
    ),
    'lines', v_lines_json
  );
  v_result := public.rpc_update_draft_bill_v2(p_tenant_id, p_bill_id, v_payload);
  RETURN v_result || jsonb_build_object(
    'line_ids', to_jsonb(p_line_ids), 'pp_customer_group_id', v_customer_id,
    'profit_pct', v_profit, 'books_exchange_rate', v_rate, 'txn_currency_code', v_txn_ccy
  );
END;
$$;

CREATE OR REPLACE FUNCTION "public"."list_pp_ar_bills"(
    "p_tenant_id" bigint,
    "p_customer_group_id" bigint DEFAULT NULL::bigint,
    "p_status_bucket" "text" DEFAULT NULL::"text",
    "p_kind" "text" DEFAULT 'proxy_purchase_ar'::"text",
    "p_limit" integer DEFAULT 100
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_limit integer;
  v_bucket text;
  v_kind text;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  v_limit := greatest(1, least(COALESCE(p_limit, 100), 500));
  v_bucket := nullif(lower(btrim(COALESCE(p_status_bucket, ''))), '');
  v_kind := nullif(lower(btrim(COALESCE(p_kind, 'proxy_purchase_ar'))), '');

  IF v_bucket IS NOT NULL AND v_bucket NOT IN ('draft', 'issued', 'paid') THEN
    RAISE EXCEPTION 'invalid_arguments: status_bucket must be draft, issued, paid, or null';
  END IF;

  IF v_kind IS NOT NULL AND v_kind NOT IN ('all', 'proxy_purchase_ar', 'proxy_purchase_ar_cargo') THEN
    RAISE EXCEPTION 'invalid_arguments: p_kind must be all, proxy_purchase_ar, or proxy_purchase_ar_cargo';
  END IF;

  RETURN (
    SELECT COALESCE(jsonb_agg(q.row_json ORDER BY q.bill_id DESC), '[]'::jsonb)
    FROM (
      SELECT
        b.id AS bill_id,
        jsonb_build_object(
          'bill_id', b.id,
          'kind', b.kind,
          'status', b.status,
          'invoice_no', b.invoice_no,
          'invoice_date', b.invoice_date,
          'currency_code', b.currency_code,
          'total_amount', b.total_amount,
          'paid_amount', b.paid_amount,
          'due_amount', b.due_amount,
          'note', b.note,
          'meta', b.meta,
          'counterparty_profile_id', b.counterparty_profile_id,
          'pp_customer_group_id', COALESCE(
            nullif(b.meta->>'pp_customer_group_id', '')::bigint,
            cg.id
          ),
          'customer_group_name', cg.name,
          'pp_store_host', b.meta->>'pp_store_host',
          'pp_origin_order_number', b.meta->>'pp_origin_order_number',
          'pp_ar_bill_group_key', b.meta->>'pp_ar_bill_group_key',
          'pp_is_group_charges_bill', COALESCE((b.meta->>'pp_is_group_charges_bill')::boolean, false),
          'bundles', COALESCE(bnd.bundles, '[]'::jsonb),
          'created_at', b.created_at,
          'updated_at', b.updated_at
        ) AS row_json
      FROM money_kernel.bills b
      LEFT JOIN public.pp_people_group cg
        ON cg.tenant_id = b.tenant_id
        AND cg.type = 'customer'
        AND cg.deleted_at IS NULL
        AND (
          cg.id = nullif(b.meta->>'pp_customer_group_id', '')::bigint
          OR (
            nullif(b.meta->>'pp_customer_group_id', '') IS NULL
            AND cg.profile_id = b.counterparty_profile_id
          )
        )
      LEFT JOIN LATERAL (
        SELECT COALESCE(
          jsonb_agg(
            jsonb_build_object(
              'bundle_id', bb.id,
              'bundle_no', bb.bundle_no,
              'title', bb.title,
              'status', bb.status
            )
            ORDER BY bb.id DESC
          ),
          '[]'::jsonb
        ) AS bundles
        FROM money_kernel.bill_bundle_items bi
        JOIN money_kernel.bill_bundles bb
          ON bb.id = bi.bundle_id
          AND bb.tenant_id = bi.tenant_id
          AND bb.status <> 'voided'
        WHERE bi.tenant_id = b.tenant_id
          AND bi.bill_id = b.id
      ) bnd ON true
      WHERE b.tenant_id = p_tenant_id
        AND b.status <> 'voided'
        AND (
          (v_kind = 'all' AND b.kind IN ('proxy_purchase_ar', 'proxy_purchase_ar_cargo'))
          OR (v_kind <> 'all' AND b.kind = v_kind)
        )
        AND (
          p_customer_group_id IS NULL
          OR nullif(b.meta->>'pp_customer_group_id', '')::bigint = p_customer_group_id
          OR cg.id = p_customer_group_id
        )
        AND (
          v_bucket IS NULL
          OR (v_bucket = 'draft' AND b.status = 'draft')
          OR (v_bucket = 'issued' AND b.status IN ('issued', 'partial'))
          OR (v_bucket = 'paid' AND b.status IN ('paid', 'written_off'))
        )
      ORDER BY b.id DESC
      LIMIT v_limit
    ) q
  );
END;
$$;

CREATE OR REPLACE FUNCTION "public"."list_pp_ar_billable_lines"(
    "p_tenant_id" bigint,
    "p_customer_group_id" bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  IF p_customer_group_id IS NULL THEN
    RETURN '[]'::jsonb;
  END IF;

  RETURN (
    SELECT COALESCE(
      jsonb_agg(
        public._pp_order_line_to_json(l, ship.shipment_id, ship.shipment_status)
        || jsonb_build_object(
          'customer_group_name', cg.name,
          'supplier_group_name', sg.name,
          'request_number', req.request_number,
          'request_bucket_instructions', req.bucket_instructions,
          'ar_billable_qty', public._pp_order_line_ar_billable_qty(p_tenant_id, l.id),
          'ar_billed_qty', public._pp_order_line_billed_qty(p_tenant_id, l.id, 'proxy_purchase_ar'),
          'shipment_allocations', public._pp_order_line_shipments_json(p_tenant_id, l.id),
          'purchase_batches', public._pp_order_line_purchase_batches_json(p_tenant_id, l.id)
        )
        ORDER BY l.id ASC
      ),
      '[]'::jsonb
    )
    FROM public.pp_order_lines l
    LEFT JOIN LATERAL (
      SELECT s.id AS shipment_id, s.status::text AS shipment_status
      FROM public.pp_shipment_line sl
      INNER JOIN public.pp_shipment s
        ON s.id = sl.shipment_id
        AND s.tenant_id = l.tenant_id
        AND s.deleted_at IS NULL
      WHERE sl.tenant_id = l.tenant_id
        AND sl.order_line_id = l.id
        AND sl.deleted_at IS NULL
      ORDER BY s.created_at DESC, s.id DESC
      LIMIT 1
    ) ship ON true
    LEFT JOIN public.pp_people_group cg ON cg.id = l.pp_customer_group_id AND cg.deleted_at IS NULL
    LEFT JOIN public.pp_people_group sg ON sg.id = l.pp_supplier_group_id AND sg.deleted_at IS NULL
    LEFT JOIN public.pp_purchase_requests req
      ON req.id = l.purchase_request_id
      AND req.tenant_id = p_tenant_id
      AND req.deleted_at IS NULL
    WHERE l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL
      AND l.pp_customer_group_id = p_customer_group_id
      AND public._pp_order_line_ar_billable_qty(p_tenant_id, l.id) > 0
  );
END;
$$;

CREATE OR REPLACE FUNCTION "public"."create_pp_ar_cargo_bill"(
    "p_tenant_id" bigint,
    "p_customer_group_id" bigint,
    "p_weight_kg" numeric,
    "p_cargo_rate_per_kg" numeric,
    "p_txn_currency_code" "text",
    "p_books_exchange_rate" numeric,
    "p_note" "text" DEFAULT NULL::"text",
    "p_invoice_date" "date" DEFAULT NULL::"date",
    "p_bundle_id" bigint DEFAULT NULL::bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_from_profile  bigint;
  v_to_profile    bigint;
  v_txn_ccy       text;
  v_weight        numeric;
  v_rate_per_kg   numeric;
  v_fx_rate       numeric;
  v_bdt_total     numeric;
  v_note          text;
  v_desc          text;
  v_payload       jsonb;
  v_result        jsonb;
  v_bill_id       bigint;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  v_weight := coalesce(p_weight_kg, 0);
  IF v_weight <= 0 THEN
    RAISE EXCEPTION 'invalid_arguments: weight_kg must be positive';
  END IF;

  v_rate_per_kg := coalesce(p_cargo_rate_per_kg, 0);
  IF v_rate_per_kg <= 0 THEN
    RAISE EXCEPTION 'invalid_arguments: cargo_rate_per_kg must be positive';
  END IF;

  v_txn_ccy := upper(btrim(coalesce(p_txn_currency_code, 'BDT')));
  IF NOT EXISTS (SELECT 1 FROM public.global_currencies c WHERE c.code = v_txn_ccy) THEN
    RAISE EXCEPTION 'invalid_arguments: currency % not in global_currencies', v_txn_ccy;
  END IF;

  v_fx_rate := CASE
    WHEN v_txn_ccy = 'BDT' THEN 1
    ELSE coalesce(p_books_exchange_rate, 0)
  END;
  IF v_fx_rate <= 0 THEN
    RAISE EXCEPTION 'invalid_arguments: books_exchange_rate must be positive';
  END IF;

  SELECT g.profile_id INTO v_from_profile
  FROM public.pp_people_group g
  WHERE g.id = p_customer_group_id
    AND g.tenant_id = p_tenant_id
    AND g.type = 'customer'
    AND g.deleted_at IS NULL;

  IF v_from_profile IS NULL THEN
    RAISE EXCEPTION 'invalid_state: customer group % has no profile', p_customer_group_id;
  END IF;

  v_to_profile := public._kernel_tenant_mirror_profile_id(p_tenant_id);
  IF v_to_profile IS NULL THEN
    RAISE EXCEPTION 'invalid_state: tenant self profile missing';
  END IF;

  v_bdt_total := round(v_weight * v_rate_per_kg * v_fx_rate, 2);
  v_note := nullif(btrim(coalesce(p_note, '')), '');
  v_desc := format(
    'AR Cargo (%s kg @ %s %s/kg × %s)',
    round(v_weight, 4),
    round(v_rate_per_kg, 4),
    v_txn_ccy,
    round(v_fx_rate, 4)
  );

  v_payload := jsonb_build_object(
    'tenant_id', p_tenant_id,
    'kind', 'proxy_purchase_ar_cargo',
    'currency_code', 'BDT',
    'invoice_date', COALESCE(p_invoice_date, CURRENT_DATE),
    'from_profile_id', v_from_profile,
    'to_profile_id', v_to_profile,
    'counterparty_profile_id', v_from_profile,
    'source_type', 'proxy_purchase',
    'note', v_note,
    'meta', jsonb_build_object(
      'pp_customer_group_id', p_customer_group_id,
      'weight_kg', v_weight,
      'cargo_rate_per_kg', v_rate_per_kg,
      'txn_currency_code', v_txn_ccy,
      'books_exchange_rate', v_fx_rate
    ),
    'lines', jsonb_build_array(
      jsonb_build_object(
        'item_kind', 'charge',
        'description', v_desc,
        'quantity', v_weight,
        'unit_price', round(v_rate_per_kg * v_fx_rate, 4),
        'line_total', v_bdt_total,
        'meta', jsonb_build_object(
          'weight_kg', v_weight,
          'cargo_rate_per_kg', v_rate_per_kg,
          'txn_currency_code', v_txn_ccy,
          'books_exchange_rate', v_fx_rate
        )
      )
    )
  );

  v_result := public.rpc_create_bill(v_payload);
  v_bill_id := nullif(v_result->>'bill_id', '')::bigint;

  IF v_bill_id IS NULL THEN
    RAISE EXCEPTION 'create_bill_failed: missing bill_id';
  END IF;

  IF p_bundle_id IS NOT NULL THEN
    PERFORM public.rpc_add_bills_to_bundle(p_tenant_id, p_bundle_id, ARRAY[v_bill_id]);
  END IF;

  RETURN v_result || jsonb_build_object(
    'pp_customer_group_id', p_customer_group_id,
    'weight_kg', v_weight,
    'cargo_rate_per_kg', v_rate_per_kg,
    'txn_currency_code', v_txn_ccy,
    'books_exchange_rate', v_fx_rate,
    'total_amount', v_bdt_total
  );
END;
$$;

CREATE OR REPLACE FUNCTION "public"."update_pp_ar_cargo_bill_draft"(
    "p_tenant_id" bigint,
    "p_bill_id" bigint,
    "p_weight_kg" numeric,
    "p_cargo_rate_per_kg" numeric,
    "p_txn_currency_code" "text",
    "p_books_exchange_rate" numeric,
    "p_note" "text" DEFAULT NULL::"text",
    "p_invoice_date" "date" DEFAULT NULL::"date"
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_bill          money_kernel.bills;
  v_txn_ccy       text;
  v_weight        numeric;
  v_rate_per_kg   numeric;
  v_fx_rate       numeric;
  v_bdt_total     numeric;
  v_note          text;
  v_desc          text;
  v_payload       jsonb;
  v_result        jsonb;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  SELECT * INTO v_bill
  FROM money_kernel.bills b
  WHERE b.id = p_bill_id
    AND b.tenant_id = p_tenant_id
    AND b.kind = 'proxy_purchase_ar_cargo'
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: proxy purchase AR cargo bill %', p_bill_id USING ERRCODE = 'P0002';
  END IF;

  IF v_bill.status <> 'draft' THEN
    RAISE EXCEPTION 'invalid_state: only draft bills can be updated (got %)', v_bill.status;
  END IF;

  v_weight := coalesce(p_weight_kg, 0);
  IF v_weight <= 0 THEN
    RAISE EXCEPTION 'invalid_arguments: weight_kg must be positive';
  END IF;

  v_rate_per_kg := coalesce(p_cargo_rate_per_kg, 0);
  IF v_rate_per_kg <= 0 THEN
    RAISE EXCEPTION 'invalid_arguments: cargo_rate_per_kg must be positive';
  END IF;

  v_txn_ccy := upper(btrim(coalesce(p_txn_currency_code, 'BDT')));
  IF NOT EXISTS (SELECT 1 FROM public.global_currencies c WHERE c.code = v_txn_ccy) THEN
    RAISE EXCEPTION 'invalid_arguments: currency % not in global_currencies', v_txn_ccy;
  END IF;

  v_fx_rate := CASE
    WHEN v_txn_ccy = 'BDT' THEN 1
    ELSE coalesce(p_books_exchange_rate, 0)
  END;
  IF v_fx_rate <= 0 THEN
    RAISE EXCEPTION 'invalid_arguments: books_exchange_rate must be positive';
  END IF;

  v_bdt_total := round(v_weight * v_rate_per_kg * v_fx_rate, 2);
  v_note := nullif(btrim(coalesce(p_note, '')), '');
  v_desc := format(
    'AR Cargo (%s kg @ %s %s/kg × %s)',
    round(v_weight, 4),
    round(v_rate_per_kg, 4),
    v_txn_ccy,
    round(v_fx_rate, 4)
  );

  v_payload := jsonb_build_object(
    'currency_code', 'BDT',
    'invoice_date', COALESCE(p_invoice_date, v_bill.invoice_date),
    'note', v_note,
    'meta', COALESCE(v_bill.meta, '{}'::jsonb) || jsonb_build_object(
      'weight_kg', v_weight,
      'cargo_rate_per_kg', v_rate_per_kg,
      'txn_currency_code', v_txn_ccy,
      'books_exchange_rate', v_fx_rate
    ),
    'lines', jsonb_build_array(
      jsonb_build_object(
        'item_kind', 'charge',
        'description', v_desc,
        'quantity', v_weight,
        'unit_price', round(v_rate_per_kg * v_fx_rate, 4),
        'line_total', v_bdt_total,
        'meta', jsonb_build_object(
          'weight_kg', v_weight,
          'cargo_rate_per_kg', v_rate_per_kg,
          'txn_currency_code', v_txn_ccy,
          'books_exchange_rate', v_fx_rate
        )
      )
    )
  );

  v_result := public.rpc_update_draft_bill_v2(p_tenant_id, p_bill_id, v_payload);

  RETURN v_result || jsonb_build_object(
    'weight_kg', v_weight,
    'cargo_rate_per_kg', v_rate_per_kg,
    'txn_currency_code', v_txn_ccy,
    'books_exchange_rate', v_fx_rate,
    'total_amount', v_bdt_total
  );
END;
$$;

CREATE OR REPLACE FUNCTION "public"."get_pp_ar_cargo_bill"(
    "p_tenant_id" bigint,
    "p_bill_id" bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_bill          money_kernel.bills;
  v_customer_id   bigint;
  v_customer_name text;
  v_bundles       jsonb;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_bill
  FROM money_kernel.bills b
  WHERE b.id = p_bill_id
    AND b.tenant_id = p_tenant_id
    AND b.kind = 'proxy_purchase_ar_cargo';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: proxy purchase AR cargo bill %', p_bill_id USING ERRCODE = 'P0002';
  END IF;

  v_customer_id := nullif(v_bill.meta->>'pp_customer_group_id', '')::bigint;

  SELECT g.name INTO v_customer_name
  FROM public.pp_people_group g
  WHERE g.tenant_id = p_tenant_id
    AND g.type = 'customer'
    AND g.deleted_at IS NULL
    AND (g.id = v_customer_id OR (v_customer_id IS NULL AND g.profile_id = v_bill.counterparty_profile_id))
  LIMIT 1;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'bundle_id', bb.id,
        'bundle_no', bb.bundle_no,
        'title', bb.title,
        'status', bb.status
      )
      ORDER BY bb.id DESC
    ),
    '[]'::jsonb
  )
  INTO v_bundles
  FROM money_kernel.bill_bundle_items bi
  JOIN money_kernel.bill_bundles bb
    ON bb.id = bi.bundle_id
    AND bb.tenant_id = bi.tenant_id
    AND bb.status <> 'voided'
  WHERE bi.tenant_id = p_tenant_id
    AND bi.bill_id = p_bill_id;

  RETURN jsonb_build_object(
    'bill', jsonb_build_object(
      'bill_id', v_bill.id,
      'kind', v_bill.kind,
      'status', v_bill.status,
      'invoice_no', v_bill.invoice_no,
      'invoice_date', v_bill.invoice_date,
      'currency_code', v_bill.currency_code,
      'total_amount', v_bill.total_amount,
      'paid_amount', v_bill.paid_amount,
      'due_amount', v_bill.due_amount,
      'note', v_bill.note,
      'meta', COALESCE(v_bill.meta, '{}'::jsonb),
      'counterparty_profile_id', v_bill.counterparty_profile_id,
      'pp_customer_group_id', v_customer_id,
      'customer_group_name', v_customer_name
    ),
    'bundles', v_bundles
  );
END;
$$;

GRANT EXECUTE ON FUNCTION "public"."list_pp_ar_bills"(bigint, bigint, text, text, integer) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION "public"."list_pp_ar_bills_for_customer_page"(
    "p_tenant_id" bigint,
    "p_search" "text" DEFAULT NULL::"text",
    "p_status_bucket" "text" DEFAULT NULL::"text",
    "p_kind" "text" DEFAULT 'all'::"text",
    "p_limit" integer DEFAULT 25,
    "p_cursor_id" bigint DEFAULT NULL::bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_group_id bigint;
  v_limit integer;
  v_search text;
  v_bucket text;
  v_kind text;
  v_data jsonb;
  v_fetched integer;
  v_has_more boolean := false;
  v_next_cursor bigint := NULL;
BEGIN
  SELECT r.people_group_id INTO v_group_id
  FROM public._pp_resolve_proxy_customer_member(p_tenant_id) r
  LIMIT 1;

  IF v_group_id IS NULL THEN
    RAISE EXCEPTION 'Proxy customer membership required' USING ERRCODE = '42501';
  END IF;

  v_limit := greatest(1, least(COALESCE(p_limit, 25), 100));
  v_search := nullif(btrim(COALESCE(p_search, '')), '');
  v_bucket := nullif(lower(btrim(COALESCE(p_status_bucket, ''))), '');
  IF v_bucket = 'all' THEN
    v_bucket := NULL;
  END IF;
  v_kind := nullif(lower(btrim(COALESCE(p_kind, 'all'))), '');

  IF v_bucket IS NOT NULL AND v_bucket NOT IN ('draft', 'issued', 'paid') THEN
    RAISE EXCEPTION 'invalid_arguments: status_bucket must be draft, issued, paid, or all';
  END IF;

  IF v_kind IS NOT NULL AND v_kind NOT IN ('all', 'proxy_purchase_ar', 'proxy_purchase_ar_cargo') THEN
    RAISE EXCEPTION 'invalid_arguments: p_kind must be all, proxy_purchase_ar, or proxy_purchase_ar_cargo';
  END IF;

  SELECT COALESCE(jsonb_agg(q.row_json ORDER BY q.bill_id DESC), '[]'::jsonb)
  INTO v_data
  FROM (
    SELECT
      b.id AS bill_id,
      jsonb_build_object(
        'bill_id', b.id,
        'kind', b.kind,
        'status', b.status,
        'invoice_no', b.invoice_no,
        'invoice_date', b.invoice_date,
        'currency_code', b.currency_code,
        'total_amount', b.total_amount,
        'paid_amount', b.paid_amount,
        'due_amount', b.due_amount,
        'note', b.note,
        'meta', b.meta,
        'counterparty_profile_id', b.counterparty_profile_id,
        'pp_customer_group_id', COALESCE(
          nullif(b.meta->>'pp_customer_group_id', '')::bigint,
          cg.id
        ),
        'customer_group_name', cg.name,
        'pp_store_host', b.meta->>'pp_store_host',
        'pp_origin_order_number', b.meta->>'pp_origin_order_number',
        'pp_ar_bill_group_key', b.meta->>'pp_ar_bill_group_key',
        'pp_is_group_charges_bill', COALESCE((b.meta->>'pp_is_group_charges_bill')::boolean, false),
        'bundles', COALESCE(bnd.bundles, '[]'::jsonb),
        'created_at', b.created_at,
        'updated_at', b.updated_at
      ) AS row_json
    FROM money_kernel.bills b
    LEFT JOIN public.pp_people_group cg
      ON cg.tenant_id = b.tenant_id
      AND cg.type = 'customer'
      AND cg.deleted_at IS NULL
      AND (
        cg.id = nullif(b.meta->>'pp_customer_group_id', '')::bigint
        OR (
          nullif(b.meta->>'pp_customer_group_id', '') IS NULL
          AND cg.profile_id = b.counterparty_profile_id
        )
      )
    LEFT JOIN LATERAL (
      SELECT COALESCE(
        jsonb_agg(
          jsonb_build_object(
            'bundle_id', bb.id,
            'bundle_no', bb.bundle_no,
            'title', bb.title,
            'status', bb.status
          )
          ORDER BY bb.id DESC
        ),
        '[]'::jsonb
      ) AS bundles
      FROM money_kernel.bill_bundle_items bi
      JOIN money_kernel.bill_bundles bb
        ON bb.id = bi.bundle_id
        AND bb.tenant_id = bi.tenant_id
        AND bb.status <> 'voided'
      WHERE bi.tenant_id = b.tenant_id
        AND bi.bill_id = b.id
    ) bnd ON true
    WHERE b.tenant_id = p_tenant_id
      AND b.status <> 'voided'
      AND (
        (v_kind = 'all' AND b.kind IN ('proxy_purchase_ar', 'proxy_purchase_ar_cargo'))
        OR (v_kind <> 'all' AND b.kind = v_kind)
      )
      AND (
        nullif(b.meta->>'pp_customer_group_id', '')::bigint = v_group_id
        OR cg.id = v_group_id
      )
      AND (
        v_bucket IS NULL
        OR (v_bucket = 'draft' AND b.status = 'draft')
        OR (v_bucket = 'issued' AND b.status IN ('issued', 'partial'))
        OR (v_bucket = 'paid' AND b.status IN ('paid', 'written_off'))
      )
      AND (
        v_search IS NULL
        OR COALESCE(b.invoice_no, '') ILIKE '%' || v_search || '%'
        OR ('Bill #' || b.id::text) ILIKE '%' || v_search || '%'
        OR COALESCE(b.meta->>'pp_origin_order_number', '') ILIKE '%' || v_search || '%'
        OR COALESCE(b.meta->>'pp_store_host', '') ILIKE '%' || v_search || '%'
        OR EXISTS (
          SELECT 1
          FROM money_kernel.bill_bundle_items bi2
          JOIN money_kernel.bill_bundles bb2
            ON bb2.id = bi2.bundle_id
            AND bb2.tenant_id = bi2.tenant_id
            AND bb2.status <> 'voided'
          WHERE bi2.tenant_id = b.tenant_id
            AND bi2.bill_id = b.id
            AND COALESCE(bb2.bundle_no, '') ILIKE '%' || v_search || '%'
        )
        OR EXISTS (
          SELECT 1
          FROM money_kernel.bill_lines bl2
          JOIN public.pp_order_lines ol2
            ON bl2.source_id ~ '^[0-9]+$'
            AND ol2.id = bl2.source_id::bigint
            AND ol2.tenant_id = b.tenant_id
            AND ol2.deleted_at IS NULL
          LEFT JOIN public.pp_purchase_requests req2
            ON req2.id = ol2.purchase_request_id
            AND req2.tenant_id = b.tenant_id
            AND req2.deleted_at IS NULL
          WHERE bl2.tenant_id = b.tenant_id
            AND bl2.bill_id = b.id
            AND bl2.source_entity = 'pp_order_line'
            AND (
              ol2.url ILIKE '%' || v_search || '%'
              OR COALESCE(req2.request_number, '') ILIKE '%' || v_search || '%'
            )
        )
      )
      AND (p_cursor_id IS NULL OR b.id < p_cursor_id)
    ORDER BY b.id DESC
    LIMIT v_limit + 1
  ) q;

  v_fetched := COALESCE(jsonb_array_length(v_data), 0);
  IF v_fetched > v_limit THEN
    v_has_more := true;
    v_data := COALESCE(
      (
        SELECT jsonb_agg(elem ORDER BY (elem->>'bill_id')::bigint DESC)
        FROM (
          SELECT elem
          FROM jsonb_array_elements(v_data) AS elem
          LIMIT v_limit
        ) trimmed
      ),
      '[]'::jsonb
    );
  END IF;

  IF v_has_more AND COALESCE(jsonb_array_length(v_data), 0) > 0 THEN
    v_next_cursor := (v_data->(jsonb_array_length(v_data) - 1)->>'bill_id')::bigint;
  END IF;

  RETURN jsonb_build_object(
    'data', v_data,
    'meta', jsonb_build_object(
      'has_more', v_has_more,
      'next_cursor', v_next_cursor
    )
  );
END;
$$;

ALTER FUNCTION "public"."list_pp_ar_bills_for_customer_page"(
    bigint, text, text, text, integer, bigint
) OWNER TO "postgres";

GRANT EXECUTE ON FUNCTION "public"."list_pp_ar_bills_for_customer_page"(
    bigint, text, text, text, integer, bigint
) TO "anon", "authenticated", "service_role";

CREATE OR REPLACE FUNCTION "public"."get_pp_ar_bill_for_customer_print"(
    "p_tenant_id" bigint,
    "p_bill_id" bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_group_id      bigint;
  v_bill          money_kernel.bills;
  v_meta          jsonb;
  v_txn_ccy       text;
  v_rate          numeric;
  v_shipping_fee  numeric;
  v_tax_fee       numeric;
  v_other_fee     numeric;
  v_lines         jsonb;
BEGIN
  SELECT r.people_group_id INTO v_group_id
  FROM public._pp_resolve_proxy_customer_member(p_tenant_id) r
  LIMIT 1;

  IF v_group_id IS NULL THEN
    RAISE EXCEPTION 'Proxy customer membership required' USING ERRCODE = '42501';
  END IF;

  SELECT b.* INTO v_bill
  FROM money_kernel.bills b
  WHERE b.id = p_bill_id
    AND b.tenant_id = p_tenant_id
    AND b.status <> 'voided'
    AND b.kind IN ('proxy_purchase_ar', 'proxy_purchase_ar_cargo')
    AND (
      nullif(b.meta->>'pp_customer_group_id', '')::bigint = v_group_id
      OR EXISTS (
        SELECT 1
        FROM public.pp_people_group cg
        WHERE cg.tenant_id = b.tenant_id
          AND cg.type = 'customer'
          AND cg.deleted_at IS NULL
          AND cg.id = v_group_id
          AND cg.profile_id = b.counterparty_profile_id
      )
    );

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: proxy purchase bill %', p_bill_id USING ERRCODE = 'P0002';
  END IF;

  v_meta := COALESCE(v_bill.meta, '{}'::jsonb);

  IF v_bill.kind = 'proxy_purchase_ar_cargo' THEN
    SELECT COALESCE(
      jsonb_agg(
        jsonb_build_object(
          'id', bl.id,
          'purchase_request_id', 0,
          'pp_customer_group_id', v_group_id,
          'url', '',
          'product_name', COALESCE(nullif(btrim(bl.description), ''), 'Cargo Charge'),
          'description', bl.description,
          'image_url', NULL,
          'unit_price', bl.unit_price,
          'currency_code', upper(COALESCE(v_bill.currency_code, 'BDT')),
          'status', 'done',
          'placement_status', 'delivered',
          'needed_qty', bl.quantity,
          'placed_qty', bl.quantity,
          'local_warehouse_qty', 0,
          'delivered_qty', 0,
          'cancelled_qty', 0,
          'billed_qty', bl.quantity,
          'created_at', bl.created_at,
          'updated_at', bl.updated_at
        )
        ORDER BY bl.id ASC
      ),
      '[]'::jsonb
    )
    INTO v_lines
    FROM money_kernel.bill_lines bl
    WHERE bl.tenant_id = p_tenant_id
      AND bl.bill_id = p_bill_id;
  ELSE
    WITH bill_order_lines AS (
      SELECT
        COALESCE(
          NULLIF(bl.meta->>'pp_order_line_id', '')::bigint,
          sl.order_line_id,
          CASE WHEN bl.source_entity = 'public.pp_order_lines' THEN NULLIF(bl.source_id, '')::bigint ELSE NULL END
        ) AS order_line_id,
        SUM(bl.quantity) AS billed_qty
      FROM money_kernel.bill_lines bl
      LEFT JOIN public.pp_shipment_line sl
        ON bl.source_entity = 'public.pp_shipment_line'
        AND sl.id::text = bl.source_id
        AND sl.tenant_id = p_tenant_id
        AND sl.deleted_at IS NULL
      WHERE bl.tenant_id = p_tenant_id
        AND bl.bill_id = p_bill_id
        AND bl.source_entity IN ('public.pp_shipment_line', 'public.pp_order_lines')
      GROUP BY 1
    )
    SELECT COALESCE(
      jsonb_agg(
        jsonb_build_object(
          'id', l.id,
          'purchase_request_id', l.purchase_request_id,
          'pp_customer_group_id', l.pp_customer_group_id,
          'url', l.url,
          'product_name', l.product_name,
          'description', l.description,
          'image_url', l.image_url,
          'unit_price', l.unit_price,
          'currency_code', l.currency_code,
          'status', l.status,
          'placement_status', l.placement_status,
          'needed_qty', l.needed_qty,
          'placed_qty', l.placed_qty,
          'local_warehouse_qty', l.local_warehouse_qty,
          'delivered_qty', l.delivered_qty,
          'cancelled_qty', l.cancelled_qty,
          'billed_qty', bol.billed_qty,
          'created_at', l.created_at,
          'updated_at', l.updated_at
        )
        ORDER BY l.id ASC
      ),
      '[]'::jsonb
    )
    INTO v_lines
    FROM bill_order_lines bol
    INNER JOIN public.pp_order_lines l
      ON l.id = bol.order_line_id
      AND l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL;
  END IF;

  v_txn_ccy := COALESCE(
    nullif(upper(btrim(v_meta->>'txn_currency_code')), ''),
    nullif(upper(btrim(v_lines->0->>'currency_code')), ''),
    upper(COALESCE(v_bill.currency_code, 'BDT'))
  );

  v_rate := COALESCE(
    nullif(v_meta->>'books_exchange_rate', '')::numeric,
    CASE WHEN v_txn_ccy = 'BDT' THEN 1 ELSE 1 END
  );
  v_shipping_fee := COALESCE(nullif(v_meta->>'shipping_fee', '')::numeric, 0);
  v_tax_fee := COALESCE(nullif(v_meta->>'tax_fee', '')::numeric, 0);
  v_other_fee := COALESCE(nullif(v_meta->>'other_fee', '')::numeric, 0);

  RETURN jsonb_build_object(
    'bill', jsonb_build_object(
      'bill_id', v_bill.id,
      'kind', v_bill.kind,
      'invoice_no', v_bill.invoice_no,
      'status', v_bill.status,
      'currency_code', upper(COALESCE(v_bill.currency_code, 'BDT')),
      'note', v_bill.note,
      'invoice_date', v_bill.invoice_date,
      'due_date', v_bill.due_date,
      'total_amount', v_bill.total_amount,
      'paid_amount', v_bill.paid_amount,
      'due_amount', v_bill.due_amount,
      'profit_pct', nullif(v_meta->>'profit_pct', '')::numeric,
      'books_exchange_rate', v_rate,
      'txn_currency_code', v_txn_ccy,
      'apply_profit_on_fees', COALESCE((v_meta->>'apply_profit_on_fees')::boolean, false),
      'shipping_fee', v_shipping_fee,
      'tax_fee', v_tax_fee,
      'other_fee', v_other_fee,
      'pp_store_host', v_meta->>'pp_store_host',
      'pp_origin_order_number', v_meta->>'pp_origin_order_number'
    ),
    'lines', COALESCE(v_lines, '[]'::jsonb)
  );
END;
$$;

ALTER FUNCTION "public"."get_pp_ar_bill_for_customer_print"(bigint, bigint) OWNER TO "postgres";

GRANT ALL ON FUNCTION "public"."get_pp_ar_bill_for_customer_print"(bigint, bigint) TO "anon", "authenticated", "service_role";
GRANT EXECUTE ON FUNCTION "public"."list_pp_ar_billable_lines"(bigint, bigint) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION "public"."create_pp_cargo_bill_from_shipment"(bigint, bigint, numeric, text, text, date, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION "public"."update_pp_cargo_bill_draft"(bigint, bigint, numeric, text, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION "public"."delete_pp_cargo_bill_draft"(bigint, bigint) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION "public"."create_pp_ar_cargo_bill"(bigint, bigint, numeric, numeric, text, numeric, text, date, bigint) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION "public"."update_pp_ar_cargo_bill_draft"(bigint, bigint, numeric, numeric, text, numeric, text, date) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION "public"."get_pp_ar_cargo_bill"(bigint, bigint) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION "public"."_pp_mark_report_snapshot_stale"("p_tenant_id" bigint)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET "search_path" TO 'public', 'pg_temp'
AS $$
BEGIN
  UPDATE public.pp_report_snapshot_meta
  SET is_stale = true
  WHERE tenant_id = p_tenant_id;

  UPDATE public.pp_report_shipment_snapshot
  SET is_stale = true
  WHERE tenant_id = p_tenant_id;
END;
$$;

ALTER FUNCTION "public"."_pp_mark_report_snapshot_stale"(bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_trg_mark_report_stale_from_bills"()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
AS $$
DECLARE
  v_kind text;
  v_tenant_id bigint;
BEGIN
  v_kind := COALESCE(NEW.kind, OLD.kind);
  v_tenant_id := COALESCE(NEW.tenant_id, OLD.tenant_id);
  IF v_kind LIKE 'proxy_purchase%' AND v_tenant_id IS NOT NULL THEN
    PERFORM public._pp_mark_report_snapshot_stale(v_tenant_id);
  END IF;
  RETURN COALESCE(NEW, OLD);
END;
$$;

ALTER FUNCTION "public"."_pp_trg_mark_report_stale_from_bills"() OWNER TO "postgres";

DROP TRIGGER IF EXISTS "trg_pp_bills_mark_report_stale" ON "money_kernel"."bills";
CREATE TRIGGER "trg_pp_bills_mark_report_stale"
  AFTER INSERT OR UPDATE OR DELETE ON "money_kernel"."bills"
  FOR EACH ROW
  EXECUTE FUNCTION "public"."_pp_trg_mark_report_stale_from_bills"();

CREATE OR REPLACE FUNCTION "public"."_pp_trg_mark_report_stale_from_bundles"()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
AS $$
DECLARE
  v_tenant_id bigint;
BEGIN
  v_tenant_id := COALESCE(NEW.tenant_id, OLD.tenant_id);
  IF v_tenant_id IS NOT NULL THEN
    PERFORM public._pp_mark_report_snapshot_stale(v_tenant_id);
  END IF;
  RETURN COALESCE(NEW, OLD);
END;
$$;

ALTER FUNCTION "public"."_pp_trg_mark_report_stale_from_bundles"() OWNER TO "postgres";

DROP TRIGGER IF EXISTS "trg_pp_bill_bundles_mark_report_stale" ON "money_kernel"."bill_bundles";
CREATE TRIGGER "trg_pp_bill_bundles_mark_report_stale"
  AFTER INSERT OR UPDATE OR DELETE ON "money_kernel"."bill_bundles"
  FOR EACH ROW
  EXECUTE FUNCTION "public"."_pp_trg_mark_report_stale_from_bundles"();

CREATE OR REPLACE FUNCTION "public"."_pp_trg_mark_report_stale"()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET "search_path" TO 'public', 'pg_temp'
AS $$
DECLARE
  v_tenant_id bigint;
BEGIN
  v_tenant_id := COALESCE(NEW.tenant_id, OLD.tenant_id);
  IF v_tenant_id IS NOT NULL THEN
    PERFORM public._pp_mark_report_snapshot_stale(v_tenant_id);
  END IF;
  RETURN COALESCE(NEW, OLD);
END;
$$;

ALTER FUNCTION "public"."_pp_trg_mark_report_stale"() OWNER TO "postgres";

DROP TRIGGER IF EXISTS "trg_pp_order_lines_mark_report_stale" ON "public"."pp_order_lines";
CREATE TRIGGER "trg_pp_order_lines_mark_report_stale"
  AFTER INSERT OR UPDATE OR DELETE ON "public"."pp_order_lines"
  FOR EACH ROW
  EXECUTE FUNCTION "public"."_pp_trg_mark_report_stale"();

DROP TRIGGER IF EXISTS "trg_pp_shipment_line_mark_report_stale" ON "public"."pp_shipment_line";
CREATE TRIGGER "trg_pp_shipment_line_mark_report_stale"
  AFTER INSERT OR UPDATE OR DELETE ON "public"."pp_shipment_line"
  FOR EACH ROW
  EXECUTE FUNCTION "public"."_pp_trg_mark_report_stale"();

DROP TRIGGER IF EXISTS "trg_pp_shipment_mark_report_stale" ON "public"."pp_shipment";
CREATE TRIGGER "trg_pp_shipment_mark_report_stale"
  AFTER INSERT OR UPDATE OR DELETE ON "public"."pp_shipment"
  FOR EACH ROW
  EXECUTE FUNCTION "public"."_pp_trg_mark_report_stale"();

DROP TRIGGER IF EXISTS "trg_pp_people_group_mark_report_stale" ON "public"."pp_people_group";
CREATE TRIGGER "trg_pp_people_group_mark_report_stale"
  AFTER INSERT OR UPDATE OR DELETE ON "public"."pp_people_group"
  FOR EACH ROW
  EXECUTE FUNCTION "public"."_pp_trg_mark_report_stale"();

CREATE OR REPLACE FUNCTION "public"."_pp_trg_sync_order_line_from_shipment_line"()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET "search_path" TO 'public', 'pg_temp'
AS $$
DECLARE
  v_tenant_id bigint;
  v_line_id bigint;
BEGIN
  v_tenant_id := COALESCE(NEW.tenant_id, OLD.tenant_id);
  v_line_id := COALESCE(NEW.order_line_id, OLD.order_line_id);
  IF v_tenant_id IS NOT NULL AND v_line_id IS NOT NULL THEN
    PERFORM public.pp_recompute_order_line_placement(v_tenant_id, v_line_id);
  END IF;
  RETURN COALESCE(NEW, OLD);
END;
$$;

ALTER FUNCTION "public"."_pp_trg_sync_order_line_from_shipment_line"() OWNER TO "postgres";

DROP TRIGGER IF EXISTS "trg_pp_shipment_line_sync_order_line" ON "public"."pp_shipment_line";
CREATE TRIGGER "trg_pp_shipment_line_sync_order_line"
  AFTER INSERT OR UPDATE OR DELETE ON "public"."pp_shipment_line"
  FOR EACH ROW
  EXECUTE FUNCTION "public"."_pp_trg_sync_order_line_from_shipment_line"();

CREATE OR REPLACE FUNCTION "public"."_pp_trg_sync_order_lines_from_shipment"()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET "search_path" TO 'public', 'pg_temp'
AS $$
DECLARE
  v_line_id bigint;
BEGIN
  FOR v_line_id IN
    SELECT DISTINCT sl.order_line_id
    FROM public.pp_shipment_line sl
    WHERE sl.shipment_id = NEW.id
      AND sl.tenant_id = NEW.tenant_id
      AND sl.deleted_at IS NULL
  LOOP
    PERFORM public.pp_recompute_order_line_placement(NEW.tenant_id, v_line_id);
  END LOOP;
  RETURN NEW;
END;
$$;

ALTER FUNCTION "public"."_pp_trg_sync_order_lines_from_shipment"() OWNER TO "postgres";

DROP TRIGGER IF EXISTS "trg_pp_shipment_sync_order_lines" ON "public"."pp_shipment";
CREATE TRIGGER "trg_pp_shipment_sync_order_lines"
  AFTER UPDATE OF "status", "deleted_at" ON "public"."pp_shipment"
  FOR EACH ROW
  WHEN (NEW.status IS DISTINCT FROM OLD.status OR NEW.deleted_at IS DISTINCT FROM OLD.deleted_at)
  EXECUTE FUNCTION "public"."_pp_trg_sync_order_lines_from_shipment"();

CREATE OR REPLACE FUNCTION "public"."_pp_auto_upsert_draft_ap_bill_for_order_host"(
    "p_tenant_id" bigint,
    "p_supplier_group_id" bigint,
    "p_store_host" "text",
    "p_origin_order_number" "text"
) RETURNS bigint
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_origin          text := NULLIF(btrim(COALESCE(p_origin_order_number, '')), '');
  v_store_host      text := NULLIF(btrim(COALESCE(p_store_host, '')), '');
  v_draft_bill_id   bigint;
  v_draft_ccy       text;
  v_draft_note      text;
  v_draft_date      date;
  v_ship_fee        numeric := 0;
  v_tax_fee         numeric := 0;
  v_other_fee       numeric := 0;
  v_line_ids        bigint[] := ARRAY[]::bigint[];
  v_quantities      jsonb := '{}'::jsonb;
  v_web_prices      jsonb := '{}'::jsonb;
  v_currency_code   text;
  v_res             jsonb;
  r                 record;
BEGIN
  IF p_supplier_group_id IS NULL OR v_origin IS NULL THEN
    RETURN NULL;
  END IF;

  -- Placement already checked tenant membership. Bind the books tenant when the
  -- request has no session tenant so the draft bill can be saved.
  IF public.auth_tenant_id() IS NULL THEN
    PERFORM set_config('request.jwt.claim.tenant_id', p_tenant_id::text, true);
  END IF;

  SELECT b.id, b.currency_code, b.note, b.invoice_date
  INTO v_draft_bill_id, v_draft_ccy, v_draft_note, v_draft_date
  FROM money_kernel.bills b
  WHERE b.tenant_id = p_tenant_id
    AND b.kind = 'proxy_purchase_ap'
    AND b.status = 'draft'
    AND (b.meta->>'pp_supplier_group_id') ~ '^[0-9]+$'
    AND (b.meta->>'pp_supplier_group_id')::bigint = p_supplier_group_id
    AND b.meta->>'pp_origin_order_number' = v_origin
    AND NULLIF(btrim(COALESCE(b.meta->>'pp_store_host', '')), '') IS NOT DISTINCT FROM v_store_host
  ORDER BY b.id DESC
  LIMIT 1;

  FOR r IN
    SELECT
      b.order_line_id,
      SUM(b.placed_qty) AS placed_qty,
      (ARRAY_AGG(b.web_purchase_price ORDER BY b.id DESC))[1] AS effective_price,
      (ARRAY_AGG(UPPER(btrim(COALESCE(NULLIF(b.currency_code, ''), NULLIF(l.currency_code, ''), 'GBP'))) ORDER BY b.id DESC))[1] AS ccy
    FROM public.pp_purchase_batches b
    INNER JOIN public.pp_order_lines l
      ON l.id = b.order_line_id
      AND l.tenant_id = b.tenant_id
      AND l.deleted_at IS NULL
    WHERE b.tenant_id = p_tenant_id
      AND b.pp_supplier_group_id = p_supplier_group_id
      AND b.origin_order_number = v_origin
      AND public._pp_order_line_url_host(l.url) IS NOT DISTINCT FROM v_store_host
      AND b.deleted_at IS NULL
      AND b.placed_qty > 0
      AND b.web_purchase_price IS NOT NULL
      AND b.web_purchase_price > 0
      AND NOT EXISTS (
        SELECT 1
        FROM money_kernel.bill_lines bl
        INNER JOIN money_kernel.bills mb
          ON mb.tenant_id = bl.tenant_id
          AND mb.id = bl.bill_id
        WHERE bl.tenant_id = p_tenant_id
          AND mb.kind = 'proxy_purchase_ap'
          AND mb.status <> 'voided'
          AND (
            mb.status <> 'draft'
            OR mb.id IS DISTINCT FROM v_draft_bill_id
          )
          AND (
            (bl.source_entity IN ('public.pp_purchase_batches', 'pp_purchase_batches') AND bl.source_id = b.id::text)
            OR (bl.source_entity IN ('public.pp_order_lines', 'pp_order_lines') AND bl.source_id = b.order_line_id::text)
          )
      )
    GROUP BY b.order_line_id
    ORDER BY b.order_line_id
  LOOP
    v_line_ids := array_append(v_line_ids, r.order_line_id);
    v_quantities := v_quantities || jsonb_build_object(r.order_line_id::text, r.placed_qty);
    v_web_prices := v_web_prices || jsonb_build_object(r.order_line_id::text, r.effective_price);
    IF v_currency_code IS NULL THEN
      v_currency_code := r.ccy;
    END IF;
  END LOOP;

  IF cardinality(v_line_ids) = 0 THEN
    IF v_draft_bill_id IS NOT NULL THEN
      BEGIN
        PERFORM public.delete_pp_ap_bill_draft(p_tenant_id, v_draft_bill_id);
      EXCEPTION
        WHEN OTHERS THEN
          IF SQLERRM LIKE 'access_denied:%' THEN
            RETURN v_draft_bill_id;
          END IF;
          RAISE;
      END;
    END IF;
    RETURN NULL;
  END IF;

  IF v_draft_bill_id IS NULL THEN
    BEGIN
      v_res := public.create_pp_ap_bill_from_lines(
        p_tenant_id,
        v_line_ids,
        COALESCE(v_currency_code, 'GBP'),
        NULL,
        v_quantities,
        v_web_prices,
        0, 0, 0,
        NULL
      );
      RETURN NULLIF(v_res->>'bill_id', '')::bigint;
    EXCEPTION
      WHEN OTHERS THEN
        IF SQLERRM LIKE 'access_denied:%' THEN
          RETURN NULL;
        END IF;
        RAISE;
    END;
  ELSE
    SELECT
      COALESCE(SUM(CASE WHEN bl.meta->>'kind' = 'store_shipping_fee' THEN bl.line_total ELSE 0 END), 0),
      COALESCE(SUM(CASE WHEN bl.meta->>'kind' = 'store_tax_fee' THEN bl.line_total ELSE 0 END), 0),
      COALESCE(SUM(CASE WHEN bl.meta->>'kind' = 'store_other_fee' THEN bl.line_total ELSE 0 END), 0)
    INTO v_ship_fee, v_tax_fee, v_other_fee
    FROM money_kernel.bill_lines bl
    WHERE bl.tenant_id = p_tenant_id
      AND bl.bill_id = v_draft_bill_id;

    BEGIN
      PERFORM public.update_pp_ap_bill_draft(
        p_tenant_id,
        v_draft_bill_id,
        v_line_ids,
        COALESCE(v_draft_ccy, v_currency_code, 'GBP'),
        v_draft_note,
        v_draft_date,
        v_quantities,
        v_web_prices,
        v_ship_fee,
        v_tax_fee,
        v_other_fee,
        NULL
      );
      RETURN v_draft_bill_id;
    EXCEPTION
      WHEN OTHERS THEN
        IF SQLERRM LIKE 'access_denied:%' THEN
          RETURN v_draft_bill_id;
        END IF;
        RAISE;
    END;
  END IF;
END;
$$;

ALTER FUNCTION "public"."_pp_auto_upsert_draft_ap_bill_for_order_host"(bigint, bigint, "text", "text") OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_auto_upsert_draft_ap_bill_for_order"(
    "p_tenant_id" bigint,
    "p_supplier_group_id" bigint,
    "p_origin_order_number" "text"
) RETURNS bigint
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_origin  text := NULLIF(btrim(COALESCE(p_origin_order_number, '')), '');
  v_host    text;
  v_last_id bigint;
BEGIN
  IF p_supplier_group_id IS NULL OR v_origin IS NULL THEN
    RETURN NULL;
  END IF;

  FOR v_host IN
    SELECT DISTINCT public._pp_order_line_url_host(l.url) AS store_host
    FROM public.pp_purchase_batches b
    INNER JOIN public.pp_order_lines l
      ON l.id = b.order_line_id
      AND l.tenant_id = b.tenant_id
      AND l.deleted_at IS NULL
    WHERE b.tenant_id = p_tenant_id
      AND b.pp_supplier_group_id = p_supplier_group_id
      AND b.origin_order_number = v_origin
      AND b.deleted_at IS NULL
      AND b.placed_qty > 0
      AND b.web_purchase_price IS NOT NULL
      AND b.web_purchase_price > 0
  LOOP
    v_last_id := public._pp_auto_upsert_draft_ap_bill_for_order_host(
      p_tenant_id,
      p_supplier_group_id,
      v_host,
      v_origin
    );
  END LOOP;

  RETURN v_last_id;
END;
$$;

ALTER FUNCTION "public"."_pp_auto_upsert_draft_ap_bill_for_order"(bigint, bigint, "text") OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_trg_auto_draft_ap_from_batch"()
RETURNS trigger
LANGUAGE "plpgsql"
SECURITY DEFINER
SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
AS $$
DECLARE
  v_store_host  text;
  v_old_origin  text;
  v_new_origin  text;
  v_old_ok      boolean := false;
  v_new_ok      boolean := false;
BEGIN
  SELECT public._pp_order_line_url_host(l.url)
  INTO v_store_host
  FROM public.pp_order_lines l
  WHERE l.id = NEW.order_line_id
    AND l.tenant_id = NEW.tenant_id
    AND l.deleted_at IS NULL;

  v_new_origin := NULLIF(btrim(COALESCE(NEW.origin_order_number, '')), '');
  v_new_ok := (
    NEW.deleted_at IS NULL
    AND NEW.placed_qty > 0
    AND NEW.web_purchase_price IS NOT NULL
    AND NEW.web_purchase_price > 0
    AND NEW.pp_supplier_group_id IS NOT NULL
    AND v_new_origin IS NOT NULL
  );

  IF TG_OP = 'UPDATE' THEN
    v_old_origin := NULLIF(btrim(COALESCE(OLD.origin_order_number, '')), '');
    v_old_ok := (
      OLD.deleted_at IS NULL
      AND OLD.placed_qty > 0
      AND OLD.web_purchase_price IS NOT NULL
      AND OLD.web_purchase_price > 0
      AND OLD.pp_supplier_group_id IS NOT NULL
      AND v_old_origin IS NOT NULL
    );

    IF v_old_ok AND (
      NOT v_new_ok
      OR OLD.pp_supplier_group_id IS DISTINCT FROM NEW.pp_supplier_group_id
      OR v_old_origin IS DISTINCT FROM v_new_origin
    ) THEN
      PERFORM public._pp_sync_order_line_from_batches(OLD.tenant_id, OLD.order_line_id);
      PERFORM public._pp_auto_upsert_draft_ap_bill_for_order_host(
        OLD.tenant_id,
        OLD.pp_supplier_group_id,
        v_store_host,
        v_old_origin
      );
    END IF;
  END IF;

  IF v_new_ok THEN
    PERFORM public._pp_sync_order_line_from_batches(NEW.tenant_id, NEW.order_line_id);

    PERFORM public._pp_auto_upsert_draft_ap_bill_for_order_host(
      NEW.tenant_id,
      NEW.pp_supplier_group_id,
      v_store_host,
      v_new_origin
    );
  END IF;

  RETURN NEW;
END;
$$;

ALTER FUNCTION "public"."_pp_trg_auto_draft_ap_from_batch"() OWNER TO "postgres";

DROP TRIGGER IF EXISTS "trg_pp_purchase_batches_auto_draft_ap" ON "public"."pp_purchase_batches";
CREATE TRIGGER "trg_pp_purchase_batches_auto_draft_ap"
  AFTER INSERT OR UPDATE OF "placed_qty", "web_purchase_price", "origin_order_number", "pp_supplier_group_id", "deleted_at"
  ON "public"."pp_purchase_batches"
  FOR EACH ROW
  EXECUTE FUNCTION "public"."_pp_trg_auto_draft_ap_from_batch"();

CREATE OR REPLACE FUNCTION "public"."_refresh_pp_billing_snapshots_core"(
  "p_tenant_id" bigint,
  "p_only_if_stale" boolean DEFAULT false
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
AS $$
DECLARE
  v_now                   timestamptz := now();
  v_uid                   uuid := auth.uid();
  v_is_stale              boolean;
  v_existing_refreshed_at timestamptz;
  v_existing_refreshed_by uuid;
  v_ap_rows               integer := 0;
  v_cust_rows             integer := 0;
  v_kpis                  jsonb;
  v_paid_by_ccy           jsonb;
  v_cust_totals           record;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext('pp_report_snapshot:' || p_tenant_id::text));

  IF p_only_if_stale THEN
    SELECT m.is_stale, m.refreshed_at, m.refreshed_by
    INTO v_is_stale, v_existing_refreshed_at, v_existing_refreshed_by
    FROM public.pp_report_snapshot_meta m
    WHERE m.tenant_id = p_tenant_id;

    IF FOUND AND NOT COALESCE(v_is_stale, true) THEN
      RETURN jsonb_build_object(
        'refreshed_at', v_existing_refreshed_at,
        'refreshed_by', v_existing_refreshed_by,
        'skipped', true
      );
    END IF;
  END IF;

  -- 1. Recompute AP Bill Snapshots
  DELETE FROM public.pp_report_ap_bill_snapshot s
  WHERE s.tenant_id = p_tenant_id
    AND NOT EXISTS (
      SELECT 1
      FROM money_kernel.bills b
      WHERE b.tenant_id = p_tenant_id
        AND b.id = s.ap_bill_id
        AND b.kind = 'proxy_purchase_ap'
        AND b.status <> 'voided'
    );

  WITH ap_bills AS (
    SELECT
      b.id AS ap_bill_id,
      COALESCE(NULLIF(b.meta->>'pp_supplier_group_id', '')::bigint, sg.id) AS pp_supplier_group_id,
      sg2.name AS supplier_name,
      b.invoice_no,
      COALESCE(NULLIF(b.meta->>'pp_store_host', ''), 'unknown') AS store_host,
      b.currency_code,
      b.status,
      b.invoice_date,
      b.total_amount,
      b.paid_amount,
      b.due_amount
    FROM money_kernel.bills b
    LEFT JOIN public.pp_people_group sg
      ON sg.tenant_id = b.tenant_id
      AND sg.type = 'supplier'
      AND sg.deleted_at IS NULL
      AND sg.profile_id = b.counterparty_profile_id
    LEFT JOIN public.pp_people_group sg2
      ON sg2.tenant_id = b.tenant_id
      AND sg2.id = COALESCE(NULLIF(b.meta->>'pp_supplier_group_id', '')::bigint, sg.id)
      AND sg2.deleted_at IS NULL
    WHERE b.tenant_id = p_tenant_id
      AND b.kind = 'proxy_purchase_ap'
      AND b.status <> 'voided'
  ),
  ap_line_agg AS (
    SELECT
      bl.bill_id,
      COALESCE(SUM(bl.line_total) FILTER (WHERE COALESCE(bl.meta->>'kind', '') NOT IN ('store_shipping_fee', 'store_tax_fee', 'store_other_fee')), 0) AS items_paid,
      COALESCE(SUM(bl.line_total) FILTER (WHERE bl.meta->>'kind' = 'store_shipping_fee'), 0) AS shipping_paid,
      COALESCE(SUM(bl.line_total) FILTER (WHERE bl.meta->>'kind' = 'store_tax_fee'), 0) AS tax_paid,
      COALESCE(SUM(bl.line_total) FILTER (WHERE bl.meta->>'kind' = 'store_other_fee'), 0) AS other_paid,
      COALESCE(
        jsonb_agg(
          jsonb_build_object(
            'line_id', bl.id,
            'description', bl.description,
            'qty', bl.quantity,
            'unit_price', bl.unit_price,
            'line_total', bl.line_total,
            'kind', COALESCE(bl.meta->>'kind', 'item')
          )
          ORDER BY bl.line_no ASC, bl.id ASC
        ),
        '[]'::jsonb
      ) AS lines_json
    FROM money_kernel.bill_lines bl
    INNER JOIN ap_bills ab ON ab.ap_bill_id = bl.bill_id
    WHERE bl.tenant_id = p_tenant_id
    GROUP BY bl.bill_id
  ),
  ar_alloc_by_ap AS (
    SELECT
      (alloc->>'ap_bill_id')::bigint AS ap_bill_id,
      COALESCE(NULLIF(arb.meta->>'pp_customer_group_id', '')::bigint, cg.id) AS pp_customer_group_id,
      COALESCE(SUM((alloc->>'amount')::numeric) FILTER (WHERE arbl.meta->>'kind' = 'store_shipping_fee'), 0) AS billed_shipping,
      COALESCE(SUM((alloc->>'amount')::numeric) FILTER (WHERE arbl.meta->>'kind' = 'store_tax_fee'), 0) AS billed_tax,
      COALESCE(SUM((alloc->>'amount')::numeric) FILTER (WHERE arbl.meta->>'kind' = 'store_other_fee'), 0) AS billed_other,
      COALESCE(SUM((alloc->>'amount')::numeric), 0) AS billed_total
    FROM money_kernel.bills arb
    INNER JOIN money_kernel.bill_lines arbl
      ON arbl.tenant_id = arb.tenant_id
      AND arbl.bill_id = arb.id
    CROSS JOIN LATERAL jsonb_array_elements(COALESCE(arbl.meta->'ap_bill_allocations', '[]'::jsonb)) AS alloc
    LEFT JOIN public.pp_people_group cg
      ON cg.tenant_id = arb.tenant_id
      AND cg.type = 'customer'
      AND cg.deleted_at IS NULL
      AND cg.profile_id = arb.counterparty_profile_id
    WHERE arb.tenant_id = p_tenant_id
      AND arb.kind = 'proxy_purchase_ar'
      AND arb.status NOT IN ('voided', 'draft')
      AND arbl.meta->>'kind' IN ('store_shipping_fee', 'store_tax_fee', 'store_other_fee')
      AND NULLIF(alloc->>'ap_bill_id', '') IS NOT NULL
    GROUP BY (alloc->>'ap_bill_id')::bigint, COALESCE(NULLIF(arb.meta->>'pp_customer_group_id', '')::bigint, cg.id)
  ),
  ar_alloc_totals AS (
    SELECT
      ap_bill_id,
      COALESCE(SUM(billed_total), 0) AS total_extras_collected_ar
    FROM ar_alloc_by_ap
    GROUP BY ap_bill_id
  ),
  ap_cust_lines AS (
    SELECT
      bl.bill_id AS ap_bill_id,
      ol.pp_customer_group_id,
      COALESCE(cg.name, 'Customer #' || ol.pp_customer_group_id::text) AS customer_name,
      COUNT(DISTINCT ol.id)::int AS items_count,
      COALESCE(SUM(bl.line_total), 0) AS items_source_cost
    FROM money_kernel.bill_lines bl
    INNER JOIN ap_bills ab ON ab.ap_bill_id = bl.bill_id
    INNER JOIN public.pp_order_lines ol
      ON ol.tenant_id = bl.tenant_id
      AND ol.id::text = bl.source_id
      AND ol.deleted_at IS NULL
    LEFT JOIN public.pp_people_group cg
      ON cg.tenant_id = ol.tenant_id
      AND cg.id = ol.pp_customer_group_id
      AND cg.deleted_at IS NULL
    WHERE bl.tenant_id = p_tenant_id
      AND bl.source_entity = 'public.pp_order_lines'
      AND ol.pp_customer_group_id IS NOT NULL
    GROUP BY bl.bill_id, ol.pp_customer_group_id, cg.name
  ),
  ap_cust_counts AS (
    SELECT ap_bill_id, GREATEST(COUNT(*)::int, 1) AS customer_count
    FROM ap_cust_lines
    GROUP BY ap_bill_id
  ),
  ap_cust_status AS (
    SELECT
      acl.ap_bill_id,
      COALESCE(
        jsonb_agg(
          jsonb_build_object(
            'pp_customer_group_id', acl.pp_customer_group_id,
            'customer_name', acl.customer_name,
            'items_count', acl.items_count,
            'items_source_cost', acl.items_source_cost,
            'expected_extras_share', round((COALESCE(la.shipping_paid, 0) + COALESCE(la.tax_paid, 0) + COALESCE(la.other_paid, 0)) / acc.customer_count, 2),
            'billed_shipping', COALESCE(aa.billed_shipping, 0),
            'billed_tax', COALESCE(aa.billed_tax, 0),
            'billed_other', COALESCE(aa.billed_other, 0),
            'billed_total', COALESCE(aa.billed_total, 0),
            'remaining_extras', GREATEST(
              0,
              round((COALESCE(la.shipping_paid, 0) + COALESCE(la.tax_paid, 0) + COALESCE(la.other_paid, 0)) / acc.customer_count, 2) - COALESCE(aa.billed_total, 0)
            )
          )
          ORDER BY acl.customer_name ASC
        ),
        '[]'::jsonb
      ) AS customer_status_json
    FROM ap_cust_lines acl
    INNER JOIN ap_cust_counts acc ON acc.ap_bill_id = acl.ap_bill_id
    LEFT JOIN ap_line_agg la ON la.bill_id = acl.ap_bill_id
    LEFT JOIN ar_alloc_by_ap aa
      ON aa.ap_bill_id = acl.ap_bill_id
      AND aa.pp_customer_group_id = acl.pp_customer_group_id
    GROUP BY acl.ap_bill_id
  )
  INSERT INTO public.pp_report_ap_bill_snapshot (
    tenant_id,
    ap_bill_id,
    pp_supplier_group_id,
    supplier_name,
    invoice_no,
    store_host,
    currency_code,
    status,
    invoice_date,
    items_paid,
    shipping_paid,
    tax_paid,
    other_paid,
    total_extras_paid,
    total_amount,
    paid_amount,
    due_amount,
    lines_json,
    total_extras_collected_ar,
    net_extras_profit,
    customer_status_json,
    refreshed_at
  )
  SELECT
    p_tenant_id,
    ab.ap_bill_id,
    ab.pp_supplier_group_id,
    ab.supplier_name,
    ab.invoice_no,
    ab.store_host,
    ab.currency_code,
    ab.status,
    ab.invoice_date,
    COALESCE(la.items_paid, 0),
    COALESCE(la.shipping_paid, 0),
    COALESCE(la.tax_paid, 0),
    COALESCE(la.other_paid, 0),
    COALESCE(la.shipping_paid, 0) + COALESCE(la.tax_paid, 0) + COALESCE(la.other_paid, 0),
    ab.total_amount,
    ab.paid_amount,
    ab.due_amount,
    COALESCE(la.lines_json, '[]'::jsonb),
    COALESCE(at.total_extras_collected_ar, 0),
    COALESCE(at.total_extras_collected_ar, 0) - (COALESCE(la.shipping_paid, 0) + COALESCE(la.tax_paid, 0) + COALESCE(la.other_paid, 0)),
    COALESCE(acs.customer_status_json, '[]'::jsonb),
    v_now
  FROM ap_bills ab
  LEFT JOIN ap_line_agg la ON la.bill_id = ab.ap_bill_id
  LEFT JOIN ar_alloc_totals at ON at.ap_bill_id = ab.ap_bill_id
  LEFT JOIN ap_cust_status acs ON acs.ap_bill_id = ab.ap_bill_id
  ON CONFLICT (tenant_id, ap_bill_id) DO UPDATE SET
    pp_supplier_group_id      = EXCLUDED.pp_supplier_group_id,
    supplier_name             = EXCLUDED.supplier_name,
    invoice_no                = EXCLUDED.invoice_no,
    store_host                = EXCLUDED.store_host,
    currency_code             = EXCLUDED.currency_code,
    status                    = EXCLUDED.status,
    invoice_date              = EXCLUDED.invoice_date,
    items_paid                = EXCLUDED.items_paid,
    shipping_paid             = EXCLUDED.shipping_paid,
    tax_paid                  = EXCLUDED.tax_paid,
    other_paid                = EXCLUDED.other_paid,
    total_extras_paid         = EXCLUDED.total_extras_paid,
    total_amount              = EXCLUDED.total_amount,
    paid_amount               = EXCLUDED.paid_amount,
    due_amount                = EXCLUDED.due_amount,
    lines_json                = EXCLUDED.lines_json,
    total_extras_collected_ar = EXCLUDED.total_extras_collected_ar,
    net_extras_profit         = EXCLUDED.net_extras_profit,
    customer_status_json      = EXCLUDED.customer_status_json,
    refreshed_at              = EXCLUDED.refreshed_at;

  GET DIAGNOSTICS v_ap_rows = ROW_COUNT;

  -- 2. Recompute Customer Snapshots
  WITH target_customers AS (
    SELECT DISTINCT cg.id AS pp_customer_group_id, cg.name AS customer_name, cg.profile_id
    FROM public.pp_people_group cg
    WHERE cg.tenant_id = p_tenant_id
      AND cg.type = 'customer'
      AND cg.deleted_at IS NULL
      AND (
        EXISTS (
          SELECT 1 FROM public.pp_order_lines ol
          WHERE ol.tenant_id = p_tenant_id
            AND ol.pp_customer_group_id = cg.id
            AND ol.deleted_at IS NULL
        )
        OR EXISTS (
          SELECT 1 FROM money_kernel.bills b
          WHERE b.tenant_id = p_tenant_id
            AND b.kind IN ('proxy_purchase_ar', 'proxy_purchase_ar_cargo')
            AND b.status NOT IN ('voided', 'draft')
            AND (
              NULLIF(b.meta->>'pp_customer_group_id', '')::bigint = cg.id
              OR (NULLIF(b.meta->>'pp_customer_group_id', '') IS NULL AND b.counterparty_profile_id = cg.profile_id)
            )
        )
      )
  )
  DELETE FROM public.pp_report_customer_snapshot cs
  WHERE cs.tenant_id = p_tenant_id
    AND NOT EXISTS (
      SELECT 1 FROM target_customers tc
      WHERE tc.pp_customer_group_id = cs.pp_customer_group_id
    );

  WITH target_customers AS (
    SELECT DISTINCT cg.id AS pp_customer_group_id, cg.name AS customer_name, cg.profile_id
    FROM public.pp_people_group cg
    WHERE cg.tenant_id = p_tenant_id
      AND cg.type = 'customer'
      AND cg.deleted_at IS NULL
      AND (
        EXISTS (
          SELECT 1 FROM public.pp_order_lines ol
          WHERE ol.tenant_id = p_tenant_id
            AND ol.pp_customer_group_id = cg.id
            AND ol.deleted_at IS NULL
        )
        OR EXISTS (
          SELECT 1 FROM money_kernel.bills b
          WHERE b.tenant_id = p_tenant_id
            AND b.kind IN ('proxy_purchase_ar', 'proxy_purchase_ar_cargo')
            AND b.status NOT IN ('voided', 'draft')
            AND (
              NULLIF(b.meta->>'pp_customer_group_id', '')::bigint = cg.id
              OR (NULLIF(b.meta->>'pp_customer_group_id', '') IS NULL AND b.counterparty_profile_id = cg.profile_id)
            )
        )
      )
  ),
  order_line_stats AS (
    SELECT
      ol.pp_customer_group_id,
      COUNT(ol.id)::int AS items_count,
      COALESCE(SUM(COALESCE(ol.web_purchase_price, ol.unit_price, 0) * COALESCE(ol.placed_qty, ol.needed_qty, 0)), 0) AS items_source_cost
    FROM public.pp_order_lines ol
    WHERE ol.tenant_id = p_tenant_id
      AND ol.deleted_at IS NULL
      AND ol.pp_customer_group_id IS NOT NULL
    GROUP BY ol.pp_customer_group_id
  ),
  ar_bills AS (
    SELECT
      b.id AS bill_id,
      COALESCE(NULLIF(b.meta->>'pp_customer_group_id', '')::bigint, tc.pp_customer_group_id) AS pp_customer_group_id,
      b.kind,
      b.status,
      b.invoice_no,
      b.invoice_date,
      b.currency_code,
      b.total_amount,
      b.paid_amount,
      b.due_amount,
      b.note,
      b.meta->>'txn_currency_code' AS txn_currency_code,
      NULLIF(b.meta->>'books_exchange_rate', '')::numeric AS books_exchange_rate
    FROM money_kernel.bills b
    INNER JOIN target_customers tc
      ON NULLIF(b.meta->>'pp_customer_group_id', '')::bigint = tc.pp_customer_group_id
      OR (NULLIF(b.meta->>'pp_customer_group_id', '') IS NULL AND b.counterparty_profile_id = tc.profile_id)
    WHERE b.tenant_id = p_tenant_id
      AND b.kind IN ('proxy_purchase_ar', 'proxy_purchase_ar_cargo')
      AND b.status NOT IN ('voided', 'draft')
  ),
  ar_line_stats AS (
    SELECT
      ab.pp_customer_group_id,
      COALESCE(SUM(COALESCE(NULLIF(bl.meta->>'billed_unit_source', '')::numeric, 0) * bl.quantity) FILTER (
        WHERE ab.kind = 'proxy_purchase_ar'
          AND COALESCE(bl.meta->>'kind', '') NOT IN ('store_shipping_fee', 'store_tax_fee', 'store_other_fee')
      ), 0) AS items_billed_source,
      COALESCE(SUM(bl.line_total) FILTER (
        WHERE ab.kind = 'proxy_purchase_ar'
          AND COALESCE(bl.meta->>'kind', '') NOT IN ('store_shipping_fee', 'store_tax_fee', 'store_other_fee')
      ), 0) AS items_billed_bdt,
      COALESCE(SUM(COALESCE(NULLIF(bl.meta->>'source_amount', '')::numeric, 0)) FILTER (
        WHERE ab.kind = 'proxy_purchase_ar'
          AND bl.meta->>'kind' IN ('store_shipping_fee', 'store_tax_fee', 'store_other_fee')
      ), 0) AS store_charges_billed_source,
      COALESCE(SUM(bl.line_total) FILTER (
        WHERE ab.kind = 'proxy_purchase_ar'
          AND bl.meta->>'kind' IN ('store_shipping_fee', 'store_tax_fee', 'store_other_fee')
      ), 0) AS store_charges_billed_bdt
    FROM money_kernel.bill_lines bl
    INNER JOIN ar_bills ab ON ab.bill_id = bl.bill_id
    WHERE bl.tenant_id = p_tenant_id
    GROUP BY ab.pp_customer_group_id
  ),
  ar_bill_totals AS (
    SELECT
      pp_customer_group_id,
      COALESCE(SUM(total_amount) FILTER (WHERE kind = 'proxy_purchase_ar_cargo'), 0) AS cargo_billed_bdt,
      COALESCE(SUM(total_amount), 0) AS total_billed_bdt,
      COALESCE(SUM(paid_amount), 0) AS paid_bdt,
      COALESCE(SUM(due_amount), 0) AS due_bdt
    FROM ar_bills
    GROUP BY pp_customer_group_id
  ),
  ar_bill_lines_safe AS (
    SELECT
      bl.bill_id,
      COALESCE(
        jsonb_agg(
          jsonb_build_object(
            'line_id', bl.id,
            'description', bl.description,
            'qty', bl.quantity,
            'unit_price', bl.unit_price,
            'line_total', bl.line_total,
            'kind', COALESCE(bl.meta->>'kind', CASE WHEN ab.kind = 'proxy_purchase_ar_cargo' THEN 'cargo' ELSE 'item' END)
          )
          ORDER BY bl.line_no ASC, bl.id ASC
        ),
        '[]'::jsonb
      ) AS lines
    FROM money_kernel.bill_lines bl
    INNER JOIN ar_bills ab ON ab.bill_id = bl.bill_id
    WHERE bl.tenant_id = p_tenant_id
      AND ab.status <> 'draft'
    GROUP BY bl.bill_id
  ),
  customer_bills_json AS (
    SELECT
      ab.pp_customer_group_id,
      COALESCE(
        jsonb_agg(
          jsonb_build_object(
            'bill_id', ab.bill_id,
            'kind', ab.kind,
            'status', ab.status,
            'invoice_no', ab.invoice_no,
            'invoice_date', ab.invoice_date,
            'currency_code', ab.currency_code,
            'total_amount', ab.total_amount,
            'paid_amount', ab.paid_amount,
            'due_amount', ab.due_amount,
            'note', ab.note,
            'txn_currency_code', ab.txn_currency_code,
            'books_exchange_rate', ab.books_exchange_rate,
            'lines', COALESCE(bls.lines, '[]'::jsonb)
          )
          ORDER BY ab.bill_id DESC
        ),
        '[]'::jsonb
      ) AS bills_json
    FROM ar_bills ab
    LEFT JOIN ar_bill_lines_safe bls ON bls.bill_id = ab.bill_id
    WHERE ab.status <> 'draft'
    GROUP BY ab.pp_customer_group_id
  ),
  customer_bundles_json AS (
    SELECT
      tc.pp_customer_group_id,
      COALESCE(
        jsonb_agg(
          jsonb_build_object(
            'bundle_id', bb.id,
            'bundle_no', bb.bundle_no,
            'title', bb.title,
            'status', bb.status,
            'currency_code', bb.currency_code,
            'created_at', bb.created_at,
            'total_amount', COALESCE(agg.total_amount, 0),
            'paid_amount', COALESCE(agg.paid_amount, 0),
            'due_amount', COALESCE(agg.due_amount, 0),
            'bill_ids', COALESCE(agg.bill_ids, '[]'::jsonb)
          )
          ORDER BY bb.id DESC
        ),
        '[]'::jsonb
      ) AS bundles_json
    FROM target_customers tc
    INNER JOIN money_kernel.bill_bundles bb
      ON bb.tenant_id = p_tenant_id
      AND bb.status <> 'voided'
      AND bb.counterparty_profile_id = tc.profile_id
    LEFT JOIN LATERAL (
      SELECT
        COALESCE(SUM(b.total_amount), 0) AS total_amount,
        COALESCE(SUM(b.paid_amount), 0) AS paid_amount,
        COALESCE(SUM(b.due_amount), 0) AS due_amount,
        COALESCE(jsonb_agg(b.id ORDER BY b.id DESC), '[]'::jsonb) AS bill_ids
      FROM money_kernel.bill_bundle_items bi
      INNER JOIN money_kernel.bills b
        ON b.tenant_id = bi.tenant_id
        AND b.id = bi.bill_id
        AND b.status NOT IN ('voided', 'draft')
      WHERE bi.tenant_id = bb.tenant_id
        AND bi.bundle_id = bb.id
    ) agg ON true
    GROUP BY tc.pp_customer_group_id
  ),
  customer_ap_breakdown AS (
    SELECT
      (cs_elem->>'pp_customer_group_id')::bigint AS pp_customer_group_id,
      COALESCE(SUM((cs_elem->>'remaining_extras')::numeric), 0) AS unbilled_store_charges_remaining,
      COALESCE(
        jsonb_agg(
          jsonb_build_object(
            'ap_bill_id', aps.ap_bill_id,
            'invoice_no', aps.invoice_no,
            'store_host', aps.store_host,
            'currency_code', aps.currency_code,
            'items_count', (cs_elem->>'items_count')::int,
            'items_source_cost', (cs_elem->>'items_source_cost')::numeric,
            'expected_extras_share', (cs_elem->>'expected_extras_share')::numeric,
            'billed_extras', (cs_elem->>'billed_total')::numeric,
            'remaining_extras', (cs_elem->>'remaining_extras')::numeric
          )
          ORDER BY aps.ap_bill_id DESC
        ),
        '[]'::jsonb
      ) AS ap_breakdown_json
    FROM public.pp_report_ap_bill_snapshot aps
    CROSS JOIN LATERAL jsonb_array_elements(aps.customer_status_json) AS cs_elem
    WHERE aps.tenant_id = p_tenant_id
      AND NULLIF(cs_elem->>'pp_customer_group_id', '') IS NOT NULL
    GROUP BY (cs_elem->>'pp_customer_group_id')::bigint
  )
  INSERT INTO public.pp_report_customer_snapshot (
    tenant_id,
    pp_customer_group_id,
    customer_name,
    items_count,
    items_source_cost,
    items_billed_source,
    items_billed_bdt,
    store_charges_billed_source,
    store_charges_billed_bdt,
    cargo_billed_bdt,
    total_billed_bdt,
    paid_bdt,
    due_bdt,
    unbilled_store_charges_remaining,
    bills_json,
    bundles_json,
    ap_breakdown_json,
    refreshed_at
  )
  SELECT
    p_tenant_id,
    tc.pp_customer_group_id,
    tc.customer_name,
    COALESCE(ols.items_count, 0),
    COALESCE(ols.items_source_cost, 0),
    COALESCE(als.items_billed_source, 0),
    COALESCE(als.items_billed_bdt, 0),
    COALESCE(als.store_charges_billed_source, 0),
    COALESCE(als.store_charges_billed_bdt, 0),
    COALESCE(abt.cargo_billed_bdt, 0),
    COALESCE(abt.total_billed_bdt, 0),
    COALESCE(abt.paid_bdt, 0),
    COALESCE(abt.due_bdt, 0),
    COALESCE(cab.unbilled_store_charges_remaining, 0),
    COALESCE(cbj.bills_json, '[]'::jsonb),
    COALESCE(cbnj.bundles_json, '[]'::jsonb),
    COALESCE(cab.ap_breakdown_json, '[]'::jsonb),
    v_now
  FROM target_customers tc
  LEFT JOIN order_line_stats ols ON ols.pp_customer_group_id = tc.pp_customer_group_id
  LEFT JOIN ar_line_stats als ON als.pp_customer_group_id = tc.pp_customer_group_id
  LEFT JOIN ar_bill_totals abt ON abt.pp_customer_group_id = tc.pp_customer_group_id
  LEFT JOIN customer_bills_json cbj ON cbj.pp_customer_group_id = tc.pp_customer_group_id
  LEFT JOIN customer_bundles_json cbnj ON cbnj.pp_customer_group_id = tc.pp_customer_group_id
  LEFT JOIN customer_ap_breakdown cab ON cab.pp_customer_group_id = tc.pp_customer_group_id
  ON CONFLICT (tenant_id, pp_customer_group_id) DO UPDATE SET
    customer_name                    = EXCLUDED.customer_name,
    items_count                      = EXCLUDED.items_count,
    items_source_cost                = EXCLUDED.items_source_cost,
    items_billed_source              = EXCLUDED.items_billed_source,
    items_billed_bdt                 = EXCLUDED.items_billed_bdt,
    store_charges_billed_source      = EXCLUDED.store_charges_billed_source,
    store_charges_billed_bdt         = EXCLUDED.store_charges_billed_bdt,
    cargo_billed_bdt                 = EXCLUDED.cargo_billed_bdt,
    total_billed_bdt                 = EXCLUDED.total_billed_bdt,
    paid_bdt                         = EXCLUDED.paid_bdt,
    due_bdt                          = EXCLUDED.due_bdt,
    unbilled_store_charges_remaining = EXCLUDED.unbilled_store_charges_remaining,
    bills_json                       = EXCLUDED.bills_json,
    bundles_json                     = EXCLUDED.bundles_json,
    ap_breakdown_json                = EXCLUDED.ap_breakdown_json,
    refreshed_at                     = EXCLUDED.refreshed_at;

  GET DIAGNOSTICS v_cust_rows = ROW_COUNT;

  -- 3. Compute Top-Level KPIs & Stamp Meta
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'currency_code', q.currency_code,
        'bill_count', q.bill_count,
        'items_paid', q.items_paid,
        'extras_paid', q.extras_paid,
        'extras_collected_ar', q.extras_collected_ar,
        'net_extras_profit', q.net_extras_profit,
        'total_amount', q.total_amount,
        'paid_amount', q.paid_amount,
        'due_amount', q.due_amount
      )
      ORDER BY q.currency_code ASC
    ),
    '[]'::jsonb
  )
  INTO v_paid_by_ccy
  FROM (
    SELECT
      currency_code,
      COUNT(*)::int AS bill_count,
      COALESCE(SUM(items_paid), 0) AS items_paid,
      COALESCE(SUM(total_extras_paid), 0) AS extras_paid,
      COALESCE(SUM(total_extras_collected_ar), 0) AS extras_collected_ar,
      COALESCE(SUM(net_extras_profit), 0) AS net_extras_profit,
      COALESCE(SUM(total_amount), 0) AS total_amount,
      COALESCE(SUM(paid_amount), 0) AS paid_amount,
      COALESCE(SUM(due_amount), 0) AS due_amount
    FROM public.pp_report_ap_bill_snapshot
    WHERE tenant_id = p_tenant_id
      AND status <> 'draft'
    GROUP BY currency_code
  ) q;

  SELECT
    COALESCE(SUM(items_billed_bdt), 0) AS items_billed_bdt,
    COALESCE(SUM(store_charges_billed_bdt), 0) AS store_charges_billed_bdt,
    COALESCE(SUM(cargo_billed_bdt), 0) AS cargo_billed_bdt,
    COALESCE(SUM(total_billed_bdt), 0) AS total_billed_bdt,
    COALESCE(SUM(paid_bdt), 0) AS total_paid_bdt,
    COALESCE(SUM(due_bdt), 0) AS total_due_bdt,
    COALESCE(SUM(unbilled_store_charges_remaining), 0) AS total_unbilled_store_charges
  INTO v_cust_totals
  FROM public.pp_report_customer_snapshot
  WHERE tenant_id = p_tenant_id;

  v_kpis := jsonb_build_object(
    'paid_to_stores_by_currency', v_paid_by_ccy,
    'items_billed_bdt', COALESCE(v_cust_totals.items_billed_bdt, 0),
    'store_charges_billed_bdt', COALESCE(v_cust_totals.store_charges_billed_bdt, 0),
    'cargo_billed_bdt', COALESCE(v_cust_totals.cargo_billed_bdt, 0),
    'total_billed_bdt', COALESCE(v_cust_totals.total_billed_bdt, 0),
    'total_paid_bdt', COALESCE(v_cust_totals.total_paid_bdt, 0),
    'total_due_bdt', COALESCE(v_cust_totals.total_due_bdt, 0),
    'total_unbilled_store_charges', COALESCE(v_cust_totals.total_unbilled_store_charges, 0),
    'ap_bill_count', v_ap_rows,
    'customer_count', v_cust_rows
  );

  INSERT INTO public.pp_report_snapshot_meta (
    tenant_id, kpis, refreshed_at, refreshed_by, is_stale
  )
  VALUES (
    p_tenant_id, v_kpis, v_now, v_uid, false
  )
  ON CONFLICT (tenant_id) DO UPDATE SET
    kpis         = EXCLUDED.kpis,
    refreshed_at = EXCLUDED.refreshed_at,
    refreshed_by = EXCLUDED.refreshed_by,
    is_stale     = false;

  RETURN jsonb_build_object(
    'refreshed_at', v_now,
    'refreshed_by', v_uid,
    'customer_rows', v_cust_rows,
    'ap_bill_rows', v_ap_rows
  );
END;
$$;

ALTER FUNCTION "public"."_refresh_pp_billing_snapshots_core"(bigint, boolean) OWNER TO "postgres";

REVOKE ALL ON FUNCTION "public"."_refresh_pp_billing_snapshots_core"(bigint, boolean) FROM PUBLIC;
REVOKE ALL ON FUNCTION "public"."_refresh_pp_billing_snapshots_core"(bigint, boolean) FROM "anon";
REVOKE ALL ON FUNCTION "public"."_refresh_pp_billing_snapshots_core"(bigint, boolean) FROM "authenticated";
GRANT EXECUTE ON FUNCTION "public"."_refresh_pp_billing_snapshots_core"(bigint, boolean) TO "service_role";

CREATE OR REPLACE FUNCTION "public"."refresh_pp_billing_snapshots"("p_tenant_id" bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
AS $$
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  RETURN public._refresh_pp_billing_snapshots_core(p_tenant_id, false);
END;
$$;

ALTER FUNCTION "public"."refresh_pp_billing_snapshots"(bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."get_pp_billing_reconciliation_report"("p_tenant_id" bigint)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
AS $$
DECLARE
  v_meta             public.pp_report_snapshot_meta%ROWTYPE;
  v_by_customer      jsonb;
  v_by_ap_bill       jsonb;
  v_by_cargo_ap_bill jsonb;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  SELECT * INTO v_meta
  FROM public.pp_report_snapshot_meta m
  WHERE m.tenant_id = p_tenant_id;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'pp_customer_group_id', c.pp_customer_group_id,
        'customer_name', c.customer_name,
        'items_count', c.items_count,
        'items_source_cost', c.items_source_cost,
        'items_billed_source', c.items_billed_source,
        'items_billed_bdt', c.items_billed_bdt,
        'store_charges_billed_source', c.store_charges_billed_source,
        'store_charges_billed_bdt', c.store_charges_billed_bdt,
        'cargo_billed_bdt', c.cargo_billed_bdt,
        'total_billed_bdt', c.total_billed_bdt,
        'paid_bdt', c.paid_bdt,
        'due_bdt', c.due_bdt,
        'unbilled_store_charges_remaining', c.unbilled_store_charges_remaining,
        'bills_json', c.bills_json,
        'ap_breakdown_json', c.ap_breakdown_json
      )
      ORDER BY c.due_bdt DESC, c.total_billed_bdt DESC, c.customer_name ASC
    ),
    '[]'::jsonb
  )
  INTO v_by_customer
  FROM public.pp_report_customer_snapshot c
  WHERE c.tenant_id = p_tenant_id;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'ap_bill_id', a.ap_bill_id,
        'pp_supplier_group_id', a.pp_supplier_group_id,
        'supplier_name', a.supplier_name,
        'invoice_no', a.invoice_no,
        'store_host', a.store_host,
        'currency_code', a.currency_code,
        'status', a.status,
        'invoice_date', a.invoice_date,
        'items_paid', a.items_paid,
        'shipping_paid', a.shipping_paid,
        'tax_paid', a.tax_paid,
        'other_paid', a.other_paid,
        'total_extras_paid', a.total_extras_paid,
        'total_amount', a.total_amount,
        'paid_amount', a.paid_amount,
        'due_amount', a.due_amount,
        'total_extras_collected_ar', a.total_extras_collected_ar,
        'net_extras_profit', a.net_extras_profit,
        'lines_json', a.lines_json,
        'customer_status_json', a.customer_status_json
      )
      ORDER BY a.invoice_date DESC NULLS LAST, a.ap_bill_id DESC
    ),
    '[]'::jsonb
  )
  INTO v_by_ap_bill
  FROM public.pp_report_ap_bill_snapshot a
  WHERE a.tenant_id = p_tenant_id;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'ap_bill_id', b.id,
        'invoice_no', b.invoice_no,
        'cargo_invoice_no', NULLIF(b.meta->>'cargo_invoice_no', ''),
        'invoice_date', b.invoice_date,
        'status', b.status,
        'pp_cargo_group_id', COALESCE(NULLIF(b.meta->>'pp_cargo_group_id', '')::bigint, cg.id, s.pp_cargo_group_id),
        'cargo_partner_name', cg2.name,
        'pp_shipment_id', COALESCE(NULLIF(b.meta->>'pp_shipment_id', '')::bigint, s.id),
        'shipment_code', COALESCE(s.shipment_code, NULLIF(b.meta->>'shipment_code', '')),
        'shipment_name', s.name,
        'total_weight_kg', s.total_weight_kg,
        'currency_code', b.currency_code,
        'total_amount', b.total_amount,
        'paid_amount', b.paid_amount,
        'due_amount', b.due_amount,
        'note', b.note
      )
      ORDER BY b.invoice_date DESC NULLS LAST, b.id DESC
    ),
    '[]'::jsonb
  )
  INTO v_by_cargo_ap_bill
  FROM money_kernel.bills b
  LEFT JOIN LATERAL (
    SELECT sh.id, sh.shipment_code, sh.name, sh.total_weight_kg, sh.pp_cargo_group_id
    FROM public.pp_shipment sh
    WHERE sh.tenant_id = b.tenant_id
      AND sh.deleted_at IS NULL
      AND (sh.cargo_bill_id = b.id OR sh.id = NULLIF(b.meta->>'pp_shipment_id', '')::bigint)
    ORDER BY (sh.cargo_bill_id = b.id) DESC, sh.id DESC
    LIMIT 1
  ) s ON true
  LEFT JOIN public.pp_people_group cg
    ON cg.tenant_id = b.tenant_id
    AND cg.type = 'cargo'
    AND cg.deleted_at IS NULL
    AND cg.profile_id = b.counterparty_profile_id
  LEFT JOIN public.pp_people_group cg2
    ON cg2.tenant_id = b.tenant_id
    AND cg2.id = COALESCE(NULLIF(b.meta->>'pp_cargo_group_id', '')::bigint, cg.id, s.pp_cargo_group_id)
    AND cg2.deleted_at IS NULL
  WHERE b.tenant_id = p_tenant_id
    AND b.kind = 'proxy_purchase_cargo'
    AND b.status <> 'voided';

  RETURN jsonb_build_object(
    'meta', jsonb_build_object(
      'refreshed_at', v_meta.refreshed_at,
      'refreshed_by', v_meta.refreshed_by,
      'is_stale', COALESCE(v_meta.is_stale, true)
    ),
    'kpis', COALESCE(v_meta.kpis, '{}'::jsonb),
    'by_customer', v_by_customer,
    'by_ap_bill', v_by_ap_bill,
    'by_cargo_ap_bill', v_by_cargo_ap_bill
  );
END;
$$;

ALTER FUNCTION "public"."get_pp_billing_reconciliation_report"(bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."get_pp_customer_billing_summary"("p_tenant_id" bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET "search_path" TO 'public', 'pg_temp'
AS $$
DECLARE
  v_customer_group_id bigint;
  v_refreshed_at      timestamptz;
  v_is_stale          boolean;
  v_row               public.pp_report_customer_snapshot%ROWTYPE;
BEGIN
  SELECT r.people_group_id INTO v_customer_group_id
  FROM public._pp_resolve_proxy_customer_member(p_tenant_id) r;

  IF v_customer_group_id IS NULL THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  SELECT m.refreshed_at, m.is_stale
  INTO v_refreshed_at, v_is_stale
  FROM public.pp_report_snapshot_meta m
  WHERE m.tenant_id = p_tenant_id;

  IF NOT FOUND OR COALESCE(v_is_stale, true) THEN
    PERFORM public._refresh_pp_billing_snapshots_core(p_tenant_id, true);
    SELECT m.refreshed_at INTO v_refreshed_at
    FROM public.pp_report_snapshot_meta m
    WHERE m.tenant_id = p_tenant_id;
  END IF;

  SELECT * INTO v_row
  FROM public.pp_report_customer_snapshot c
  WHERE c.tenant_id = p_tenant_id
    AND c.pp_customer_group_id = v_customer_group_id;

  RETURN jsonb_build_object(
    'refreshed_at', COALESCE(v_row.refreshed_at, v_refreshed_at),
    'summary', jsonb_build_object(
      'customer_name', v_row.customer_name,
      'items_count', COALESCE(v_row.items_count, 0),
      'items_billed_source', COALESCE(v_row.items_billed_source, 0),
      'items_billed_bdt', COALESCE(v_row.items_billed_bdt, 0),
      'store_charges_billed_source', COALESCE(v_row.store_charges_billed_source, 0),
      'store_charges_billed_bdt', COALESCE(v_row.store_charges_billed_bdt, 0),
      'cargo_billed_bdt', COALESCE(v_row.cargo_billed_bdt, 0),
      'total_billed_bdt', COALESCE(v_row.total_billed_bdt, 0),
      'paid_bdt', COALESCE(v_row.paid_bdt, 0),
      'due_bdt', COALESCE(v_row.due_bdt, 0)
    ),
    'bills', COALESCE(v_row.bills_json, '[]'::jsonb),
    'bundles', COALESCE(v_row.bundles_json, '[]'::jsonb)
  );
END;
$$;

ALTER FUNCTION "public"."get_pp_customer_billing_summary"(bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."get_pp_supplier_billing_summary"("p_tenant_id" bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET "search_path" TO 'public', 'pg_temp'
AS $$
DECLARE
  v_supplier_group_id bigint;
  v_refreshed_at      timestamptz;
  v_is_stale          boolean;
  v_summary           jsonb;
  v_ap_bills          jsonb;
  v_by_store          jsonb;
BEGIN
  SELECT r.people_group_id INTO v_supplier_group_id
  FROM public._pp_resolve_proxy_supplier_member(p_tenant_id) r;

  IF v_supplier_group_id IS NULL THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  SELECT m.refreshed_at, m.is_stale
  INTO v_refreshed_at, v_is_stale
  FROM public.pp_report_snapshot_meta m
  WHERE m.tenant_id = p_tenant_id;

  IF NOT FOUND OR COALESCE(v_is_stale, true) THEN
    PERFORM public._refresh_pp_billing_snapshots_core(p_tenant_id, true);
    SELECT m.refreshed_at INTO v_refreshed_at
    FROM public.pp_report_snapshot_meta m
    WHERE m.tenant_id = p_tenant_id;
  END IF;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'currency_code', q.currency_code,
        'bill_count', q.bill_count,
        'items_paid', q.items_paid,
        'store_extras_paid', q.store_extras_paid,
        'total_amount', q.total_amount,
        'paid_amount', q.paid_amount,
        'due_amount', q.due_amount
      )
      ORDER BY q.currency_code ASC
    ),
    '[]'::jsonb
  )
  INTO v_summary
  FROM (
    SELECT
      a.currency_code,
      COUNT(*)::int AS bill_count,
      COALESCE(SUM(a.items_paid), 0) AS items_paid,
      COALESCE(SUM(a.total_extras_paid), 0) AS store_extras_paid,
      COALESCE(SUM(a.total_amount), 0) AS total_amount,
      COALESCE(SUM(a.paid_amount), 0) AS paid_amount,
      COALESCE(SUM(a.due_amount), 0) AS due_amount
    FROM public.pp_report_ap_bill_snapshot a
    WHERE a.tenant_id = p_tenant_id
      AND a.pp_supplier_group_id = v_supplier_group_id
    GROUP BY a.currency_code
  ) q;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'ap_bill_id', a.ap_bill_id,
        'invoice_no', a.invoice_no,
        'store_host', a.store_host,
        'currency_code', a.currency_code,
        'status', a.status,
        'invoice_date', a.invoice_date,
        'items_paid', a.items_paid,
        'shipping_paid', a.shipping_paid,
        'tax_paid', a.tax_paid,
        'other_paid', a.other_paid,
        'total_extras_paid', a.total_extras_paid,
        'total_amount', a.total_amount,
        'paid_amount', a.paid_amount,
        'due_amount', a.due_amount,
        'lines', a.lines_json
      )
      ORDER BY a.invoice_date DESC NULLS LAST, a.ap_bill_id DESC
    ),
    '[]'::jsonb
  )
  INTO v_ap_bills
  FROM public.pp_report_ap_bill_snapshot a
  WHERE a.tenant_id = p_tenant_id
    AND a.pp_supplier_group_id = v_supplier_group_id;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'store_host', q.store_host,
        'currency_code', q.currency_code,
        'bill_count', q.bill_count,
        'items_paid', q.items_paid,
        'store_extras_paid', q.store_extras_paid,
        'total_amount', q.total_amount,
        'paid_amount', q.paid_amount,
        'due_amount', q.due_amount
      )
      ORDER BY q.total_amount DESC, q.store_host ASC
    ),
    '[]'::jsonb
  )
  INTO v_by_store
  FROM (
    SELECT
      COALESCE(a.store_host, 'unknown') AS store_host,
      a.currency_code,
      COUNT(*)::int AS bill_count,
      COALESCE(SUM(a.items_paid), 0) AS items_paid,
      COALESCE(SUM(a.total_extras_paid), 0) AS store_extras_paid,
      COALESCE(SUM(a.total_amount), 0) AS total_amount,
      COALESCE(SUM(a.paid_amount), 0) AS paid_amount,
      COALESCE(SUM(a.due_amount), 0) AS due_amount
    FROM public.pp_report_ap_bill_snapshot a
    WHERE a.tenant_id = p_tenant_id
      AND a.pp_supplier_group_id = v_supplier_group_id
    GROUP BY COALESCE(a.store_host, 'unknown'), a.currency_code
  ) q;

  RETURN jsonb_build_object(
    'refreshed_at', v_refreshed_at,
    'summary', v_summary,
    'ap_bills', v_ap_bills,
    'by_store', v_by_store
  );
END;
$$;

ALTER FUNCTION "public"."get_pp_supplier_billing_summary"(bigint) OWNER TO "postgres";

REVOKE ALL ON FUNCTION "public"."_pp_mark_report_snapshot_stale"(bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION "public"."_pp_mark_report_snapshot_stale"(bigint) FROM "anon", "authenticated";
GRANT EXECUTE ON FUNCTION "public"."_pp_mark_report_snapshot_stale"(bigint) TO "service_role";

REVOKE ALL ON FUNCTION "public"."refresh_pp_billing_snapshots"(bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION "public"."refresh_pp_billing_snapshots"(bigint) FROM "anon";
GRANT EXECUTE ON FUNCTION "public"."refresh_pp_billing_snapshots"(bigint) TO "authenticated";
GRANT EXECUTE ON FUNCTION "public"."refresh_pp_billing_snapshots"(bigint) TO "service_role";
GRANT ALL ON FUNCTION "public"."get_pp_billing_reconciliation_report"(bigint) TO "anon", "authenticated", "service_role";
GRANT ALL ON FUNCTION "public"."get_pp_customer_billing_summary"(bigint) TO "anon", "authenticated", "service_role";
GRANT ALL ON FUNCTION "public"."get_pp_supplier_billing_summary"(bigint) TO "anon", "authenticated", "service_role";

CREATE OR REPLACE FUNCTION "public"."mark_pp_ar_bill_delivered"(
    "p_tenant_id" bigint,
    "p_bill_id" bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_bill            money_kernel.bills%ROWTYPE;
  v_bl              record;
  v_line            public.pp_order_lines%ROWTYPE;
  v_line_id         bigint;
  v_add             numeric;
  v_needed          numeric;
  v_new_delivered   numeric;
  v_lines_touched   int := 0;
  v_fulfillment     text;
  v_repair_lines    boolean := false;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  SELECT * INTO v_bill
  FROM money_kernel.bills b
  WHERE b.id = p_bill_id
    AND b.tenant_id = p_tenant_id
    AND b.kind = 'proxy_purchase_ar'
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: proxy purchase AR bill %', p_bill_id USING ERRCODE = 'P0002';
  END IF;

  IF v_bill.status = 'voided' THEN
    RAISE EXCEPTION 'invalid_state: cannot mark voided bill % as delivered', p_bill_id
      USING ERRCODE = '22023';
  END IF;

  IF v_bill.status = 'draft' THEN
    RAISE EXCEPTION 'invalid_state: issue bill % before marking delivered', p_bill_id
      USING ERRCODE = '22023';
  END IF;

  v_fulfillment := nullif(lower(btrim(COALESCE(v_bill.meta->>'fulfillment_status', ''))), '');
  IF v_fulfillment = 'delivered' THEN
    SELECT EXISTS (
      SELECT 1
      FROM (
        SELECT
          COALESCE(
            NULLIF(bl.meta->>'pp_order_line_id', '')::bigint,
            sl.order_line_id,
            CASE
              WHEN bl.source_entity = 'public.pp_order_lines'
                THEN NULLIF(bl.source_id, '')::bigint
              ELSE NULL
            END
          ) AS order_line_id,
          SUM(GREATEST(0, COALESCE(bl.quantity, 0))) AS add_qty
        FROM money_kernel.bill_lines bl
        LEFT JOIN public.pp_shipment_line sl
          ON bl.source_entity = 'public.pp_shipment_line'
          AND sl.id::text = bl.source_id
          AND sl.tenant_id = p_tenant_id
          AND sl.deleted_at IS NULL
        WHERE bl.tenant_id = p_tenant_id
          AND bl.bill_id = p_bill_id
          AND bl.source_entity IN ('public.pp_shipment_line', 'public.pp_order_lines')
        GROUP BY 1
      ) bol
      INNER JOIN public.pp_order_lines l
        ON l.id = bol.order_line_id
        AND l.tenant_id = p_tenant_id
        AND l.deleted_at IS NULL
      WHERE bol.order_line_id IS NOT NULL
        AND bol.add_qty > 0
        AND COALESCE(l.delivered_qty, 0) = 0
    ) INTO v_repair_lines;

    IF NOT v_repair_lines THEN
      RETURN jsonb_build_object(
        'ok', true,
        'bill_id', p_bill_id,
        'fulfillment_status', 'delivered',
        'idempotent', true,
        'lines_updated', 0
      );
    END IF;
  END IF;

  FOR v_bl IN
    SELECT
      x.order_line_id,
      SUM(x.qty) AS add_qty
    FROM (
      SELECT
        COALESCE(
          NULLIF(bl.meta->>'pp_order_line_id', '')::bigint,
          sl.order_line_id,
          CASE
            WHEN bl.source_entity = 'public.pp_order_lines'
              THEN NULLIF(bl.source_id, '')::bigint
            ELSE NULL
          END
        ) AS order_line_id,
        GREATEST(0, COALESCE(bl.quantity, 0)) AS qty
      FROM money_kernel.bill_lines bl
      LEFT JOIN public.pp_shipment_line sl
        ON bl.source_entity = 'public.pp_shipment_line'
        AND sl.id::text = bl.source_id
        AND sl.tenant_id = p_tenant_id
        AND sl.deleted_at IS NULL
      WHERE bl.tenant_id = p_tenant_id
        AND bl.bill_id = p_bill_id
        AND bl.source_entity IN ('public.pp_shipment_line', 'public.pp_order_lines')
    ) x
    WHERE x.order_line_id IS NOT NULL
      AND x.qty > 0
    GROUP BY x.order_line_id
  LOOP
    v_line_id := v_bl.order_line_id;
    v_add := GREATEST(0, COALESCE(v_bl.add_qty, 0));
    IF v_add <= 0 THEN
      CONTINUE;
    END IF;

    SELECT * INTO v_line
    FROM public.pp_order_lines l
    WHERE l.id = v_line_id
      AND l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL
    FOR UPDATE;

    IF NOT FOUND THEN
      CONTINUE;
    END IF;

    v_needed := GREATEST(0, COALESCE(v_line.needed_qty, 0) - COALESCE(v_line.cancelled_qty, 0));
    v_new_delivered := LEAST(
      v_needed,
      COALESCE(v_line.delivered_qty, 0) + v_add
    );

  UPDATE public.pp_order_lines l
    SET delivered_qty = v_new_delivered,
        placement_status = CASE
          WHEN v_new_delivered >= v_needed AND v_needed > 0 THEN 'delivered'
          ELSE l.placement_status
        END,
        status = CASE
          WHEN v_new_delivered >= v_needed AND v_needed > 0
            THEN public.pp_derive_order_line_status_from_placement('delivered')
          ELSE l.status
        END,
        updated_at = now()
    WHERE l.id = v_line_id
      AND l.tenant_id = p_tenant_id;

    UPDATE public.pp_bundle_box_lines bln
    SET delivered_qty = LEAST(bln.packed_qty, GREATEST(COALESCE(bln.delivered_qty, 0), v_new_delivered)),
        updated_at = now()
    FROM public.pp_bundle_boxes bx
    INNER JOIN money_kernel.bill_bundle_items bi
      ON bi.tenant_id = bx.tenant_id
      AND bi.bundle_id = bx.bundle_id
      AND bi.bill_id = p_bill_id
    WHERE bx.id = bln.box_id
      AND bx.tenant_id = p_tenant_id
      AND bx.deleted_at IS NULL
      AND bln.tenant_id = p_tenant_id
      AND bln.deleted_at IS NULL
      AND bln.order_line_id = v_line_id;

    v_lines_touched := v_lines_touched + 1;
  END LOOP;

  UPDATE money_kernel.bills b
  SET meta = COALESCE(b.meta, '{}'::jsonb)
      || jsonb_build_object('fulfillment_status', 'delivered'),
      updated_at = now()
  WHERE b.id = p_bill_id
    AND b.tenant_id = p_tenant_id;

  RETURN jsonb_build_object(
    'ok', true,
    'bill_id', p_bill_id,
    'fulfillment_status', 'delivered',
    'lines_updated', v_lines_touched
  );
END;
$$;

ALTER FUNCTION "public"."mark_pp_ar_bill_delivered"(bigint, bigint) OWNER TO "postgres";

REVOKE ALL ON FUNCTION "public"."mark_pp_ar_bill_delivered"(bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION "public"."mark_pp_ar_bill_delivered"(bigint, bigint) TO authenticated;
GRANT EXECUTE ON FUNCTION "public"."mark_pp_ar_bill_delivered"(bigint, bigint) TO service_role;

CREATE OR REPLACE FUNCTION "public"."void_pp_ar_bill"(
    "p_tenant_id" bigint,
    "p_bill_id" bigint,
    "p_reason" "text" DEFAULT NULL::"text"
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_bill          money_kernel.bills%ROWTYPE;
  v_void_res      jsonb;
  v_unlinked_cnt  int := 0;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'void');

  SELECT * INTO v_bill
  FROM money_kernel.bills b
  WHERE b.id = p_bill_id
    AND b.tenant_id = p_tenant_id
    AND b.kind = 'proxy_purchase_ar'
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: Store AR Bill %', p_bill_id USING ERRCODE = 'P0002';
  END IF;

  IF v_bill.status = 'voided' THEN
    RETURN jsonb_build_object(
      'ok', true,
      'bill_id', p_bill_id,
      'status', 'voided',
      'idempotent', true
    );
  END IF;

  IF COALESCE(v_bill.paid_amount, 0) > 0 THEN
    RAISE EXCEPTION 'invalid_state: Cannot void Store AR Bill % with paid_amount > 0; issue an AR Credit Note instead',
      p_bill_id USING ERRCODE = '22023';
  END IF;

  v_void_res := public.rpc_void_bill(
    p_tenant_id,
    p_bill_id,
    COALESCE(NULLIF(btrim(p_reason), ''), 'Voided Store AR Bill'),
    false
  );

  DELETE FROM money_kernel.bill_bundle_items bi
  USING money_kernel.bill_bundles bb
  WHERE bi.tenant_id = p_tenant_id
    AND bi.bill_id = p_bill_id
    AND bb.tenant_id = bi.tenant_id
    AND bb.id = bi.bundle_id
    AND bb.status = 'open';
  GET DIAGNOSTICS v_unlinked_cnt = ROW_COUNT;

  RETURN v_void_res || jsonb_build_object(
    'ok', true,
    'unlinked_open_bundles', v_unlinked_cnt
  );
END;
$$;

REVOKE ALL ON FUNCTION "public"."void_pp_ar_bill"(bigint, bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION "public"."void_pp_ar_bill"(bigint, bigint, text) TO authenticated;
GRANT EXECUTE ON FUNCTION "public"."void_pp_ar_bill"(bigint, bigint, text) TO service_role;

CREATE OR REPLACE FUNCTION "public"."create_pp_ar_credit_note"(
    "p_tenant_id" bigint,
    "p_parent_bill_id" bigint,
    "p_amount" numeric DEFAULT NULL::numeric,
    "p_line_quantities" jsonb DEFAULT NULL::jsonb,
    "p_note" "text" DEFAULT NULL::"text",
    "p_apply_to_parent" boolean DEFAULT true,
    "p_request_nonce" uuid DEFAULT NULL::uuid
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_parent              money_kernel.bills%ROWTYPE;
  v_bl                  money_kernel.bill_lines%ROWTYPE;
  v_lines_json          jsonb := '[]'::jsonb;
  v_prior_credited      numeric := 0;
  v_rem_bill_total      numeric := 0;
  v_line_credited_qty   numeric := 0;
  v_line_credited_amt   numeric := 0;
  v_rem_line_qty        numeric := 0;
  v_rem_line_amt        numeric := 0;
  v_cred_qty            numeric;
  v_line_total          numeric;
  v_total               numeric := 0;
  v_note                text;
  v_idem                text;
  v_payload             jsonb;
  v_res                 jsonb;
  v_cn_bill_id          bigint;
  v_apply_amt           numeric;
  v_settle_res          jsonb := NULL;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  SELECT * INTO v_parent
  FROM money_kernel.bills b
  WHERE b.id = p_parent_bill_id
    AND b.tenant_id = p_tenant_id
    AND b.kind = 'proxy_purchase_ar'
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: Store AR Bill %', p_parent_bill_id USING ERRCODE = 'P0002';
  END IF;

  IF v_parent.status NOT IN ('issued', 'partial', 'paid', 'written_off') THEN
    RAISE EXCEPTION 'invalid_state: AR Credit Note parent bill % must be issued/partial/paid/written_off, got %',
      p_parent_bill_id, v_parent.status USING ERRCODE = '22023';
  END IF;

  SELECT COALESCE(SUM(b.total_amount), 0)
  INTO v_prior_credited
  FROM money_kernel.bills b
  WHERE b.tenant_id = p_tenant_id
    AND b.parent_bill_id = p_parent_bill_id
    AND b.kind = 'credit_note'
    AND b.status <> 'voided';

  v_rem_bill_total := GREATEST(0, v_parent.total_amount - v_prior_credited);
  IF v_rem_bill_total <= 0 THEN
    RAISE EXCEPTION 'invalid_state: Store AR Bill % is already fully credited',
      p_parent_bill_id USING ERRCODE = '22023';
  END IF;

  IF p_line_quantities IS NOT NULL AND jsonb_typeof(p_line_quantities) = 'object' THEN
    FOR v_bl IN
      SELECT bl.*
      FROM money_kernel.bill_lines bl
      WHERE bl.tenant_id = p_tenant_id
        AND bl.bill_id = p_parent_bill_id
      ORDER BY bl.id ASC
    LOOP
      v_cred_qty := COALESCE(
        NULLIF((p_line_quantities->>v_bl.id::text)::numeric, NULL),
        CASE WHEN v_bl.source_id IS NOT NULL THEN NULLIF((p_line_quantities->>v_bl.source_id)::numeric, NULL) ELSE NULL END,
        0
      );

      IF v_cred_qty > 0 THEN
        SELECT
          COALESCE(SUM(cbl.quantity), 0),
          COALESCE(SUM(cbl.line_total), 0)
        INTO v_line_credited_qty, v_line_credited_amt
        FROM money_kernel.bill_lines cbl
        INNER JOIN money_kernel.bills cb
          ON cb.tenant_id = cbl.tenant_id
          AND cb.id = cbl.bill_id
        WHERE cb.tenant_id = p_tenant_id
          AND cb.parent_bill_id = p_parent_bill_id
          AND cb.kind = 'credit_note'
          AND cb.status <> 'voided'
          AND (
            NULLIF(cbl.meta->>'parent_bill_line_id', '')::bigint = v_bl.id
            OR (
              NULLIF(cbl.meta->>'parent_bill_line_id', '') IS NULL
              AND v_bl.source_entity IS NOT NULL
              AND cbl.source_entity = v_bl.source_entity
              AND cbl.source_id = v_bl.source_id
            )
          );

        v_rem_line_qty := GREATEST(0, v_bl.quantity - v_line_credited_qty);
        v_rem_line_amt := GREATEST(0, v_bl.line_total - v_line_credited_amt);

        IF v_cred_qty > v_rem_line_qty THEN
          RAISE EXCEPTION 'invalid_arguments: credit qty (%) exceeds remaining creditable qty (%) for bill line %',
            v_cred_qty, v_rem_line_qty, v_bl.id USING ERRCODE = '22023';
        END IF;

        v_line_total := CASE
          WHEN v_cred_qty = v_rem_line_qty THEN v_rem_line_amt
          ELSE LEAST(v_rem_line_amt, round(v_bl.unit_price * v_cred_qty, 0))
        END;

        v_lines_json := v_lines_json || jsonb_build_array(
          jsonb_build_object(
            'item_kind', 'credit',
            'description', COALESCE(v_bl.description, 'AR Credit Note'),
            'quantity', v_cred_qty,
            'unit_price', CASE WHEN v_cred_qty > 0 THEN round(v_line_total / v_cred_qty, 4) ELSE v_bl.unit_price END,
            'line_total', v_line_total,
            'source_entity', v_bl.source_entity,
            'source_id', v_bl.source_id,
            'meta', COALESCE(v_bl.meta, '{}'::jsonb) || jsonb_build_object(
              'parent_bill_line_id', v_bl.id,
              'credited_qty', v_cred_qty
            )
          )
        );
        v_total := v_total + v_line_total;
      END IF;
    END LOOP;
  ELSIF p_amount IS NULL OR round(p_amount, 2) = v_rem_bill_total THEN
    -- Full remaining credit: copy remaining uncredited parent lines so item ar_billed_qty is released
    FOR v_bl IN
      SELECT bl.*
      FROM money_kernel.bill_lines bl
      WHERE bl.tenant_id = p_tenant_id
        AND bl.bill_id = p_parent_bill_id
      ORDER BY bl.id ASC
    LOOP
      SELECT
        COALESCE(SUM(cbl.quantity), 0),
        COALESCE(SUM(cbl.line_total), 0)
      INTO v_line_credited_qty, v_line_credited_amt
      FROM money_kernel.bill_lines cbl
      INNER JOIN money_kernel.bills cb
        ON cb.tenant_id = cbl.tenant_id
        AND cb.id = cbl.bill_id
      WHERE cb.tenant_id = p_tenant_id
        AND cb.parent_bill_id = p_parent_bill_id
        AND cb.kind = 'credit_note'
        AND cb.status <> 'voided'
        AND (
          NULLIF(cbl.meta->>'parent_bill_line_id', '')::bigint = v_bl.id
          OR (
            NULLIF(cbl.meta->>'parent_bill_line_id', '') IS NULL
            AND v_bl.source_entity IS NOT NULL
            AND cbl.source_entity = v_bl.source_entity
            AND cbl.source_id = v_bl.source_id
          )
        );

      v_rem_line_qty := GREATEST(0, v_bl.quantity - v_line_credited_qty);
      v_rem_line_amt := GREATEST(0, v_bl.line_total - v_line_credited_amt);

      IF v_rem_line_amt > 0 THEN
        v_cred_qty := CASE WHEN v_rem_line_qty > 0 THEN v_rem_line_qty ELSE v_bl.quantity END;
        v_lines_json := v_lines_json || jsonb_build_array(
          jsonb_build_object(
            'item_kind', 'credit',
            'description', COALESCE(v_bl.description, 'AR Credit Note'),
            'quantity', v_cred_qty,
            'unit_price', CASE WHEN v_cred_qty > 0 THEN round(v_rem_line_amt / v_cred_qty, 4) ELSE v_bl.unit_price END,
            'line_total', v_rem_line_amt,
            'source_entity', v_bl.source_entity,
            'source_id', v_bl.source_id,
            'meta', COALESCE(v_bl.meta, '{}'::jsonb) || jsonb_build_object(
              'parent_bill_line_id', v_bl.id,
              'credited_qty', v_cred_qty
            )
          )
        );
        v_total := v_total + v_rem_line_amt;
      END IF;
    END LOOP;
  ELSE
    v_total := round(p_amount, 2);
    IF v_total <= 0 OR v_total > v_rem_bill_total THEN
      RAISE EXCEPTION 'invalid_arguments: credit note amount (%) must be > 0 and <= remaining creditable total (%)',
        v_total, v_rem_bill_total USING ERRCODE = '22023';
    END IF;

    v_lines_json := jsonb_build_array(
      jsonb_build_object(
        'item_kind', 'credit',
        'description', COALESCE(NULLIF(btrim(p_note), ''), 'AR Credit Note for ' || COALESCE(v_parent.invoice_no, p_parent_bill_id::text)),
        'quantity', 1,
        'unit_price', v_total,
        'line_total', v_total,
        'meta', jsonb_build_object('pp_ar_credit_scope', 'bill_amount')
      )
    );
  END IF;

  IF jsonb_array_length(v_lines_json) = 0 OR v_total <= 0 THEN
    RAISE EXCEPTION 'invalid_arguments: AR Credit Note must have positive total' USING ERRCODE = '22023';
  END IF;

  IF v_total > v_rem_bill_total THEN
    RAISE EXCEPTION 'invalid_arguments: credit note total (%) exceeds remaining creditable total (%)',
      v_total, v_rem_bill_total USING ERRCODE = '22023';
  END IF;

  v_note := NULLIF(btrim(COALESCE(p_note, '')), '');
  v_idem := 'pp-ar-cn-' || p_tenant_id::text || '-' || COALESCE(p_request_nonce, gen_random_uuid())::text;

  v_payload := jsonb_build_object(
    'tenant_id', p_tenant_id,
    'kind', 'credit_note',
    'parent_bill_id', p_parent_bill_id,
    'counterparty_profile_id', v_parent.counterparty_profile_id,
    'source_type', 'proxy_purchase',
    'note', COALESCE(v_note, 'AR Credit Note for ' || COALESCE(v_parent.invoice_no, p_parent_bill_id::text)),
    'idempotency_key', v_idem,
    'auto_issue', true,
    'meta', jsonb_build_object(
      'reason', COALESCE(v_note, 'AR Credit Note for ' || COALESCE(v_parent.invoice_no, p_parent_bill_id::text)),
      'pp_ar_credit_note', true,
      'parent_bill_id', p_parent_bill_id,
      'parent_invoice_no', v_parent.invoice_no,
      'pp_customer_group_id', v_parent.meta->'pp_customer_group_id'
    ),
    'lines', v_lines_json
  );

  v_res := public.rpc_create_bill(v_payload);
  v_cn_bill_id := NULLIF(v_res->>'bill_id', '')::bigint;

  IF COALESCE(p_apply_to_parent, true) AND v_cn_bill_id IS NOT NULL AND v_parent.due_amount > 0 THEN
    v_apply_amt := LEAST(v_total, v_parent.due_amount);
    IF v_apply_amt > 0 THEN
      v_settle_res := public.rpc_apply_document_settlement(
        p_tenant_id,
        v_cn_bill_id,
        p_parent_bill_id,
        v_apply_amt,
        'pp-ar-cn-apply-' || v_cn_bill_id::text
      );
    END IF;
  END IF;

  RETURN v_res || jsonb_build_object(
    'ok', true,
    'parent_bill_id', p_parent_bill_id,
    'credit_amount', v_total,
    'settlement', v_settle_res
  );
END;
$$;

REVOKE ALL ON FUNCTION "public"."create_pp_ar_credit_note"(bigint, bigint, numeric, jsonb, text, boolean, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION "public"."create_pp_ar_credit_note"(bigint, bigint, numeric, jsonb, text, boolean, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION "public"."create_pp_ar_credit_note"(bigint, bigint, numeric, jsonb, text, boolean, uuid) TO service_role;


DROP FUNCTION IF EXISTS "public"."pack_pp_bundle_lines"(bigint, bigint, jsonb);
DROP FUNCTION IF EXISTS "public"."set_pp_bundle_weight"(bigint, bigint, numeric);
DROP FUNCTION IF EXISTS "public"."handover_pp_bundle"(bigint, bigint, jsonb);
DROP FUNCTION IF EXISTS "public"."_pp_order_line_packed_sum"(bigint, bigint);

CREATE OR REPLACE FUNCTION "public"."_pp_bill_line_order_line_id"(
    "p_tenant_id" bigint,
    "p_source_entity" "text",
    "p_source_id" "text",
    "p_meta" "jsonb"
) RETURNS bigint
    LANGUAGE "sql"
    STABLE
    AS $$
  SELECT COALESCE(
    NULLIF(btrim(p_meta->>'pp_order_line_id'), '')::bigint,
    CASE
      WHEN p_source_entity = 'public.pp_order_lines'
        THEN NULLIF(btrim(p_source_id), '')::bigint
    END,
    CASE
      WHEN p_source_entity = 'public.pp_shipment_line' THEN (
        SELECT sl.order_line_id
        FROM public.pp_shipment_line sl
        WHERE sl.tenant_id = p_tenant_id
          AND sl.id = NULLIF(btrim(p_source_id), '')::bigint
          AND sl.deleted_at IS NULL
        LIMIT 1
      )
    END
  );
$$;

ALTER FUNCTION "public"."_pp_bill_line_order_line_id"(bigint, text, text, jsonb) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."_pp_bundle_billed_items_agg"(
    "p_tenant_id" bigint,
    "p_bundle_id" bigint
) RETURNS TABLE (
    "order_line_id" bigint,
    "billed_qty" numeric
)
    LANGUAGE "sql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
  SELECT
    x.order_line_id,
    sum(x.qty)::numeric AS billed_qty
  FROM (
    SELECT
      public._pp_bill_line_order_line_id(
        p_tenant_id,
        bl.source_entity,
        bl.source_id,
        bl.meta
      ) AS order_line_id,
      bl.quantity AS qty
    FROM money_kernel.bill_bundle_items bi
    INNER JOIN money_kernel.bills b
      ON b.tenant_id = bi.tenant_id
      AND b.id = bi.bill_id
      AND b.kind = 'proxy_purchase_ar'
      AND b.status <> 'voided'
    INNER JOIN money_kernel.bill_lines bl
      ON bl.tenant_id = b.tenant_id
      AND bl.bill_id = b.id
    WHERE bi.tenant_id = p_tenant_id
      AND bi.bundle_id = p_bundle_id
  ) x
  WHERE x.order_line_id IS NOT NULL
    AND x.qty > 0
  GROUP BY x.order_line_id;
$$;

ALTER FUNCTION "public"."_pp_bundle_billed_items_agg"(bigint, bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."list_pp_bundle_boxes"(
    "p_tenant_id" bigint,
    "p_bundle_id" bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_boxes jsonb;
  v_billed jsonb;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM 1
  FROM money_kernel.bill_bundles bb
  WHERE bb.tenant_id = p_tenant_id
    AND bb.id = p_bundle_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Bundle % not found', p_bundle_id USING ERRCODE = 'P0002';
  END IF;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', bx.id,
        'box_no', bx.box_no,
        'weight_kg', bx.weight_kg,
        'lines', COALESCE((
          SELECT jsonb_agg(
            jsonb_build_object(
              'order_line_id', bln.order_line_id,
              'packed_qty', bln.packed_qty,
              'delivered_qty', bln.delivered_qty,
              'product_name', ol.product_name,
              'image_url', ol.image_url,
              'url', ol.url
            )
            ORDER BY bln.order_line_id
          )
          FROM public.pp_bundle_box_lines bln
          INNER JOIN public.pp_order_lines ol
            ON ol.id = bln.order_line_id
            AND ol.tenant_id = p_tenant_id
            AND ol.deleted_at IS NULL
          WHERE bln.tenant_id = p_tenant_id
            AND bln.box_id = bx.id
            AND bln.deleted_at IS NULL
        ), '[]'::jsonb)
      )
      ORDER BY bx.box_no, bx.id
    ),
    '[]'::jsonb
  ) INTO v_boxes
  FROM public.pp_bundle_boxes bx
  WHERE bx.tenant_id = p_tenant_id
    AND bx.bundle_id = p_bundle_id
    AND bx.deleted_at IS NULL;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'order_line_id', agg.order_line_id,
        'billed_qty', agg.billed_qty,
        'boxed_qty', COALESCE(boxed.total_boxed, 0),
        'product_name', ol.product_name,
        'image_url', ol.image_url,
        'url', ol.url
      )
      ORDER BY agg.order_line_id
    ),
    '[]'::jsonb
  ) INTO v_billed
  FROM public._pp_bundle_billed_items_agg(p_tenant_id, p_bundle_id) agg
  LEFT JOIN LATERAL (
    SELECT sum(bln.packed_qty) AS total_boxed
    FROM public.pp_bundle_box_lines bln
    INNER JOIN public.pp_bundle_boxes bx
      ON bx.id = bln.box_id
      AND bx.tenant_id = p_tenant_id
      AND bx.bundle_id = p_bundle_id
      AND bx.deleted_at IS NULL
    WHERE bln.tenant_id = p_tenant_id
      AND bln.order_line_id = agg.order_line_id
      AND bln.deleted_at IS NULL
  ) boxed ON true
  INNER JOIN public.pp_order_lines ol
    ON ol.id = agg.order_line_id
    AND ol.tenant_id = p_tenant_id
    AND ol.deleted_at IS NULL;

  RETURN jsonb_build_object(
    'bundle_id', p_bundle_id,
    'boxes', v_boxes,
    'billed_items', v_billed
  );
END;
$$;

ALTER FUNCTION "public"."list_pp_bundle_boxes"(bigint, bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."ensure_pp_bundle_default_box"(
    "p_tenant_id" bigint,
    "p_bundle_id" bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_box_count int;
  v_box1_id bigint;
  v_bundle_status text;
  v_rec record;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  SELECT bb.status INTO v_bundle_status
  FROM money_kernel.bill_bundles bb
  WHERE bb.tenant_id = p_tenant_id
    AND bb.id = p_bundle_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Bundle % not found', p_bundle_id USING ERRCODE = 'P0002';
  END IF;

  SELECT count(*)::int INTO v_box_count
  FROM public.pp_bundle_boxes bx
  WHERE bx.tenant_id = p_tenant_id
    AND bx.bundle_id = p_bundle_id
    AND bx.deleted_at IS NULL;

  IF v_box_count = 0 AND v_bundle_status = 'open' THEN
    INSERT INTO public.pp_bundle_boxes (tenant_id, bundle_id, box_no)
    VALUES (p_tenant_id, p_bundle_id, 1)
    RETURNING id INTO v_box1_id;

    FOR v_rec IN
      SELECT * FROM public._pp_bundle_billed_items_agg(p_tenant_id, p_bundle_id)
    LOOP
      IF v_rec.billed_qty > 0 THEN
        INSERT INTO public.pp_bundle_box_lines (
          tenant_id, box_id, order_line_id, packed_qty
        ) VALUES (
          p_tenant_id, v_box1_id, v_rec.order_line_id, v_rec.billed_qty
        )
        ON CONFLICT ("tenant_id", "box_id", "order_line_id")
        WHERE ("deleted_at" IS NULL)
        DO UPDATE SET
          packed_qty = EXCLUDED.packed_qty,
          updated_at = now();
      END IF;
    END LOOP;
  END IF;

  RETURN public.list_pp_bundle_boxes(p_tenant_id, p_bundle_id);
END;
$$;

ALTER FUNCTION "public"."ensure_pp_bundle_default_box"(bigint, bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."sync_pp_bundle_boxes_to_billed"(
    "p_tenant_id" bigint,
    "p_bundle_id" bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_bundle_status text;
  v_box1_id bigint;
  v_order_line_id bigint;
  v_billed numeric;
  v_boxed numeric;
  v_remainder numeric;
  v_excess numeric;
  v_take numeric;
  v_new_packed numeric;
  v_existing numeric;
  v_bln record;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  SELECT bb.status INTO v_bundle_status
  FROM money_kernel.bill_bundles bb
  WHERE bb.tenant_id = p_tenant_id
    AND bb.id = p_bundle_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Bundle % not found', p_bundle_id USING ERRCODE = 'P0002';
  END IF;

  FOR v_order_line_id IN
    SELECT x.order_line_id
    FROM (
      SELECT agg.order_line_id
      FROM public._pp_bundle_billed_items_agg(p_tenant_id, p_bundle_id) agg
      UNION
      SELECT bln.order_line_id
      FROM public.pp_bundle_box_lines bln
      INNER JOIN public.pp_bundle_boxes bx
        ON bx.id = bln.box_id
        AND bx.tenant_id = p_tenant_id
        AND bx.bundle_id = p_bundle_id
        AND bx.deleted_at IS NULL
      WHERE bln.tenant_id = p_tenant_id
        AND bln.deleted_at IS NULL
    ) x
  LOOP
    SELECT COALESCE(sum(agg.billed_qty), 0) INTO v_billed
    FROM public._pp_bundle_billed_items_agg(p_tenant_id, p_bundle_id) agg
    WHERE agg.order_line_id = v_order_line_id;

    SELECT COALESCE(sum(bln.packed_qty), 0) INTO v_boxed
    FROM public.pp_bundle_box_lines bln
    INNER JOIN public.pp_bundle_boxes bx
      ON bx.id = bln.box_id
      AND bx.tenant_id = p_tenant_id
      AND bx.bundle_id = p_bundle_id
      AND bx.deleted_at IS NULL
    WHERE bln.tenant_id = p_tenant_id
      AND bln.order_line_id = v_order_line_id
      AND bln.deleted_at IS NULL;

    v_excess := v_boxed - v_billed;
    IF v_excess > 0 THEN
      FOR v_bln IN
        SELECT bln.id, bln.packed_qty, bln.delivered_qty
        FROM public.pp_bundle_box_lines bln
        INNER JOIN public.pp_bundle_boxes bx
          ON bx.id = bln.box_id
          AND bx.tenant_id = p_tenant_id
          AND bx.bundle_id = p_bundle_id
          AND bx.deleted_at IS NULL
        WHERE bln.tenant_id = p_tenant_id
          AND bln.order_line_id = v_order_line_id
          AND bln.deleted_at IS NULL
        ORDER BY bx.box_no ASC, bx.id ASC, bln.id ASC
      LOOP
        EXIT WHEN v_excess <= 0;
        v_take := LEAST(v_bln.packed_qty, v_excess);
        v_new_packed := v_bln.packed_qty - v_take;
        v_excess := v_excess - v_take;
        IF v_new_packed <= 0 THEN
          UPDATE public.pp_bundle_box_lines
          SET deleted_at = now(),
              updated_at = now()
          WHERE id = v_bln.id
            AND tenant_id = p_tenant_id;
        ELSE
          UPDATE public.pp_bundle_box_lines
          SET packed_qty = v_new_packed,
              delivered_qty = LEAST(v_bln.delivered_qty, v_new_packed),
              updated_at = now()
          WHERE id = v_bln.id
            AND tenant_id = p_tenant_id;
        END IF;
      END LOOP;
    END IF;

    IF v_bundle_status <> 'open' THEN
      CONTINUE;
    END IF;

    SELECT COALESCE(sum(agg.billed_qty), 0) INTO v_billed
    FROM public._pp_bundle_billed_items_agg(p_tenant_id, p_bundle_id) agg
    WHERE agg.order_line_id = v_order_line_id;

    SELECT COALESCE(sum(bln.packed_qty), 0) INTO v_boxed
    FROM public.pp_bundle_box_lines bln
    INNER JOIN public.pp_bundle_boxes bx
      ON bx.id = bln.box_id
      AND bx.tenant_id = p_tenant_id
      AND bx.bundle_id = p_bundle_id
      AND bx.deleted_at IS NULL
    WHERE bln.tenant_id = p_tenant_id
      AND bln.order_line_id = v_order_line_id
      AND bln.deleted_at IS NULL;

    v_remainder := v_billed - v_boxed;
    IF v_remainder <= 0 THEN
      CONTINUE;
    END IF;

    SELECT bx.id INTO v_box1_id
    FROM public.pp_bundle_boxes bx
    WHERE bx.tenant_id = p_tenant_id
      AND bx.bundle_id = p_bundle_id
      AND bx.deleted_at IS NULL
    ORDER BY bx.box_no ASC, bx.id ASC
    LIMIT 1;

    IF v_box1_id IS NULL THEN
      INSERT INTO public.pp_bundle_boxes (tenant_id, bundle_id, box_no)
      VALUES (p_tenant_id, p_bundle_id, 1)
      RETURNING id INTO v_box1_id;
    END IF;

    SELECT bln.packed_qty INTO v_existing
    FROM public.pp_bundle_box_lines bln
    WHERE bln.tenant_id = p_tenant_id
      AND bln.box_id = v_box1_id
      AND bln.order_line_id = v_order_line_id
      AND bln.deleted_at IS NULL;

    IF v_existing IS NULL THEN
      UPDATE public.pp_bundle_box_lines
      SET deleted_at = NULL,
          packed_qty = v_remainder,
          delivered_qty = 0,
          updated_at = now()
      WHERE tenant_id = p_tenant_id
        AND box_id = v_box1_id
        AND order_line_id = v_order_line_id
        AND deleted_at IS NOT NULL;

      IF NOT FOUND THEN
        INSERT INTO public.pp_bundle_box_lines (
          tenant_id, box_id, order_line_id, packed_qty
        ) VALUES (
          p_tenant_id, v_box1_id, v_order_line_id, v_remainder
        )
        ON CONFLICT ("tenant_id", "box_id", "order_line_id")
        WHERE ("deleted_at" IS NULL)
        DO UPDATE SET
          packed_qty = public.pp_bundle_box_lines.packed_qty + EXCLUDED.packed_qty,
          updated_at = now();
      END IF;
    ELSE
      UPDATE public.pp_bundle_box_lines
      SET packed_qty = v_existing + v_remainder,
          updated_at = now()
      WHERE tenant_id = p_tenant_id
        AND box_id = v_box1_id
        AND order_line_id = v_order_line_id
        AND deleted_at IS NULL;
    END IF;
  END LOOP;

  RETURN public.list_pp_bundle_boxes(p_tenant_id, p_bundle_id);
END;
$$;

ALTER FUNCTION "public"."sync_pp_bundle_boxes_to_billed"(bigint, bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."create_pp_bundle_box"(
    "p_tenant_id" bigint,
    "p_bundle_id" bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_next int;
  v_id bigint;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM 1
  FROM money_kernel.bill_bundles bb
  WHERE bb.tenant_id = p_tenant_id
    AND bb.id = p_bundle_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Bundle % not found', p_bundle_id USING ERRCODE = 'P0002';
  END IF;

  SELECT COALESCE(max(bx.box_no), 0) + 1 INTO v_next
  FROM public.pp_bundle_boxes bx
  WHERE bx.tenant_id = p_tenant_id
    AND bx.bundle_id = p_bundle_id
    AND bx.deleted_at IS NULL;

  INSERT INTO public.pp_bundle_boxes (tenant_id, bundle_id, box_no)
  VALUES (p_tenant_id, p_bundle_id, v_next)
  RETURNING id INTO v_id;

  RETURN jsonb_build_object(
    'id', v_id,
    'box_no', v_next,
    'bundle_id', p_bundle_id
  );
END;
$$;

ALTER FUNCTION "public"."create_pp_bundle_box"(bigint, bigint) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."save_pp_bundle_box_lines"(
    "p_tenant_id" bigint,
    "p_box_id" bigint,
    "p_lines" jsonb
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_item jsonb;
  v_order_line_id bigint;
  v_packed_qty numeric;
  v_bundle_id bigint;
  v_count int := 0;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  SELECT bx.bundle_id INTO v_bundle_id
  FROM public.pp_bundle_boxes bx
  WHERE bx.id = p_box_id
    AND bx.tenant_id = p_tenant_id
    AND bx.deleted_at IS NULL;
  IF v_bundle_id IS NULL THEN
    RAISE EXCEPTION 'Box % not found', p_box_id USING ERRCODE = 'P0002';
  END IF;

  IF p_lines IS NULL OR jsonb_typeof(p_lines) <> 'array' THEN
    RAISE EXCEPTION 'p_lines must be a json array' USING ERRCODE = '22023';
  END IF;

  FOR v_item IN SELECT value FROM jsonb_array_elements(p_lines)
  LOOP
    v_order_line_id := NULLIF(v_item->>'order_line_id', '')::bigint;
    v_packed_qty := NULLIF(v_item->>'packed_qty', '')::numeric;

    IF v_order_line_id IS NULL OR v_packed_qty IS NULL OR v_packed_qty < 0 THEN
      RAISE EXCEPTION 'Each item requires order_line_id and non-negative packed_qty' USING ERRCODE = '22023';
    END IF;

    IF v_packed_qty = 0 THEN
      UPDATE public.pp_bundle_box_lines
      SET deleted_at = now(),
          updated_at = now()
      WHERE tenant_id = p_tenant_id
        AND box_id = p_box_id
        AND order_line_id = v_order_line_id
        AND deleted_at IS NULL;
    ELSE
      UPDATE public.pp_bundle_box_lines
      SET deleted_at = NULL,
          packed_qty = v_packed_qty,
          delivered_qty = 0,
          updated_at = now()
      WHERE tenant_id = p_tenant_id
        AND box_id = p_box_id
        AND order_line_id = v_order_line_id
        AND deleted_at IS NOT NULL;

      IF NOT FOUND THEN
        INSERT INTO public.pp_bundle_box_lines (
          tenant_id, box_id, order_line_id, packed_qty
        ) VALUES (
          p_tenant_id, p_box_id, v_order_line_id, v_packed_qty
        )
        ON CONFLICT ("tenant_id", "box_id", "order_line_id")
        WHERE ("deleted_at" IS NULL)
        DO UPDATE SET
          packed_qty = EXCLUDED.packed_qty,
          updated_at = now();
      END IF;
    END IF;

    v_count := v_count + 1;
  END LOOP;

  RETURN jsonb_build_object(
    'box_id', p_box_id,
    'bundle_id', v_bundle_id,
    'saved_count', v_count
  );
END;
$$;

ALTER FUNCTION "public"."save_pp_bundle_box_lines"(bigint, bigint, jsonb) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."set_pp_bundle_box_weight"(
    "p_tenant_id" bigint,
    "p_box_id" bigint,
    "p_weight_kg" numeric
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  IF p_weight_kg IS NULL OR p_weight_kg < 0 THEN
    RAISE EXCEPTION 'Weight must be non-negative' USING ERRCODE = '22023';
  END IF;

  UPDATE public.pp_bundle_boxes bx
  SET weight_kg = round(p_weight_kg, 3),
      updated_at = now()
  WHERE bx.id = p_box_id
    AND bx.tenant_id = p_tenant_id
    AND bx.deleted_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Box % not found', p_box_id USING ERRCODE = 'P0002';
  END IF;

  RETURN jsonb_build_object(
    'box_id', p_box_id,
    'weight_kg', round(p_weight_kg, 3)
  );
END;
$$;

ALTER FUNCTION "public"."set_pp_bundle_box_weight"(bigint, bigint, numeric) OWNER TO "postgres";

CREATE OR REPLACE FUNCTION "public"."handover_pp_bundle_box"(
    "p_tenant_id" bigint,
    "p_box_id" bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_updated int;
  v_bundle_status text;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  SELECT bb.status INTO v_bundle_status
  FROM public.pp_bundle_boxes bx
  INNER JOIN money_kernel.bill_bundles bb
    ON bb.id = bx.bundle_id
    AND bb.tenant_id = bx.tenant_id
  WHERE bx.id = p_box_id
    AND bx.tenant_id = p_tenant_id
    AND bx.deleted_at IS NULL;

  IF v_bundle_status IS NULL THEN
    RAISE EXCEPTION 'Box % not found', p_box_id USING ERRCODE = 'P0002';
  END IF;

  IF v_bundle_status <> 'open' THEN
    RAISE EXCEPTION 'invalid_state: bundle must be open to handover box' USING ERRCODE = '22023';
  END IF;

  UPDATE public.pp_bundle_box_lines bln
  SET delivered_qty = bln.packed_qty,
      updated_at = now()
  FROM public.pp_bundle_boxes bx
  WHERE bx.id = p_box_id
    AND bx.tenant_id = p_tenant_id
    AND bx.deleted_at IS NULL
    AND bln.box_id = bx.id
    AND bln.tenant_id = p_tenant_id
    AND bln.deleted_at IS NULL;

  GET DIAGNOSTICS v_updated = ROW_COUNT;

  RETURN jsonb_build_object(
    'box_id', p_box_id,
    'updated_count', v_updated
  );
END;
$$;

ALTER FUNCTION "public"."handover_pp_bundle_box"(bigint, bigint) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."list_pp_ar_credit_notes"(
    "p_tenant_id" bigint,
    "p_parent_bill_ids" bigint[]
) RETURNS "jsonb"
    LANGUAGE "sql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'bill_id', cn.id,
        'parent_bill_id', cn.parent_bill_id,
        'invoice_no', cn.invoice_no,
        'status', cn.status,
        'currency_code', cn.currency_code,
        'total_amount', cn.total_amount,
        'due_amount', cn.due_amount,
        'note', cn.note,
        'created_at', cn.created_at
      )
      ORDER BY cn.id DESC
    ),
    '[]'::jsonb
  )
  FROM money_kernel.bills cn
  WHERE cn.tenant_id = p_tenant_id
    AND cn.parent_bill_id = ANY(COALESCE(p_parent_bill_ids, ARRAY[]::bigint[]))
    AND cn.kind = 'credit_note'
    AND cn.status <> 'voided'
    AND public.has_active_tenant_membership(p_tenant_id);
$$;

REVOKE ALL ON FUNCTION "public"."list_pp_ar_credit_notes"(bigint, bigint[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION "public"."list_pp_ar_credit_notes"(bigint, bigint[]) TO authenticated;
GRANT EXECUTE ON FUNCTION "public"."list_pp_ar_credit_notes"(bigint, bigint[]) TO service_role;

CREATE OR REPLACE FUNCTION "public"."list_pp_store_ap_order_groups_page"(
    "p_tenant_id" bigint,
    "p_store_host" "text",
    "p_limit" integer DEFAULT 25,
    "p_cursor_sort_key" "text" DEFAULT NULL::"text"
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_store text;
  v_limit integer;
  v_rows jsonb := '[]'::jsonb;
  v_fetched integer;
  v_has_more boolean := false;
  v_next_cursor text := NULL;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  v_store := nullif(lower(btrim(COALESCE(p_store_host, ''))), '');
  IF v_store IS NULL THEN
    RETURN jsonb_build_object(
      'data', '[]'::jsonb,
      'meta', jsonb_build_object('has_more', false, 'next_cursor', NULL)
    );
  END IF;

  v_limit := greatest(1, least(COALESCE(p_limit, 25), 100));

  WITH store_groups AS (
    SELECT
      COALESCE(NULLIF(btrim(l.origin_order_number), ''), '') AS sort_key,
      array_remove(array_agg(DISTINCT l.bill_id), NULL) AS line_bill_ids
    FROM public.pp_order_lines l
    WHERE l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL
      AND lower(COALESCE(public._pp_order_line_url_host(l.url), '')) = v_store
    GROUP BY 1
  ),
  paged_groups AS (
    SELECT g.sort_key, g.line_bill_ids
    FROM store_groups g
    WHERE p_cursor_sort_key IS NULL OR g.sort_key < p_cursor_sort_key
    ORDER BY g.sort_key DESC
    LIMIT v_limit + 1
  )
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'sort_key', pg.sort_key,
        'order_key', CASE WHEN pg.sort_key = '' THEN '__UNASSIGNED__' ELSE pg.sort_key END,
        'order_no', NULLIF(pg.sort_key, ''),
        'lines', COALESCE(gl.lines_json, '[]'::jsonb),
        'bill', gb.bill_json
      )
      ORDER BY pg.sort_key DESC
    ),
    '[]'::jsonb
  )
  INTO v_rows
  FROM paged_groups pg
  LEFT JOIN LATERAL (
    SELECT COALESCE(
      jsonb_agg(
        public._pp_order_line_to_json(l, ship.shipment_id, ship.shipment_status)
        || jsonb_build_object(
          'customer_group_name', cg.name,
          'supplier_group_name', sg.name,
          'request_number', req.request_number,
          'request_bucket_instructions', req.bucket_instructions,
          'invoice_no', b.invoice_no,
          'ar_invoice_no', arb.invoice_no,
          'ap_bills', public._pp_order_line_linked_bills_json(p_tenant_id, l.id, 'proxy_purchase_ap'),
          'ar_bills', public._pp_order_line_linked_bills_json(p_tenant_id, l.id, 'proxy_purchase_ar'),
          'shipment_allocations', public._pp_order_line_shipments_json(p_tenant_id, l.id),
          'shipped_qty', public._pp_order_line_shipped_qty(p_tenant_id, l.id),
          'uk_ready_qty', public._pp_order_line_uk_ready_qty(p_tenant_id, l.id),
          'ap_billed_qty', public._pp_order_line_billed_qty(p_tenant_id, l.id, 'proxy_purchase_ap'),
          'ar_billed_qty', public._pp_order_line_billed_qty(p_tenant_id, l.id, 'proxy_purchase_ar'),
          'purchase_batches', public._pp_order_line_purchase_batches_json(p_tenant_id, l.id)
        )
        ORDER BY l.created_at DESC, l.id DESC
      ),
      '[]'::jsonb
    ) AS lines_json
    FROM public.pp_order_lines l
    LEFT JOIN LATERAL (
      SELECT s.id AS shipment_id, s.status::text AS shipment_status
      FROM public.pp_shipment_line sl
      INNER JOIN public.pp_shipment s
        ON s.id = sl.shipment_id
        AND s.tenant_id = l.tenant_id
        AND s.deleted_at IS NULL
      WHERE sl.tenant_id = l.tenant_id
        AND sl.order_line_id = l.id
        AND sl.deleted_at IS NULL
      ORDER BY s.created_at DESC, s.id DESC
      LIMIT 1
    ) ship ON true
    LEFT JOIN public.pp_people_group cg ON cg.id = l.pp_customer_group_id AND cg.deleted_at IS NULL
    LEFT JOIN public.pp_people_group sg ON sg.id = l.pp_supplier_group_id AND sg.deleted_at IS NULL
    LEFT JOIN public.pp_purchase_requests req
      ON req.id = l.purchase_request_id
      AND req.tenant_id = p_tenant_id
      AND req.deleted_at IS NULL
    LEFT JOIN money_kernel.bills b
      ON b.id = l.bill_id
      AND b.tenant_id = p_tenant_id
    LEFT JOIN money_kernel.bills arb
      ON arb.id = l.ar_bill_id
      AND arb.tenant_id = p_tenant_id
    WHERE l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL
      AND lower(COALESCE(public._pp_order_line_url_host(l.url), '')) = v_store
      AND COALESCE(NULLIF(btrim(l.origin_order_number), ''), '') = pg.sort_key
  ) gl ON true
  LEFT JOIN LATERAL (
    SELECT jsonb_build_object(
      'bill_id', b.id,
      'kind', b.kind,
      'status', b.status,
      'invoice_no', b.invoice_no,
      'invoice_date', b.invoice_date,
      'currency_code', b.currency_code,
      'total_amount', b.total_amount,
      'paid_amount', b.paid_amount,
      'due_amount', b.due_amount,
      'books_exchange_rate', (
        SELECT round(SUM(bs.allocated_books_amount) / NULLIF(SUM(bs.allocated_amount), 0), 6)
        FROM money_kernel.bill_settlements bs
        WHERE bs.tenant_id = p_tenant_id
          AND bs.bill_id = b.id
          AND bs.settlement_kind = 'pay'
          AND bs.allocated_books_amount > 0
      ),
      'note', b.note,
      'store_host', b.meta->>'pp_store_host',
      'origin_order_number', b.meta->>'pp_origin_order_number',
      'pp_supplier_group_id', nullif(b.meta->>'pp_supplier_group_id', '')::bigint,
      'created_at', b.created_at,
      'updated_at', b.updated_at
    ) AS bill_json
    FROM money_kernel.bills b
    WHERE b.tenant_id = p_tenant_id
      AND b.kind = 'proxy_purchase_ap'
      AND b.status <> 'voided'
      AND lower(COALESCE(b.meta->>'pp_store_host', '')) = v_store
      AND (
        (pg.sort_key <> '' AND btrim(COALESCE(b.meta->>'pp_origin_order_number', '')) = pg.sort_key)
        OR b.id = ANY(pg.line_bill_ids)
      )
    ORDER BY
      CASE WHEN pg.sort_key <> '' AND btrim(COALESCE(b.meta->>'pp_origin_order_number', '')) = pg.sort_key THEN 0 ELSE 1 END,
      b.id DESC
    LIMIT 1
  ) gb ON true;

  v_fetched := COALESCE(jsonb_array_length(v_rows), 0);
  IF v_fetched > v_limit THEN
    v_has_more := true;
    v_rows := COALESCE(
      (
        SELECT jsonb_agg(elem ORDER BY (elem->>'sort_key') DESC)
        FROM (
          SELECT elem
          FROM jsonb_array_elements(v_rows) AS elem
          LIMIT v_limit
        ) trimmed
      ),
      '[]'::jsonb
    );
  END IF;

  IF v_has_more AND COALESCE(jsonb_array_length(v_rows), 0) > 0 THEN
    v_next_cursor := v_rows->(jsonb_array_length(v_rows) - 1)->>'sort_key';
  END IF;

  RETURN jsonb_build_object(
    'data', v_rows,
    'meta', jsonb_build_object(
      'has_more', v_has_more,
      'next_cursor', v_next_cursor
    )
  );
END;
$$;

ALTER FUNCTION "public"."list_pp_store_ap_order_groups_page"(bigint, text, integer, text) OWNER TO "postgres";
REVOKE ALL ON FUNCTION "public"."list_pp_store_ap_order_groups_page"(bigint, text, integer, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION "public"."list_pp_store_ap_order_groups_page"(bigint, text, integer, text) TO authenticated;
GRANT EXECUTE ON FUNCTION "public"."list_pp_store_ap_order_groups_page"(bigint, text, integer, text) TO service_role;

CREATE OR REPLACE FUNCTION "public"."list_pp_ar_bundles_page"(
    "p_tenant_id" bigint,
    "p_bundle_kind" "text" DEFAULT 'proxy_purchase_ar'::"text",
    "p_counterparty_profile_id" bigint DEFAULT NULL::bigint,
    "p_status" "text" DEFAULT NULL::"text",
    "p_limit" integer DEFAULT 25,
    "p_cursor_id" bigint DEFAULT NULL::bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'money_kernel', 'public', 'pg_temp'
    AS $$
DECLARE
  v_limit integer := greatest(1, least(COALESCE(p_limit, 25), 100));
  v_data jsonb := '[]'::jsonb;
  v_fetched integer;
  v_has_more boolean := false;
  v_next_cursor bigint := NULL;
BEGIN
  PERFORM money_kernel.assert_kernel_money_read(p_tenant_id);

  SELECT COALESCE(jsonb_agg(q.row_json ORDER BY q.id DESC), '[]'::jsonb)
  INTO v_data
  FROM (
    SELECT
      bb.id,
      jsonb_build_object(
        'id', bb.id,
        'bundle_no', bb.bundle_no,
        'bundle_kind', bb.bundle_kind,
        'title', bb.title,
        'status', bb.status,
        'counterparty_profile_id', bb.counterparty_profile_id,
        'currency_code', bb.currency_code,
        'meta', bb.meta,
        'note', bb.note,
        'created_at', bb.created_at,
        'updated_at', bb.updated_at,
        'bill_count', COALESCE(agg.bill_count, 0),
        'total_amount', COALESCE(agg.total_amount, 0),
        'paid_amount', COALESCE(agg.paid_amount, 0),
        'due_amount', COALESCE(agg.due_amount, 0),
        'written_off_amount', COALESCE(agg.written_off_amount, 0)
      ) AS row_json
    FROM money_kernel.bill_bundles bb
    LEFT JOIN LATERAL (
      SELECT
        COUNT(*) FILTER (WHERE b.status <> 'voided')::int AS bill_count,
        COALESCE(SUM(b.total_amount) FILTER (WHERE b.status <> 'voided'), 0) AS total_amount,
        COALESCE(SUM(b.paid_amount) FILTER (WHERE b.status <> 'voided'), 0) AS paid_amount,
        COALESCE(SUM(b.due_amount) FILTER (WHERE b.status <> 'voided'), 0) AS due_amount,
        COALESCE(SUM(b.written_off_amount) FILTER (WHERE b.status <> 'voided'), 0) AS written_off_amount
      FROM money_kernel.bill_bundle_items bi
      JOIN money_kernel.bills b
        ON b.id = bi.bill_id AND b.tenant_id = bi.tenant_id
      WHERE bi.tenant_id = bb.tenant_id AND bi.bundle_id = bb.id
    ) agg ON true
    WHERE bb.tenant_id = p_tenant_id
      AND (p_bundle_kind IS NULL OR bb.bundle_kind = p_bundle_kind)
      AND (p_counterparty_profile_id IS NULL OR bb.counterparty_profile_id = p_counterparty_profile_id)
      AND (p_status IS NULL OR bb.status = p_status)
      AND (p_status IS NOT NULL OR bb.status <> 'voided')
      AND (p_cursor_id IS NULL OR bb.id < p_cursor_id)
    ORDER BY bb.id DESC
    LIMIT v_limit + 1
  ) q;

  v_fetched := COALESCE(jsonb_array_length(v_data), 0);
  IF v_fetched > v_limit THEN
    v_has_more := true;
    v_data := COALESCE(
      (
        SELECT jsonb_agg(elem ORDER BY (elem->>'id')::bigint DESC)
        FROM (
          SELECT elem
          FROM jsonb_array_elements(v_data) AS elem
          LIMIT v_limit
        ) trimmed
      ),
      '[]'::jsonb
    );
  END IF;

  IF v_has_more AND COALESCE(jsonb_array_length(v_data), 0) > 0 THEN
    v_next_cursor := (v_data->(jsonb_array_length(v_data) - 1)->>'id')::bigint;
  END IF;

  RETURN jsonb_build_object(
    'data', v_data,
    'meta', jsonb_build_object(
      'has_more', v_has_more,
      'next_cursor', v_next_cursor
    )
  );
END;
$$;

ALTER FUNCTION "public"."list_pp_ar_bundles_page"(bigint, text, bigint, text, integer, bigint) OWNER TO "postgres";
REVOKE ALL ON FUNCTION "public"."list_pp_ar_bundles_page"(bigint, text, bigint, text, integer, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION "public"."list_pp_ar_bundles_page"(bigint, text, bigint, text, integer, bigint) TO authenticated;
GRANT EXECUTE ON FUNCTION "public"."list_pp_ar_bundles_page"(bigint, text, bigint, text, integer, bigint) TO service_role;

CREATE OR REPLACE FUNCTION "public"."list_pp_ar_store_order_groups_page"(
    "p_tenant_id" bigint,
    "p_customer_group_id" bigint,
    "p_limit" integer DEFAULT 25,
    "p_cursor_store_host" "text" DEFAULT NULL::"text",
    "p_cursor_order_no" "text" DEFAULT NULL::"text",
    "p_filter" "text" DEFAULT NULL::"text"
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_limit integer;
  v_filter text;
  v_rows jsonb := '[]'::jsonb;
  v_fetched integer;
  v_has_more boolean := false;
  v_next_cursor jsonb := NULL;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  IF p_customer_group_id IS NULL THEN
    RETURN jsonb_build_object(
      'data', '[]'::jsonb,
      'meta', jsonb_build_object('has_more', false, 'next_cursor', NULL)
    );
  END IF;

  v_limit := greatest(1, least(COALESCE(p_limit, 25), 100));
  v_filter := COALESCE(NULLIF(lower(btrim(p_filter)), ''), 'all');

  WITH raw_groups AS (
    SELECT
      COALESCE(NULLIF(public._pp_order_line_url_host(l.url), ''), 'unknown') AS store_host,
      COALESCE(NULLIF(btrim(l.origin_order_number), ''), 'NO_ORDER') AS order_no
    FROM public.pp_order_lines l
    WHERE l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL
      AND l.pp_customer_group_id = p_customer_group_id

    UNION

    SELECT
      COALESCE(NULLIF(btrim(b.meta->>'pp_store_host'), ''), 'unknown') AS store_host,
      COALESCE(NULLIF(btrim(b.meta->>'pp_origin_order_number'), ''), 'NO_ORDER') AS order_no
    FROM money_kernel.bills b
    LEFT JOIN public.pp_people_group cg
      ON cg.tenant_id = b.tenant_id
      AND cg.type = 'customer'
      AND cg.deleted_at IS NULL
      AND (
        cg.id = nullif(b.meta->>'pp_customer_group_id', '')::bigint
        OR (
          nullif(b.meta->>'pp_customer_group_id', '') IS NULL
          AND cg.profile_id = b.counterparty_profile_id
        )
      )
    WHERE b.tenant_id = p_tenant_id
      AND b.status <> 'voided'
      AND b.kind = 'proxy_purchase_ar'
      AND (
        nullif(b.meta->>'pp_customer_group_id', '')::bigint = p_customer_group_id
        OR cg.id = p_customer_group_id
      )
  ),
  distinct_groups AS (
    SELECT
      rg.store_host,
      rg.order_no,
      (rg.order_no = 'NO_ORDER') AS is_no_order
    FROM raw_groups rg
  ),
  filtered_groups AS (
    SELECT dg.store_host, dg.order_no, dg.is_no_order
    FROM distinct_groups dg
    WHERE (
      v_filter IN ('all', 'store')
      OR (
        v_filter = 'ready'
        AND EXISTS (
          SELECT 1
          FROM public.pp_order_lines l
          WHERE l.tenant_id = p_tenant_id
            AND l.deleted_at IS NULL
            AND l.pp_customer_group_id = p_customer_group_id
            AND COALESCE(NULLIF(public._pp_order_line_url_host(l.url), ''), 'unknown') = dg.store_host
            AND COALESCE(NULLIF(btrim(l.origin_order_number), ''), 'NO_ORDER') = dg.order_no
            AND public._pp_order_line_ar_billable_qty(p_tenant_id, l.id) > 0
        )
      )
      OR (
        v_filter = 'billed'
        AND EXISTS (
          SELECT 1
          FROM money_kernel.bills b
          LEFT JOIN public.pp_people_group cg
            ON cg.tenant_id = b.tenant_id
            AND cg.type = 'customer'
            AND cg.deleted_at IS NULL
            AND (
              cg.id = nullif(b.meta->>'pp_customer_group_id', '')::bigint
              OR (
                nullif(b.meta->>'pp_customer_group_id', '') IS NULL
                AND cg.profile_id = b.counterparty_profile_id
              )
            )
          WHERE b.tenant_id = p_tenant_id
            AND b.status <> 'voided'
            AND b.kind = 'proxy_purchase_ar'
            AND (
              nullif(b.meta->>'pp_customer_group_id', '')::bigint = p_customer_group_id
              OR cg.id = p_customer_group_id
            )
            AND COALESCE(NULLIF(btrim(b.meta->>'pp_store_host'), ''), 'unknown') = dg.store_host
            AND COALESCE(NULLIF(btrim(b.meta->>'pp_origin_order_number'), ''), 'NO_ORDER') = dg.order_no
        )
      )
      OR (
        v_filter = 'not_billed_not_ready'
        AND NOT EXISTS (
          SELECT 1
          FROM public.pp_order_lines l
          WHERE l.tenant_id = p_tenant_id
            AND l.deleted_at IS NULL
            AND l.pp_customer_group_id = p_customer_group_id
            AND COALESCE(NULLIF(public._pp_order_line_url_host(l.url), ''), 'unknown') = dg.store_host
            AND COALESCE(NULLIF(btrim(l.origin_order_number), ''), 'NO_ORDER') = dg.order_no
            AND public._pp_order_line_ar_billable_qty(p_tenant_id, l.id) > 0
        )
        AND NOT EXISTS (
          SELECT 1
          FROM money_kernel.bills b
          LEFT JOIN public.pp_people_group cg
            ON cg.tenant_id = b.tenant_id
            AND cg.type = 'customer'
            AND cg.deleted_at IS NULL
            AND (
              cg.id = nullif(b.meta->>'pp_customer_group_id', '')::bigint
              OR (
                nullif(b.meta->>'pp_customer_group_id', '') IS NULL
                AND cg.profile_id = b.counterparty_profile_id
              )
            )
          WHERE b.tenant_id = p_tenant_id
            AND b.status <> 'voided'
            AND b.kind = 'proxy_purchase_ar'
            AND (
              nullif(b.meta->>'pp_customer_group_id', '')::bigint = p_customer_group_id
              OR cg.id = p_customer_group_id
            )
            AND COALESCE(NULLIF(btrim(b.meta->>'pp_store_host'), ''), 'unknown') = dg.store_host
            AND COALESCE(NULLIF(btrim(b.meta->>'pp_origin_order_number'), ''), 'NO_ORDER') = dg.order_no
        )
      )
    )
  ),
  paged_groups AS (
    SELECT fg.store_host, fg.order_no, fg.is_no_order
    FROM filtered_groups fg
    WHERE (
      p_cursor_store_host IS NULL
      OR (fg.store_host, fg.is_no_order, fg.order_no) > (
        p_cursor_store_host,
        (COALESCE(p_cursor_order_no, '') = 'NO_ORDER'),
        COALESCE(p_cursor_order_no, '')
      )
    )
    ORDER BY fg.store_host ASC, fg.is_no_order ASC, fg.order_no ASC
    LIMIT v_limit + 1
  )
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'key', pg.store_host || '::' || pg.order_no,
        'store_host', pg.store_host,
        'order_no', pg.order_no,
        'order_lines', COALESCE(ol_agg.order_lines_json, '[]'::jsonb),
        'billable_lines', COALESCE(bl_agg.billable_lines_json, '[]'::jsonb),
        'bills', COALESCE(b_agg.bills_json, '[]'::jsonb),
        'has_charges_bill', COALESCE(b_agg.has_charges_bill, false)
      )
      ORDER BY pg.store_host ASC, pg.is_no_order ASC, pg.order_no ASC
    ),
    '[]'::jsonb
  )
  INTO v_rows
  FROM paged_groups pg
  LEFT JOIN LATERAL (
    SELECT COALESCE(
      jsonb_agg(
        public._pp_order_line_to_json(l, ship.shipment_id, ship.shipment_status)
        || jsonb_build_object(
          'customer_group_name', cg.name,
          'supplier_group_name', sg.name,
          'request_number', req.request_number,
          'request_bucket_instructions', req.bucket_instructions,
          'invoice_no', b.invoice_no,
          'ar_invoice_no', arb.invoice_no,
          'ap_bills', public._pp_order_line_linked_bills_json(p_tenant_id, l.id, 'proxy_purchase_ap'),
          'ar_bills', public._pp_order_line_linked_bills_json(p_tenant_id, l.id, 'proxy_purchase_ar'),
          'shipment_allocations', public._pp_order_line_shipments_json(p_tenant_id, l.id),
          'shipped_qty', public._pp_order_line_shipped_qty(p_tenant_id, l.id),
          'uk_ready_qty', public._pp_order_line_uk_ready_qty(p_tenant_id, l.id),
          'ap_billed_qty', public._pp_order_line_billed_qty(p_tenant_id, l.id, 'proxy_purchase_ap'),
          'ar_billed_qty', public._pp_order_line_billed_qty(p_tenant_id, l.id, 'proxy_purchase_ar'),
          'purchase_batches', public._pp_order_line_purchase_batches_json(p_tenant_id, l.id)
        )
        ORDER BY l.created_at DESC, l.id DESC
      ),
      '[]'::jsonb
    ) AS order_lines_json
    FROM public.pp_order_lines l
    LEFT JOIN LATERAL (
      SELECT s.id AS shipment_id, s.status::text AS shipment_status
      FROM public.pp_shipment_line sl
      INNER JOIN public.pp_shipment s
        ON s.id = sl.shipment_id
        AND s.tenant_id = l.tenant_id
        AND s.deleted_at IS NULL
      WHERE sl.tenant_id = l.tenant_id
        AND sl.order_line_id = l.id
        AND sl.deleted_at IS NULL
      ORDER BY s.created_at DESC, s.id DESC
      LIMIT 1
    ) ship ON true
    LEFT JOIN public.pp_people_group cg ON cg.id = l.pp_customer_group_id AND cg.deleted_at IS NULL
    LEFT JOIN public.pp_people_group sg ON sg.id = l.pp_supplier_group_id AND sg.deleted_at IS NULL
    LEFT JOIN public.pp_purchase_requests req
      ON req.id = l.purchase_request_id
      AND req.tenant_id = p_tenant_id
      AND req.deleted_at IS NULL
    LEFT JOIN money_kernel.bills b
      ON b.id = l.bill_id
      AND b.tenant_id = p_tenant_id
    LEFT JOIN money_kernel.bills arb
      ON arb.id = l.ar_bill_id
      AND arb.tenant_id = p_tenant_id
    WHERE l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL
      AND l.pp_customer_group_id = p_customer_group_id
      AND COALESCE(NULLIF(public._pp_order_line_url_host(l.url), ''), 'unknown') = pg.store_host
      AND COALESCE(NULLIF(btrim(l.origin_order_number), ''), 'NO_ORDER') = pg.order_no
  ) ol_agg ON true
  LEFT JOIN LATERAL (
    SELECT COALESCE(
      jsonb_agg(
        public._pp_order_line_to_json(l, ship.shipment_id, ship.shipment_status)
        || jsonb_build_object(
          'customer_group_name', cg.name,
          'supplier_group_name', sg.name,
          'request_number', req.request_number,
          'request_bucket_instructions', req.bucket_instructions,
          'ar_billable_qty', public._pp_order_line_ar_billable_qty(p_tenant_id, l.id),
          'ar_billed_qty', public._pp_order_line_billed_qty(p_tenant_id, l.id, 'proxy_purchase_ar'),
          'shipment_allocations', public._pp_order_line_shipments_json(p_tenant_id, l.id),
          'purchase_batches', public._pp_order_line_purchase_batches_json(p_tenant_id, l.id)
        )
        ORDER BY l.id ASC
      ),
      '[]'::jsonb
    ) AS billable_lines_json
    FROM public.pp_order_lines l
    LEFT JOIN LATERAL (
      SELECT s.id AS shipment_id, s.status::text AS shipment_status
      FROM public.pp_shipment_line sl
      INNER JOIN public.pp_shipment s
        ON s.id = sl.shipment_id
        AND s.tenant_id = l.tenant_id
        AND s.deleted_at IS NULL
      WHERE sl.tenant_id = l.tenant_id
        AND sl.order_line_id = l.id
        AND sl.deleted_at IS NULL
      ORDER BY s.created_at DESC, s.id DESC
      LIMIT 1
    ) ship ON true
    LEFT JOIN public.pp_people_group cg ON cg.id = l.pp_customer_group_id AND cg.deleted_at IS NULL
    LEFT JOIN public.pp_people_group sg ON sg.id = l.pp_supplier_group_id AND sg.deleted_at IS NULL
    LEFT JOIN public.pp_purchase_requests req
      ON req.id = l.purchase_request_id
      AND req.tenant_id = p_tenant_id
      AND req.deleted_at IS NULL
    WHERE l.tenant_id = p_tenant_id
      AND l.deleted_at IS NULL
      AND l.pp_customer_group_id = p_customer_group_id
      AND COALESCE(NULLIF(public._pp_order_line_url_host(l.url), ''), 'unknown') = pg.store_host
      AND COALESCE(NULLIF(btrim(l.origin_order_number), ''), 'NO_ORDER') = pg.order_no
      AND public._pp_order_line_ar_billable_qty(p_tenant_id, l.id) > 0
  ) bl_agg ON true
  LEFT JOIN LATERAL (
    SELECT
      COALESCE(
        jsonb_agg(
          jsonb_build_object(
            'bill_id', b.id,
            'kind', b.kind,
            'status', b.status,
            'invoice_no', b.invoice_no,
            'invoice_date', b.invoice_date,
            'currency_code', b.currency_code,
            'total_amount', b.total_amount,
            'paid_amount', b.paid_amount,
            'due_amount', b.due_amount,
            'note', b.note,
            'meta', b.meta,
            'counterparty_profile_id', b.counterparty_profile_id,
            'pp_customer_group_id', COALESCE(
              nullif(b.meta->>'pp_customer_group_id', '')::bigint,
              cg.id
            ),
            'customer_group_name', cg.name,
            'pp_store_host', b.meta->>'pp_store_host',
            'pp_origin_order_number', b.meta->>'pp_origin_order_number',
            'pp_ar_bill_group_key', b.meta->>'pp_ar_bill_group_key',
            'pp_is_group_charges_bill', COALESCE((b.meta->>'pp_is_group_charges_bill')::boolean, false),
            'bundles', COALESCE(bnd.bundles, '[]'::jsonb),
            'created_at', b.created_at,
            'updated_at', b.updated_at
          )
          ORDER BY b.id DESC
        ),
        '[]'::jsonb
      ) AS bills_json,
      COALESCE(bool_or(COALESCE((b.meta->>'pp_is_group_charges_bill')::boolean, false)), false) AS has_charges_bill
    FROM money_kernel.bills b
    LEFT JOIN public.pp_people_group cg
      ON cg.tenant_id = b.tenant_id
      AND cg.type = 'customer'
      AND cg.deleted_at IS NULL
      AND (
        cg.id = nullif(b.meta->>'pp_customer_group_id', '')::bigint
        OR (
          nullif(b.meta->>'pp_customer_group_id', '') IS NULL
          AND cg.profile_id = b.counterparty_profile_id
        )
      )
    LEFT JOIN LATERAL (
      SELECT COALESCE(
        jsonb_agg(
          jsonb_build_object(
            'bundle_id', bb.id,
            'bundle_no', bb.bundle_no,
            'title', bb.title,
            'status', bb.status
          )
          ORDER BY bb.id DESC
        ),
        '[]'::jsonb
      ) AS bundles
      FROM money_kernel.bill_bundle_items bi
      JOIN money_kernel.bill_bundles bb
        ON bb.id = bi.bundle_id
        AND bb.tenant_id = bi.tenant_id
        AND bb.status <> 'voided'
      WHERE bi.tenant_id = b.tenant_id
        AND bi.bill_id = b.id
    ) bnd ON true
    WHERE b.tenant_id = p_tenant_id
      AND b.status <> 'voided'
      AND b.kind = 'proxy_purchase_ar'
      AND (
        nullif(b.meta->>'pp_customer_group_id', '')::bigint = p_customer_group_id
        OR cg.id = p_customer_group_id
      )
      AND COALESCE(NULLIF(btrim(b.meta->>'pp_store_host'), ''), 'unknown') = pg.store_host
      AND COALESCE(NULLIF(btrim(b.meta->>'pp_origin_order_number'), ''), 'NO_ORDER') = pg.order_no
  ) b_agg ON true;

  v_fetched := COALESCE(jsonb_array_length(v_rows), 0);
  IF v_fetched > v_limit THEN
    v_has_more := true;
    v_rows := COALESCE(
      (
        SELECT jsonb_agg(
          elem
          ORDER BY (elem->>'store_host') ASC, ((elem->>'order_no') = 'NO_ORDER') ASC, (elem->>'order_no') ASC
        )
        FROM (
          SELECT elem
          FROM jsonb_array_elements(v_rows) AS elem
          LIMIT v_limit
        ) trimmed
      ),
      '[]'::jsonb
    );
  END IF;

  IF v_has_more AND COALESCE(jsonb_array_length(v_rows), 0) > 0 THEN
    v_next_cursor := jsonb_build_object(
      'store_host', v_rows->(jsonb_array_length(v_rows) - 1)->>'store_host',
      'order_no', v_rows->(jsonb_array_length(v_rows) - 1)->>'order_no'
    );
  END IF;

  RETURN jsonb_build_object(
    'data', v_rows,
    'meta', jsonb_build_object(
      'has_more', v_has_more,
      'next_cursor', v_next_cursor
    )
  );
END;
$$;

ALTER FUNCTION "public"."list_pp_ar_store_order_groups_page"(bigint, bigint, integer, text, text, text) OWNER TO "postgres";
REVOKE ALL ON FUNCTION "public"."list_pp_ar_store_order_groups_page"(bigint, bigint, integer, text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION "public"."list_pp_ar_store_order_groups_page"(bigint, bigint, integer, text, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION "public"."list_pp_ar_store_order_groups_page"(bigint, bigint, integer, text, text, text) TO service_role;

-- Per-shipment P&L snapshot refresh & read RPCs (see migration 20261227210500_pp_report_shipment_snapshot.sql)
DROP TRIGGER IF EXISTS "trg_pp_purchase_batches_mark_report_stale" ON "public"."pp_purchase_batches";
CREATE TRIGGER "trg_pp_purchase_batches_mark_report_stale"
  AFTER INSERT OR UPDATE OR DELETE ON "public"."pp_purchase_batches"
  FOR EACH ROW
  EXECUTE FUNCTION "public"."_pp_trg_mark_report_stale"();

DROP TRIGGER IF EXISTS "trg_pp_bundle_boxes_mark_report_stale" ON "public"."pp_bundle_boxes";
CREATE TRIGGER "trg_pp_bundle_boxes_mark_report_stale"
  AFTER INSERT OR UPDATE OR DELETE ON "public"."pp_bundle_boxes"
  FOR EACH ROW
  EXECUTE FUNCTION "public"."_pp_trg_mark_report_stale"();

CREATE OR REPLACE FUNCTION "public"."get_pp_shipment_pnl_report"(
  "p_tenant_id" bigint,
  "p_shipment_id" bigint,
  "p_force_refresh" boolean DEFAULT false
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
AS $$
DECLARE
  v_snap            public.pp_report_shipment_snapshot%ROWTYPE;
  v_enriched_bills  jsonb;
  v_store_extras    jsonb;
  v_fx_breakdown    jsonb;
  v_weighted_ap_fx  numeric(18,4);
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  v_snap := public._refresh_pp_shipment_snapshot_core(p_tenant_id, p_shipment_id, NOT COALESCE(p_force_refresh, false));

  WITH ship_ol AS (
    SELECT
      sl.order_line_id,
      SUM(sl.qty) AS ship_qty
    FROM public.pp_shipment_line sl
    WHERE sl.tenant_id = p_tenant_id
      AND sl.shipment_id = p_shipment_id
      AND sl.deleted_at IS NULL
    GROUP BY sl.order_line_id
  ),
  bill_ol AS (
    SELECT DISTINCT
      (arr.elem->>'id')::bigint AS bill_id,
      arr.elem->>'kind' AS kind,
      COALESCE(
        NULLIF(bl.meta->>'pp_order_line_id', '')::bigint,
        pb.order_line_id,
        sl.order_line_id,
        CASE WHEN bl.source_entity = 'public.pp_order_lines' THEN NULLIF(bl.source_id, '')::bigint END
      ) AS order_line_id
    FROM jsonb_array_elements(COALESCE(v_snap.bills_json, '[]'::jsonb)) AS arr(elem)
    JOIN money_kernel.bill_lines bl
      ON bl.bill_id = (arr.elem->>'id')::bigint
     AND bl.tenant_id = p_tenant_id
    LEFT JOIN public.pp_purchase_batches pb
      ON bl.source_entity = 'public.pp_purchase_batches'
     AND pb.id = NULLIF(bl.source_id, '')::bigint
     AND pb.tenant_id = p_tenant_id
     AND pb.deleted_at IS NULL
    LEFT JOIN public.pp_shipment_line sl
      ON bl.source_entity = 'public.pp_shipment_line'
     AND sl.id = NULLIF(bl.source_id, '')::bigint
     AND sl.tenant_id = p_tenant_id
     AND sl.deleted_at IS NULL
    WHERE (arr.elem->>'kind') IN ('proxy_purchase_ap', 'proxy_purchase_ar')
      AND bl.source_entity IN ('public.pp_purchase_batches', 'public.pp_order_lines', 'public.pp_shipment_line')
  ),
  ap_bill_alloc AS (
    SELECT
      x.bill_id,
      round(
        x.ship_items_source
        + x.extras_source * (x.ship_item_qty / GREATEST(x.total_item_qty, 1)),
        4
      ) AS allocated_source_amount
    FROM (
      SELECT
        b.id AS bill_id,
        COALESCE(SUM(
          CASE
            WHEN bl.source_entity IN ('public.pp_purchase_batches', 'public.pp_order_lines')
              AND so.order_line_id IS NOT NULL
            THEN bl.line_total * (LEAST(bl.quantity, so.ship_qty) / GREATEST(bl.quantity, 1))
            ELSE 0
          END
        ), 0) AS ship_items_source,
        COALESCE(SUM(
          CASE
            WHEN bl.source_entity IN ('public.pp_purchase_batches', 'public.pp_order_lines')
              AND so.order_line_id IS NOT NULL
            THEN LEAST(bl.quantity, so.ship_qty)
            ELSE 0
          END
        ), 0) AS ship_item_qty,
        COALESCE(SUM(
          CASE
            WHEN bl.source_entity IN ('public.pp_purchase_batches', 'public.pp_order_lines')
            THEN bl.quantity
            ELSE 0
          END
        ), 0) AS total_item_qty,
        COALESCE(SUM(
          CASE
            WHEN bl.source_entity IS NULL
              OR COALESCE(bl.meta->>'kind', '') IN ('store_shipping_fee', 'store_tax_fee', 'store_other_fee')
            THEN bl.line_total
            ELSE 0
          END
        ), 0) AS extras_source
      FROM jsonb_array_elements(COALESCE(v_snap.bills_json, '[]'::jsonb)) AS arr(elem)
      JOIN money_kernel.bills b
        ON b.id = (arr.elem->>'id')::bigint
       AND b.tenant_id = p_tenant_id
       AND b.kind = 'proxy_purchase_ap'
       AND b.status <> 'voided'
      JOIN money_kernel.bill_lines bl
        ON bl.bill_id = b.id
       AND bl.tenant_id = p_tenant_id
      LEFT JOIN public.pp_purchase_batches pb
        ON bl.source_entity = 'public.pp_purchase_batches'
       AND pb.id = NULLIF(bl.source_id, '')::bigint
       AND pb.tenant_id = p_tenant_id
       AND pb.deleted_at IS NULL
      LEFT JOIN ship_ol so
        ON so.order_line_id = COALESCE(
          pb.order_line_id,
          CASE WHEN bl.source_entity = 'public.pp_order_lines' THEN NULLIF(bl.source_id, '')::bigint END
        )
      GROUP BY b.id
    ) x
  ),
  product_links AS (
    SELECT DISTINCT a.bill_id, b.bill_id AS related_bill_id
    FROM bill_ol a
    JOIN bill_ol b
      ON b.order_line_id = a.order_line_id
     AND a.order_line_id IS NOT NULL
     AND (
       (a.kind = 'proxy_purchase_ap' AND b.kind = 'proxy_purchase_ar')
       OR (a.kind = 'proxy_purchase_ar' AND b.kind = 'proxy_purchase_ap')
     )
  ),
  cargo_links AS (
    SELECT DISTINCT
      (a.elem->>'id')::bigint AS bill_id,
      (b.elem->>'id')::bigint AS related_bill_id
    FROM jsonb_array_elements(COALESCE(v_snap.bills_json, '[]'::jsonb)) AS a(elem)
    JOIN jsonb_array_elements(COALESCE(v_snap.bills_json, '[]'::jsonb)) AS b(elem)
      ON (
        (a.elem->>'kind' = 'proxy_purchase_cargo' AND b.elem->>'kind' = 'proxy_purchase_ar_cargo')
        OR (a.elem->>'kind' = 'proxy_purchase_ar_cargo' AND b.elem->>'kind' = 'proxy_purchase_cargo')
      )
  ),
  all_links AS (
    SELECT bill_id, related_bill_id FROM product_links
    UNION
    SELECT bill_id, related_bill_id FROM cargo_links
  ),
  related_by_bill AS (
    SELECT
      l.bill_id,
      jsonb_agg(
        jsonb_build_object(
          'id', rb.id,
          'invoice_no', rb.invoice_no,
          'status', rb.status,
          'store_host', NULLIF(rb.meta->>'pp_store_host', ''),
          'bdt_amount', COALESCE((r_elem.elem->>'bdt_amount')::numeric, rb.total_amount)
        )
        ORDER BY rb.id ASC
      ) AS related_bills
    FROM all_links l
    JOIN money_kernel.bills rb
      ON rb.id = l.related_bill_id
     AND rb.tenant_id = p_tenant_id
     AND rb.status <> 'voided'
    LEFT JOIN jsonb_array_elements(COALESCE(v_snap.bills_json, '[]'::jsonb)) AS r_elem(elem)
      ON (r_elem.elem->>'id')::bigint = rb.id
    GROUP BY l.bill_id
  ),
  enriched_rows AS (
    SELECT
      arr.ord,
      arr.elem,
      b.id,
      b.kind,
      COALESCE(b.currency_code, 'BDT') AS currency_code,
      b.total_amount,
      b.meta,
      rel.related_bills,
      CASE
        WHEN b.kind IN ('proxy_purchase_ap', 'proxy_purchase_cargo') THEN
          COALESCE(ap_fx.active_rate, NULLIF(b.meta->>'books_exchange_rate', '')::numeric, v_snap.settlement_fx_rate)
        ELSE
          NULLIF(b.meta->>'books_exchange_rate', '')::numeric
      END AS effective_fx,
      CASE
        WHEN b.kind = 'proxy_purchase_ap' AND alloc.allocated_source_amount IS NOT NULL
          THEN alloc.allocated_source_amount
        ELSE b.total_amount
      END AS allocated_source_amount,
      CASE
        WHEN b.kind IN ('proxy_purchase_ap', 'proxy_purchase_cargo')
          AND COALESCE(b.currency_code, 'BDT') <> 'BDT'
        THEN round(
          b.total_amount * COALESCE(ap_fx.active_rate, NULLIF(b.meta->>'books_exchange_rate', '')::numeric, v_snap.settlement_fx_rate),
          2
        )
        ELSE COALESCE((arr.elem->>'bdt_amount')::numeric, b.total_amount)
      END AS full_bdt_amount,
      CASE
        WHEN b.kind IN ('proxy_purchase_ap', 'proxy_purchase_cargo')
          AND COALESCE(b.currency_code, 'BDT') <> 'BDT'
        THEN round(
          (CASE
            WHEN b.kind = 'proxy_purchase_ap' AND alloc.allocated_source_amount IS NOT NULL
              THEN alloc.allocated_source_amount
            ELSE b.total_amount
          END) * COALESCE(ap_fx.active_rate, NULLIF(b.meta->>'books_exchange_rate', '')::numeric, v_snap.settlement_fx_rate),
          2
        )
        ELSE COALESCE((arr.elem->>'bdt_amount')::numeric, b.total_amount)
      END AS allocated_bdt_amount
    FROM jsonb_array_elements(COALESCE(v_snap.bills_json, '[]'::jsonb)) WITH ORDINALITY AS arr(elem, ord)
    LEFT JOIN money_kernel.bills b
      ON b.id = (arr.elem->>'id')::bigint
     AND b.tenant_id = p_tenant_id
    LEFT JOIN ap_bill_alloc alloc
      ON alloc.bill_id = b.id
    LEFT JOIN related_by_bill rel
      ON rel.bill_id = b.id
    LEFT JOIN LATERAL (
      SELECT
        CASE
          WHEN SUM(bs.allocated_amount) > 0 THEN
            round(SUM(bs.allocated_amount * py.books_rate) / SUM(bs.allocated_amount), 6)
          ELSE NULL
        END AS active_rate
      FROM money_kernel.bill_settlements bs
      JOIN money_kernel.pays py
        ON py.id = bs.pays_id
       AND py.tenant_id = bs.tenant_id
      WHERE bs.bill_id = b.id
        AND bs.tenant_id = p_tenant_id
        AND bs.settlement_kind = 'pay'
        AND py.status = 'posted'
    ) ap_fx ON TRUE
  )
  SELECT COALESCE(
    jsonb_agg(
      er.elem || jsonb_build_object(
        'bdt_amount', er.full_bdt_amount,
        'allocated_source_amount', round(COALESCE(er.allocated_source_amount, 0), 4),
        'allocated_bdt_amount', round(COALESCE(er.allocated_bdt_amount, 0), 2),
        'is_partial_shipment', (
          er.kind = 'proxy_purchase_ap'
          AND (
            abs(COALESCE(er.allocated_source_amount, 0) - COALESCE(er.total_amount, 0)) > 0.005
            OR abs(COALESCE(er.allocated_bdt_amount, 0) - COALESCE(er.full_bdt_amount, 0)) > 0.05
          )
        ),
        'allocation_items', CASE
          WHEN er.kind = 'proxy_purchase_ap'
            AND (
              abs(COALESCE(er.allocated_source_amount, 0) - COALESCE(er.total_amount, 0)) > 0.005
              OR abs(COALESCE(er.allocated_bdt_amount, 0) - COALESCE(er.full_bdt_amount, 0)) > 0.05
            )
          THEN COALESCE((
            SELECT jsonb_agg(item_obj ORDER BY (item_obj->>'in_shipment')::boolean DESC, (item_obj->>'line_no')::int ASC)
            FROM (
              SELECT
                bl.line_no,
                jsonb_build_object(
                  'line_no', bl.line_no,
                  'order_line_id', ol.id,
                  'sku', CASE WHEN ol.id IS NOT NULL THEN 'PP-' || ol.id::text ELSE NULL END,
                  'image_url', NULLIF(trim(ol.image_url), ''),
                  'description', COALESCE(NULLIF(trim(bl.description), ''), NULLIF(trim(ol.product_name), ''), 'Item'),
                  'in_shipment', true,
                  'qty', LEAST(bl.quantity, so.ship_qty),
                  'bill_qty', bl.quantity,
                  'source_amount', round(bl.line_total * (LEAST(bl.quantity, so.ship_qty) / GREATEST(bl.quantity, 1)), 2),
                  'bdt_amount', round(
                    bl.line_total * (LEAST(bl.quantity, so.ship_qty) / GREATEST(bl.quantity, 1))
                    * COALESCE(er.effective_fx, v_snap.settlement_fx_rate),
                    2
                  ),
                  'status', COALESCE(ol.placement_status, 'shipped')
                ) AS item_obj
              FROM money_kernel.bill_lines bl
              LEFT JOIN public.pp_purchase_batches pb
                ON bl.source_entity = 'public.pp_purchase_batches'
               AND pb.id = NULLIF(bl.source_id, '')::bigint
               AND pb.tenant_id = p_tenant_id
               AND pb.deleted_at IS NULL
              LEFT JOIN public.pp_order_lines ol
                ON ol.tenant_id = p_tenant_id
               AND ol.id = COALESCE(
                 pb.order_line_id,
                 CASE WHEN bl.source_entity = 'public.pp_order_lines' THEN NULLIF(bl.source_id, '')::bigint END
               )
              JOIN ship_ol so ON so.order_line_id = ol.id
              WHERE bl.bill_id = er.id
                AND bl.tenant_id = p_tenant_id
                AND bl.source_entity IN ('public.pp_purchase_batches', 'public.pp_order_lines')
                AND LEAST(bl.quantity, so.ship_qty) > 0

              UNION ALL

              SELECT
                bl.line_no,
                jsonb_build_object(
                  'line_no', bl.line_no,
                  'order_line_id', ol.id,
                  'sku', CASE WHEN ol.id IS NOT NULL THEN 'PP-' || ol.id::text ELSE NULL END,
                  'image_url', NULLIF(trim(ol.image_url), ''),
                  'description', COALESCE(NULLIF(trim(bl.description), ''), NULLIF(trim(ol.product_name), ''), 'Item'),
                  'in_shipment', false,
                  'qty', GREATEST(bl.quantity - COALESCE(so.ship_qty, 0), 0),
                  'bill_qty', bl.quantity,
                  'source_amount', round(bl.line_total * (GREATEST(bl.quantity - COALESCE(so.ship_qty, 0), 0) / GREATEST(bl.quantity, 1)), 2),
                  'bdt_amount', round(
                    bl.line_total * (GREATEST(bl.quantity - COALESCE(so.ship_qty, 0), 0) / GREATEST(bl.quantity, 1))
                    * COALESCE(er.effective_fx, v_snap.settlement_fx_rate),
                    2
                  ),
                  'status', COALESCE(ol.placement_status, 'unshipped')
                ) AS item_obj
              FROM money_kernel.bill_lines bl
              LEFT JOIN public.pp_purchase_batches pb
                ON bl.source_entity = 'public.pp_purchase_batches'
               AND pb.id = NULLIF(bl.source_id, '')::bigint
               AND pb.tenant_id = p_tenant_id
               AND pb.deleted_at IS NULL
              LEFT JOIN public.pp_order_lines ol
                ON ol.tenant_id = p_tenant_id
               AND ol.id = COALESCE(
                 pb.order_line_id,
                 CASE WHEN bl.source_entity = 'public.pp_order_lines' THEN NULLIF(bl.source_id, '')::bigint END
               )
              LEFT JOIN ship_ol so ON so.order_line_id = ol.id
              WHERE bl.bill_id = er.id
                AND bl.tenant_id = p_tenant_id
                AND bl.source_entity IN ('public.pp_purchase_batches', 'public.pp_order_lines')
                AND GREATEST(bl.quantity - COALESCE(so.ship_qty, 0), 0) > 0
            ) split_items
          ), '[]'::jsonb)
          ELSE '[]'::jsonb
        END,
        'store_host', NULLIF(er.meta->>'pp_store_host', ''),
        'weight_kg', NULLIF(er.meta->>'weight_kg', '')::numeric,
        'cargo_rate_per_kg', NULLIF(er.meta->>'cargo_rate_per_kg', '')::numeric,
        'txn_currency_code', NULLIF(er.meta->>'txn_currency_code', ''),
        'fx_rate', er.effective_fx,
        'related_bills', COALESCE(er.related_bills, '[]'::jsonb)
      )
      ORDER BY er.ord
    ),
    '[]'::jsonb
  )
  INTO v_enriched_bills
  FROM enriched_rows er;

  WITH b_agg AS (
    SELECT
      COALESCE(SUM((e->>'allocated_source_amount')::numeric) FILTER (
        WHERE e->>'kind' = 'proxy_purchase_ap' AND COALESCE(e->>'currency_code', 'BDT') <> 'BDT'
      ), 0) AS store_ap_source,
      COALESCE(SUM((e->>'allocated_bdt_amount')::numeric) FILTER (
        WHERE e->>'kind' = 'proxy_purchase_ap' AND COALESCE(e->>'currency_code', 'BDT') <> 'BDT'
      ), 0) AS store_ap_bdt,
      COALESCE(SUM((e->>'allocated_source_amount')::numeric) FILTER (
        WHERE e->>'kind' = 'proxy_purchase_cargo' AND COALESCE(e->>'currency_code', 'BDT') <> 'BDT'
      ), 0) AS cargo_ap_source,
      COALESCE(SUM((e->>'allocated_bdt_amount')::numeric) FILTER (
        WHERE e->>'kind' = 'proxy_purchase_cargo' AND COALESCE(e->>'currency_code', 'BDT') <> 'BDT'
      ), 0) AS cargo_ap_bdt,
      CASE
        WHEN COALESCE(SUM((e->>'bdt_amount')::numeric) FILTER (
          WHERE e->>'kind' IN ('proxy_purchase_ar', 'proxy_purchase_ar_cargo')
            AND NULLIF(e->>'fx_rate', '')::numeric > 0
        ), 0) > 0
        THEN round(
          SUM((e->>'bdt_amount')::numeric * NULLIF(e->>'fx_rate', '')::numeric) FILTER (
            WHERE e->>'kind' IN ('proxy_purchase_ar', 'proxy_purchase_ar_cargo')
              AND NULLIF(e->>'fx_rate', '')::numeric > 0
          )
          / SUM((e->>'bdt_amount')::numeric) FILTER (
            WHERE e->>'kind' IN ('proxy_purchase_ar', 'proxy_purchase_ar_cargo')
              AND NULLIF(e->>'fx_rate', '')::numeric > 0
          ),
          4
        )
        ELSE NULL
      END AS ar_fx
    FROM jsonb_array_elements(COALESCE(v_enriched_bills, '[]'::jsonb)) AS arr(e)
  )
  SELECT
    CASE
      WHEN (store_ap_source + cargo_ap_source) > 0
        THEN round((store_ap_bdt + cargo_ap_bdt) / (store_ap_source + cargo_ap_source), 4)
      ELSE v_snap.settlement_fx_rate
    END,
    jsonb_build_object(
      'weighted_ap_fx', CASE
        WHEN (store_ap_source + cargo_ap_source) > 0
          THEN round((store_ap_bdt + cargo_ap_bdt) / (store_ap_source + cargo_ap_source), 4)
        ELSE v_snap.settlement_fx_rate
      END,
      'store_ap_fx', CASE WHEN store_ap_source > 0 THEN round(store_ap_bdt / store_ap_source, 4) ELSE NULL END,
      'store_ap_source', round(store_ap_source, 2),
      'store_ap_bdt', round(store_ap_bdt, 2),
      'cargo_ap_fx', CASE WHEN cargo_ap_source > 0 THEN round(cargo_ap_bdt / cargo_ap_source, 4) ELSE NULL END,
      'cargo_ap_source', round(cargo_ap_source, 2),
      'cargo_ap_bdt', round(cargo_ap_bdt, 2),
      'total_ap_source', round(store_ap_source + cargo_ap_source, 2),
      'total_ap_bdt', round(store_ap_bdt + cargo_ap_bdt, 2),
      'ar_fx', ar_fx
    )
  INTO v_weighted_ap_fx, v_fx_breakdown
  FROM b_agg;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'bill_id', b.id,
        'kind', b.kind,
        'invoice_no', b.invoice_no,
        'store_host', COALESCE(NULLIF(b.meta->>'pp_store_host', ''), arr.elem->>'counterparty', 'Store'),
        'description', COALESCE(NULLIF(bl.description, ''), NULLIF(bl.meta->>'kind', ''), 'Store extra'),
        'currency_code', b.currency_code,
        'source_amount', bl.line_total,
        'fx_rate',
          CASE
            WHEN b.kind = 'proxy_purchase_ap' AND COALESCE(b.currency_code, 'BDT') <> 'BDT' THEN
              COALESCE(public._pp_bill_active_fx_rate(p_tenant_id, b.id), v_snap.settlement_fx_rate)
            ELSE 1
          END,
        'bdt_amount',
          round(
            bl.line_total * CASE
              WHEN b.kind = 'proxy_purchase_ap' AND COALESCE(b.currency_code, 'BDT') <> 'BDT' THEN
                COALESCE(public._pp_bill_active_fx_rate(p_tenant_id, b.id), v_snap.settlement_fx_rate)
              ELSE 1
            END,
            2
          )
      )
      ORDER BY b.kind ASC, b.id ASC, bl.id ASC
    ),
    '[]'::jsonb
  )
  INTO v_store_extras
  FROM jsonb_array_elements(COALESCE(v_snap.bills_json, '[]'::jsonb)) AS arr(elem)
  JOIN money_kernel.bills b
    ON b.id = (arr.elem->>'id')::bigint
   AND b.tenant_id = p_tenant_id
   AND b.kind IN ('proxy_purchase_ap', 'proxy_purchase_ar')
   AND b.status <> 'voided'
  JOIN money_kernel.bill_lines bl
    ON bl.bill_id = b.id
   AND bl.tenant_id = p_tenant_id
   AND (
     bl.source_entity IS NULL
     OR COALESCE(bl.meta->>'kind', '') IN ('store_shipping_fee', 'store_tax_fee', 'store_other_fee')
   );

  RETURN to_jsonb(v_snap)
    || jsonb_build_object(
      'settlement_fx_rate', COALESCE(v_weighted_ap_fx, v_snap.settlement_fx_rate),
      'fx_breakdown', COALESCE(v_fx_breakdown, '{}'::jsonb),
      'bills_json', v_enriched_bills,
      'store_extras_json', v_store_extras
    );
END;
$$;

ALTER FUNCTION "public"."get_pp_shipment_pnl_report"(bigint, bigint, boolean) OWNER TO "postgres";
GRANT EXECUTE ON FUNCTION "public"."get_pp_shipment_pnl_report"(bigint, bigint, boolean) TO "authenticated", "service_role";

CREATE OR REPLACE FUNCTION "public"."get_pp_store_report_list"(
  "p_tenant_id" bigint,
  "p_period_mode" text DEFAULT NULL,
  "p_period_month" text DEFAULT NULL,
  "p_period_year" integer DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
AS $$
DECLARE
  v_mode  text := lower(NULLIF(btrim(COALESCE(p_period_mode, '')), ''));
  v_month text := NULLIF(btrim(COALESCE(p_period_month, '')), '');
  v_rows  jsonb;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  WITH ap_bills AS (
    SELECT
      b.id,
      COALESCE(NULLIF(lower(btrim(b.meta->>'pp_store_host')), ''), 'unknown') AS store_host,
      COALESCE(b.currency_code, 'BDT') AS currency_code,
      b.status,
      b.total_amount,
      b.paid_amount,
      b.due_amount
    FROM money_kernel.bills b
    WHERE b.tenant_id = p_tenant_id
      AND b.kind = 'proxy_purchase_ap'
      AND b.status <> 'voided'
  ),
  bill_line_totals AS (
    SELECT
      bl.bill_id,
      COALESCE(SUM(bl.line_total) FILTER (
        WHERE COALESCE(bl.meta->>'kind', '') NOT IN ('store_shipping_fee', 'store_tax_fee', 'store_other_fee')
      ), 0) AS items_total,
      COALESCE(SUM(bl.line_total) FILTER (
        WHERE bl.meta->>'kind' IN ('store_shipping_fee', 'store_tax_fee', 'store_other_fee')
      ), 0) AS extras_total
    FROM money_kernel.bill_lines bl
    INNER JOIN ap_bills ab ON ab.id = bl.bill_id
    WHERE bl.tenant_id = p_tenant_id
    GROUP BY bl.bill_id
  ),
  period_paid_by_bill AS (
    SELECT
      bs.bill_id,
      COALESCE(SUM(bs.allocated_amount), 0) AS paid_in_period
    FROM money_kernel.bill_settlements bs
    INNER JOIN ap_bills ab ON ab.id = bs.bill_id
    INNER JOIN money_kernel.pays py
      ON py.id = bs.pays_id
     AND py.tenant_id = bs.tenant_id
    WHERE bs.tenant_id = p_tenant_id
      AND bs.settlement_kind = 'pay'
      AND py.status = 'posted'
      AND (
        v_mode IS NULL
        OR (v_mode = 'month' AND (v_month IS NULL OR to_char(py.payment_date, 'YYYY-MM') = v_month))
        OR (v_mode = 'year' AND (p_period_year IS NULL OR EXTRACT(YEAR FROM py.payment_date)::int = p_period_year))
      )
    GROUP BY bs.bill_id
  ),
  grouped AS (
    SELECT
      ab.store_host,
      ab.currency_code,
      COUNT(*)::int AS bill_count,
      COUNT(*) FILTER (WHERE ab.status <> 'draft' AND ab.due_amount > 0)::int AS open_bill_count,
      COUNT(*) FILTER (WHERE ab.status = 'draft')::int AS draft_bill_count,
      COALESCE(SUM(ab.total_amount), 0) AS total_order_value,
      COALESCE(SUM(COALESCE(blt.items_total, 0)), 0) AS items_total,
      COALESCE(SUM(COALESCE(blt.extras_total, 0)), 0) AS extras_total,
      COALESCE(SUM(ab.paid_amount), 0) AS total_paid,
      COALESCE(SUM(ab.due_amount), 0) AS total_due,
      COALESCE(SUM(COALESCE(ppb.paid_in_period, 0)), 0) AS paid_in_period
    FROM ap_bills ab
    LEFT JOIN bill_line_totals blt ON blt.bill_id = ab.id
    LEFT JOIN period_paid_by_bill ppb ON ppb.bill_id = ab.id
    GROUP BY ab.store_host, ab.currency_code
  )
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'row_key', g.store_host || '::' || g.currency_code,
        'store_host', g.store_host,
        'currency_code', g.currency_code,
        'bill_count', g.bill_count,
        'open_bill_count', g.open_bill_count,
        'draft_bill_count', g.draft_bill_count,
        'total_order_value', round(g.total_order_value, 2),
        'items_total', round(g.items_total, 2),
        'extras_total', round(g.extras_total, 2),
        'total_paid', round(g.total_paid, 2),
        'total_due', round(g.total_due, 2),
        'paid_in_period', round(g.paid_in_period, 2)
      )
      ORDER BY g.total_due DESC, g.total_order_value DESC, g.store_host ASC, g.currency_code ASC
    ),
    '[]'::jsonb
  )
  INTO v_rows
  FROM grouped g;

  RETURN jsonb_build_object('rows', v_rows);
END;
$$;

ALTER FUNCTION "public"."get_pp_store_report_list"(bigint, text, text, integer) OWNER TO "postgres";
GRANT EXECUTE ON FUNCTION "public"."get_pp_store_report_list"(bigint, text, text, integer) TO "authenticated", "service_role";


CREATE OR REPLACE FUNCTION "public"."get_pp_store_report_detail"(
  "p_tenant_id" bigint,
  "p_store_host" text
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
AS $$
DECLARE
  v_store_host          text := COALESCE(NULLIF(lower(btrim(COALESCE(p_store_host, ''))), ''), 'unknown');
  v_currency_summaries  jsonb;
  v_bills               jsonb;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  WITH store_bills AS (
    SELECT
      b.id AS bill_id,
      b.invoice_no,
      b.invoice_date,
      b.created_at,
      b.status,
      COALESCE(b.currency_code, 'BDT') AS currency_code,
      COALESCE(NULLIF(b.meta->>'pp_supplier_group_id', '')::bigint, sg.id) AS pp_supplier_group_id,
      sg2.name AS supplier_name,
      b.total_amount,
      b.paid_amount,
      b.due_amount,
      b.note
    FROM money_kernel.bills b
    LEFT JOIN public.pp_people_group sg
      ON sg.tenant_id = b.tenant_id
     AND sg.type = 'supplier'
     AND sg.deleted_at IS NULL
     AND sg.profile_id = b.counterparty_profile_id
    LEFT JOIN public.pp_people_group sg2
      ON sg2.tenant_id = b.tenant_id
     AND sg2.id = COALESCE(NULLIF(b.meta->>'pp_supplier_group_id', '')::bigint, sg.id)
     AND sg2.deleted_at IS NULL
    WHERE b.tenant_id = p_tenant_id
      AND b.kind = 'proxy_purchase_ap'
      AND b.status <> 'voided'
      AND COALESCE(NULLIF(lower(btrim(b.meta->>'pp_store_host')), ''), 'unknown') = v_store_host
  ),
  bill_line_agg AS (
    SELECT
      bl.bill_id,
      COUNT(*)::int AS line_count,
      COALESCE(SUM(bl.line_total) FILTER (
        WHERE COALESCE(bl.meta->>'kind', '') NOT IN ('store_shipping_fee', 'store_tax_fee', 'store_other_fee')
      ), 0) AS items_amount,
      COALESCE(SUM(bl.line_total) FILTER (WHERE bl.meta->>'kind' = 'store_shipping_fee'), 0) AS shipping_amount,
      COALESCE(SUM(bl.line_total) FILTER (WHERE bl.meta->>'kind' = 'store_tax_fee'), 0) AS tax_amount,
      COALESCE(SUM(bl.line_total) FILTER (WHERE bl.meta->>'kind' = 'store_other_fee'), 0) AS other_amount
    FROM money_kernel.bill_lines bl
    INNER JOIN store_bills sb ON sb.bill_id = bl.bill_id
    WHERE bl.tenant_id = p_tenant_id
    GROUP BY bl.bill_id
  )
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'currency_code', c.currency_code,
        'bill_count', c.bill_count,
        'open_bill_count', c.open_bill_count,
        'draft_bill_count', c.draft_bill_count,
        'paid_bill_count', c.paid_bill_count,
        'total_order_value', round(c.total_order_value, 2),
        'items_total', round(c.items_total, 2),
        'extras_total', round(c.extras_total, 2),
        'total_paid', round(c.total_paid, 2),
        'total_due', round(c.total_due, 2)
      )
      ORDER BY c.total_order_value DESC, c.currency_code ASC
    ),
    '[]'::jsonb
  )
  INTO v_currency_summaries
  FROM (
    SELECT
      sb.currency_code,
      COUNT(*)::int AS bill_count,
      COUNT(*) FILTER (WHERE sb.status <> 'draft' AND sb.due_amount > 0)::int AS open_bill_count,
      COUNT(*) FILTER (WHERE sb.status = 'draft')::int AS draft_bill_count,
      COUNT(*) FILTER (WHERE sb.status = 'paid' OR (sb.status <> 'draft' AND sb.due_amount <= 0))::int AS paid_bill_count,
      COALESCE(SUM(sb.total_amount), 0) AS total_order_value,
      COALESCE(SUM(COALESCE(bla.items_amount, 0)), 0) AS items_total,
      COALESCE(SUM(COALESCE(bla.shipping_amount, 0) + COALESCE(bla.tax_amount, 0) + COALESCE(bla.other_amount, 0)), 0) AS extras_total,
      COALESCE(SUM(sb.paid_amount), 0) AS total_paid,
      COALESCE(SUM(sb.due_amount), 0) AS total_due
    FROM store_bills sb
    LEFT JOIN bill_line_agg bla ON bla.bill_id = sb.bill_id
    GROUP BY sb.currency_code
  ) c;

  WITH store_bills AS (
    SELECT
      b.id AS bill_id,
      b.invoice_no,
      b.invoice_date,
      b.created_at,
      b.status,
      COALESCE(b.currency_code, 'BDT') AS currency_code,
      COALESCE(NULLIF(b.meta->>'pp_supplier_group_id', '')::bigint, sg.id) AS pp_supplier_group_id,
      sg2.name AS supplier_name,
      b.total_amount,
      b.paid_amount,
      b.due_amount,
      b.note
    FROM money_kernel.bills b
    LEFT JOIN public.pp_people_group sg
      ON sg.tenant_id = b.tenant_id
     AND sg.type = 'supplier'
     AND sg.deleted_at IS NULL
     AND sg.profile_id = b.counterparty_profile_id
    LEFT JOIN public.pp_people_group sg2
      ON sg2.tenant_id = b.tenant_id
     AND sg2.id = COALESCE(NULLIF(b.meta->>'pp_supplier_group_id', '')::bigint, sg.id)
     AND sg2.deleted_at IS NULL
    WHERE b.tenant_id = p_tenant_id
      AND b.kind = 'proxy_purchase_ap'
      AND b.status <> 'voided'
      AND COALESCE(NULLIF(lower(btrim(b.meta->>'pp_store_host')), ''), 'unknown') = v_store_host
  ),
  bill_line_agg AS (
    SELECT
      bl.bill_id,
      COUNT(*)::int AS line_count,
      COALESCE(SUM(bl.line_total) FILTER (
        WHERE COALESCE(bl.meta->>'kind', '') NOT IN ('store_shipping_fee', 'store_tax_fee', 'store_other_fee')
      ), 0) AS items_amount,
      COALESCE(SUM(bl.line_total) FILTER (WHERE bl.meta->>'kind' = 'store_shipping_fee'), 0) AS shipping_amount,
      COALESCE(SUM(bl.line_total) FILTER (WHERE bl.meta->>'kind' = 'store_tax_fee'), 0) AS tax_amount,
      COALESCE(SUM(bl.line_total) FILTER (WHERE bl.meta->>'kind' = 'store_other_fee'), 0) AS other_amount
    FROM money_kernel.bill_lines bl
    INNER JOIN store_bills sb ON sb.bill_id = bl.bill_id
    WHERE bl.tenant_id = p_tenant_id
    GROUP BY bl.bill_id
  )
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'bill_id', sb.bill_id,
        'invoice_no', sb.invoice_no,
        'invoice_date', sb.invoice_date,
        'created_at', sb.created_at,
        'status', sb.status,
        'currency_code', sb.currency_code,
        'pp_supplier_group_id', sb.pp_supplier_group_id,
        'supplier_name', sb.supplier_name,
        'items_amount', round(COALESCE(bla.items_amount, 0), 2),
        'shipping_amount', round(COALESCE(bla.shipping_amount, 0), 2),
        'tax_amount', round(COALESCE(bla.tax_amount, 0), 2),
        'other_amount', round(COALESCE(bla.other_amount, 0), 2),
        'extras_amount', round(COALESCE(bla.shipping_amount, 0) + COALESCE(bla.tax_amount, 0) + COALESCE(bla.other_amount, 0), 2),
        'total_amount', round(sb.total_amount, 2),
        'paid_amount', round(sb.paid_amount, 2),
        'due_amount', round(sb.due_amount, 2),
        'note', sb.note,
        'line_count', COALESCE(bla.line_count, 0)
      )
      ORDER BY sb.invoice_date DESC NULLS LAST, sb.bill_id DESC
    ),
    '[]'::jsonb
  )
  INTO v_bills
  FROM store_bills sb
  LEFT JOIN bill_line_agg bla ON bla.bill_id = sb.bill_id;

  RETURN jsonb_build_object(
    'store_host', v_store_host,
    'currency_summaries', v_currency_summaries,
    'bills', v_bills
  );
END;
$$;

ALTER FUNCTION "public"."get_pp_store_report_detail"(bigint, text) OWNER TO "postgres";
GRANT EXECUTE ON FUNCTION "public"."get_pp_store_report_detail"(bigint, text) TO "authenticated", "service_role";

CREATE OR REPLACE FUNCTION "public"."get_pp_cargo_report_list"(
  "p_tenant_id" bigint,
  "p_period_mode" text DEFAULT NULL,
  "p_period_month" text DEFAULT NULL,
  "p_period_year" integer DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
AS $$
DECLARE
  v_mode  text := lower(NULLIF(btrim(COALESCE(p_period_mode, '')), ''));
  v_month text := NULLIF(btrim(COALESCE(p_period_month, '')), '');
  v_rows  jsonb;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  WITH cargo_bills AS (
    SELECT
      b.id AS bill_id,
      COALESCE(NULLIF(b.meta->>'pp_cargo_group_id', '')::bigint, cg.id, sh.pp_cargo_group_id) AS pp_cargo_group_id,
      COALESCE(cg2.name, 'Unassigned Cargo') AS cargo_partner_name,
      COALESCE(b.currency_code, 'GBP') AS currency_code,
      b.status,
      COALESCE(b.total_amount, 0) AS total_amount,
      COALESCE(b.paid_amount, 0) AS paid_amount,
      COALESCE(b.due_amount, 0) AS due_amount,
      COALESCE(ss.actual_weight_kg, sh.total_weight_kg, 0) AS shipped_weight_kg,
      COALESCE(ss.billed_weight_kg, 0) AS billed_weight_kg,
      COALESCE(ss.ap_cargo_bdt, b.total_amount * NULLIF(b.meta->>'books_exchange_rate', '')::numeric, 0) AS ap_cargo_bdt,
      COALESCE(ss.ar_cargo_bdt, 0) AS ar_cargo_bdt
    FROM money_kernel.bills b
    LEFT JOIN LATERAL (
      SELECT s.id, s.total_weight_kg, s.pp_cargo_group_id
      FROM public.pp_shipment s
      WHERE s.tenant_id = b.tenant_id
        AND s.deleted_at IS NULL
        AND (s.cargo_bill_id = b.id OR s.id = NULLIF(b.meta->>'pp_shipment_id', '')::bigint)
      ORDER BY (s.cargo_bill_id = b.id) DESC, s.id DESC
      LIMIT 1
    ) sh ON true
    LEFT JOIN public.pp_people_group cg
      ON cg.tenant_id = b.tenant_id
      AND cg.type = 'cargo'
      AND cg.deleted_at IS NULL
      AND cg.profile_id = b.counterparty_profile_id
    LEFT JOIN public.pp_people_group cg2
      ON cg2.tenant_id = b.tenant_id
      AND cg2.id = COALESCE(NULLIF(b.meta->>'pp_cargo_group_id', '')::bigint, cg.id, sh.pp_cargo_group_id)
      AND cg2.deleted_at IS NULL
    LEFT JOIN public.pp_report_shipment_snapshot ss
      ON ss.tenant_id = b.tenant_id
      AND ss.shipment_id = sh.id
    WHERE b.tenant_id = p_tenant_id
      AND b.kind = 'proxy_purchase_cargo'
      AND b.status <> 'voided'
  ),
  period_paid_by_bill AS (
    SELECT
      bs.bill_id,
      COALESCE(SUM(bs.allocated_amount), 0) AS paid_in_period
    FROM money_kernel.bill_settlements bs
    INNER JOIN cargo_bills cb ON cb.bill_id = bs.bill_id
    INNER JOIN money_kernel.pays py
      ON py.id = bs.pays_id
     AND py.tenant_id = bs.tenant_id
    WHERE bs.tenant_id = p_tenant_id
      AND bs.settlement_kind = 'pay'
      AND py.status = 'posted'
      AND (
        v_mode IS NULL
        OR (v_mode = 'month' AND (v_month IS NULL OR to_char(py.payment_date, 'YYYY-MM') = v_month))
        OR (v_mode = 'year' AND (p_period_year IS NULL OR EXTRACT(YEAR FROM py.payment_date)::int = p_period_year))
      )
    GROUP BY bs.bill_id
  ),
  claims_by_group AS (
    SELECT
      c.pp_cargo_group_id,
      COALESCE(SUM(c.excess_debit_amount), 0) AS claim_debit_balance
    FROM public.pp_cargo_claims c
    WHERE c.tenant_id = p_tenant_id
      AND c.status IN ('open', 'partially_applied')
      AND c.deleted_at IS NULL
    GROUP BY c.pp_cargo_group_id
  ),
  grouped AS (
    SELECT
      cb.pp_cargo_group_id,
      cb.cargo_partner_name,
      cb.currency_code,
      COUNT(*)::int AS bill_count,
      COUNT(*) FILTER (WHERE cb.status <> 'draft' AND cb.due_amount > 0)::int AS open_bill_count,
      COUNT(*) FILTER (WHERE cb.status = 'draft')::int AS draft_bill_count,
      COALESCE(SUM(cb.shipped_weight_kg), 0) AS shipped_weight_kg,
      COALESCE(SUM(cb.billed_weight_kg), 0) AS billed_weight_kg,
      COALESCE(SUM(cb.total_amount), 0) AS total_billed,
      COALESCE(SUM(cb.paid_amount), 0) AS total_paid,
      COALESCE(SUM(cb.due_amount), 0) AS total_due,
      COALESCE(SUM(COALESCE(ppb.paid_in_period, 0)), 0) AS paid_in_period,
      COALESCE(MAX(cl.claim_debit_balance), 0) AS claim_debit_balance,
      COALESCE(SUM(cb.ap_cargo_bdt), 0) AS ap_cargo_bdt,
      COALESCE(SUM(cb.ar_cargo_bdt), 0) AS ar_cargo_bdt
    FROM cargo_bills cb
    LEFT JOIN period_paid_by_bill ppb ON ppb.bill_id = cb.bill_id
    LEFT JOIN claims_by_group cl ON cl.pp_cargo_group_id = cb.pp_cargo_group_id
    GROUP BY cb.pp_cargo_group_id, cb.cargo_partner_name, cb.currency_code
  )
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'row_key', COALESCE(g.pp_cargo_group_id::text, 'none') || '::' || g.currency_code,
        'pp_cargo_group_id', g.pp_cargo_group_id,
        'cargo_partner_name', g.cargo_partner_name,
        'currency_code', g.currency_code,
        'bill_count', g.bill_count,
        'open_bill_count', g.open_bill_count,
        'draft_bill_count', g.draft_bill_count,
        'shipped_weight_kg', round(g.shipped_weight_kg, 3),
        'billed_weight_kg', round(g.billed_weight_kg, 3),
        'total_billed', round(g.total_billed, 2),
        'total_paid', round(g.total_paid, 2),
        'total_due', round(g.total_due, 2),
        'paid_in_period', round(g.paid_in_period, 2),
        'claim_debit_balance', round(g.claim_debit_balance, 2),
        'ap_cargo_bdt', round(g.ap_cargo_bdt, 2),
        'ar_cargo_bdt', round(g.ar_cargo_bdt, 2),
        'cargo_margin_bdt', round(g.ar_cargo_bdt - g.ap_cargo_bdt, 2)
      )
      ORDER BY g.total_due DESC, g.total_billed DESC, g.cargo_partner_name ASC, g.currency_code ASC
    ),
    '[]'::jsonb
  )
  INTO v_rows
  FROM grouped g;

  RETURN jsonb_build_object('rows', v_rows);
END;
$$;

ALTER FUNCTION "public"."get_pp_cargo_report_list"(bigint, text, text, integer) OWNER TO "postgres";
GRANT EXECUTE ON FUNCTION "public"."get_pp_cargo_report_list"(bigint, text, text, integer) TO "authenticated", "service_role";


CREATE OR REPLACE FUNCTION "public"."get_pp_cargo_report_detail"(
  "p_tenant_id" bigint,
  "p_pp_cargo_group_id" bigint DEFAULT NULL,
  "p_currency_code" text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
AS $$
DECLARE
  v_currency text := upper(NULLIF(btrim(COALESCE(p_currency_code, '')), ''));
  v_bills    jsonb;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  WITH cargo_bills AS (
    SELECT
      b.id AS ap_bill_id,
      b.invoice_no,
      NULLIF(b.meta->>'cargo_invoice_no', '') AS cargo_invoice_no,
      b.invoice_date,
      b.status,
      COALESCE(NULLIF(b.meta->>'pp_cargo_group_id', '')::bigint, cg.id, sh.pp_cargo_group_id) AS pp_cargo_group_id,
      COALESCE(NULLIF(b.meta->>'pp_shipment_id', '')::bigint, sh.id) AS shipment_id,
      COALESCE(sh.shipment_code, NULLIF(b.meta->>'shipment_code', '')) AS shipment_code,
      sh.name AS shipment_name,
      COALESCE(ss.actual_weight_kg, sh.total_weight_kg, 0) AS weight_kg,
      COALESCE(ss.billed_weight_kg, 0) AS billed_weight_kg,
      COALESCE(b.currency_code, 'GBP') AS currency_code,
      COALESCE(b.total_amount, 0) AS total_amount,
      COALESCE(b.paid_amount, 0) AS paid_amount,
      COALESCE(b.due_amount, 0) AS due_amount,
      COALESCE(ss.ap_cargo_bdt, b.total_amount * NULLIF(b.meta->>'books_exchange_rate', '')::numeric, 0) AS ap_cargo_bdt,
      COALESCE(ss.ar_cargo_bdt, 0) AS ar_cargo_bdt,
      b.note
    FROM money_kernel.bills b
    LEFT JOIN LATERAL (
      SELECT s.id, s.shipment_code, s.name, s.total_weight_kg, s.pp_cargo_group_id
      FROM public.pp_shipment s
      WHERE s.tenant_id = b.tenant_id
        AND s.deleted_at IS NULL
        AND (s.cargo_bill_id = b.id OR s.id = NULLIF(b.meta->>'pp_shipment_id', '')::bigint)
      ORDER BY (s.cargo_bill_id = b.id) DESC, s.id DESC
      LIMIT 1
    ) sh ON true
    LEFT JOIN public.pp_people_group cg
      ON cg.tenant_id = b.tenant_id
      AND cg.type = 'cargo'
      AND cg.deleted_at IS NULL
      AND cg.profile_id = b.counterparty_profile_id
    LEFT JOIN public.pp_report_shipment_snapshot ss
      ON ss.tenant_id = b.tenant_id
      AND ss.shipment_id = sh.id
    WHERE b.tenant_id = p_tenant_id
      AND b.kind = 'proxy_purchase_cargo'
      AND b.status <> 'voided'
  )
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'ap_bill_id', cb.ap_bill_id,
        'invoice_no', cb.invoice_no,
        'cargo_invoice_no', cb.cargo_invoice_no,
        'invoice_date', cb.invoice_date,
        'status', cb.status,
        'shipment_id', cb.shipment_id,
        'shipment_code', cb.shipment_code,
        'shipment_name', cb.shipment_name,
        'weight_kg', round(cb.weight_kg, 3),
        'billed_weight_kg', round(cb.billed_weight_kg, 3),
        'currency_code', cb.currency_code,
        'total_amount', round(cb.total_amount, 2),
        'paid_amount', round(cb.paid_amount, 2),
        'due_amount', round(cb.due_amount, 2),
        'ap_cargo_bdt', round(cb.ap_cargo_bdt, 2),
        'ar_cargo_bdt', round(cb.ar_cargo_bdt, 2),
        'note', cb.note
      )
      ORDER BY cb.invoice_date DESC NULLS LAST, cb.ap_bill_id DESC
    ),
    '[]'::jsonb
  )
  INTO v_bills
  FROM cargo_bills cb
  WHERE (
    (p_pp_cargo_group_id IS NULL AND cb.pp_cargo_group_id IS NULL)
    OR cb.pp_cargo_group_id = p_pp_cargo_group_id
  )
    AND (v_currency IS NULL OR cb.currency_code = v_currency);

  RETURN jsonb_build_object('bills', v_bills);
END;
$$;

ALTER FUNCTION "public"."get_pp_cargo_report_detail"(bigint, bigint, text) OWNER TO "postgres";
GRANT EXECUTE ON FUNCTION "public"."get_pp_cargo_report_detail"(bigint, bigint, text) TO "authenticated", "service_role";

CREATE OR REPLACE FUNCTION "public"."get_pp_supplier_report_list"(
  "p_tenant_id" bigint,
  "p_period_mode" text DEFAULT NULL,
  "p_period_month" text DEFAULT NULL,
  "p_period_year" integer DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
AS $$
DECLARE
  v_mode  text := lower(NULLIF(btrim(COALESCE(p_period_mode, '')), ''));
  v_month text := NULLIF(btrim(COALESCE(p_period_month, '')), '');
  v_rows  jsonb;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  WITH ap_bills AS (
    SELECT
      b.id AS bill_id,
      COALESCE(NULLIF(b.meta->>'pp_supplier_group_id', '')::bigint, sg.id) AS pp_supplier_group_id,
      COALESCE(sg2.name, 'Unassigned Supplier') AS supplier_name,
      COALESCE(b.currency_code, 'GBP') AS currency_code,
      b.status,
      COALESCE(b.total_amount, 0) AS total_amount,
      COALESCE(b.paid_amount, 0) AS paid_amount,
      COALESCE(b.due_amount, 0) AS due_amount
    FROM money_kernel.bills b
    LEFT JOIN public.pp_people_group sg
      ON sg.tenant_id = b.tenant_id
      AND sg.type = 'supplier'
      AND sg.deleted_at IS NULL
      AND sg.profile_id = b.counterparty_profile_id
    LEFT JOIN public.pp_people_group sg2
      ON sg2.tenant_id = b.tenant_id
      AND sg2.id = COALESCE(NULLIF(b.meta->>'pp_supplier_group_id', '')::bigint, sg.id)
      AND sg2.deleted_at IS NULL
    WHERE b.tenant_id = p_tenant_id
      AND b.kind = 'proxy_purchase_ap'
      AND b.status <> 'voided'
  ),
  bill_line_totals AS (
    SELECT
      bl.bill_id,
      COALESCE(SUM(bl.line_total) FILTER (
        WHERE COALESCE(bl.meta->>'kind', '') NOT IN ('store_shipping_fee', 'store_tax_fee', 'store_other_fee')
      ), 0) AS items_total,
      COALESCE(SUM(bl.line_total) FILTER (
        WHERE bl.meta->>'kind' IN ('store_shipping_fee', 'store_tax_fee', 'store_other_fee')
      ), 0) AS extras_total
    FROM money_kernel.bill_lines bl
    INNER JOIN ap_bills ab ON ab.bill_id = bl.bill_id
    WHERE bl.tenant_id = p_tenant_id
    GROUP BY bl.bill_id
  ),
  period_paid_by_bill AS (
    SELECT
      bs.bill_id,
      COALESCE(SUM(bs.allocated_amount), 0) AS paid_in_period
    FROM money_kernel.bill_settlements bs
    INNER JOIN ap_bills ab ON ab.bill_id = bs.bill_id
    INNER JOIN money_kernel.pays py
      ON py.id = bs.pays_id
     AND py.tenant_id = bs.tenant_id
    WHERE bs.tenant_id = p_tenant_id
      AND bs.settlement_kind = 'pay'
      AND py.status = 'posted'
      AND (
        v_mode IS NULL
        OR (v_mode = 'month' AND (v_month IS NULL OR to_char(py.payment_date, 'YYYY-MM') = v_month))
        OR (v_mode = 'year' AND (p_period_year IS NULL OR EXTRACT(YEAR FROM py.payment_date)::int = p_period_year))
      )
    GROUP BY bs.bill_id
  ),
  grouped AS (
    SELECT
      ab.pp_supplier_group_id,
      ab.supplier_name,
      ab.currency_code,
      COUNT(*)::int AS bill_count,
      COUNT(*) FILTER (WHERE ab.status <> 'draft' AND ab.due_amount > 0)::int AS open_bill_count,
      COUNT(*) FILTER (WHERE ab.status = 'draft')::int AS draft_bill_count,
      COALESCE(SUM(ab.total_amount), 0) AS total_billed,
      COALESCE(SUM(COALESCE(blt.items_total, 0)), 0) AS items_total,
      COALESCE(SUM(COALESCE(blt.extras_total, 0)), 0) AS extras_total,
      COALESCE(SUM(ab.total_amount) FILTER (WHERE ab.status = 'draft'), 0) AS draft_amount,
      COALESCE(SUM(ab.paid_amount), 0) AS total_paid,
      COALESCE(SUM(ab.due_amount) FILTER (WHERE ab.status <> 'draft'), 0) AS total_due,
      COALESCE(SUM(COALESCE(ppb.paid_in_period, 0)), 0) AS paid_in_period
    FROM ap_bills ab
    LEFT JOIN bill_line_totals blt ON blt.bill_id = ab.bill_id
    LEFT JOIN period_paid_by_bill ppb ON ppb.bill_id = ab.bill_id
    GROUP BY ab.pp_supplier_group_id, ab.supplier_name, ab.currency_code
  )
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'row_key', COALESCE(g.pp_supplier_group_id::text, 'none') || '::' || g.currency_code,
        'pp_supplier_group_id', g.pp_supplier_group_id,
        'supplier_name', g.supplier_name,
        'currency_code', g.currency_code,
        'bill_count', g.bill_count,
        'open_bill_count', g.open_bill_count,
        'draft_bill_count', g.draft_bill_count,
        'total_billed', round(g.total_billed, 2),
        'items_total', round(g.items_total, 2),
        'extras_total', round(g.extras_total, 2),
        'draft_amount', round(g.draft_amount, 2),
        'total_paid', round(g.total_paid, 2),
        'total_due', round(g.total_due, 2),
        'paid_in_period', round(g.paid_in_period, 2)
      )
      ORDER BY g.total_due DESC, g.draft_amount DESC, g.total_billed DESC, g.supplier_name ASC, g.currency_code ASC
    ),
    '[]'::jsonb
  )
  INTO v_rows
  FROM grouped g;

  RETURN jsonb_build_object('rows', v_rows);
END;
$$;

ALTER FUNCTION "public"."get_pp_supplier_report_list"(bigint, text, text, integer) OWNER TO "postgres";
GRANT EXECUTE ON FUNCTION "public"."get_pp_supplier_report_list"(bigint, text, text, integer) TO "authenticated", "service_role";


CREATE OR REPLACE FUNCTION "public"."get_pp_supplier_report_detail"(
  "p_tenant_id" bigint,
  "p_pp_supplier_group_id" bigint DEFAULT NULL,
  "p_currency_code" text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
AS $$
DECLARE
  v_currency text := upper(NULLIF(btrim(COALESCE(p_currency_code, '')), ''));
  v_bills    jsonb;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  WITH ap_bills AS (
    SELECT
      b.id AS bill_id,
      b.invoice_no,
      b.invoice_date,
      b.status,
      COALESCE(NULLIF(b.meta->>'pp_supplier_group_id', '')::bigint, sg.id) AS pp_supplier_group_id,
      COALESCE(NULLIF(lower(btrim(b.meta->>'pp_store_host')), ''), 'unknown') AS store_host,
      COALESCE(b.currency_code, 'GBP') AS currency_code,
      COALESCE(b.total_amount, 0) AS total_amount,
      COALESCE(b.paid_amount, 0) AS paid_amount,
      COALESCE(b.due_amount, 0) AS due_amount,
      b.note
    FROM money_kernel.bills b
    LEFT JOIN public.pp_people_group sg
      ON sg.tenant_id = b.tenant_id
      AND sg.type = 'supplier'
      AND sg.deleted_at IS NULL
      AND sg.profile_id = b.counterparty_profile_id
    WHERE b.tenant_id = p_tenant_id
      AND b.kind = 'proxy_purchase_ap'
      AND b.status <> 'voided'
  ),
  bill_line_agg AS (
    SELECT
      bl.bill_id,
      COUNT(*)::int AS line_count,
      COALESCE(SUM(bl.line_total) FILTER (
        WHERE COALESCE(bl.meta->>'kind', '') NOT IN ('store_shipping_fee', 'store_tax_fee', 'store_other_fee')
      ), 0) AS items_amount,
      COALESCE(SUM(bl.line_total) FILTER (
        WHERE bl.meta->>'kind' IN ('store_shipping_fee', 'store_tax_fee', 'store_other_fee')
      ), 0) AS extras_amount
    FROM money_kernel.bill_lines bl
    INNER JOIN ap_bills ab ON ab.bill_id = bl.bill_id
    WHERE bl.tenant_id = p_tenant_id
    GROUP BY bl.bill_id
  )
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'bill_id', ab.bill_id,
        'invoice_no', ab.invoice_no,
        'invoice_date', ab.invoice_date,
        'status', ab.status,
        'store_host', ab.store_host,
        'currency_code', ab.currency_code,
        'items_amount', round(COALESCE(bla.items_amount, 0), 2),
        'extras_amount', round(COALESCE(bla.extras_amount, 0), 2),
        'total_amount', round(ab.total_amount, 2),
        'paid_amount', round(ab.paid_amount, 2),
        'due_amount', round(ab.due_amount, 2),
        'note', ab.note,
        'line_count', COALESCE(bla.line_count, 0)
      )
      ORDER BY ab.invoice_date DESC NULLS LAST, ab.bill_id DESC
    ),
    '[]'::jsonb
  )
  INTO v_bills
  FROM ap_bills ab
  LEFT JOIN bill_line_agg bla ON bla.bill_id = ab.bill_id
  WHERE (
    (p_pp_supplier_group_id IS NULL AND ab.pp_supplier_group_id IS NULL)
    OR ab.pp_supplier_group_id = p_pp_supplier_group_id
  )
    AND (v_currency IS NULL OR ab.currency_code = v_currency);

  RETURN jsonb_build_object('bills', v_bills);
END;
$$;

ALTER FUNCTION "public"."get_pp_supplier_report_detail"(bigint, bigint, text) OWNER TO "postgres";
GRANT EXECUTE ON FUNCTION "public"."get_pp_supplier_report_detail"(bigint, bigint, text) TO "authenticated", "service_role";

CREATE OR REPLACE FUNCTION "public"."get_pp_customer_report_list"(
  "p_tenant_id" bigint,
  "p_period_mode" text DEFAULT NULL,
  "p_period_month" text DEFAULT NULL,
  "p_period_year" integer DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
AS $$
DECLARE
  v_mode  text := lower(NULLIF(btrim(COALESCE(p_period_mode, '')), ''));
  v_month text := NULLIF(btrim(COALESCE(p_period_month, '')), '');
  v_rows  jsonb;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  WITH ar_bills AS (
    SELECT
      b.id AS bill_id,
      b.kind,
      COALESCE(NULLIF(b.meta->>'pp_customer_group_id', '')::bigint, cg.id) AS pp_customer_group_id,
      COALESCE(cg2.name, 'Unassigned Customer') AS customer_name,
      COALESCE(b.currency_code, 'BDT') AS currency_code,
      b.status,
      COALESCE(b.total_amount, 0) AS total_amount,
      COALESCE(b.paid_amount, 0) AS paid_amount,
      COALESCE(b.due_amount, 0) AS due_amount
    FROM money_kernel.bills b
    LEFT JOIN public.pp_people_group cg
      ON cg.tenant_id = b.tenant_id
      AND cg.type = 'customer'
      AND cg.deleted_at IS NULL
      AND cg.profile_id = b.counterparty_profile_id
    LEFT JOIN public.pp_people_group cg2
      ON cg2.tenant_id = b.tenant_id
      AND cg2.id = COALESCE(NULLIF(b.meta->>'pp_customer_group_id', '')::bigint, cg.id)
      AND cg2.deleted_at IS NULL
    WHERE b.tenant_id = p_tenant_id
      AND b.kind IN ('proxy_purchase_ar', 'proxy_purchase_ar_cargo', 'proxy_purchase_ar_store_charges')
      AND b.status <> 'voided'
  ),
  bill_line_totals AS (
    SELECT
      bl.bill_id,
      COALESCE(SUM(bl.line_total) FILTER (
        WHERE ab.kind = 'proxy_purchase_ar'
          AND COALESCE(bl.meta->>'kind', '') NOT IN ('store_shipping_fee', 'store_tax_fee', 'store_other_fee')
      ), 0) AS items_total,
      COALESCE(SUM(bl.line_total) FILTER (
        WHERE ab.kind = 'proxy_purchase_ar_store_charges'
          OR bl.meta->>'kind' IN ('store_shipping_fee', 'store_tax_fee', 'store_other_fee')
      ), 0) AS store_charges_total,
      COALESCE(SUM(bl.line_total) FILTER (
        WHERE ab.kind = 'proxy_purchase_ar_cargo'
      ), 0) AS cargo_total
    FROM money_kernel.bill_lines bl
    INNER JOIN ar_bills ab ON ab.bill_id = bl.bill_id
    WHERE bl.tenant_id = p_tenant_id
    GROUP BY bl.bill_id
  ),
  period_paid_by_bill AS (
    SELECT
      bs.bill_id,
      COALESCE(SUM(bs.allocated_amount), 0) AS paid_in_period
    FROM money_kernel.bill_settlements bs
    INNER JOIN ar_bills ab ON ab.bill_id = bs.bill_id
    INNER JOIN money_kernel.pays py
      ON py.id = bs.pays_id
     AND py.tenant_id = bs.tenant_id
    WHERE bs.tenant_id = p_tenant_id
      AND bs.settlement_kind = 'pay'
      AND py.status = 'posted'
      AND (
        v_mode IS NULL
        OR (v_mode = 'month' AND (v_month IS NULL OR to_char(py.payment_date, 'YYYY-MM') = v_month))
        OR (v_mode = 'year' AND (p_period_year IS NULL OR EXTRACT(YEAR FROM py.payment_date)::int = p_period_year))
      )
    GROUP BY bs.bill_id
  ),
  grouped AS (
    SELECT
      ab.pp_customer_group_id,
      ab.customer_name,
      ab.currency_code,
      COUNT(*)::int AS bill_count,
      COUNT(*) FILTER (WHERE ab.status <> 'draft' AND ab.due_amount > 0)::int AS open_bill_count,
      COUNT(*) FILTER (WHERE ab.status = 'draft')::int AS draft_bill_count,
      COALESCE(SUM(COALESCE(blt.items_total, 0)), 0) AS items_total,
      COALESCE(SUM(COALESCE(blt.store_charges_total, 0)), 0) AS store_charges_total,
      COALESCE(SUM(COALESCE(blt.cargo_total, 0)), 0) AS cargo_total,
      COALESCE(SUM(ab.total_amount), 0) AS total_billed,
      COALESCE(SUM(ab.total_amount) FILTER (WHERE ab.status = 'draft'), 0) AS draft_amount,
      COALESCE(SUM(ab.paid_amount), 0) AS total_paid,
      COALESCE(SUM(ab.due_amount) FILTER (WHERE ab.status <> 'draft'), 0) AS total_due,
      COALESCE(SUM(COALESCE(ppb.paid_in_period, 0)), 0) AS paid_in_period
    FROM ar_bills ab
    LEFT JOIN bill_line_totals blt ON blt.bill_id = ab.bill_id
    LEFT JOIN period_paid_by_bill ppb ON ppb.bill_id = ab.bill_id
    GROUP BY ab.pp_customer_group_id, ab.customer_name, ab.currency_code
  )
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'row_key', COALESCE(g.pp_customer_group_id::text, 'none') || '::' || g.currency_code,
        'pp_customer_group_id', g.pp_customer_group_id,
        'customer_name', g.customer_name,
        'currency_code', g.currency_code,
        'bill_count', g.bill_count,
        'open_bill_count', g.open_bill_count,
        'draft_bill_count', g.draft_bill_count,
        'items_total', round(g.items_total, 2),
        'store_charges_total', round(g.store_charges_total, 2),
        'cargo_total', round(g.cargo_total, 2),
        'total_billed', round(g.total_billed, 2),
        'draft_amount', round(g.draft_amount, 2),
        'total_paid', round(g.total_paid, 2),
        'total_due', round(g.total_due, 2),
        'paid_in_period', round(g.paid_in_period, 2)
      )
      ORDER BY g.total_due DESC, g.draft_amount DESC, g.total_billed DESC, g.customer_name ASC, g.currency_code ASC
    ),
    '[]'::jsonb
  )
  INTO v_rows
  FROM grouped g;

  RETURN jsonb_build_object('rows', v_rows);
END;
$$;

ALTER FUNCTION "public"."get_pp_customer_report_list"(bigint, text, text, integer) OWNER TO "postgres";
GRANT EXECUTE ON FUNCTION "public"."get_pp_customer_report_list"(bigint, text, text, integer) TO "authenticated", "service_role";


CREATE OR REPLACE FUNCTION "public"."get_pp_customer_report_detail"(
  "p_tenant_id" bigint,
  "p_pp_customer_group_id" bigint DEFAULT NULL,
  "p_currency_code" text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
AS $$
DECLARE
  v_currency text := upper(NULLIF(btrim(COALESCE(p_currency_code, '')), ''));
  v_bills    jsonb;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  WITH ar_bills AS (
    SELECT
      b.id AS bill_id,
      b.invoice_no,
      b.invoice_date,
      b.kind,
      b.status,
      COALESCE(NULLIF(b.meta->>'pp_customer_group_id', '')::bigint, cg.id) AS pp_customer_group_id,
      NULLIF(lower(btrim(b.meta->>'pp_store_host')), '') AS store_host,
      COALESCE(b.currency_code, 'BDT') AS currency_code,
      COALESCE(b.total_amount, 0) AS total_amount,
      COALESCE(b.paid_amount, 0) AS paid_amount,
      COALESCE(b.due_amount, 0) AS due_amount,
      b.note
    FROM money_kernel.bills b
    LEFT JOIN public.pp_people_group cg
      ON cg.tenant_id = b.tenant_id
      AND cg.type = 'customer'
      AND cg.deleted_at IS NULL
      AND cg.profile_id = b.counterparty_profile_id
    WHERE b.tenant_id = p_tenant_id
      AND b.kind IN ('proxy_purchase_ar', 'proxy_purchase_ar_cargo', 'proxy_purchase_ar_store_charges')
      AND b.status <> 'voided'
  ),
  bill_line_agg AS (
    SELECT
      bl.bill_id,
      COUNT(*)::int AS line_count,
      COALESCE(SUM(bl.line_total) FILTER (
        WHERE ab.kind = 'proxy_purchase_ar'
          AND COALESCE(bl.meta->>'kind', '') NOT IN ('store_shipping_fee', 'store_tax_fee', 'store_other_fee')
      ), 0) AS items_amount,
      COALESCE(SUM(bl.line_total) FILTER (
        WHERE ab.kind = 'proxy_purchase_ar_store_charges'
          OR bl.meta->>'kind' IN ('store_shipping_fee', 'store_tax_fee', 'store_other_fee')
      ), 0) AS extras_amount
    FROM money_kernel.bill_lines bl
    INNER JOIN ar_bills ab ON ab.bill_id = bl.bill_id
    WHERE bl.tenant_id = p_tenant_id
    GROUP BY bl.bill_id
  )
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'bill_id', ab.bill_id,
        'invoice_no', ab.invoice_no,
        'invoice_date', ab.invoice_date,
        'kind', ab.kind,
        'status', ab.status,
        'store_host', ab.store_host,
        'currency_code', ab.currency_code,
        'items_amount', round(COALESCE(bla.items_amount, 0), 2),
        'extras_amount', round(COALESCE(bla.extras_amount, 0), 2),
        'total_amount', round(ab.total_amount, 2),
        'paid_amount', round(ab.paid_amount, 2),
        'due_amount', round(ab.due_amount, 2),
        'note', ab.note,
        'line_count', COALESCE(bla.line_count, 0)
      )
      ORDER BY ab.invoice_date DESC NULLS LAST, ab.bill_id DESC
    ),
    '[]'::jsonb
  )
  INTO v_bills
  FROM ar_bills ab
  LEFT JOIN bill_line_agg bla ON bla.bill_id = ab.bill_id
  WHERE (
    (p_pp_customer_group_id IS NULL AND ab.pp_customer_group_id IS NULL)
    OR ab.pp_customer_group_id = p_pp_customer_group_id
  )
    AND (v_currency IS NULL OR ab.currency_code = v_currency);

  RETURN jsonb_build_object('bills', v_bills);
END;
$$;

ALTER FUNCTION "public"."get_pp_customer_report_detail"(bigint, bigint, text) OWNER TO "postgres";
GRANT EXECUTE ON FUNCTION "public"."get_pp_customer_report_detail"(bigint, bigint, text) TO "authenticated", "service_role";
