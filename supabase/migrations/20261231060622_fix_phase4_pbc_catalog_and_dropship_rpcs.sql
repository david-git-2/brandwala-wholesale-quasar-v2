-- Forward migration fixing Phase 4 RPC bugs caught by pgTAP suites:
-- 1. add_pbc_backlog_to_costing_file: remove nonexistent delivered_quantity column
-- 2. list_pbc_backlog_items: restore missing RPC called by usePbcBacklog.ts
-- 3. enforce_costing_file_item_update_rules: allow trigger-recalculated pricing columns for staff enrichment
-- 4. is_internal_costing_file_creator: include 'owner' role alongside 'admin' and 'staff'
-- 5. list_costing_files_for_actor (4-arg): remove defaults on p_page/p_page_size to avoid 2-arg overload ambiguity
-- 6. staff_set_catalog_ordered_qty: fix stale add_demand_bucket_item_internal call signature
-- 7. create_catalog_shop_order_wholesale_draft_bill: update money_kernel.bills instead of public.bills view
-- 8. record_dropship_courier_bank_transfer: resolve cashbook_point_id and pass to record_dropship_courier_remittance
-- 9. process_courier_bulk_remittance_batch: lock & update money_kernel.bills instead of public.bills view; include 'owner'
-- 10. get_courier_unremitted_financial_summary: replace dropped billing_profile_wallet_ledger with dropship_order_settlements

-- 1. add_pbc_backlog_to_costing_file
CREATE OR REPLACE FUNCTION public.add_pbc_backlog_to_costing_file(p_file_id bigint, p_backlog_ids bigint[])
 RETURNS SETOF bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_file public.product_based_costing_files%ROWTYPE;
  v_backlog public.product_based_costing_backlog_items%ROWTYPE;
  v_new_item_id bigint;
BEGIN
  SELECT * INTO v_file
  FROM public.product_based_costing_files
  WHERE id = p_file_id;

  IF v_file.id IS NULL THEN
    RAISE EXCEPTION 'costing file % not found', p_file_id;
  END IF;

  IF NOT (
    public.can_admin_manage_costing_file(v_file.tenant_id)
    OR public.can_staff_access_costing_file(v_file.tenant_id)
  ) THEN
    RAISE EXCEPTION 'access denied for tenant %', v_file.tenant_id;
  END IF;

  IF v_file.profile_id IS NULL THEN
    RAISE EXCEPTION 'costing file % must have a profile_id assigned before consuming backlog', p_file_id;
  END IF;

  IF p_backlog_ids IS NULL OR array_length(p_backlog_ids, 1) IS NULL THEN
    RETURN;
  END IF;

  FOR v_backlog IN
    SELECT *
    FROM public.product_based_costing_backlog_items
    WHERE id = ANY(p_backlog_ids)
      AND tenant_id = v_file.tenant_id
      AND profile_id = v_file.profile_id
  LOOP
    INSERT INTO public.product_based_costing_items (
      product_based_costing_file_id,
      product_id,
      name,
      image_url,
      quantity,
      confirmed_quantity,
      price_gbp,
      product_weight,
      package_weight,
      barcode,
      product_code
    )
    VALUES (
      v_file.id,
      v_backlog.product_id,
      v_backlog.name,
      v_backlog.image_url,
      v_backlog.open_quantity,
      v_backlog.open_quantity,
      v_backlog.price_gbp,
      v_backlog.product_weight::integer,
      NULL,
      v_backlog.barcode,
      v_backlog.product_code
    )
    RETURNING id INTO v_new_item_id;

    DELETE FROM public.product_based_costing_backlog_items
    WHERE id = v_backlog.id;

    RETURN NEXT v_new_item_id;
  END LOOP;

  RETURN;
END;
$function$;

