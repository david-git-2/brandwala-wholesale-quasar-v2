-- MVP 2.5: BD Packing, Bundles, Store AR (BDT) & Bundle Cargo AR (BDT)

-- 1. Create bill_bundle_shipment_lines table
CREATE TABLE IF NOT EXISTS "public"."bill_bundle_shipment_lines" (
    "id" bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    "tenant_id" bigint NOT NULL REFERENCES "public"."tenants"("id") ON DELETE CASCADE,
    "bundle_id" bigint NOT NULL REFERENCES "money_kernel"."bill_bundles"("id") ON DELETE CASCADE,
    "shipment_line_id" bigint NOT NULL REFERENCES "public"."pp_shipment_line"("id") ON DELETE CASCADE,
    "packed_qty" numeric NOT NULL,
    "delivered_qty" numeric DEFAULT 0 NOT NULL,
    "item_weight_kg" numeric(12,3),
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "deleted_at" timestamp with time zone,
    CONSTRAINT "bill_bundle_shipment_lines_packed_qty_positive" CHECK (("packed_qty" > (0)::numeric)),
    CONSTRAINT "bill_bundle_shipment_lines_delivered_qty_bounds" CHECK (("delivered_qty" >= (0)::numeric) AND ("delivered_qty" <= "packed_qty")),
    CONSTRAINT "bill_bundle_shipment_lines_weight_nonneg" CHECK (("item_weight_kg" IS NULL OR "item_weight_kg" >= (0)::numeric))
);

ALTER TABLE "public"."bill_bundle_shipment_lines" OWNER TO "postgres";

CREATE UNIQUE INDEX IF NOT EXISTS "bill_bundle_shipment_lines_uidx"
    ON "public"."bill_bundle_shipment_lines" ("tenant_id", "bundle_id", "shipment_line_id")
    WHERE ("deleted_at" IS NULL);

CREATE INDEX IF NOT EXISTS "bill_bundle_shipment_lines_shipment_line_idx"
    ON "public"."bill_bundle_shipment_lines" ("shipment_line_id")
    WHERE ("deleted_at" IS NULL);

CREATE OR REPLACE TRIGGER "trg_bill_bundle_shipment_lines_updated_at"
    BEFORE UPDATE ON "public"."bill_bundle_shipment_lines"
    FOR EACH ROW EXECUTE FUNCTION "public"."set_updated_at"();

ALTER TABLE "public"."bill_bundle_shipment_lines" ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "bill_bundle_shipment_lines_select" ON "public"."bill_bundle_shipment_lines";
CREATE POLICY "bill_bundle_shipment_lines_select" ON "public"."bill_bundle_shipment_lines"
    FOR SELECT TO "authenticated"
    USING ("public"."has_active_tenant_membership"("tenant_id"));

GRANT ALL ON TABLE "public"."bill_bundle_shipment_lines" TO "anon";
GRANT ALL ON TABLE "public"."bill_bundle_shipment_lines" TO "authenticated";
GRANT ALL ON TABLE "public"."bill_bundle_shipment_lines" TO "service_role";

-- 2. Conservation constraint: SUM(packed_qty) <= local_received_qty
CREATE OR REPLACE FUNCTION "public"."_pp_enforce_bundle_packed_qty_conservation"()
RETURNS trigger
LANGUAGE "plpgsql"
SECURITY DEFINER
SET "search_path" TO 'public'
AS $$
DECLARE
  v_local_received numeric;
  v_other_packed numeric;
  v_total_packed numeric;
BEGIN
  IF NEW.deleted_at IS NOT NULL THEN
    RETURN NEW;
  END IF;

  SELECT sl.local_received_qty INTO v_local_received
  FROM public.pp_shipment_line sl
  WHERE sl.id = NEW.shipment_line_id
    AND sl.tenant_id = NEW.tenant_id
    AND sl.deleted_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Shipment line % not found', NEW.shipment_line_id USING ERRCODE = 'P0002';
  END IF;

  SELECT COALESCE(SUM(bbsl.packed_qty), 0) INTO v_other_packed
  FROM public.bill_bundle_shipment_lines bbsl
  WHERE bbsl.tenant_id = NEW.tenant_id
    AND bbsl.shipment_line_id = NEW.shipment_line_id
    AND bbsl.deleted_at IS NULL
    AND bbsl.id IS DISTINCT FROM NEW.id;

  v_total_packed := v_other_packed + NEW.packed_qty;

  IF v_total_packed > v_local_received THEN
    RAISE EXCEPTION 'Total packed_qty (%) exceeds local_received_qty (%) for shipment line %',
      v_total_packed, v_local_received, NEW.shipment_line_id
      USING ERRCODE = '22023';
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS "trg_bill_bundle_shipment_lines_qty" ON "public"."bill_bundle_shipment_lines";
CREATE TRIGGER "trg_bill_bundle_shipment_lines_qty"
    BEFORE INSERT OR UPDATE ON "public"."bill_bundle_shipment_lines"
    FOR EACH ROW EXECUTE FUNCTION "public"."_pp_enforce_bundle_packed_qty_conservation"();

