-- A movement detail load must stay inside the caller's company.

BEGIN;

SELECT plan(2);

INSERT INTO public.tenants (name, slug, is_active)
VALUES ('Move Co A', 'move-co-a-' || substr(md5(random()::text), 1, 6), true);

INSERT INTO public.tenants (name, slug, is_active)
VALUES ('Move Co B', 'move-co-b-' || substr(md5(random()::text), 1, 6), true);

CREATE TEMP TABLE _move_ctx (
  tenant_a bigint,
  tenant_b bigint,
  move_a bigint,
  move_b bigint
);

INSERT INTO _move_ctx (tenant_a, tenant_b)
SELECT
  (SELECT id FROM public.tenants WHERE name = 'Move Co A' ORDER BY id DESC LIMIT 1),
  (SELECT id FROM public.tenants WHERE name = 'Move Co B' ORDER BY id DESC LIMIT 1);

INSERT INTO public.memberships (tenant_id, email, role, is_active)
SELECT tenant_a, 'move-a@kernel.test', 'owner', true FROM _move_ctx;

INSERT INTO public.stock_movements (tenant_id, movement_no, movement_type)
SELECT tenant_a, 'MV-A', 'adjustment' FROM _move_ctx;

UPDATE _move_ctx c
SET move_a = m.id
FROM public.stock_movements m
WHERE m.movement_no = 'MV-A' AND m.tenant_id = c.tenant_a;

INSERT INTO public.stock_movements (tenant_id, movement_no, movement_type)
SELECT tenant_b, 'MV-B', 'adjustment' FROM _move_ctx;

UPDATE _move_ctx c
SET move_b = m.id
FROM public.stock_movements m
WHERE m.movement_no = 'MV-B' AND m.tenant_id = c.tenant_b;

INSERT INTO public.stock_movement_lines (movement_id, quantity)
SELECT move_b, 3 FROM _move_ctx;

SELECT set_config(
  'request.jwt.claims',
  json_build_object('email', 'move-a@kernel.test', 'role', 'authenticated')::text,
  true
);

SELECT ok(
  (public.get_stock_movement_for_tenant(
    (SELECT tenant_a FROM _move_ctx),
    (SELECT move_a FROM _move_ctx)
  ) -> 'movement' ->> 'movement_no') = 'MV-A',
  'own company movement loads'
);

SELECT throws_ok(
  format(
    'SELECT public.get_stock_movement_for_tenant(%s, %s)',
    (SELECT tenant_a FROM _move_ctx),
    (SELECT move_b FROM _move_ctx)
  ),
  'P0001',
  'movement not found',
  'another company movement id does not load'
);

SELECT * FROM finish();
ROLLBACK;
