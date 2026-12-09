-- Fix Group B4 WMS physical count bugs:
--   1. Require stock edit / books management permission (deny read-only viewers) in create/upsert/submit/approve_stock_physical_count.
--   2. Validate p_location_id belongs to p_tenant_id and is active in create_stock_physical_count.
--   3. Reject negative counted_qty / recount_qty in upsert_stock_physical_count_line and add CHECK constraints.

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'stock_physical_count_lines_counted_qty_check'
  ) THEN
    ALTER TABLE public.stock_physical_count_lines
      ADD CONSTRAINT stock_physical_count_lines_counted_qty_check
      CHECK (counted_qty IS NULL OR counted_qty >= 0);
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'stock_physical_count_lines_recount_qty_check'
  ) THEN
    ALTER TABLE public.stock_physical_count_lines
      ADD CONSTRAINT stock_physical_count_lines_recount_qty_check
      CHECK (recount_qty IS NULL OR recount_qty >= 0);
  END IF;
END $$;

CREATE OR REPLACE FUNCTION public.create_stock_physical_count(
  p_tenant_id bigint,
  p_location_id bigint DEFAULT NULL::bigint,
  p_notes text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_row public.stock_physical_counts%rowtype;
BEGIN
  IF NOT (
    public.user_can_manage_books_tenant(p_tenant_id)
    OR public.membership_has_module_action(p_tenant_id, 'global_stock', 'edit')
    OR public.is_superadmin()
  ) THEN
    RAISE EXCEPTION 'not authorized';
  END IF;

  IF p_location_id IS NOT NULL THEN
    IF NOT EXISTS (
      SELECT 1 FROM public.stock_locations sl
      WHERE sl.id = p_location_id
        AND sl.tenant_id = p_tenant_id
        AND sl.is_active = true
    ) THEN
      RAISE EXCEPTION 'invalid count location';
    END IF;
  END IF;

  INSERT INTO public.stock_physical_counts (
    tenant_id,
    location_id,
    status,
    notes,
    created_by_email
  ) VALUES (
    p_tenant_id,
    p_location_id,
    'draft'::public.stock_physical_count_status,
    p_notes,
    public.current_user_email()
  )
  RETURNING * INTO v_row;

  RETURN jsonb_build_object('success', true, 'count', to_jsonb(v_row));
END;
$function$;

CREATE OR REPLACE FUNCTION public.upsert_stock_physical_count_line(
  p_count_id bigint,
  p_stock_id bigint,
  p_counted_qty integer,
  p_recount_qty integer DEFAULT NULL::integer
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_count public.stock_physical_counts%rowtype;
  v_stock public.global_stocks%rowtype;
  v_line public.stock_physical_count_lines%rowtype;
BEGIN
  IF p_counted_qty IS NULL OR p_counted_qty < 0 THEN
    RAISE EXCEPTION 'counted_qty must be >= 0';
  END IF;

  IF p_recount_qty IS NOT NULL AND p_recount_qty < 0 THEN
    RAISE EXCEPTION 'recount_qty must be >= 0';
  END IF;

  SELECT * INTO v_count
  FROM public.stock_physical_counts
  WHERE id = p_count_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'count session not found';
  END IF;

  IF v_count.status NOT IN (
    'draft'::public.stock_physical_count_status,
    'counting'::public.stock_physical_count_status
  ) THEN
    RAISE EXCEPTION 'count session is not editable';
  END IF;

  IF NOT (
    public.user_can_manage_books_tenant(v_count.tenant_id)
    OR public.membership_has_module_action(v_count.tenant_id, 'global_stock', 'edit')
    OR public.is_superadmin()
  ) THEN
    RAISE EXCEPTION 'not authorized';
  END IF;

  SELECT * INTO v_stock
  FROM public.global_stocks
  WHERE id = p_stock_id
    AND tenant_id = v_count.tenant_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'stock % not found', p_stock_id;
  END IF;

  IF v_count.location_id IS NOT NULL
     AND v_stock.location_id IS DISTINCT FROM v_count.location_id THEN
    RAISE EXCEPTION 'stock % is outside count location scope', p_stock_id;
  END IF;

  INSERT INTO public.stock_physical_count_lines (
    count_id,
    global_stock_id,
    system_qty,
    counted_qty,
    recount_qty
  ) VALUES (
    p_count_id,
    p_stock_id,
    v_stock.quantity,
    p_counted_qty,
    p_recount_qty
  )
  ON CONFLICT (count_id, global_stock_id) DO UPDATE SET
    system_qty = EXCLUDED.system_qty,
    counted_qty = EXCLUDED.counted_qty,
    recount_qty = COALESCE(EXCLUDED.recount_qty, stock_physical_count_lines.recount_qty),
    updated_at = now()
  RETURNING * INTO v_line;

  UPDATE public.stock_physical_counts
  SET
    status = 'counting'::public.stock_physical_count_status,
    updated_at = now()
  WHERE id = p_count_id;

  RETURN jsonb_build_object('success', true, 'line', to_jsonb(v_line));
END;
$function$;

CREATE OR REPLACE FUNCTION public.submit_stock_physical_count(p_count_id bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_count public.stock_physical_counts%rowtype;
BEGIN
  SELECT * INTO v_count
  FROM public.stock_physical_counts
  WHERE id = p_count_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'count session not found';
  END IF;

  IF NOT (
    public.user_can_manage_books_tenant(v_count.tenant_id)
    OR public.membership_has_module_action(v_count.tenant_id, 'global_stock', 'edit')
    OR public.is_superadmin()
  ) THEN
    RAISE EXCEPTION 'not authorized';
  END IF;

  IF v_count.status NOT IN (
    'draft'::public.stock_physical_count_status,
    'counting'::public.stock_physical_count_status
  ) THEN
    RAISE EXCEPTION 'count session cannot be submitted from status %', v_count.status;
  END IF;

  UPDATE public.stock_physical_counts
  SET
    status = 'pending_approval'::public.stock_physical_count_status,
    submitted_at = now(),
    updated_at = now()
  WHERE id = p_count_id;

  RETURN jsonb_build_object('success', true, 'status', 'pending_approval');
END;
$function$;

CREATE OR REPLACE FUNCTION public.approve_stock_physical_count(p_count_id bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_count public.stock_physical_counts%rowtype;
  v_line public.stock_physical_count_lines%rowtype;
  v_stock public.global_stocks%rowtype;
  v_mov_payload jsonb;
  v_mov_id bigint;
  v_final_qty integer;
  v_variance integer;
  v_line_count integer := 0;
BEGIN
  SELECT * INTO v_count
  FROM public.stock_physical_counts
  WHERE id = p_count_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'count session not found';
  END IF;

  IF v_count.status <> 'pending_approval'::public.stock_physical_count_status THEN
    RAISE EXCEPTION 'count session must be pending_approval';
  END IF;

  IF NOT (
    public.user_can_manage_books_tenant(v_count.tenant_id)
    OR public.membership_has_module_action(v_count.tenant_id, 'global_stock', 'edit')
    OR public.is_superadmin()
  ) THEN
    RAISE EXCEPTION 'not authorized';
  END IF;

  IF v_count.movement_id IS NOT NULL THEN
    RETURN jsonb_build_object(
      'success', true,
      'status', 'posted',
      'movement_id', v_count.movement_id
    );
  END IF;

  v_mov_payload := public.create_stock_movement(
    v_count.tenant_id,
    'adjustment'::public.stock_movement_type,
    coalesce(v_count.notes, 'Cycle count approve'),
    'stock_physical_count',
    p_count_id::text
  );
  v_mov_id := (v_mov_payload->'movement'->>'id')::bigint;

  FOR v_line IN
    SELECT * FROM public.stock_physical_count_lines WHERE count_id = p_count_id
  LOOP
    v_final_qty := coalesce(v_line.recount_qty, v_line.counted_qty, v_line.system_qty);
    UPDATE public.stock_physical_count_lines
    SET approved_qty = v_final_qty, updated_at = now()
    WHERE id = v_line.id;

    v_variance := v_final_qty - v_line.system_qty;
    IF v_variance = 0 THEN
      CONTINUE;
    END IF;

    SELECT * INTO v_stock
    FROM public.global_stocks
    WHERE id = v_line.global_stock_id
      AND tenant_id = v_count.tenant_id;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'stock % not found for count line', v_line.global_stock_id;
    END IF;

    IF v_variance > 0 THEN
      PERFORM public.add_stock_movement_line(
        v_mov_id,
        v_line.global_stock_id,
        abs(v_variance),
        v_stock.location_id,
        v_stock.location_id,
        NULL,
        v_stock.availability,
        NULL,
        v_stock.grade_tag_id
      );
    ELSE
      PERFORM public.add_stock_movement_line(
        v_mov_id,
        v_line.global_stock_id,
        abs(v_variance),
        v_stock.location_id,
        v_stock.location_id,
        v_stock.availability,
        NULL,
        NULL,
        NULL
      );
    END IF;
    v_line_count := v_line_count + 1;
  END LOOP;

  IF v_line_count > 0 THEN
    PERFORM public.post_stock_movement(v_mov_id);
  ELSE
    DELETE FROM public.stock_movements WHERE id = v_mov_id;
    v_mov_id := NULL;
  END IF;

  UPDATE public.stock_physical_counts
  SET
    status = 'posted'::public.stock_physical_count_status,
    movement_id = v_mov_id,
    approved_at = now(),
    updated_at = now()
  WHERE id = p_count_id;

  RETURN jsonb_build_object(
    'success', true,
    'status', 'posted',
    'movement_id', v_mov_id,
    'variance_lines', v_line_count
  );
END;
$function$;
