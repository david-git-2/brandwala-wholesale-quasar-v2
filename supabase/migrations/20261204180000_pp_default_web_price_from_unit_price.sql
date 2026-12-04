-- Default web_purchase_price to unit_price (customer price) when a new
-- order line or purchase batch is inserted without an explicit web_purchase_price.

CREATE OR REPLACE FUNCTION "public"."_pp_default_order_line_web_price"() RETURNS trigger
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
BEGIN
  IF NEW.web_purchase_price IS NULL AND NEW.unit_price IS NOT NULL THEN
    NEW.web_purchase_price := NEW.unit_price;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS "trg_pp_order_lines_default_web_price" ON "public"."pp_order_lines";
CREATE TRIGGER "trg_pp_order_lines_default_web_price"
  BEFORE INSERT ON "public"."pp_order_lines"
  FOR EACH ROW EXECUTE FUNCTION "public"."_pp_default_order_line_web_price"();

CREATE OR REPLACE FUNCTION "public"."_pp_default_batch_web_price"() RETURNS trigger
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
BEGIN
  IF NEW.web_purchase_price IS NULL AND NEW.order_line_id IS NOT NULL THEN
    SELECT COALESCE(l.web_purchase_price, l.unit_price)
    INTO NEW.web_purchase_price
    FROM public.pp_order_lines l
    WHERE l.id = NEW.order_line_id
      AND l.tenant_id = NEW.tenant_id;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS "trg_pp_purchase_batches_default_web_price" ON "public"."pp_purchase_batches";
CREATE TRIGGER "trg_pp_purchase_batches_default_web_price"
  BEFORE INSERT ON "public"."pp_purchase_batches"
  FOR EACH ROW EXECUTE FUNCTION "public"."_pp_default_batch_web_price"();
