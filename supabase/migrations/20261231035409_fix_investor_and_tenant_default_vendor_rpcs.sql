-- Fix stale table/function/parameter references discovered by Phase 2 pgTAP tests:
-- 1. ensure_default_vendor: public.global_markets -> public.markets
-- 2. list_investor_profiles & get_investor_dashboard_summary:
--    public.get_wallet_account_balances -> public.get_cashbook_account_balances
-- 3. record_investor_capital_adjustment & refresh_shipment_investor_profits:
--    record_ledger_transaction(p_parent_tenant_id => ...) -> (p_tenant_id => ...)

CREATE OR REPLACE FUNCTION public.ensure_default_vendor(p_tenant_id bigint)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_tenant public.tenants%rowtype;
  v_vendor_id bigint;
  v_market_code text;
begin
  if p_tenant_id is null then
    raise exception 'p_tenant_id is required';
  end if;

  select * into v_tenant
  from public.tenants
  where id = p_tenant_id;

  if not found then
    raise exception 'tenant % not found', p_tenant_id;
  end if;

  if v_tenant.parent_id is not null then
    raise exception 'ensure_default_vendor requires a parent tenant (got child %)', p_tenant_id;
  end if;

  if auth.uid() is not null then
    if not (
      public.is_superadmin()
      or public.user_can_manage_parent_tenant(p_tenant_id)
      or exists (
        select 1
        from public.memberships m
        where m.tenant_id = p_tenant_id
          and lower(trim(m.email)) = public.current_user_email()
          and m.role in ('admin', 'staff')
          and m.is_active = true
      )
    ) then
      raise exception 'not allowed';
    end if;
  end if;

  select id into v_vendor_id
  from public.vendors
  where tenant_id = p_tenant_id
    and is_default = true
  limit 1;

  if v_vendor_id is not null then
    return v_vendor_id;
  end if;

  select id into v_vendor_id
  from public.vendors
  where tenant_id = p_tenant_id
    and upper(trim(code)) = 'DEFAULT'
  limit 1;

  if v_vendor_id is not null then
    update public.vendors
    set is_default = true,
        name = coalesce(nullif(trim(name), ''), 'Default Vendor'),
        updated_at = now()
    where id = v_vendor_id;
    return v_vendor_id;
  end if;

  select upper(trim(code)) into v_market_code
  from public.markets
  where is_active = true
  order by id asc
  limit 1;

  if v_market_code is null or v_market_code = '' then
    v_market_code := 'BD';
  end if;

  insert into public.vendors (
    tenant_id,
    name,
    code,
    market_code,
    is_default
  )
  values (
    p_tenant_id,
    'Default Vendor',
    'DEFAULT',
    v_market_code,
    true
  )
  returning id into v_vendor_id;

  insert into public.cashbook_accounts (
    tenant_id,
    entity_type,
    entity_id,
    currency_code,
    available_balance,
    pending_balance,
    locked_balance
  )
  values (
    p_tenant_id,
    'vendor',
    v_vendor_id,
    'BDT',
    0.0000,
    0.0000,
    0.0000
  )
  on conflict (tenant_id, entity_type, entity_id, currency_code)
  do update set updated_at = now();

  return v_vendor_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.list_investor_profiles(
  p_tenant_id bigint,
  p_limit integer DEFAULT 50,
  p_offset integer DEFAULT 0,
  p_search text DEFAULT NULL::text
)
 RETURNS TABLE(
   id bigint,
   tenant_id bigint,
   name text,
   phone text,
   email text,
   address text,
   is_active boolean,
   currency_code text,
   notes text,
   created_at timestamp with time zone,
   updated_at timestamp with time zone,
   total_capital_in numeric,
   total_withdrawn numeric,
   deployed_capital numeric,
   available_balance numeric,
   total_count bigint
 )
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_total_count bigint;
begin
  if not public.membership_has_module_action(p_tenant_id, 'investor_profiles', 'view') then
    raise exception 'not allowed';
  end if;

  select count(*) into v_total_count
  from public.investors i
  where i.tenant_id = p_tenant_id
    and (p_search is null or i.name ilike '%' || p_search || '%' or i.email ilike '%' || p_search || '%');

  return query
  select
    i.id,
    i.tenant_id,
    i.name,
    i.phone,
    i.email,
    i.address,
    i.is_active,
    i.currency_code,
    i.notes,
    i.created_at,
    i.updated_at,
    public.investor_uwl_flow_total(p_tenant_id, i.id, 'in') as total_capital_in,
    public.investor_uwl_flow_total(p_tenant_id, i.id, 'out') as total_withdrawn,
    coalesce((
      select sum(si.allocated_cost)
      from public.shipment_investments si
      where si.investor_id = i.id and si.status = 'active'
    ), 0.00)::numeric as deployed_capital,
    (
      coalesce((
        public.get_cashbook_account_balances(p_tenant_id, 'investor', i.id, i.currency_code)
          ->> 'available_balance'
      )::numeric, 0.00)
      - coalesce((
        select sum(si.allocated_cost)
        from public.shipment_investments si
        where si.investor_id = i.id and si.status = 'active'
      ), 0.00)
    )::numeric as available_balance,
    v_total_count
  from public.investors i
  where i.tenant_id = p_tenant_id
    and (p_search is null or i.name ilike '%' || p_search || '%' or i.email ilike '%' || p_search || '%')
  order by i.name asc
  limit p_limit
  offset p_offset;
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_investor_dashboard_summary(p_tenant_id bigint, p_investor_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_total_capital_in numeric(12,2) := 0;
  v_total_withdrawn numeric(12,2) := 0;
  v_deployed_capital numeric(12,2) := 0;
  v_realized_profit numeric(12,2) := 0;
  v_unrealized_profit numeric(12,2) := 0;
  v_wallet_available numeric(12,2) := 0;
begin
  if not (
    public.user_can_manage_parent_tenant(p_tenant_id)
    or (public.auth_investor_id() = p_investor_id)
  ) then
    raise exception 'not allowed';
  end if;

  v_total_capital_in := public.investor_uwl_flow_total(p_tenant_id, p_investor_id, 'in');
  v_total_withdrawn := public.investor_uwl_flow_total(p_tenant_id, p_investor_id, 'out');

  select coalesce(sum(si.allocated_cost), 0) into v_deployed_capital
  from public.shipment_investments si
  where si.investor_id = p_investor_id and si.status = 'active';

  select
    coalesce(sum(case when si.profit_status = 'realized' then si.computed_profit else 0 end), 0),
    coalesce(sum(case when si.profit_status in ('open', 'partial') then si.computed_profit else 0 end), 0)
  into v_realized_profit, v_unrealized_profit
  from public.shipment_investments si
  where si.investor_id = p_investor_id and si.status = 'active';

  select coalesce((
    public.get_cashbook_account_balances(p_tenant_id, 'investor', p_investor_id, 'BDT')
      ->> 'available_balance'
  )::numeric, 0) into v_wallet_available;

  return jsonb_build_object(
    'total_capital_in', v_total_capital_in,
    'deployed_capital', v_deployed_capital,
    'unallocated_cash', v_wallet_available - v_deployed_capital,
    'realized_profit', v_realized_profit,
    'unrealized_profit', v_unrealized_profit,
    'withdrawable_balance', v_realized_profit - v_total_withdrawn,
    'total_withdrawn', v_total_withdrawn
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.record_investor_capital_adjustment(
  p_tenant_id bigint,
  p_investor_id bigint,
  p_amount numeric,
  p_date date,
  p_method public.investor_payment_method,
  p_note text
)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_source_id text := gen_random_uuid()::text;
  v_currency text := 'BDT';
  v_abs numeric(12,2);
begin
  if not public.membership_has_module_action(p_tenant_id, 'investor_capital_ledger', 'edit') then
    raise exception 'not allowed';
  end if;

  if p_amount is null or p_amount = 0 then
    raise exception 'amount must be non-zero';
  end if;

  v_abs := abs(p_amount);

  select coalesce(i.currency_code, 'BDT') into v_currency
  from public.investors i
  where i.id = p_investor_id and i.tenant_id = p_tenant_id;

  if not found then
    raise exception 'investor not found';
  end if;

  if p_amount > 0 then
    perform public.record_ledger_transaction(
      p_tenant_id => public.resolve_parent_tenant_id(p_tenant_id),
      p_operating_tenant_id => p_tenant_id,
      p_entity_type => 'investor',
      p_entity_id => p_investor_id,
      p_type => 'credit',
      p_amount => v_abs,
      p_currency_code => v_currency,
      p_exchange_rate => 1.000000,
      p_source_type => 'adjustment',
      p_source_id => v_source_id,
      p_metadata => jsonb_build_object(
        'section', 'investor_capital',
        'transaction_type', 'capital_adjustment',
        'method', p_method,
        'date', p_date,
        'notes', p_note
      )
    );
  else
    perform public.record_ledger_transaction(
      p_tenant_id => public.resolve_parent_tenant_id(p_tenant_id),
      p_operating_tenant_id => p_tenant_id,
      p_entity_type => 'investor',
      p_entity_id => p_investor_id,
      p_type => 'debit',
      p_amount => v_abs,
      p_currency_code => v_currency,
      p_exchange_rate => 1.000000,
      p_source_type => 'adjustment',
      p_source_id => v_source_id,
      p_metadata => jsonb_build_object(
        'section', 'investor_capital',
        'transaction_type', 'capital_adjustment',
        'method', p_method,
        'date', p_date,
        'notes', p_note
      )
    );
  end if;

  return jsonb_build_object(
    'ok', true,
    'source_id', v_source_id,
    'tenant_id', p_tenant_id,
    'investor_id', p_investor_id,
    'amount', p_amount,
    'date', p_date,
    'method', p_method,
    'transaction_type', 'capital_adjustment',
    'note', p_note
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.refresh_shipment_investor_profits(p_global_shipment_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_shipment public.global_shipments;
  v_pnl jsonb;
  v_buy numeric(12,2);
  v_profit numeric(12,2);
  v_updated integer := 0;
  v_inv record;
  v_status text;
  v_sold_qty numeric;
  v_received_qty numeric;
  v_computed_profit numeric(12,2);
begin
  select * into v_shipment from public.global_shipments where id = p_global_shipment_id;
  if v_shipment.id is null then raise exception 'global shipment not found'; end if;

  if not public.user_can_manage_parent_tenant(v_shipment.tenant_id) then
    raise exception 'not allowed';
  end if;

  v_pnl := public.get_shipment_pnl(v_shipment.tenant_id, p_global_shipment_id);
  v_buy := coalesce((v_pnl -> 'totals' ->> 'landed_cost')::numeric, 0.00);
  v_profit := coalesce((v_pnl -> 'totals' ->> 'gross_profit')::numeric, 0.00);

  select
    coalesce(sum(ordered_quantity), 0),
    coalesce(sum(sold_qty), 0)
  into v_received_qty, v_sold_qty
  from (
    select
      si.ordered_quantity,
      coalesce(sum(ii.quantity - ii.return_quantity), 0) as sold_qty
    from public.global_shipment_items si
    left join public.global_invoice_items ii on ii.shipment_item_id = si.id
    left join public.bills inv on inv.id = ii.invoice_id and inv.invoice_status = 'issued'::public.global_invoice_status
    where si.shipment_id = p_global_shipment_id
    group by si.id, si.ordered_quantity
  ) t;

  if v_received_qty = 0 then
    v_status := 'open';
  elsif v_sold_qty >= v_received_qty then
    v_status := 'realized';
  elsif v_sold_qty > 0 then
    v_status := 'partial';
  else
    v_status := 'open';
  end if;

  for v_inv in
    select * from public.shipment_investments
    where global_shipment_id = p_global_shipment_id
      and status = 'active'
      and cost_share_pct is not null
  loop
    v_computed_profit := round(v_profit * v_inv.cost_share_pct / 100.0, 2);

    update public.shipment_investments
    set
      allocated_cost = round(v_buy * v_inv.cost_share_pct / 100.0, 2),
      computed_profit = v_computed_profit,
      profit_status = v_status
    where id = v_inv.id;

    -- Update investor pending profit bucket if profit is realized
    if v_computed_profit > 0 and v_status = 'realized' then
      if not exists (
        select 1 from public.cashbook_entries
        where tenant_id = v_shipment.tenant_id
          and entity_type = 'investor'
          and entity_id = v_inv.investor_id
          and source_type = 'vendor_purchase'
          and source_id = p_global_shipment_id::text
          and metadata->>'purpose' = 'shipment_investor_profit'
      ) then
        perform public.record_ledger_transaction(
          p_tenant_id => v_shipment.tenant_id,
          p_operating_tenant_id => coalesce(v_shipment.assigned_child_tenant_id, v_shipment.tenant_id),
          p_entity_type => 'investor',
          p_entity_id => v_inv.investor_id,
          p_type => 'credit',
          p_amount => v_computed_profit,
          p_currency_code => 'BDT',
          p_exchange_rate => 1.000000,
          p_source_type => 'vendor_purchase',
          p_source_id => p_global_shipment_id::text,
          p_metadata => jsonb_build_object(
            'section', 'investor_capital',
            'purpose', 'shipment_investor_profit',
            'transaction_type', 'profit_accrued',
            'label', 'Shipment Profit Distribution',
            'shipment_id', p_global_shipment_id
          ),
          p_target_bucket => 'pending'
        );
      end if;
    end if;

    v_updated := v_updated + 1;
  end loop;

  return jsonb_build_object(
    'global_shipment_id', p_global_shipment_id,
    'updated_count', v_updated,
    'buy_cost_total', v_buy,
    'profit_total', v_profit,
    'profit_status', v_status
  );
end;
$function$;
