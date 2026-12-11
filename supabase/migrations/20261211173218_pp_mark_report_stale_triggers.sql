CREATE OR REPLACE FUNCTION "public"."_pp_trg_mark_report_stale"()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET "search_path" TO 'public', 'pg_temp'
AS $$
DECLARE
  v_tenant_id bigint;
BEGIN
  v_tenant_id := COALESCE(NEW.tenant_id, OLD.tenant_id);
  IF v_tenant_id IS NOT NULL THEN
    PERFORM public._pp_mark_report_snapshot_stale(v_tenant_id);
  END IF;
  RETURN COALESCE(NEW, OLD);
END;
$$;

ALTER FUNCTION "public"."_pp_trg_mark_report_stale"() OWNER TO "postgres";

DROP TRIGGER IF EXISTS "trg_pp_order_lines_mark_report_stale" ON "public"."pp_order_lines";
CREATE TRIGGER "trg_pp_order_lines_mark_report_stale"
  AFTER INSERT OR UPDATE OR DELETE ON "public"."pp_order_lines"
  FOR EACH ROW
  EXECUTE FUNCTION "public"."_pp_trg_mark_report_stale"();

DROP TRIGGER IF EXISTS "trg_pp_shipment_line_mark_report_stale" ON "public"."pp_shipment_line";
CREATE TRIGGER "trg_pp_shipment_line_mark_report_stale"
  AFTER INSERT OR UPDATE OR DELETE ON "public"."pp_shipment_line"
  FOR EACH ROW
  EXECUTE FUNCTION "public"."_pp_trg_mark_report_stale"();

DROP TRIGGER IF EXISTS "trg_pp_shipment_mark_report_stale" ON "public"."pp_shipment";
CREATE TRIGGER "trg_pp_shipment_mark_report_stale"
  AFTER INSERT OR UPDATE OR DELETE ON "public"."pp_shipment"
  FOR EACH ROW
  EXECUTE FUNCTION "public"."_pp_trg_mark_report_stale"();

DROP TRIGGER IF EXISTS "trg_pp_people_group_mark_report_stale" ON "public"."pp_people_group";
CREATE TRIGGER "trg_pp_people_group_mark_report_stale"
  AFTER INSERT OR UPDATE OR DELETE ON "public"."pp_people_group"
  FOR EACH ROW
  EXECUTE FUNCTION "public"."_pp_trg_mark_report_stale"();
