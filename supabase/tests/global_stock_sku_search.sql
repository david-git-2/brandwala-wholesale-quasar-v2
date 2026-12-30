begin;
select plan(6);

select is(
  public.parse_global_stock_sku_id('S104-P552-BDM-891'),
  891::bigint,
  'parses catalog-linked stock SKU id'
);

select is(
  public.parse_global_stock_sku_id('  s104-i312-std-892  '),
  892::bigint,
  'parses manual item stock SKU case-insensitively with whitespace'
);

select is(
  public.parse_global_stock_sku_id('S0-X0-G14-893'),
  893::bigint,
  'parses unlinked stock SKU with numeric grade code'
);

select is(
  public.parse_global_stock_sku_id('8711000279502'),
  null::bigint,
  'returns null for retail EAN-13 supplier barcode'
);

select is(
  public.parse_global_stock_sku_id('S104-P552-BDM-0'),
  null::bigint,
  'returns null for zero stock id'
);

select is(
  public.parse_global_stock_sku_id(
    public.format_global_stock_sku(891, 104, 552, 312, 'box_damage', 'Box Damage', 5)
  ),
  891::bigint,
  'round-trips format_global_stock_sku -> parse_global_stock_sku_id'
);

select * from finish();
rollback;