-- 2. list_pbc_backlog_items
CREATE OR REPLACE FUNCTION public.list_pbc_backlog_items(
  p_tenant_id bigint,
  p_profile_id bigint
)
 RETURNS TABLE(
   id bigint,
   tenant_id bigint,
   profile_id bigint,
   product_id bigint,
   open_quantity integer,
   name text,
   image_url text,
   barcode text,
   product_code text,
   price_gbp numeric,
   product_weight numeric,
   package_weight numeric,
   note text,
   last_costing_file_id bigint,
   last_costing_item_id bigint,
   created_at timestamp with time zone,
   updated_at timestamp with time zone
 )
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF NOT (
    public.can_admin_manage_costing_file(p_tenant_id)
    OR public.can_staff_access_costing_file(p_tenant_id)
  ) THEN
    RAISE EXCEPTION 'access denied for tenant %', p_tenant_id;
  END IF;

  RETURN QUERY
  SELECT
    bi.id,
    bi.tenant_id,
    bi.profile_id,
    bi.product_id,
    bi.open_quantity,
    bi.name,
    bi.image_url,
    bi.barcode,
    bi.product_code,
    bi.price_gbp,
    bi.product_weight,
    bi.package_weight,
    bi.note,
    bi.last_costing_file_id,
    bi.last_costing_item_id,
    bi.created_at,
    bi.updated_at
  FROM public.product_based_costing_backlog_items bi
  WHERE bi.tenant_id = p_tenant_id
    AND bi.profile_id = p_profile_id
  ORDER BY bi.updated_at DESC;
END;
$function$;

GRANT EXECUTE ON FUNCTION public.list_pbc_backlog_items(bigint, bigint) TO authenticated;
GRANT EXECUTE ON FUNCTION public.list_pbc_backlog_items(bigint, bigint) TO service_role;

-- 3. enforce_costing_file_item_update_rules
CREATE OR REPLACE FUNCTION public.enforce_costing_file_item_update_rules()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_actor_role text;
  v_file_status public.costing_file_status;
begin
  v_actor_role := public.current_costing_item_actor_role(old.costing_file_id);

  select cf.status
  into v_file_status
  from public.costing_files cf
  where cf.id = old.costing_file_id;

  if v_actor_role = 'admin' then
    return new;
  end if;

  if v_actor_role = 'staff' then
    -- Derived pricing columns (auxiliary_price_gbp, item_price_gbp, cargo_rate,
    -- costing_price_gbp, costing_price_bdt, offer_price_bdt) are automatically
    -- recomputed by trg_costing_file_items_apply_calculations before this trigger runs.
    if new.costing_file_id is distinct from old.costing_file_id
      or new.website_url is distinct from old.website_url
      or new.quantity is distinct from old.quantity
      or new.status is distinct from old.status
      or new.customer_profit_rate is distinct from old.customer_profit_rate
      or new.offer_price_override_bdt is distinct from old.offer_price_override_bdt
      or new.created_by_email is distinct from old.created_by_email
      or new.created_at is distinct from old.created_at
    then
      raise exception 'staff can update enrichment fields only';
    end if;

    return new;
  end if;

  if v_actor_role = 'customer' then
    if v_file_status = 'draft' then
      if new.costing_file_id is distinct from old.costing_file_id
        or new.status is distinct from old.status
        or new.name is distinct from old.name
        or new.image_url is distinct from old.image_url
        or new.product_weight is distinct from old.product_weight
        or new.package_weight is distinct from old.package_weight
        or new.price_in_web_gbp is distinct from old.price_in_web_gbp
        or new.delivery_price_gbp is distinct from old.delivery_price_gbp
        or new.auxiliary_price_gbp is distinct from old.auxiliary_price_gbp
        or new.item_price_gbp is distinct from old.item_price_gbp
        or new.cargo_rate is distinct from old.cargo_rate
        or new.costing_price_gbp is distinct from old.costing_price_gbp
        or new.costing_price_bdt is distinct from old.costing_price_bdt
        or new.offer_price_bdt is distinct from old.offer_price_bdt
        or new.offer_price_override_bdt is distinct from old.offer_price_override_bdt
        or new.customer_profit_rate is distinct from old.customer_profit_rate
        or new.created_by_email is distinct from old.created_by_email
        or new.created_at is distinct from old.created_at
      then
        raise exception 'customer can update website_url and quantity only while file is draft';
      end if;

      return new;
    end if;

    if v_file_status = 'offered' then
      if new.costing_file_id is distinct from old.costing_file_id
        or new.website_url is distinct from old.website_url
        or new.quantity is distinct from old.quantity
        or new.name is distinct from old.name
        or new.image_url is distinct from old.image_url
        or new.product_weight is distinct from old.product_weight
        or new.package_weight is distinct from old.package_weight
        or new.price_in_web_gbp is distinct from old.price_in_web_gbp
        or new.delivery_price_gbp is distinct from old.delivery_price_gbp
        or new.auxiliary_price_gbp is distinct from old.auxiliary_price_gbp
        or new.item_price_gbp is distinct from old.item_price_gbp
        or new.cargo_rate is distinct from old.cargo_rate
        or new.costing_price_gbp is distinct from old.costing_price_gbp
        or new.costing_price_bdt is distinct from old.costing_price_bdt
        or new.offer_price_bdt is distinct from old.offer_price_bdt
        or new.offer_price_override_bdt is distinct from old.offer_price_override_bdt
        or new.created_by_email is distinct from old.created_by_email
        or new.created_at is distinct from old.created_at
      then
        raise exception 'customer can update item status and customer_profit_rate only when file is offered';
      end if;

      return new;
    end if;

    raise exception 'customer cannot update costing file items in the current file status';
  end if;

  raise exception 'current user cannot update costing file items';
