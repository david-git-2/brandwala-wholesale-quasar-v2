-- Adjust item landed_cost_bdt and outcome cost when active (non-voided) vendor credits exist.
-- Ensures warehouse stock valuation (global_stocks -> global_shipment_items.landed_cost_bdt),
-- Shipment Report Products tab (get_tenant_shipment_profit_report), and warehouse_value_bdt
-- reflect vendor price discounts without spilling credit amounts into other items via surplus.

CREATE OR REPLACE FUNCTION public.stamp_global_shipment_landed_costs(p_shipment_id bigint)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'money_kernel', 'pg_temp'
AS $function$
DECLARE
  v_ship public.global_shipments%rowtype;
  v_fx jsonb;
  v_material_bdt numeric := 0;
  v_freight_bdt numeric := 0;
  v_customs_bdt numeric := 0;
  v_handling_bdt numeric := 0;
  v_finance_bdt numeric := 0;
  v_other_bdt numeric := 0;
  v_prod_rate numeric := 1;
  v_freight_per_kg numeric := 0;
  v_kg_basis numeric := 0;
  v_pack_kg numeric := 0;
  v_total_line_goods numeric := 0;
  v_surplus numeric := 0;
  v_total_goods_bdt numeric := 0;
  v_total_cif numeric := 0;
  v_total_qty numeric := 0;
  v_freight_assigned numeric := 0;
  v_freight_remainder numeric := 0;
  v_zero_weight_qty numeric := 0;
  v_updated integer := 0;
  r record;
  v_unit_kg numeric;
  v_goods_per_unit numeric;
  v_line_goods numeric;
  v_surplus_per_unit numeric;
  v_freight_per_unit numeric;
  v_line_freight numeric;
  v_unit_cif numeric;
  v_landed numeric;
  v_customs_unit numeric;
  v_handling_unit numeric;
  v_other_unit numeric;
  v_finance_unit numeric;
  v_goods_incl_surplus numeric;
  v_credit_unit numeric;
  v_credit_bdt_unit numeric;