-- 3. BD Packing & Weighing RPCs
CREATE OR REPLACE FUNCTION "public"."pack_pp_bundle_lines"(
    "p_tenant_id" bigint,
    "p_bundle_id" bigint,
    "p_lines" jsonb
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_item jsonb;
  v_shipment_line_id bigint;
  v_packed_qty numeric;
  v_weight_kg numeric;
  v_count int := 0;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM 1
  FROM money_kernel.bill_bundles b
  WHERE b.id = p_bundle_id
    AND b.tenant_id = p_tenant_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Bundle % not found', p_bundle_id USING ERRCODE = 'P0002';
  END IF;

  IF p_lines IS NULL OR jsonb_typeof(p_lines) <> 'array' OR jsonb_array_length(p_lines) = 0 THEN
    RAISE EXCEPTION 'At least one line is required' USING ERRCODE = '22023';
  END IF;

  FOR v_item IN SELECT value FROM jsonb_array_elements(p_lines)
  LOOP
    v_shipment_line_id := NULLIF(v_item->>'shipment_line_id', '')::bigint;
    v_packed_qty := NULLIF(v_item->>'packed_qty', '')::numeric;
    v_weight_kg := NULLIF(v_item->>'item_weight_kg', '')::numeric;

    IF v_shipment_line_id IS NULL OR v_packed_qty IS NULL OR v_packed_qty <= 0 THEN
      RAISE EXCEPTION 'Each item requires shipment_line_id and positive packed_qty' USING ERRCODE = '22023';
    END IF;

    INSERT INTO public.bill_bundle_shipment_lines (
      tenant_id, bundle_id, shipment_line_id, packed_qty, item_weight_kg
    ) VALUES (
      p_tenant_id, p_bundle_id, v_shipment_line_id, v_packed_qty, v_weight_kg
    )
    ON CONFLICT ("tenant_id", "bundle_id", "shipment_line_id")
    WHERE ("deleted_at" IS NULL)
    DO UPDATE SET
      packed_qty = EXCLUDED.packed_qty,
      item_weight_kg = COALESCE(EXCLUDED.item_weight_kg, public.bill_bundle_shipment_lines.item_weight_kg),
      updated_at = now();

    v_count := v_count + 1;
  END LOOP;

  RETURN jsonb_build_object(
    'bundle_id', p_bundle_id,
    'packed_count', v_count
  );
END;
$$;

CREATE OR REPLACE FUNCTION "public"."set_pp_bundle_weight"(
    "p_tenant_id" bigint,
    "p_bundle_id" bigint,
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

  UPDATE money_kernel.bill_bundles b
  SET meta = COALESCE(b.meta, '{}'::jsonb) || jsonb_build_object('weight_kg', round(p_weight_kg, 3)),
      updated_at = now()
  WHERE b.id = p_bundle_id
    AND b.tenant_id = p_tenant_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Bundle % not found', p_bundle_id USING ERRCODE = 'P0002';
  END IF;

  RETURN jsonb_build_object(
    'bundle_id', p_bundle_id,
    'weight_kg', round(p_weight_kg, 3)
  );
END;
$$;

CREATE OR REPLACE FUNCTION "public"."handover_pp_bundle"(
    "p_tenant_id" bigint,
    "p_bundle_id" bigint,
    "p_deliveries" jsonb DEFAULT NULL::jsonb
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_item jsonb;
  v_shipment_line_id bigint;
  v_delivered_qty numeric;
  v_updated int := 0;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  IF p_deliveries IS NULL THEN
    UPDATE public.bill_bundle_shipment_lines bbsl
    SET delivered_qty = bbsl.packed_qty,
        updated_at = now()
    WHERE bbsl.tenant_id = p_tenant_id
      AND bbsl.bundle_id = p_bundle_id
      AND bbsl.deleted_at IS NULL;
    GET DIAGNOSTICS v_updated = ROW_COUNT;
  ELSE
    FOR v_item IN SELECT value FROM jsonb_array_elements(p_deliveries)
    LOOP
      v_shipment_line_id := NULLIF(v_item->>'shipment_line_id', '')::bigint;
      v_delivered_qty := NULLIF(v_item->>'delivered_qty', '')::numeric;

      UPDATE public.bill_bundle_shipment_lines bbsl
      SET delivered_qty = v_delivered_qty,
          updated_at = now()
      WHERE bbsl.tenant_id = p_tenant_id
        AND bbsl.bundle_id = p_bundle_id
        AND bbsl.shipment_line_id = v_shipment_line_id
        AND bbsl.deleted_at IS NULL;
      IF FOUND THEN
        v_updated := v_updated + 1;
      END IF;
    END LOOP;
  END IF;

  RETURN jsonb_build_object(
    'bundle_id', p_bundle_id,
    'updated_count', v_updated
  );
END;
$$;