end;
$function$;

-- 4. is_internal_costing_file_creator
CREATE OR REPLACE FUNCTION public.is_internal_costing_file_creator(p_tenant_id bigint, p_email text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (
    select 1
    from public.memberships m
    where lower(trim(m.email)) = lower(trim(coalesce(p_email, '')))
      and m.is_active = true
      and (
        (m.tenant_id = p_tenant_id and m.role in ('owner', 'admin', 'staff'))
        or (m.tenant_id is null and m.role = 'superadmin')
      )
  );
$function$;

-- 5. list_costing_files_for_actor (4-arg without defaults on p_page/p_page_size)
DROP FUNCTION IF EXISTS public.list_costing_files_for_actor(bigint, bigint, integer, integer);

CREATE FUNCTION public.list_costing_files_for_actor(
  p_tenant_id bigint,
  p_customer_group_id bigint,
  p_page integer,
  p_page_size integer
)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_total_count bigint;
  v_data jsonb;
  v_total_pages integer;
  v_page integer := greatest(coalesce(p_page, 1), 1);
  v_page_size integer := greatest(coalesce(p_page_size, 20), 1);
begin
  select count(*)
  into v_total_count
  from public.costing_files cf
  where (p_tenant_id is null or cf.tenant_id = p_tenant_id)
    and (p_customer_group_id is null or cf.customer_group_id = p_customer_group_id)
    and public.can_view_costing_file(cf.id);

  select coalesce(jsonb_agg(row_to_json(r)), '[]'::jsonb)
  into v_data
  from (
    select
      cf.id,
      cf.name,
      cf.market,
      cf.status,
      cf.customer_group_id,
      cf.tenant_id,
      cf.created_by_email,
      public.resolve_costing_file_creator_label(
        cf.tenant_id,
        cf.customer_group_id,
        cf.created_by_email
      ) as created_by_label,
      cf.default_shipment_id,
      cf.created_at,
      cf.updated_at
    from public.costing_files cf
    where (p_tenant_id is null or cf.tenant_id = p_tenant_id)
      and (p_customer_group_id is null or cf.customer_group_id = p_customer_group_id)
      and public.can_view_costing_file(cf.id)
    order by cf.id desc
    limit v_page_size
    offset (v_page - 1) * v_page_size
  ) r;

  if v_total_count = 0 then
    v_total_pages := 0;
  else
    v_total_pages := ceil(v_total_count::float / v_page_size)::integer;
  end if;

  return jsonb_build_object(
    'data', v_data,
    'meta', jsonb_build_object(
      'total_count', v_total_count,
      'page', v_page,
      'page_size', v_page_size,
      'total_pages', v_total_pages
    )
  );
end;
$function$;

GRANT EXECUTE ON FUNCTION public.list_costing_files_for_actor(bigint, bigint, integer, integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.list_costing_files_for_actor(bigint, bigint, integer, integer) TO service_role;

-- 6. staff_set_catalog_ordered_qty
CREATE OR REPLACE FUNCTION public.staff_set_catalog_ordered_qty(p_order_id bigint, p_items jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_order record;
  v_desk_tenant_id bigint;
  v_item_row record;
  v_target_qty integer;
  v_allocated integer;
  v_shortfall integer;
  v_product record;
begin
  select * into v_order from public.shop_orders where id = p_order_id;
  if not found then
    raise exception 'Order not found: %', p_order_id;
  end if;

  v_desk_tenant_id := v_order.tenant_id;

  if not public.is_tenant_staff(v_desk_tenant_id) then
    raise exception 'access denied';
  end if;

  if v_order.shop_type_snapshot <> 'vendor_catalog' then
    raise exception 'staff_set_catalog_ordered_qty is only valid for vendor_catalog orders.';
  end if;

  if public.normalize_shop_order_procurement_status(v_order.status) <> 'procuring' then
    raise exception 'order must be procuring to mark packed';
  end if;

  update public.shop_orders
  set
    status = 'packed'::public.shop_order_status,
    placed_at = coalesce(placed_at, now()),
    updated_at = now()
  where id = p_order_id;

  for v_item_row in
    select oi.*
    from public.shop_order_items oi
    where oi.order_id = p_order_id
  loop
    v_target_qty := coalesce(v_item_row.confirmed_quantity, v_item_row.quantity, 0);

    select coalesce(pd.delivered_quantity, 0)
    into v_allocated
    from public.preorder_demand pd
    where pd.source_type = 'shop_order_item'
      and pd.source_id = v_item_row.id;

    v_shortfall := greatest(v_target_qty - coalesce(v_allocated, 0), 0);

    if v_shortfall > 0 and v_order.profile_id is not null then
        select p.barcode, p.product_code
        into v_product
        from public.products p
        where p.id = v_item_row.product_id;

        perform public.add_demand_bucket_item_internal(
          p_tenant_id => v_order.tenant_id,
          p_profile_id => v_order.profile_id,
          p_product_id => v_item_row.product_id,
          p_source_type => 'shop_order_item'::public.demand_bucket_source_type,
          p_source_id => v_item_row.id,
          p_snapshot => jsonb_build_object(
            'name', coalesce(v_item_row.name, ''),
            'image_url', v_item_row.image_url,
            'barcode', v_product.barcode,
            'product_code', v_product.product_code,
            'note', null
          ),
          p_quantity => v_shortfall
        );

        insert into public.customer_order_backlog_items (
          tenant_id,
          profile_id,
          product_id,
          order_id,
          order_item_id,
          requested_quantity,
          fulfilled_quantity,
          backlog_status
        ) values (
          v_order.tenant_id,
          v_order.profile_id,
          v_item_row.product_id,
          p_order_id,
          v_item_row.id,
          v_shortfall,
          0,
          'open'
        )
        on conflict (tenant_id, profile_id, product_id)
        do update set
          requested_quantity = customer_order_backlog_items.requested_quantity + excluded.requested_quantity,
          backlog_status = 'open',
          updated_at = now();
    end if;
  end loop;

  perform public.notify_catalog_shop_order(
    p_order_id := p_order_id,
    p_notify_staff := false,
    p_notify_customer := true,
    p_event_type := 'catalog.order.packed',
    p_title := format('%s is packing', v_order.order_no),
    p_body := 'We will mark it on the way when it ships.'
  );

  return public.get_shop_order_for_staff(v_desk_tenant_id, p_order_id);
end;
$function$;

-- 7. create_catalog_shop_order_wholesale_draft_bill
CREATE OR REPLACE FUNCTION public.create_catalog_shop_order_wholesale_draft_bill(
  p_tenant_id bigint,
  p_order_id bigint,
  p_settlement_kind public.bill_settlement_kind DEFAULT 'take'::public.bill_settlement_kind
)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'money_kernel', 'public', 'pg_temp'
AS $function$
DECLARE
  v_order public.shop_orders%rowtype;
  v_built jsonb;
  v_payload jsonb;
  v_result jsonb;
  v_invoice_id bigint;
  v_bill public.bills%rowtype;
BEGIN
  IF p_tenant_id IS NULL OR p_order_id IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'tenant_id and order_id required');
  END IF;

  IF NOT public.is_tenant_staff(p_tenant_id) THEN
    RETURN jsonb_build_object('success', false, 'error', 'access denied');
  END IF;

  SELECT * INTO v_order FROM public.shop_orders WHERE id = p_order_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'error', 'order not found');
  END IF;

  IF v_order.tenant_id IS DISTINCT FROM p_tenant_id THEN
    RETURN jsonb_build_object('success', false, 'error', 'tenant mismatch');
  END IF;

  v_built := public.build_catalog_shop_order_wholesale_draft_payload(p_order_id, p_settlement_kind);
  IF coalesce(v_built->>'success', 'false') <> 'true' THEN
    RETURN v_built;
  END IF;

  v_payload := v_built->'payload';
  v_result := public.create_sales_invoice_from_payload(p_tenant_id, v_payload);

  IF coalesce(v_result->>'success', 'false') <> 'true' THEN
    RETURN coalesce(
      v_result,
      jsonb_build_object('success', false, 'error', 'failed to create draft bill')
    );
  END IF;

  v_invoice_id := nullif(v_result->>'invoice_id', '')::bigint;
  IF v_invoice_id IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'invoice_id missing');
  END IF;

  UPDATE money_kernel.bills
  SET
    source_type = 'shop_order',
    source_id = p_order_id::text,
    meta = coalesce(meta, '{}'::jsonb) || jsonb_build_object('shop_order_id', p_order_id),
    updated_at = now()
  WHERE id = v_invoice_id;

  SELECT * INTO v_bill FROM public.bills WHERE id = v_invoice_id;

  RETURN jsonb_build_object(
    'success', true,
    'invoice_id', v_invoice_id,
    'invoice_no', v_bill.invoice_no,
    'invoice_status', v_bill.invoice_status,
    'settlement_kind', v_bill.settlement_kind,
    'order_id', p_order_id
  );
