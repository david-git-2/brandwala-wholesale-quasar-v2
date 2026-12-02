-- Include MVP 3 shipment_line split/loss/claim fields in _pp_order_line_shipments_json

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
        'shipment_line_id', sl.id,
        'shipment_id', s.id,
        'shipment_code', s.shipment_code,
        'name', s.name,
        'status', s.status,
        'qty', sl.qty,
        'cargo_received_qty', sl.cargo_received_qty,
        'returned_to_uk_qty', sl.returned_to_uk_qty,
        'cargo_handoff_lost_qty', sl.cargo_handoff_lost_qty,
        'flight_lost_qty', sl.flight_lost_qty,
        'local_received_qty', sl.local_received_qty,
        'local_damaged_qty', sl.local_damaged_qty,
        'local_lost_qty', sl.local_lost_qty,
        'liability_party', sl.liability_party,
        'claim_amount', sl.claim_amount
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
