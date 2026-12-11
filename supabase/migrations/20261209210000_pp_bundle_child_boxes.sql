-- pp_bundle_child_boxes: billed AR items into child boxes under BND
-- Child physical boxes under a bill bundle (BND); contents = billed AR order lines only.
DROP TRIGGER IF EXISTS "trg_bill_bundle_shipment_lines_qty" ON "public"."bill_bundle_shipment_lines";
DROP TABLE IF EXISTS "public"."bill_bundle_shipment_lines";

CREATE TABLE IF NOT EXISTS "public"."pp_bundle_boxes" (
    "id" bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    "tenant_id" bigint NOT NULL REFERENCES "public"."tenants"("id") ON DELETE CASCADE,
    "bundle_id" bigint NOT NULL,
    "box_no" integer NOT NULL,
    "weight_kg" numeric(12, 3),
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "deleted_at" timestamp with time zone,
    CONSTRAINT "pp_bundle_boxes_weight_nonneg" CHECK (("weight_kg" IS NULL OR "weight_kg" >= (0)::numeric)),
    CONSTRAINT "pp_bundle_boxes_box_no_positive" CHECK (("box_no" > 0)),
    CONSTRAINT "pp_bundle_boxes_bundle_fkey"
        FOREIGN KEY ("tenant_id", "bundle_id")
        REFERENCES "money_kernel"."bill_bundles"("tenant_id", "id") ON DELETE CASCADE
);

ALTER TABLE "public"."pp_bundle_boxes" OWNER TO "postgres";

CREATE UNIQUE INDEX IF NOT EXISTS "pp_bundle_boxes_uidx"
    ON "public"."pp_bundle_boxes" ("tenant_id", "bundle_id", "box_no")
    WHERE ("deleted_at" IS NULL);

CREATE INDEX IF NOT EXISTS "pp_bundle_boxes_bundle_idx"
    ON "public"."pp_bundle_boxes" ("tenant_id", "bundle_id")
    WHERE ("deleted_at" IS NULL);

CREATE OR REPLACE TRIGGER "trg_pp_bundle_boxes_updated_at"
    BEFORE UPDATE ON "public"."pp_bundle_boxes"
    FOR EACH ROW EXECUTE FUNCTION "public"."set_updated_at"();

ALTER TABLE "public"."pp_bundle_boxes" ENABLE ROW LEVEL SECURITY;

CREATE POLICY "pp_bundle_boxes_select" ON "public"."pp_bundle_boxes"
    FOR SELECT TO "authenticated"
    USING ("public"."has_active_tenant_membership"("tenant_id"));

CREATE TABLE IF NOT EXISTS "public"."pp_bundle_box_lines" (
    "id" bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    "tenant_id" bigint NOT NULL REFERENCES "public"."tenants"("id") ON DELETE CASCADE,
    "box_id" bigint NOT NULL REFERENCES "public"."pp_bundle_boxes"("id") ON DELETE CASCADE,
    "order_line_id" bigint NOT NULL REFERENCES "public"."pp_order_lines"("id") ON DELETE CASCADE,
    "packed_qty" numeric NOT NULL,
    "delivered_qty" numeric DEFAULT 0 NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "deleted_at" timestamp with time zone,
    CONSTRAINT "pp_bundle_box_lines_packed_qty_positive" CHECK (("packed_qty" > (0)::numeric)),
    CONSTRAINT "pp_bundle_box_lines_delivered_qty_bounds" CHECK (
        ("delivered_qty" >= (0)::numeric) AND ("delivered_qty" <= "packed_qty")
    )
);

ALTER TABLE "public"."pp_bundle_box_lines" OWNER TO "postgres";

CREATE UNIQUE INDEX IF NOT EXISTS "pp_bundle_box_lines_uidx"
    ON "public"."pp_bundle_box_lines" ("tenant_id", "box_id", "order_line_id")
    WHERE ("deleted_at" IS NULL);

CREATE INDEX IF NOT EXISTS "pp_bundle_box_lines_order_line_idx"
    ON "public"."pp_bundle_box_lines" ("tenant_id", "order_line_id")
    WHERE ("deleted_at" IS NULL);

CREATE OR REPLACE TRIGGER "trg_pp_bundle_box_lines_updated_at"
    BEFORE UPDATE ON "public"."pp_bundle_box_lines"
    FOR EACH ROW EXECUTE FUNCTION "public"."set_updated_at"();

ALTER TABLE "public"."pp_bundle_box_lines" ENABLE ROW LEVEL SECURITY;

CREATE POLICY "pp_bundle_box_lines_select" ON "public"."pp_bundle_box_lines"
    FOR SELECT TO "authenticated"
    USING ("public"."has_active_tenant_membership"("tenant_id"));

