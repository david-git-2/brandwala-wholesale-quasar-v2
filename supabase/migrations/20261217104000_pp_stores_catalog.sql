CREATE TABLE IF NOT EXISTS "public"."pp_stores" (
    "id" bigint NOT NULL,
    "tenant_id" bigint NOT NULL,
    "store_code" "text" NOT NULL,
    "customer_group_ids" bigint[] DEFAULT '{}'::bigint[] NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "pp_stores_store_code_not_blank" CHECK (("length"(TRIM(BOTH FROM "store_code")) > 0))
);

ALTER TABLE "public"."pp_stores" OWNER TO "postgres";

CREATE SEQUENCE IF NOT EXISTS "public"."pp_stores_id_seq"
    START WITH 1 INCREMENT BY 1 NO MINVALUE NO MAXVALUE CACHE 1;

ALTER SEQUENCE "public"."pp_stores_id_seq" OWNER TO "postgres";
ALTER SEQUENCE "public"."pp_stores_id_seq" OWNED BY "public"."pp_stores"."id";
ALTER TABLE ONLY "public"."pp_stores" ALTER COLUMN "id" SET DEFAULT "nextval"('"public"."pp_stores_id_seq"'::"regclass");

ALTER TABLE ONLY "public"."pp_stores"
    ADD CONSTRAINT "pp_stores_pkey" PRIMARY KEY ("id");

ALTER TABLE ONLY "public"."pp_stores"
    ADD CONSTRAINT "pp_stores_tenant_id_fkey" FOREIGN KEY ("tenant_id") REFERENCES "public"."tenants"("id") ON DELETE CASCADE;

CREATE UNIQUE INDEX IF NOT EXISTS "pp_stores_tenant_code_uidx"
    ON "public"."pp_stores" ("tenant_id", "store_code");

CREATE INDEX IF NOT EXISTS "pp_stores_tenant_customer_groups_idx"
    ON "public"."pp_stores" USING "gin" ("customer_group_ids");

CREATE OR REPLACE FUNCTION "public"."_pp_touch_store"(
    "p_tenant_id" bigint,
    "p_url" "text",
    "p_customer_group_id" bigint
) RETURNS "void"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_code text := public._pp_order_line_url_host(p_url);
BEGIN
  IF length(v_code) = 0 OR p_customer_group_id IS NULL THEN
    RETURN;
  END IF;

  INSERT INTO public.pp_stores (tenant_id, store_code, customer_group_ids)
  VALUES (p_tenant_id, v_code, ARRAY[p_customer_group_id])
  ON CONFLICT ("tenant_id", "store_code") DO UPDATE
  SET
    customer_group_ids = CASE
      WHEN p_customer_group_id = ANY(pp_stores.customer_group_ids) THEN pp_stores.customer_group_ids
      ELSE pp_stores.customer_group_ids || p_customer_group_id
    END,
    updated_at = now();
END;
$$;

CREATE OR REPLACE FUNCTION "public"."list_pp_stores"(
    "p_tenant_id" bigint,
    "p_customer_group_id" bigint DEFAULT NULL::bigint
) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    STABLE
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  RETURN (
    SELECT COALESCE(
      jsonb_agg(
        jsonb_build_object(
          'store_code', s.store_code
        )
        ORDER BY s.store_code
      ),
      '[]'::jsonb
    )
    FROM public.pp_stores s
    WHERE s.tenant_id = p_tenant_id
      AND (
        p_customer_group_id IS NULL
        OR p_customer_group_id = ANY (s.customer_group_ids)
      )
  );
END;
$$;

CREATE OR REPLACE FUNCTION "public"."_pp_order_lines_touch_store_trg"() RETURNS "trigger"
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
BEGIN
  IF TG_OP = 'INSERT' OR (TG_OP = 'UPDATE' AND NEW.url IS DISTINCT FROM OLD.url) THEN
    PERFORM public._pp_touch_store(NEW.tenant_id, NEW.url, NEW.pp_customer_group_id);
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS "trg_pp_order_lines_touch_store" ON "public"."pp_order_lines";
CREATE TRIGGER "trg_pp_order_lines_touch_store"
    AFTER INSERT OR UPDATE OF "url" ON "public"."pp_order_lines"
    FOR EACH ROW EXECUTE FUNCTION "public"."_pp_order_lines_touch_store_trg"();

CREATE OR REPLACE TRIGGER "trg_pp_stores_updated_at"
    BEFORE UPDATE ON "public"."pp_stores"
    FOR EACH ROW EXECUTE FUNCTION "public"."set_updated_at"();

ALTER TABLE "public"."pp_stores" ENABLE ROW LEVEL SECURITY;

CREATE POLICY "pp_stores_select" ON "public"."pp_stores"
    FOR SELECT TO "authenticated"
    USING ("public"."has_active_tenant_membership"("tenant_id"));

GRANT SELECT ON TABLE "public"."pp_stores" TO "anon";
GRANT SELECT ON TABLE "public"."pp_stores" TO "authenticated";
GRANT SELECT ON TABLE "public"."pp_stores" TO "service_role";

GRANT ALL ON SEQUENCE "public"."pp_stores_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."pp_stores_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."pp_stores_id_seq" TO "service_role";

GRANT ALL ON FUNCTION "public"."list_pp_stores"(bigint, bigint) TO "anon";
GRANT ALL ON FUNCTION "public"."list_pp_stores"(bigint, bigint) TO "authenticated";
GRANT ALL ON FUNCTION "public"."list_pp_stores"(bigint, bigint) TO "service_role";