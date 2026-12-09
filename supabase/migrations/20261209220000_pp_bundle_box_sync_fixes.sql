-- pp_bundle_box_sync_fixes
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
GRANT ALL ON FUNCTION "public"."sync_pp_bundle_boxes_to_billed"(bigint, bigint) TO "anon", "authenticated", "service_role";