GRANT ALL ON TABLE "public"."pp_bundle_boxes" TO "anon", "authenticated", "service_role";
GRANT ALL ON TABLE "public"."pp_bundle_box_lines" TO "anon", "authenticated", "service_role";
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
  v_seed_all boolean := false;
  v_box1_id bigint;
  v_rec record;
  v_boxed numeric;
  v_remainder numeric;
  v_existing numeric;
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

  SELECT count(*)::int INTO v_box_count
  FROM public.pp_bundle_boxes bx
  WHERE bx.tenant_id = p_tenant_id
    AND bx.bundle_id = p_bundle_id
    AND bx.deleted_at IS NULL;

  IF v_box_count = 0 THEN
    INSERT INTO public.pp_bundle_boxes (tenant_id, bundle_id, box_no)
    VALUES (p_tenant_id, p_bundle_id, 1)
    RETURNING id INTO v_box1_id;
    v_seed_all := true;
  ELSE
    SELECT bx.id INTO v_box1_id
    FROM public.pp_bundle_boxes bx
    WHERE bx.tenant_id = p_tenant_id
      AND bx.bundle_id = p_bundle_id
      AND bx.deleted_at IS NULL
    ORDER BY bx.box_no ASC, bx.id ASC
    LIMIT 1;
  END IF;

  FOR v_rec IN
    SELECT * FROM public._pp_bundle_billed_items_agg(p_tenant_id, p_bundle_id)
  LOOP
  SELECT COALESCE(sum(bln.packed_qty), 0) INTO v_boxed
    FROM public.pp_bundle_box_lines bln
    INNER JOIN public.pp_bundle_boxes bx
      ON bx.id = bln.box_id
      AND bx.tenant_id = p_tenant_id
      AND bx.bundle_id = p_bundle_id
      AND bx.deleted_at IS NULL
    WHERE bln.tenant_id = p_tenant_id
      AND bln.order_line_id = v_rec.order_line_id
      AND bln.deleted_at IS NULL;

  v_remainder := v_rec.billed_qty - v_boxed;

    IF v_seed_all AND v_rec.billed_qty > 0 THEN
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
    ELSIF NOT v_seed_all AND v_remainder > 0 THEN
      SELECT bln.packed_qty INTO v_existing
      FROM public.pp_bundle_box_lines bln
      WHERE bln.tenant_id = p_tenant_id
        AND bln.box_id = v_box1_id
        AND bln.order_line_id = v_rec.order_line_id
        AND bln.deleted_at IS NULL;

      IF v_existing IS NULL THEN
        INSERT INTO public.pp_bundle_box_lines (
          tenant_id, box_id, order_line_id, packed_qty
        ) VALUES (
          p_tenant_id, v_box1_id, v_rec.order_line_id, v_remainder
        );
      ELSE
        UPDATE public.pp_bundle_box_lines
        SET packed_qty = v_existing + v_remainder,
            updated_at = now()
        WHERE tenant_id = p_tenant_id
          AND box_id = v_box1_id
          AND order_line_id = v_rec.order_line_id
          AND deleted_at IS NULL;
      END IF;
    END IF;
  END LOOP;

  RETURN public.list_pp_bundle_boxes(p_tenant_id, p_bundle_id);
END;
$$;

ALTER FUNCTION "public"."ensure_pp_bundle_default_box"(bigint, bigint) OWNER TO "postgres";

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
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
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

GRANT ALL ON FUNCTION "public"."_pp_bill_line_order_line_id"(bigint, text, text, jsonb) TO "anon", "authenticated", "service_role";
GRANT ALL ON FUNCTION "public"."_pp_bundle_billed_items_agg"(bigint, bigint) TO "anon", "authenticated", "service_role";
GRANT ALL ON FUNCTION "public"."list_pp_bundle_boxes"(bigint, bigint) TO "anon", "authenticated", "service_role";
GRANT ALL ON FUNCTION "public"."ensure_pp_bundle_default_box"(bigint, bigint) TO "anon", "authenticated", "service_role";
GRANT ALL ON FUNCTION "public"."create_pp_bundle_box"(bigint, bigint) TO "anon", "authenticated", "service_role";
GRANT ALL ON FUNCTION "public"."save_pp_bundle_box_lines"(bigint, bigint, jsonb) TO "anon", "authenticated", "service_role";
GRANT ALL ON FUNCTION "public"."set_pp_bundle_box_weight"(bigint, bigint, numeric) TO "anon", "authenticated", "service_role";
GRANT ALL ON FUNCTION "public"."handover_pp_bundle_box"(bigint, bigint) TO "anon", "authenticated", "service_role";
