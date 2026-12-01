-- MVP 4 Task 2.1: allow pack_pp_bundle_lines to unpack a shipment line down to 0
-- by soft-deleting the active bill_bundle_shipment_lines row (trigger enforces AR-billed guard).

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

    IF v_shipment_line_id IS NULL OR v_packed_qty IS NULL OR v_packed_qty < 0 THEN
      RAISE EXCEPTION 'Each item requires shipment_line_id and non-negative packed_qty' USING ERRCODE = '22023';
    END IF;

    IF v_packed_qty = 0 THEN
      UPDATE public.bill_bundle_shipment_lines
      SET deleted_at = now(),
          updated_at = now()
      WHERE tenant_id = p_tenant_id
        AND bundle_id = p_bundle_id
        AND shipment_line_id = v_shipment_line_id
        AND deleted_at IS NULL;
    ELSE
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
    END IF;

    v_count := v_count + 1;
  END LOOP;

  RETURN jsonb_build_object(
    'bundle_id', p_bundle_id,
    'packed_count', v_count
  );
END;
$$;
