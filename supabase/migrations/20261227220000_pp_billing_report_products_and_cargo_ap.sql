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