BEGIN
  SELECT * INTO v_ship FROM public.global_shipments WHERE id = p_shipment_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'shipment not found';
  END IF;

  v_fx := public._global_shipment_landed_fx_inputs(p_shipment_id);
  v_prod_rate := coalesce((v_fx ->> 'product_conversion_rate')::numeric, 1);
  v_freight_per_kg := coalesce((v_fx ->> 'freight_bdt_per_kg')::numeric, 0);
  v_kg_basis := coalesce((v_fx ->> 'kg_basis')::numeric, 0);
  v_material_bdt := coalesce((v_fx #>> '{material,bdt_paid}')::numeric, 0);
  v_freight_bdt := coalesce((v_fx ->> 'freight_bdt')::numeric, 0);
  v_customs_bdt := coalesce((v_fx #>> '{customs,bdt_paid}')::numeric, 0);
  v_handling_bdt := coalesce((v_fx #>> '{handling,bdt_paid}')::numeric, 0);
  v_finance_bdt := coalesce((v_fx #>> '{finance,bdt_paid}')::numeric, 0);
  v_other_bdt := coalesce((v_fx #>> '{other,bdt_paid}')::numeric, 0);

  SELECT coalesce(sum(
    ((coalesce(gsi.product_weight, 0) + coalesce(gsi.package_weight, 0)) * gsi.ordered_quantity) / 1000.0
  ), 0)
    INTO v_pack_kg
    FROM public.global_shipment_items gsi
   WHERE gsi.shipment_id = p_shipment_id;

  IF v_kg_basis <= 0 THEN
    v_kg_basis := v_pack_kg;
  END IF;

  IF v_kg_basis > 0 AND v_freight_per_kg <= 0 AND v_freight_bdt > 0 THEN
    v_freight_per_kg := v_freight_bdt / v_kg_basis;
  END IF;

  SELECT coalesce(sum(gsi.ordered_quantity), 0)
    INTO v_total_qty
    FROM public.global_shipment_items gsi
   WHERE gsi.shipment_id = p_shipment_id;

  DROP TABLE IF EXISTS pg_temp._landed_wip;
  CREATE TEMP TABLE _landed_wip ON COMMIT DROP AS
  SELECT
    gsi.id,
    gsi.purchase_price,
    gsi.ordered_quantity,
    gsi.product_weight,
    gsi.package_weight,
    coalesce(vc.total_credit_foreign, 0)::numeric AS total_credit_foreign,
    0::numeric AS goods_per_unit,
    0::numeric AS line_goods_bdt,
    0::numeric AS surplus_per_unit,
    0::numeric AS freight_per_unit,
    0::numeric AS unit_cif,
    0::numeric AS landed
  FROM public.global_shipment_items gsi
  LEFT JOIN (
    SELECT
      c.shipment_item_id,
      coalesce(sum(c.credit_amount), 0)::numeric AS total_credit_foreign
    FROM public.global_shipment_outcome_vendor_credits c
    LEFT JOIN money_kernel.bills cn ON cn.id = c.credit_note_id
    WHERE c.shipment_id = p_shipment_id
      AND (cn.id IS NULL OR cn.status <> 'voided')
    GROUP BY c.shipment_item_id
  ) vc ON vc.shipment_item_id = gsi.id
  WHERE gsi.shipment_id = p_shipment_id;

  IF v_ship.type::text IN ('local', 'domestic') THEN
    PERFORM set_config('app.allow_landed_cost_stamp', '1', true);
    FOR r IN SELECT * FROM _landed_wip LOOP
      v_unit_kg := (coalesce(r.product_weight, 0) + coalesce(r.package_weight, 0)) / 1000.0;
      v_line_freight := 0;
      IF v_pack_kg > 0 OR v_kg_basis > 0 THEN
        v_line_freight := CASE
          WHEN coalesce(v_kg_basis, 0) > 0 AND v_unit_kg > 0
            THEN (v_unit_kg * r.ordered_quantity / v_kg_basis) * v_freight_bdt
          ELSE 0
        END;
      END IF;
      v_credit_unit := CASE
        WHEN r.ordered_quantity > 0 THEN r.total_credit_foreign / r.ordered_quantity
        ELSE 0
      END;
      v_landed := greatest(0, coalesce(r.purchase_price, 0) - v_credit_unit)
        + CASE WHEN r.ordered_quantity > 0 THEN v_line_freight / r.ordered_quantity ELSE 0 END;
      UPDATE public.global_shipment_items
      SET landed_cost_bdt = round(v_landed::numeric, 4)
      WHERE id = r.id;
      v_updated := v_updated + 1;
    END LOOP;
    PERFORM public._stamp_global_shipment_outcome_costs(p_shipment_id);
    RETURN v_updated;
  END IF;

  FOR r IN SELECT * FROM _landed_wip LOOP
    v_goods_per_unit := coalesce(r.purchase_price, 0) * v_prod_rate;
    v_line_goods := v_goods_per_unit * coalesce(r.ordered_quantity, 0);
    v_total_line_goods := v_total_line_goods + v_line_goods;
    UPDATE _landed_wip
    SET goods_per_unit = v_goods_per_unit,
        line_goods_bdt = v_line_goods
    WHERE id = r.id;
  END LOOP;

  v_surplus := greatest(0, v_material_bdt - v_total_line_goods);

  FOR r IN SELECT * FROM _landed_wip LOOP
    v_surplus_per_unit := 0;
    IF v_total_line_goods > 0 AND v_surplus > 0 AND r.ordered_quantity > 0 THEN
      v_surplus_per_unit := (r.line_goods_bdt / v_total_line_goods) * v_surplus / r.ordered_quantity;
    END IF;
    UPDATE _landed_wip SET surplus_per_unit = v_surplus_per_unit WHERE id = r.id;
  END LOOP;

  FOR r IN SELECT * FROM _landed_wip LOOP
    v_unit_kg := (coalesce(r.product_weight, 0) + coalesce(r.package_weight, 0)) / 1000.0;
    v_freight_per_unit := 0;
    IF v_unit_kg > 0 AND r.ordered_quantity > 0 THEN
      v_line_freight := round(v_unit_kg * v_freight_per_kg * r.ordered_quantity, 2);
      v_freight_assigned := v_freight_assigned + v_line_freight;
      v_freight_per_unit := v_line_freight / r.ordered_quantity;
    ELSIF v_unit_kg <= 0 THEN
      v_zero_weight_qty := v_zero_weight_qty + coalesce(r.ordered_quantity, 0);
    END IF;
    UPDATE _landed_wip SET freight_per_unit = v_freight_per_unit WHERE id = r.id;
  END LOOP;

  v_freight_remainder := greatest(0, v_freight_bdt - v_freight_assigned);
  IF v_freight_remainder > 0 AND v_zero_weight_qty > 0 THEN
    FOR r IN SELECT * FROM _landed_wip
      WHERE (coalesce(product_weight, 0) + coalesce(package_weight, 0)) <= 0
        AND ordered_quantity > 0
    LOOP
      v_freight_per_unit := coalesce(r.freight_per_unit, 0)
        + (r.ordered_quantity / v_zero_weight_qty) * v_freight_remainder / r.ordered_quantity;
      UPDATE _landed_wip SET freight_per_unit = v_freight_per_unit WHERE id = r.id;
    END LOOP;
  END IF;

  FOR r IN SELECT * FROM _landed_wip LOOP
    v_goods_incl_surplus := r.goods_per_unit + r.surplus_per_unit;
    v_unit_cif := v_goods_incl_surplus + r.freight_per_unit;
    v_total_goods_bdt := v_total_goods_bdt + v_goods_incl_surplus * r.ordered_quantity;
    v_total_cif := v_total_cif + v_unit_cif * r.ordered_quantity;
    UPDATE _landed_wip SET unit_cif = v_unit_cif WHERE id = r.id;
  END LOOP;

  PERFORM set_config('app.allow_landed_cost_stamp', '1', true);

  FOR r IN SELECT * FROM _landed_wip LOOP
    v_goods_incl_surplus := r.goods_per_unit + r.surplus_per_unit;
    v_customs_unit := CASE
      WHEN v_total_cif > 0 THEN round((r.unit_cif / v_total_cif) * v_customs_bdt, 4)
      ELSE 0
    END;
    v_handling_unit := CASE WHEN v_total_qty > 0 THEN round(v_handling_bdt / v_total_qty, 4) ELSE 0 END;
    v_other_unit := CASE WHEN v_total_qty > 0 THEN round(v_other_bdt / v_total_qty, 4) ELSE 0 END;
    v_finance_unit := CASE
      WHEN v_total_goods_bdt > 0 AND r.ordered_quantity > 0 THEN
        round(((v_goods_incl_surplus * r.ordered_quantity) / v_total_goods_bdt) * v_finance_bdt / r.ordered_quantity, 4)
      ELSE 0
    END;
    v_credit_bdt_unit := CASE
      WHEN r.ordered_quantity > 0 THEN (r.total_credit_foreign / r.ordered_quantity) * v_prod_rate
      ELSE 0
    END;
    v_landed := greatest(
      0,
      v_goods_incl_surplus + r.freight_per_unit + v_customs_unit + v_handling_unit + v_finance_unit + v_other_unit
        - v_credit_bdt_unit
    );

    UPDATE public.global_shipment_items
    SET landed_cost_bdt = round(v_landed::numeric, 4)
    WHERE id = r.id;
    v_updated := v_updated + 1;
  END LOOP;

  PERFORM public._stamp_global_shipment_outcome_costs(p_shipment_id);

  RETURN v_updated;
END;
$function$;

CREATE OR REPLACE FUNCTION public._stamp_global_shipment_outcome_costs(p_shipment_id bigint)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'money_kernel'
AS $function$
declare
  v_ship public.global_shipments%rowtype;
  v_cargo_foreign numeric := 0;
  v_blended numeric := 1;
  v_fx jsonb;
  v_pack_kg numeric := 0;
  v_updated integer := 0;
  r_out record;
  r_line record;
  v_line_gross numeric;
  v_line_cargo_share numeric;
  v_out_credit_foreign numeric;
  v_effective_price numeric;
  v_unit_base numeric;
  v_landed numeric;
begin
  select * into v_ship from public.global_shipments where id = p_shipment_id;
  if not found then
    return 0;
  end if;

  v_fx := public._global_shipment_landed_fx_inputs(p_shipment_id);
  v_cargo_foreign := coalesce((v_fx ->> 'cargo_foreign')::numeric, 0);
  v_blended := coalesce((v_fx ->> 'blended_rate')::numeric, 1);

  select coalesce(sum(
    ((coalesce(gsi.product_weight, 0) + coalesce(gsi.package_weight, 0)) * gsi.ordered_quantity) / 1000.0
  ), 0)
  into v_pack_kg
  from public.global_shipment_items gsi
  where gsi.shipment_id = p_shipment_id;

  for r_out in
    select o.*
    from public.global_shipment_item_outcomes o
    inner join public.global_shipment_items gsi on gsi.id = o.shipment_item_id
    where gsi.shipment_id = p_shipment_id
      and o.reason <> 'ordered'::public.global_shipment_outcome_reason
  loop
    select * into r_line from public.global_shipment_items where id = r_out.shipment_item_id;

    v_line_gross := (
      (coalesce(r_line.product_weight, 0) + coalesce(r_line.package_weight, 0)) * r_line.ordered_quantity
    ) / 1000.0;

    if v_pack_kg > 0 then
      v_line_cargo_share := (v_line_gross / v_pack_kg) * v_cargo_foreign;
    elsif (select coalesce(sum(ordered_quantity), 0) from public.global_shipment_items where shipment_id = p_shipment_id) > 0 then
      v_line_cargo_share := (r_line.ordered_quantity::numeric
        / (select sum(ordered_quantity) from public.global_shipment_items where shipment_id = p_shipment_id)
      ) * v_cargo_foreign;
    else
      v_line_cargo_share := 0;
    end if;

    select coalesce(sum(c.credit_amount), 0)::numeric
    into v_out_credit_foreign
    from public.global_shipment_outcome_vendor_credits c
    left join money_kernel.bills cn on cn.id = c.credit_note_id
    where c.outcome_id = r_out.id
      and (cn.id is null or cn.status <> 'voided');

    v_effective_price := greatest(
      0,
      coalesce(r_out.purchase_price, 0)
        - case when coalesce(r_out.quantity, 0) > 0 then v_out_credit_foreign / r_out.quantity else 0 end
    );

    if r_line.ordered_quantity > 0 then
      v_unit_base := v_effective_price + (v_line_cargo_share / r_line.ordered_quantity);
    else
      v_unit_base := v_effective_price;
    end if;

    if v_ship.type::text in ('local', 'domestic') then
      v_landed := v_unit_base;
    else
      v_landed := v_unit_base * v_blended;
    end if;

    update public.global_shipment_item_outcomes
    set cost = round(v_landed::numeric, 4)
    where id = r_out.id;

    v_updated := v_updated + 1;
  end loop;

  return v_updated;
end;
$function$;

CREATE OR REPLACE FUNCTION public.apply_shipment_outcome_vendor_discount(
  p_shipment_id bigint,
  p_source_outcome_id bigint,
  p_quantity integer,
  p_new_purchase_price numeric
)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_ship public.global_shipments%rowtype;
  v_src public.global_shipment_item_outcomes%rowtype;
  v_gsi public.global_shipment_items%rowtype;
  v_parent bigint;
  v_prev_price numeric;
  v_unit_drop numeric;
  v_credit numeric;
  v_credited_qty integer;
  v_row_id bigint;
  v_parent_ap money_kernel.bills%rowtype;
  v_draft_cn_id bigint;
  v_cn_id bigint;
  v_cn_no text;
  v_cn_status text;
  v_desc text;
  v_new_line jsonb;
  v_existing_lines jsonb;
  v_merged_lines jsonb;
  v_rpc jsonb;
BEGIN
  IF p_quantity IS NULL OR p_quantity < 1 THEN
    RAISE EXCEPTION 'quantity must be at least 1';
  END IF;

  IF p_new_purchase_price IS NULL OR p_new_purchase_price < 0 THEN
    RAISE EXCEPTION 'purchase price must be >= 0';
  END IF;

  SELECT * INTO v_ship FROM public.global_shipments WHERE id = p_shipment_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'shipment not found';
  END IF;

  v_parent := v_ship.tenant_id;
  IF NOT public.user_can_manage_books_tenant(v_parent) THEN
    RAISE EXCEPTION 'not allowed';
  END IF;

  IF v_ship.status = 'cancelled' THEN
    RAISE EXCEPTION 'shipment is cancelled';
  END IF;

  IF coalesce(v_ship.is_closed, false) THEN
    RAISE EXCEPTION 'shipment is closed';
  END IF;

  IF v_ship.status <> 'received' THEN
    RAISE EXCEPTION 'shipment must be received to record vendor credit';
  END IF;

  SELECT o.* INTO v_src
  FROM public.global_shipment_item_outcomes o
  INNER JOIN public.global_shipment_items gsi ON gsi.id = o.shipment_item_id
  WHERE o.id = p_source_outcome_id
    AND gsi.shipment_id = p_shipment_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'outcome not found on shipment';
  END IF;

  IF v_src.reason = 'ordered'::public.global_shipment_outcome_reason THEN
    RAISE EXCEPTION 'cannot credit ordered row';
  END IF;

  IF v_src.kind <> 'sellable'::public.global_shipment_outcome_kind THEN
    RAISE EXCEPTION 'outcome must be sellable';
  END IF;

  IF p_quantity > v_src.quantity THEN
    RAISE EXCEPTION 'quantity % exceeds split qty %', p_quantity, v_src.quantity;
  END IF;

  SELECT coalesce(sum(c.quantity), 0)::integer INTO v_credited_qty
  FROM public.global_shipment_outcome_vendor_credits c
  WHERE c.outcome_id = v_src.id;

  IF v_credited_qty + p_quantity > v_src.quantity THEN
    RAISE EXCEPTION 'credited quantity % exceeds split qty % (already credited %)',
      v_credited_qty + p_quantity, v_src.quantity, v_credited_qty;
  END IF;

  v_prev_price := coalesce(v_src.purchase_price, 0);
  IF p_new_purchase_price >= v_prev_price THEN
    RAISE EXCEPTION 'new purchase price (%) must be lower than current price (%)',
      p_new_purchase_price, v_prev_price;
  END IF;

  SELECT * INTO v_gsi FROM public.global_shipment_items WHERE id = v_src.shipment_item_id;

  -- Resolve the Material AP bill for this shipment/section (never attach to Freight AP).
  SELECT b.* INTO v_parent_ap
  FROM money_kernel.bills b
  WHERE b.tenant_id = v_parent
    AND b.kind = 'shipment_cost_ap'
    AND b.status <> 'voided'
    AND b.source_type = 'shipment_cost'
    AND b.source_id = p_shipment_id::text
    AND b.meta->>'ap_kind' = 'material'
    AND (
      v_gsi.section_id IS NULL
      OR (b.meta->>'section_id')::bigint IS NOT DISTINCT FROM v_gsi.section_id
      OR b.meta->>'section_id' IS NULL
    )
  ORDER BY
    CASE WHEN (b.meta->>'section_id')::bigint IS NOT DISTINCT FROM v_gsi.section_id THEN 0 ELSE 1 END,
    b.id DESC
  LIMIT 1
  FOR UPDATE;

  IF NOT FOUND THEN
    v_parent_ap.id := NULL;
  END IF;

  v_unit_drop := round(v_prev_price - p_new_purchase_price, 4);
  v_credit := round(v_unit_drop * p_quantity, 4);

  INSERT INTO public.global_shipment_outcome_vendor_credits (
    tenant_id,
    shipment_id,
    shipment_item_id,
    outcome_id,
    quantity,
    previous_purchase_price,
    new_purchase_price,
    credit_amount,
    created_by_email
  ) VALUES (
    v_parent,
    p_shipment_id,
    v_src.shipment_item_id,
    v_src.id,
    p_quantity,
    v_prev_price,
    p_new_purchase_price,
    v_credit,
    public.current_user_email()
  )
  RETURNING id INTO v_row_id;

  IF v_parent_ap.id IS NOT NULL THEN
    v_desc := coalesce(nullif(btrim(v_gsi.name), ''), 'Shipment item')
      || ' · ' || p_quantity || ' pcs ('
      || to_char(round(v_prev_price, 2), 'FM999999990.00')
      || ' -> '
      || to_char(round(p_new_purchase_price, 2), 'FM999999990.00')
      || ')';

    v_new_line := jsonb_strip_nulls(jsonb_build_object(
      'item_kind', 'charge',
      'product_id', v_gsi.product_id,
      'description', v_desc,
      'quantity', p_quantity,
      'unit_price', v_unit_drop,
      'line_total', v_credit,
      'shipment_item_id', v_src.shipment_item_id,
      'shipment_id', p_shipment_id,
      'meta', jsonb_build_object('vendor_credit_id', v_row_id, 'outcome_id', v_src.id)
    ));

    SELECT id INTO v_draft_cn_id
    FROM money_kernel.bills
    WHERE tenant_id = v_parent
      AND kind = 'credit_note'
      AND parent_bill_id = v_parent_ap.id
      AND status = 'draft'
    ORDER BY id DESC
    LIMIT 1
    FOR UPDATE;

    IF v_draft_cn_id IS NULL THEN
      v_rpc := public.rpc_create_bill(jsonb_strip_nulls(jsonb_build_object(
        'tenant_id', v_parent,
        'kind', 'credit_note',
        'parent_bill_id', v_parent_ap.id,
        'currency_code', v_parent_ap.currency_code,
        'note', 'Vendor credit — Shipment ' || coalesce(nullif(btrim(v_ship.name), ''), '#' || p_shipment_id::text),
        'auto_issue', false,
        'meta', jsonb_build_object(
          'shipment_id', p_shipment_id,
          'section_id', v_gsi.section_id,
          'reason', 'Shipment vendor credit',
          'source', 'shipment_outcome_vendor_credit'
        ),
        'lines', jsonb_build_array(v_new_line)
      )));
      v_cn_id := nullif(v_rpc->>'bill_id', '')::bigint;
      IF v_cn_id IS NULL THEN
        RAISE EXCEPTION 'failed to create draft credit_note: %', coalesce(v_rpc->>'error', 'unknown error');
      END IF;
    ELSE
      SELECT coalesce(
        jsonb_agg(
          jsonb_strip_nulls(jsonb_build_object(
            'item_kind', bl.item_kind,
            'product_id', bl.product_id,
            'description', bl.description,
            'quantity', bl.quantity,
            'unit_price', bl.unit_price,
            'line_total', bl.line_total,
            'shipment_item_id', bl.shipment_item_id,
            'global_stock_id', bl.global_stock_id,
            'shipment_id', bl.shipment_id,
            'source_entity', bl.source_entity,
            'source_id', bl.source_id,
            'meta', bl.meta
          ))
          ORDER BY bl.line_no, bl.id
        ),
        '[]'::jsonb
      )
      INTO v_existing_lines
      FROM money_kernel.bill_lines bl
      WHERE bl.tenant_id = v_parent
        AND bl.bill_id = v_draft_cn_id;

      v_merged_lines := v_existing_lines || jsonb_build_array(v_new_line);

      PERFORM public.rpc_update_draft_bill_v2(
        v_parent,
        v_draft_cn_id,
        jsonb_build_object('lines', v_merged_lines)
      );
      v_cn_id := v_draft_cn_id;
    END IF;

    UPDATE public.global_shipment_outcome_vendor_credits
    SET credit_note_id = v_cn_id
    WHERE id = v_row_id;

    SELECT invoice_no, status INTO v_cn_no, v_cn_status
    FROM money_kernel.bills
    WHERE id = v_cn_id;
  END IF;

  -- Re-stamp landed_cost_bdt and outcome costs so warehouse & profit reports reflect the credit immediately.
  PERFORM public.stamp_global_shipment_landed_costs(p_shipment_id);

  RETURN jsonb_build_object(
    'mode', 'record',
    'id', v_row_id,
    'shipment_id', p_shipment_id,
    'outcome_id', v_src.id,
    'quantity', p_quantity,
    'previous_purchase_price', v_prev_price,
    'new_purchase_price', p_new_purchase_price,
    'credit_amount', v_credit,
    'credit_note_id', v_cn_id,
    'credit_note_no', v_cn_no,
    'credit_note_status', v_cn_status
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.delete_shipment_outcome_vendor_credit(p_credit_id bigint)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_credit public.global_shipment_outcome_vendor_credits%rowtype;
  v_ship public.global_shipments%rowtype;
  v_cn money_kernel.bills%rowtype;
  v_remaining_lines jsonb;
BEGIN
  IF p_credit_id IS NULL THEN
    RAISE EXCEPTION 'credit id required';
  END IF;

  SELECT * INTO v_credit
  FROM public.global_shipment_outcome_vendor_credits
  WHERE id = p_credit_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'vendor credit not found';
  END IF;

  SELECT * INTO v_ship
  FROM public.global_shipments
  WHERE id = v_credit.shipment_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'shipment not found';
  END IF;

  IF NOT public.user_can_manage_books_tenant(v_ship.tenant_id) THEN
    RAISE EXCEPTION 'not allowed';
  END IF;

  IF v_ship.status = 'cancelled' THEN
    RAISE EXCEPTION 'shipment is cancelled';
  END IF;

  IF coalesce(v_ship.is_closed, false) THEN
    RAISE EXCEPTION 'shipment is closed';
  END IF;

  IF v_ship.status <> 'received' THEN
    RAISE EXCEPTION 'shipment must be received to remove vendor credit';
  END IF;

  IF v_credit.credit_note_id IS NOT NULL THEN
    SELECT * INTO v_cn
    FROM money_kernel.bills
    WHERE id = v_credit.credit_note_id
    FOR UPDATE;

    IF FOUND THEN
      IF v_cn.status IN ('issued', 'partial', 'paid') THEN
        RAISE EXCEPTION 'Credit note % is already %. Void it before removing this vendor credit.',
          v_cn.invoice_no, v_cn.status;
      END IF;

      IF v_cn.status = 'draft' THEN
        SELECT coalesce(
          jsonb_agg(
            jsonb_strip_nulls(jsonb_build_object(
              'item_kind', bl.item_kind,
              'product_id', bl.product_id,
              'description', bl.description,
              'quantity', bl.quantity,
              'unit_price', bl.unit_price,
              'line_total', bl.line_total,
              'shipment_item_id', bl.shipment_item_id,
              'global_stock_id', bl.global_stock_id,
              'shipment_id', bl.shipment_id,
              'source_entity', bl.source_entity,
              'source_id', bl.source_id,
              'meta', bl.meta
            ))
            ORDER BY bl.line_no, bl.id
          ),
          '[]'::jsonb
        )
        INTO v_remaining_lines
        FROM money_kernel.bill_lines bl
        WHERE bl.tenant_id = v_ship.tenant_id
          AND bl.bill_id = v_cn.id
          AND coalesce((bl.meta->>'vendor_credit_id')::bigint, -1) <> p_credit_id;

        IF jsonb_array_length(v_remaining_lines) > 0 THEN
          PERFORM public.rpc_update_draft_bill_v2(
            v_ship.tenant_id,
            v_cn.id,
            jsonb_build_object('lines', v_remaining_lines)
          );
        ELSE
          PERFORM public.rpc_void_bill(
            v_ship.tenant_id,
            v_cn.id,
            'Removed last vendor credit',
            false
          );
        END IF;
      END IF;
    END IF;
  END IF;

  DELETE FROM public.global_shipment_outcome_vendor_credits
  WHERE id = p_credit_id;

  -- Restore landed_cost_bdt and outcome costs after removing the vendor credit.
  PERFORM public.stamp_global_shipment_landed_costs(v_credit.shipment_id);
END;
$function$;

CREATE OR REPLACE FUNCTION public._trg_bills_void_cn_restamp_shipment_cost()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'money_kernel'
AS $function$
DECLARE
  v_ship_id bigint;
BEGIN
  IF NEW.kind = 'credit_note'
     AND NEW.status = 'voided'
     AND OLD.status IS DISTINCT FROM 'voided'
  THEN
    FOR v_ship_id IN
      SELECT DISTINCT c.shipment_id
      FROM public.global_shipment_outcome_vendor_credits c
      WHERE c.credit_note_id = NEW.id
    LOOP
      PERFORM public.stamp_global_shipment_landed_costs(v_ship_id);
    END LOOP;
  END IF;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_bills_void_cn_restamp_shipment_cost ON money_kernel.bills;
CREATE TRIGGER trg_bills_void_cn_restamp_shipment_cost
  AFTER UPDATE OF status ON money_kernel.bills
  FOR EACH ROW
  WHEN (NEW.kind = 'credit_note' AND NEW.status = 'voided' AND OLD.status IS DISTINCT FROM 'voided')
  EXECUTE FUNCTION public._trg_bills_void_cn_restamp_shipment_cost();

-- Backfill existing shipments that have active vendor credits.
DO $$
DECLARE
  v_ship_id bigint;
BEGIN
  FOR v_ship_id IN
    SELECT DISTINCT c.shipment_id
    FROM public.global_shipment_outcome_vendor_credits c
    LEFT JOIN money_kernel.bills cn ON cn.id = c.credit_note_id
    WHERE cn.id IS NULL OR cn.status <> 'voided'
  LOOP
    PERFORM public.stamp_global_shipment_landed_costs(v_ship_id);
  END LOOP;
END;
$$;