END;
$function$;

-- 8. record_dropship_courier_bank_transfer
CREATE OR REPLACE FUNCTION public.record_dropship_courier_bank_transfer(
  p_tenant_id bigint,
  p_order_id bigint,
  p_payload jsonb
)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'money_kernel', 'public', 'pg_temp'
AS $function$
declare
  v_order public.shop_orders;
  v_settlement public.dropship_order_settlements;
  v_remit jsonb;
  v_net_amount numeric(15,2);
  v_courier_charge numeric(15,2);
  v_collected_cod numeric(15,2);
  v_remittance_ref text;
  v_bank_trx_id text;
  v_cashbook_point_id bigint;
begin
  if not public.is_tenant_staff(p_tenant_id) then
    raise exception 'access denied';
  end if;

  select * into v_order
  from public.shop_orders
  where id = p_order_id
  for update;

  if not found then
    raise exception 'order not found';
  end if;

  if v_order.tenant_id is distinct from p_tenant_id then
    raise exception 'order not found';
  end if;

  select * into v_settlement
  from public.dropship_order_settlements
  where shop_order_id = p_order_id;

  if not found then
    raise exception 'settlement is required before recording courier bank transfer';
  end if;

  if v_settlement.remittance_at is not null then
    return jsonb_build_object(
      'success', true,
      'already_recorded', true,
      'message', 'Courier bank transfer already recorded',
      'order_id', p_order_id,
      'remittance', null
    );
  end if;

  if v_order.status not in ('delivered', 'payment_received') then
    raise exception 'bank transfer requires delivered or payment_received status (current: %)', v_order.status;
  end if;

  v_remittance_ref := nullif(trim(coalesce(p_payload->>'remittance_ref', '')), '');
  v_bank_trx_id := nullif(trim(coalesce(p_payload->>'bank_trx_id', '')), '');

  if v_remittance_ref is null then
    raise exception 'remittance_ref is required';
  end if;

  v_collected_cod := coalesce(
    v_settlement.collected_cod_amount,
    v_order.cod_collect_amount,
    0
  );

  v_net_amount := coalesce((p_payload->>'net_amount')::numeric, 0);

  if v_net_amount <= 0 then
    raise exception 'net_amount must be positive';
  end if;

  if v_collected_cod > 0 and v_net_amount > (v_collected_cod + 0.01) then
    raise exception 'Net remittance (%) exceeds collected COD (%)', v_net_amount, v_collected_cod;
  end if;

  v_courier_charge := greatest(v_collected_cod - v_net_amount, 0);

  v_cashbook_point_id := nullif(trim(coalesce(p_payload->>'cashbook_point_id', '')), '')::bigint;
  if v_cashbook_point_id is null then
    select cl.id into v_cashbook_point_id
    from money_kernel.cash_locations cl
    where cl.tenant_id = public.resolve_books_tenant_id(v_order.tenant_id)
      and cl.is_active = true
    order by (upper(coalesce(cl.default_currency_code, '')) = 'BDT') desc, cl.id asc
    limit 1;
  end if;

  v_remit := public.record_dropship_courier_remittance(
    p_order_id,
    v_net_amount,
    v_remittance_ref,
    v_bank_trx_id,
    null,
    'bank_transfer',
    null,
    v_courier_charge,
    v_cashbook_point_id
  );

  if coalesce(v_remit->>'success', 'false') <> 'true' then
    return v_remit;
  end if;

  update public.dropship_order_settlements
  set remittance_at = now(), updated_at = now()
  where shop_order_id = p_order_id;

  update public.shop_orders
  set
    courier_remittance_ref = coalesce(v_remittance_ref, courier_remittance_ref),
    courier_bank_trx_id = coalesce(v_bank_trx_id, courier_bank_trx_id),
    updated_at = now()
  where id = p_order_id;

  return jsonb_build_object(
    'success', true,
    'message', 'Courier bank transfer recorded; invoice paid and merchant wallet credited from remittance remainder',
    'order_id', p_order_id,
    'net_amount', v_net_amount,
    'courier_charge', v_courier_charge,
    'collected_cod', v_collected_cod,
    'remittance', v_remit
  );
end;
$function$;

-- 9. process_courier_bulk_remittance_batch
CREATE OR REPLACE FUNCTION public.process_courier_bulk_remittance_batch(p_batch_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'money_kernel', 'public', 'pg_temp'
AS $function$
declare
  v_batch record;
  v_item record;
  v_order record;
  v_invoice public.bills;
  v_kb money_kernel.bills;
  v_new_paid numeric(18,4);
  v_new_due numeric(18,4);
  v_payment_id bigint;
  v_processed_count integer := 0;
  v_error_count integer := 0;
  v_net_remitted numeric(12,2);
  v_total_allocated numeric(12,2) := 0.00;
begin
  select * into v_batch
  from public.courier_remittance_batches
  where id = p_batch_id for update;

  if v_batch.id is null then
    raise exception 'Remittance batch #% not found', p_batch_id;
  end if;

  if v_batch.status <> 'draft' then
    raise exception 'Batch #% is already %', v_batch.batch_no, v_batch.status;
  end if;

  if not (
    public.is_superadmin()
    or exists (
      select 1 from public.memberships m
      where m.tenant_id = v_batch.tenant_id
        and lower(trim(m.email)) = public.current_user_email()
        and m.is_active = true
        and m.role in ('owner', 'admin', 'staff')
    )
  ) then
    raise exception 'Permission denied: Staff or Admin role required for tenant %', v_batch.tenant_id;
  end if;

  for v_item in
    select * from public.courier_remittance_items
    where batch_id = p_batch_id
    for update
  loop
    v_net_remitted := v_item.net_remitted_amount;

    if v_item.shop_order_id is null then
      update public.courier_remittance_items
      set status = 'error', error_message = 'Missing linked order'
      where id = v_item.id;
      v_error_count := v_error_count + 1;
      continue;
    end if;

    select * into v_order from public.shop_orders
    where id = v_item.shop_order_id for update;

    if v_order.id is null then
      update public.courier_remittance_items
      set status = 'error', error_message = 'Shop order record not found'
      where id = v_item.id;
      v_error_count := v_error_count + 1;
      continue;
    end if;

    if v_order.status <> 'delivered' then
      update public.courier_remittance_items
      set status = 'error', error_message = 'Order is not in delivered status (current: ' || v_order.status || ')'
      where id = v_item.id;
      v_error_count := v_error_count + 1;
      continue;
    end if;

    if v_order.global_invoice_id is null then
      update public.courier_remittance_items
      set status = 'error', error_message = 'Missing accounting global invoice'
      where id = v_item.id;
      v_error_count := v_error_count + 1;
      continue;
    end if;

    select * into v_kb from money_kernel.bills
    where id = v_order.global_invoice_id for update;

    if v_kb.id is null then
      update public.courier_remittance_items
      set status = 'error', error_message = 'Global invoice not found'
      where id = v_item.id;
      v_error_count := v_error_count + 1;
      continue;
    end if;

    select * into v_invoice from public.bills
    where id = v_order.global_invoice_id;

    insert into public.pays (
      tenant_id,
      profile_id,
      collection_source,
      amount,
      unallocated_amount,
      payment_date,
      method,
      reference,
      note
    )
    values (
      v_batch.tenant_id,
      v_invoice.profile_id,
      v_invoice.collection_source,
      v_net_remitted,
      0.00,
      coalesce(v_batch.payment_date, current_date),
      'bank_transfer',
      v_batch.batch_no,
      'Courier remittance batch #' || v_batch.batch_no || ' order #' || v_order.order_no
    )
    returning id into v_payment_id;

    insert into public.pay_allocations (tenant_id, payment_id, global_invoice_id, amount)
    values (v_batch.tenant_id, v_payment_id, v_order.global_invoice_id, v_net_remitted);

    v_new_paid := coalesce(v_kb.paid_amount, 0.00) + v_net_remitted;
    v_new_due := greatest(coalesce(v_kb.total_amount, 0.00) - v_new_paid - coalesce(v_kb.written_off_amount, 0.00), 0.00);

    update money_kernel.bills
    set
      paid_amount = v_new_paid,
      due_amount = v_new_due,
      status = case
        when status in ('draft', 'voided') then status
        else money_kernel.derive_bill_status(
          coalesce(total_amount, 0.00),
          v_new_paid,
          v_new_due,
          coalesce(written_off_amount, 0.00)
        )
      end,
      updated_at = now()
    where id = v_order.global_invoice_id;

    update public.shop_orders
    set
      status = 'payment_received'::public.shop_order_status,
      courier_remittance_ref = v_batch.batch_no,
      courier_bank_trx_id = coalesce(v_batch.bank_trx_id, courier_bank_trx_id),
      updated_at = now()
    where id = v_order.id;

    update public.courier_remittance_items
    set
      status = 'processed',
      error_message = null,
      global_invoice_id = v_order.global_invoice_id
    where id = v_item.id;

    v_processed_count := v_processed_count + 1;
    v_total_allocated := v_total_allocated + v_net_remitted;
  end loop;

  update public.courier_remittance_batches
  set
    status = 'posted',
    allocated_amount = v_total_allocated,
    variance_amount = net_deposited_amount - v_total_allocated,
    posted_at = now(),
    posted_by = auth.uid(),
    updated_at = now()
  where id = p_batch_id;

  return jsonb_build_object(
    'success', true,
    'batch_id', p_batch_id,
    'processed_count', v_processed_count,
    'error_count', v_error_count,
    'allocated_amount', v_total_allocated,
    'status', 'posted'
  );
end;
$function$;

-- 10. get_courier_unremitted_financial_summary
CREATE OR REPLACE FUNCTION public.get_courier_unremitted_financial_summary(p_tenant_id bigint)
 RETURNS TABLE(
   courier_service_id uuid,
   courier_name text,
   gross_cod_total numeric,
   company_wholesale_total numeric,
   middleman_margin_total numeric,
   order_count bigint
 )
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if p_tenant_id is null then
    raise exception 'Tenant ID is required';
  end if;

  return query
  select
    so.courier_service_id,
    coalesce(cs.name, so.courier_name, 'Unassigned') as courier_name,
    coalesce(sum(coalesce(so.cod_collect_amount, gi.total_amount, 0)), 0.00)::numeric(12,2) as gross_cod_total,
    (
      coalesce(sum(coalesce(so.cod_collect_amount, gi.total_amount, 0)), 0.00) -
      coalesce(sum(coalesce(
        dos.reseller_profit,
        greatest(
          coalesce(so.cod_collect_amount, 0)
          - coalesce(so.delivery_charge_amount, 0)
          - coalesce(so.cod_charge_amount, 0)
          - coalesce(gi.total_amount, 0),
          0
        ),
        0
      )), 0.00)
    )::numeric(12,2) as company_wholesale_total,
    coalesce(sum(coalesce(
      dos.reseller_profit,
      greatest(
        coalesce(so.cod_collect_amount, 0)
        - coalesce(so.delivery_charge_amount, 0)
        - coalesce(so.cod_charge_amount, 0)
        - coalesce(gi.total_amount, 0),
        0
      ),
      0
    )), 0.00)::numeric(12,2) as middleman_margin_total,
    count(so.id)::bigint as order_count
  from public.shop_orders so
  left join public.courier_services cs on cs.id = so.courier_service_id
  left join public.bills gi on gi.id = so.global_invoice_id
  left join public.dropship_order_settlements dos on dos.shop_order_id = so.id
  where so.tenant_id = p_tenant_id
    and so.status = 'delivered'
  group by so.courier_service_id, coalesce(cs.name, so.courier_name, 'Unassigned');
end;
$function$;
