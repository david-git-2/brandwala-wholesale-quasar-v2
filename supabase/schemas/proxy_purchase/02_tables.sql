-- Proxy purchase: people groups

CREATE TABLE IF NOT EXISTS "public"."pp_people_group" (
    "id" bigint NOT NULL,
    "tenant_id" bigint NOT NULL,
    "name" "text" NOT NULL,
    "type" "text" NOT NULL,
    "profile_id" bigint,
    "profit_rate" numeric DEFAULT 8 NOT NULL,
    "is_active" boolean DEFAULT true NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "deleted_at" timestamp with time zone,
    CONSTRAINT "pp_people_group_name_not_blank" CHECK (("length"(TRIM(BOTH FROM "name")) > 0)),
    CONSTRAINT "pp_people_group_profit_rate_nonneg" CHECK (("profit_rate" >= (0)::numeric)),
    CONSTRAINT "pp_people_group_type_check" CHECK (("type" = ANY (ARRAY['customer'::"text", 'supplier'::"text", 'cargo'::"text"])))
);

ALTER TABLE "public"."pp_people_group" OWNER TO "postgres";

CREATE SEQUENCE IF NOT EXISTS "public"."pp_people_group_id_seq"
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE "public"."pp_people_group_id_seq" OWNER TO "postgres";
ALTER SEQUENCE "public"."pp_people_group_id_seq" OWNED BY "public"."pp_people_group"."id";
ALTER TABLE ONLY "public"."pp_people_group" ALTER COLUMN "id" SET DEFAULT "nextval"('"public"."pp_people_group_id_seq"'::"regclass");

ALTER TABLE ONLY "public"."pp_people_group"
    ADD CONSTRAINT "pp_people_group_pkey" PRIMARY KEY ("id");

ALTER TABLE ONLY "public"."pp_people_group"
    ADD CONSTRAINT "pp_people_group_tenant_id_fkey" FOREIGN KEY ("tenant_id") REFERENCES "public"."tenants"("id") ON DELETE CASCADE;

ALTER TABLE ONLY "public"."pp_people_group"
    DROP CONSTRAINT IF EXISTS "pp_people_group_profile_fkey";
ALTER TABLE ONLY "public"."pp_people_group"
    ADD CONSTRAINT "pp_people_group_profile_fkey"
    FOREIGN KEY ("tenant_id", "profile_id") REFERENCES "public"."profiles"("tenant_id", "id");

CREATE UNIQUE INDEX IF NOT EXISTS "pp_people_group_profile_id_uidx"
    ON "public"."pp_people_group" ("profile_id")
    WHERE ("deleted_at" IS NULL AND "profile_id" IS NOT NULL);

CREATE INDEX IF NOT EXISTS "pp_people_group_tenant_type_active_idx" ON "public"."pp_people_group" USING "btree" ("tenant_id", "type") WHERE ("deleted_at" IS NULL);

CREATE TABLE IF NOT EXISTS "public"."pp_people_group_member" (
    "id" bigint NOT NULL,
    "tenant_id" bigint NOT NULL,
    "people_group_id" bigint NOT NULL,
    "name" "text" NOT NULL,
    "email" "text" NOT NULL,
    "role" "text" NOT NULL,
    "is_active" boolean DEFAULT true NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "deleted_at" timestamp with time zone,
    CONSTRAINT "pp_people_group_member_name_not_blank" CHECK (("length"(TRIM(BOTH FROM "name")) > 0)),
    CONSTRAINT "pp_people_group_member_email_not_blank" CHECK (("length"(TRIM(BOTH FROM "email")) > 0)),
    CONSTRAINT "pp_people_group_member_role_check" CHECK (("role" = ANY (ARRAY['admin'::"text", 'staff'::"text"])))
);

ALTER TABLE "public"."pp_people_group_member" OWNER TO "postgres";

CREATE SEQUENCE IF NOT EXISTS "public"."pp_people_group_member_id_seq"
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE "public"."pp_people_group_member_id_seq" OWNER TO "postgres";
ALTER SEQUENCE "public"."pp_people_group_member_id_seq" OWNED BY "public"."pp_people_group_member"."id";
ALTER TABLE ONLY "public"."pp_people_group_member" ALTER COLUMN "id" SET DEFAULT "nextval"('"public"."pp_people_group_member_id_seq"'::"regclass");

ALTER TABLE ONLY "public"."pp_people_group_member"
    ADD CONSTRAINT "pp_people_group_member_pkey" PRIMARY KEY ("id");

ALTER TABLE ONLY "public"."pp_people_group_member"
    ADD CONSTRAINT "pp_people_group_member_tenant_id_fkey" FOREIGN KEY ("tenant_id") REFERENCES "public"."tenants"("id") ON DELETE CASCADE;

ALTER TABLE ONLY "public"."pp_people_group_member"
    ADD CONSTRAINT "pp_people_group_member_people_group_id_fkey" FOREIGN KEY ("people_group_id") REFERENCES "public"."pp_people_group"("id") ON DELETE CASCADE;

CREATE UNIQUE INDEX IF NOT EXISTS "pp_people_group_member_group_email_active_uidx"
    ON "public"."pp_people_group_member" ("people_group_id", "lower"(TRIM(BOTH FROM "email")))
    WHERE ("deleted_at" IS NULL);

CREATE INDEX IF NOT EXISTS "pp_people_group_member_group_active_idx"
    ON "public"."pp_people_group_member" ("people_group_id")
    WHERE ("deleted_at" IS NULL);

CREATE OR REPLACE TRIGGER "trg_pp_people_group_updated_at"
    BEFORE UPDATE ON "public"."pp_people_group"
    FOR EACH ROW EXECUTE FUNCTION "public"."set_updated_at"();

CREATE OR REPLACE TRIGGER "trg_pp_people_group_member_updated_at"
    BEFORE UPDATE ON "public"."pp_people_group_member"
    FOR EACH ROW EXECUTE FUNCTION "public"."set_updated_at"();

-- Proxy purchase: shipments

CREATE TABLE IF NOT EXISTS "public"."pp_shipment" (
    "id" bigint NOT NULL,
    "tenant_id" bigint NOT NULL,
    "name" "text" NOT NULL,
    "shipment_code" "text" NOT NULL,
    "pp_cargo_group_id" bigint,
    "cargo_bill_id" bigint,
    "total_weight_kg" numeric(12,3),
    "status" "text" DEFAULT 'draft'::"text" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "deleted_at" timestamp with time zone,
    CONSTRAINT "pp_shipment_name_not_blank" CHECK (("length"(TRIM(BOTH FROM "name")) > 0)),
    CONSTRAINT "pp_shipment_code_not_blank" CHECK (("length"(TRIM(BOTH FROM "shipment_code")) > 0)),
    CONSTRAINT "pp_shipment_status_check" CHECK (("status" = ANY (ARRAY['draft'::"text", 'cargo_warehouse'::"text", 'in_flight'::"text", 'local_warehouse'::"text", 'cancelled'::"text"])))
);

ALTER TABLE "public"."pp_shipment" OWNER TO "postgres";

CREATE SEQUENCE IF NOT EXISTS "public"."pp_shipment_id_seq"
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE "public"."pp_shipment_id_seq" OWNER TO "postgres";
ALTER SEQUENCE "public"."pp_shipment_id_seq" OWNED BY "public"."pp_shipment"."id";
ALTER TABLE ONLY "public"."pp_shipment" ALTER COLUMN "id" SET DEFAULT "nextval"('"public"."pp_shipment_id_seq"'::"regclass");

ALTER TABLE ONLY "public"."pp_shipment"
    ADD CONSTRAINT "pp_shipment_pkey" PRIMARY KEY ("id");

ALTER TABLE ONLY "public"."pp_shipment"
    ADD CONSTRAINT "pp_shipment_tenant_id_fkey" FOREIGN KEY ("tenant_id") REFERENCES "public"."tenants"("id") ON DELETE CASCADE;

ALTER TABLE ONLY "public"."pp_shipment"
    ADD CONSTRAINT "pp_shipment_pp_cargo_group_id_fkey" FOREIGN KEY ("pp_cargo_group_id") REFERENCES "public"."pp_people_group"("id") ON DELETE SET NULL;

CREATE UNIQUE INDEX IF NOT EXISTS "pp_shipment_tenant_code_active_uidx"
    ON "public"."pp_shipment" ("tenant_id", "shipment_code")
    WHERE ("deleted_at" IS NULL);

CREATE INDEX IF NOT EXISTS "pp_shipment_tenant_active_idx"
    ON "public"."pp_shipment" ("tenant_id", "created_at" DESC)
    WHERE ("deleted_at" IS NULL);

CREATE OR REPLACE TRIGGER "trg_pp_shipment_updated_at"
    BEFORE UPDATE ON "public"."pp_shipment"
    FOR EACH ROW EXECUTE FUNCTION "public"."set_updated_at"();

-- Proxy purchase: purchase requests + order lines

CREATE TABLE IF NOT EXISTS "public"."pp_purchase_requests" (
    "id" bigint NOT NULL,
    "tenant_id" bigint NOT NULL,
    "people_group_id" bigint NOT NULL,
    "created_by_member_id" bigint,
    "status" "text" DEFAULT 'draft'::"text" NOT NULL,
    "request_number" "text",
    "bucket_instructions" "jsonb" DEFAULT '[]'::jsonb NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "deleted_at" timestamp with time zone,
    CONSTRAINT "pp_purchase_requests_status_check" CHECK (("status" = ANY (ARRAY['draft'::"text", 'requested'::"text"]))),
    CONSTRAINT "pp_purchase_requests_request_number_not_blank" CHECK (("request_number" IS NULL OR "length"(TRIM(BOTH FROM "request_number")) > 0))
);

ALTER TABLE "public"."pp_purchase_requests" OWNER TO "postgres";

CREATE SEQUENCE IF NOT EXISTS "public"."pp_purchase_requests_id_seq"
    START WITH 1 INCREMENT BY 1 NO MINVALUE NO MAXVALUE CACHE 1;

ALTER SEQUENCE "public"."pp_purchase_requests_id_seq" OWNER TO "postgres";
ALTER SEQUENCE "public"."pp_purchase_requests_id_seq" OWNED BY "public"."pp_purchase_requests"."id";
ALTER TABLE ONLY "public"."pp_purchase_requests" ALTER COLUMN "id" SET DEFAULT "nextval"('"public"."pp_purchase_requests_id_seq"'::"regclass");

ALTER TABLE ONLY "public"."pp_purchase_requests"
    ADD CONSTRAINT "pp_purchase_requests_pkey" PRIMARY KEY ("id");

ALTER TABLE ONLY "public"."pp_purchase_requests"
    ADD CONSTRAINT "pp_purchase_requests_tenant_id_fkey" FOREIGN KEY ("tenant_id") REFERENCES "public"."tenants"("id") ON DELETE CASCADE;

ALTER TABLE ONLY "public"."pp_purchase_requests"
    ADD CONSTRAINT "pp_purchase_requests_people_group_id_fkey" FOREIGN KEY ("people_group_id") REFERENCES "public"."pp_people_group"("id") ON DELETE CASCADE;

ALTER TABLE ONLY "public"."pp_purchase_requests"
    ADD CONSTRAINT "pp_purchase_requests_created_by_member_id_fkey" FOREIGN KEY ("created_by_member_id") REFERENCES "public"."pp_people_group_member"("id") ON DELETE RESTRICT;

CREATE INDEX IF NOT EXISTS "pp_purchase_requests_tenant_group_active_idx"
    ON "public"."pp_purchase_requests" ("tenant_id", "people_group_id", "created_at" DESC)
    WHERE ("deleted_at" IS NULL);

CREATE UNIQUE INDEX IF NOT EXISTS "pp_purchase_requests_tenant_number_active_uidx"
    ON "public"."pp_purchase_requests" ("tenant_id", "request_number")
    WHERE ("deleted_at" IS NULL AND "request_number" IS NOT NULL);

CREATE TABLE IF NOT EXISTS "public"."pp_order_lines" (
    "id" bigint NOT NULL,
    "tenant_id" bigint NOT NULL,
    "purchase_request_id" bigint NOT NULL,
    "pp_customer_group_id" bigint NOT NULL,
    "url" "text" NOT NULL,
    "tracking_url" "text",
    "tracking_urls" "text"[] DEFAULT '{}'::"text"[] NOT NULL,
    "needed_qty" numeric NOT NULL,
    "cart_qty" numeric DEFAULT 0 NOT NULL,
    "description" "text",
    "product_name" "text",
    "image_url" "text",
    "unit_price" numeric,
    "web_purchase_price" numeric,
    "currency_code" "text" DEFAULT 'GBP'::"text",
    "pp_supplier_group_id" bigint,
    "shipment_id" bigint,
    "is_added_to_cart" boolean DEFAULT false NOT NULL,
    "added_to_cart_at" timestamp with time zone,
    "placement_status" "text" DEFAULT 'none'::"text" NOT NULL,
    "placed_qty" numeric,
    "origin_order_number" "text",
    "payment_ref" "text",
    "in_flight_qty" numeric DEFAULT 0 NOT NULL,
    "local_warehouse_qty" numeric DEFAULT 0 NOT NULL,
    "delivered_qty" numeric DEFAULT 0 NOT NULL,
    "local_lost_qty" numeric DEFAULT 0 NOT NULL,
    "local_damaged_qty" numeric DEFAULT 0 NOT NULL,
    "bill_id" bigint,
    "ar_bill_id" bigint,
    "status" "text" DEFAULT 'draft'::"text" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "deleted_at" timestamp with time zone,
    CONSTRAINT "pp_order_lines_url_not_blank" CHECK (("length"(TRIM(BOTH FROM "url")) > 0)),
    CONSTRAINT "pp_order_lines_needed_qty_positive" CHECK (("needed_qty" > (0)::numeric)),
    CONSTRAINT "pp_order_lines_status_check" CHECK (("status" = ANY (ARRAY['draft'::"text", 'requested'::"text", 'processing'::"text", 'done'::"text", 'cancelled'::"text"]))),
    CONSTRAINT "pp_order_lines_placement_status_check" CHECK (("placement_status" = ANY (ARRAY['none'::"text", 'draft'::"text", 'requested'::"text", 'processing'::"text", 'cancelled'::"text", 'added_to_cart'::"text", 'order_placed'::"text", 'cargo_warehouse'::"text", 'in_flight'::"text", 'local_warehouse'::"text", 'delivered'::"text", 'lost'::"text"]))),
    CONSTRAINT "pp_order_lines_web_purchase_price_nonneg" CHECK (("web_purchase_price" IS NULL OR "web_purchase_price" >= (0)::numeric))
);

ALTER TABLE "public"."pp_order_lines" OWNER TO "postgres";

CREATE SEQUENCE IF NOT EXISTS "public"."pp_order_lines_id_seq"
    START WITH 1 INCREMENT BY 1 NO MINVALUE NO MAXVALUE CACHE 1;

ALTER SEQUENCE "public"."pp_order_lines_id_seq" OWNER TO "postgres";
ALTER SEQUENCE "public"."pp_order_lines_id_seq" OWNED BY "public"."pp_order_lines"."id";
ALTER TABLE ONLY "public"."pp_order_lines" ALTER COLUMN "id" SET DEFAULT "nextval"('"public"."pp_order_lines_id_seq"'::"regclass");

ALTER TABLE ONLY "public"."pp_order_lines"
    ADD CONSTRAINT "pp_order_lines_pkey" PRIMARY KEY ("id");

ALTER TABLE ONLY "public"."pp_order_lines"
    ADD CONSTRAINT "pp_order_lines_tenant_id_fkey" FOREIGN KEY ("tenant_id") REFERENCES "public"."tenants"("id") ON DELETE CASCADE;

ALTER TABLE ONLY "public"."pp_order_lines"
    ADD CONSTRAINT "pp_order_lines_purchase_request_id_fkey" FOREIGN KEY ("purchase_request_id") REFERENCES "public"."pp_purchase_requests"("id") ON DELETE CASCADE;

ALTER TABLE ONLY "public"."pp_order_lines"
    ADD CONSTRAINT "pp_order_lines_pp_customer_group_id_fkey" FOREIGN KEY ("pp_customer_group_id") REFERENCES "public"."pp_people_group"("id") ON DELETE RESTRICT;

ALTER TABLE ONLY "public"."pp_order_lines"
    ADD CONSTRAINT "pp_order_lines_pp_supplier_group_id_fkey" FOREIGN KEY ("pp_supplier_group_id") REFERENCES "public"."pp_people_group"("id") ON DELETE SET NULL;

ALTER TABLE ONLY "public"."pp_order_lines"
    ADD CONSTRAINT "pp_order_lines_shipment_id_fkey" FOREIGN KEY ("shipment_id") REFERENCES "public"."pp_shipment"("id") ON DELETE SET NULL;

ALTER TABLE ONLY "public"."pp_order_lines"
    ADD CONSTRAINT "pp_order_lines_currency_code_fkey" FOREIGN KEY ("currency_code") REFERENCES "public"."global_currencies"("code") ON DELETE RESTRICT;

CREATE INDEX IF NOT EXISTS "pp_order_lines_request_active_idx"
    ON "public"."pp_order_lines" ("purchase_request_id", "created_at" ASC)
    WHERE ("deleted_at" IS NULL);

CREATE INDEX IF NOT EXISTS "pp_order_lines_customer_group_active_idx"
    ON "public"."pp_order_lines" ("pp_customer_group_id", "created_at" DESC)
    WHERE ("deleted_at" IS NULL);

CREATE INDEX IF NOT EXISTS "pp_order_lines_bill_id_active_idx"
    ON "public"."pp_order_lines" ("bill_id")
    WHERE ("deleted_at" IS NULL AND "bill_id" IS NOT NULL);

CREATE INDEX IF NOT EXISTS "pp_order_lines_ar_bill_id_active_idx"
    ON "public"."pp_order_lines" ("ar_bill_id")
    WHERE ("deleted_at" IS NULL AND "ar_bill_id" IS NOT NULL);

CREATE OR REPLACE TRIGGER "trg_pp_purchase_requests_updated_at"
    BEFORE UPDATE ON "public"."pp_purchase_requests"
    FOR EACH ROW EXECUTE FUNCTION "public"."set_updated_at"();

CREATE OR REPLACE TRIGGER "trg_pp_order_lines_updated_at"
    BEFORE UPDATE ON "public"."pp_order_lines"
    FOR EACH ROW EXECUTE FUNCTION "public"."set_updated_at"();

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

CREATE OR REPLACE TRIGGER "trg_pp_stores_updated_at"
    BEFORE UPDATE ON "public"."pp_stores"
    FOR EACH ROW EXECUTE FUNCTION "public"."set_updated_at"();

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

ALTER FUNCTION "public"."_pp_order_lines_touch_store_trg"() OWNER TO "postgres";

CREATE OR REPLACE TRIGGER "trg_pp_order_lines_touch_store"
    AFTER INSERT OR UPDATE OF "url" ON "public"."pp_order_lines"
    FOR EACH ROW EXECUTE FUNCTION "public"."_pp_order_lines_touch_store_trg"();

-- Proxy purchase: shipment line allocations (split qty across shipments)

CREATE TABLE IF NOT EXISTS "public"."pp_shipment_line" (
    "id" bigint NOT NULL,
    "tenant_id" bigint NOT NULL,
    "shipment_id" bigint NOT NULL,
    "order_line_id" bigint NOT NULL,
    "qty" numeric NOT NULL,
    "cargo_received_qty" numeric DEFAULT 0 NOT NULL,
    "local_received_qty" numeric DEFAULT 0 NOT NULL,
    "local_damaged_qty" numeric DEFAULT 0 NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "deleted_at" timestamp with time zone,
    CONSTRAINT "pp_shipment_line_qty_positive" CHECK (("qty" > (0)::numeric)),
    CONSTRAINT "pp_shipment_line_cargo_received_qty_nonneg" CHECK (("cargo_received_qty" >= (0)::numeric)),
    CONSTRAINT "pp_shipment_line_local_received_qty_nonneg" CHECK (("local_received_qty" >= (0)::numeric)),
    CONSTRAINT "pp_shipment_line_local_damaged_qty_nonneg" CHECK (("local_damaged_qty" >= (0)::numeric)),
    CONSTRAINT "pp_shipment_line_receive_ladder" CHECK (
      ("local_received_qty" + "local_damaged_qty" <= "cargo_received_qty")
      AND ("cargo_received_qty" <= "qty")
    )
);

ALTER TABLE "public"."pp_shipment_line" OWNER TO "postgres";

CREATE SEQUENCE IF NOT EXISTS "public"."pp_shipment_line_id_seq"
    START WITH 1 INCREMENT BY 1 NO MINVALUE NO MAXVALUE CACHE 1;

ALTER SEQUENCE "public"."pp_shipment_line_id_seq" OWNER TO "postgres";
ALTER SEQUENCE "public"."pp_shipment_line_id_seq" OWNED BY "public"."pp_shipment_line"."id";
ALTER TABLE ONLY "public"."pp_shipment_line" ALTER COLUMN "id" SET DEFAULT "nextval"('"public"."pp_shipment_line_id_seq"'::"regclass");

ALTER TABLE ONLY "public"."pp_shipment_line"
    ADD CONSTRAINT "pp_shipment_line_pkey" PRIMARY KEY ("id");

ALTER TABLE ONLY "public"."pp_shipment_line"
    ADD CONSTRAINT "pp_shipment_line_tenant_id_fkey" FOREIGN KEY ("tenant_id") REFERENCES "public"."tenants"("id") ON DELETE CASCADE;

ALTER TABLE ONLY "public"."pp_shipment_line"
    ADD CONSTRAINT "pp_shipment_line_shipment_id_fkey" FOREIGN KEY ("shipment_id") REFERENCES "public"."pp_shipment"("id") ON DELETE CASCADE;

ALTER TABLE ONLY "public"."pp_shipment_line"
    ADD CONSTRAINT "pp_shipment_line_order_line_id_fkey" FOREIGN KEY ("order_line_id") REFERENCES "public"."pp_order_lines"("id") ON DELETE CASCADE;

CREATE UNIQUE INDEX IF NOT EXISTS "pp_shipment_line_shipment_line_active_uidx"
    ON "public"."pp_shipment_line" ("shipment_id", "order_line_id")
    WHERE ("deleted_at" IS NULL);

CREATE INDEX IF NOT EXISTS "pp_shipment_line_order_line_active_idx"
    ON "public"."pp_shipment_line" ("order_line_id")
    WHERE ("deleted_at" IS NULL);

CREATE OR REPLACE TRIGGER "trg_pp_shipment_line_updated_at"
    BEFORE UPDATE ON "public"."pp_shipment_line"
    FOR EACH ROW EXECUTE FUNCTION "public"."set_updated_at"();

-- Proxy purchase: billing & profit report snapshots

CREATE TABLE IF NOT EXISTS "public"."pp_report_snapshot_meta" (
    "tenant_id" bigint NOT NULL,
    "kpis" jsonb DEFAULT '{}'::jsonb NOT NULL,
    "refreshed_at" timestamp with time zone,
    "refreshed_by" uuid,
    "is_stale" boolean DEFAULT true NOT NULL,
    CONSTRAINT "pp_report_snapshot_meta_pkey" PRIMARY KEY ("tenant_id"),
    CONSTRAINT "pp_report_snapshot_meta_tenant_id_fkey" FOREIGN KEY ("tenant_id") REFERENCES "public"."tenants"("id") ON DELETE CASCADE
);

ALTER TABLE "public"."pp_report_snapshot_meta" OWNER TO "postgres";

CREATE TABLE IF NOT EXISTS "public"."pp_report_customer_snapshot" (
    "tenant_id" bigint NOT NULL,
    "pp_customer_group_id" bigint NOT NULL,
    "customer_name" text NOT NULL,
    "items_count" integer DEFAULT 0 NOT NULL,
    "items_source_cost" numeric(18,4) DEFAULT 0 NOT NULL,
    "items_billed_source" numeric(18,4) DEFAULT 0 NOT NULL,
    "items_billed_bdt" numeric(18,4) DEFAULT 0 NOT NULL,
    "store_charges_billed_source" numeric(18,4) DEFAULT 0 NOT NULL,
    "store_charges_billed_bdt" numeric(18,4) DEFAULT 0 NOT NULL,
    "cargo_billed_bdt" numeric(18,4) DEFAULT 0 NOT NULL,
    "total_billed_bdt" numeric(18,4) DEFAULT 0 NOT NULL,
    "paid_bdt" numeric(18,4) DEFAULT 0 NOT NULL,
    "due_bdt" numeric(18,4) DEFAULT 0 NOT NULL,
    "unbilled_store_charges_remaining" numeric(18,4) DEFAULT 0 NOT NULL,
    "bills_json" jsonb DEFAULT '[]'::jsonb NOT NULL,
    "bundles_json" jsonb DEFAULT '[]'::jsonb NOT NULL,
    "ap_breakdown_json" jsonb DEFAULT '[]'::jsonb NOT NULL,
    "refreshed_at" timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT "pp_report_customer_snapshot_pkey" PRIMARY KEY ("tenant_id", "pp_customer_group_id"),
    CONSTRAINT "pp_report_customer_snapshot_tenant_id_fkey" FOREIGN KEY ("tenant_id") REFERENCES "public"."tenants"("id") ON DELETE CASCADE,
    CONSTRAINT "pp_report_customer_snapshot_customer_fkey" FOREIGN KEY ("pp_customer_group_id") REFERENCES "public"."pp_people_group"("id") ON DELETE CASCADE
);

ALTER TABLE "public"."pp_report_customer_snapshot" OWNER TO "postgres";

CREATE TABLE IF NOT EXISTS "public"."pp_report_ap_bill_snapshot" (
    "tenant_id" bigint NOT NULL,
    "ap_bill_id" bigint NOT NULL,
    "pp_supplier_group_id" bigint,
    "supplier_name" text,
    "invoice_no" text,
    "store_host" text,
    "currency_code" text DEFAULT 'BDT' NOT NULL,
    "status" text NOT NULL,
    "invoice_date" date,
    "items_paid" numeric(18,4) DEFAULT 0 NOT NULL,
    "shipping_paid" numeric(18,4) DEFAULT 0 NOT NULL,
    "tax_paid" numeric(18,4) DEFAULT 0 NOT NULL,
    "other_paid" numeric(18,4) DEFAULT 0 NOT NULL,
    "total_extras_paid" numeric(18,4) DEFAULT 0 NOT NULL,
    "total_amount" numeric(18,4) DEFAULT 0 NOT NULL,
    "paid_amount" numeric(18,4) DEFAULT 0 NOT NULL,
    "due_amount" numeric(18,4) DEFAULT 0 NOT NULL,
    "lines_json" jsonb DEFAULT '[]'::jsonb NOT NULL,
    "total_extras_collected_ar" numeric(18,4) DEFAULT 0 NOT NULL,
    "net_extras_profit" numeric(18,4) DEFAULT 0 NOT NULL,
    "customer_status_json" jsonb DEFAULT '[]'::jsonb NOT NULL,
    "refreshed_at" timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT "pp_report_ap_bill_snapshot_pkey" PRIMARY KEY ("tenant_id", "ap_bill_id"),
    CONSTRAINT "pp_report_ap_bill_snapshot_tenant_id_fkey" FOREIGN KEY ("tenant_id") REFERENCES "public"."tenants"("id") ON DELETE CASCADE
);

ALTER TABLE "public"."pp_report_ap_bill_snapshot" OWNER TO "postgres";

CREATE INDEX IF NOT EXISTS "pp_report_ap_bill_snapshot_supplier_idx"
    ON "public"."pp_report_ap_bill_snapshot" ("tenant_id", "pp_supplier_group_id");

-- Child physical boxes under a bill bundle (BND); contents = billed AR order lines only.
DROP TRIGGER IF EXISTS "trg_bill_bundle_shipment_lines_qty" ON "public"."bill_bundle_shipment_lines";
DROP TABLE IF EXISTS "public"."bill_bundle_shipment_lines";

CREATE TABLE IF NOT EXISTS "public"."pp_bundle_boxes" (
    "id" bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    "tenant_id" bigint NOT NULL REFERENCES "public"."tenants"("id") ON DELETE CASCADE,
    "bundle_id" bigint NOT NULL,
    "box_no" integer NOT NULL,
    "weight_kg" numeric(12, 3),
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "deleted_at" timestamp with time zone,
    CONSTRAINT "pp_bundle_boxes_weight_nonneg" CHECK (("weight_kg" IS NULL OR "weight_kg" >= (0)::numeric)),
    CONSTRAINT "pp_bundle_boxes_box_no_positive" CHECK (("box_no" > 0)),
    CONSTRAINT "pp_bundle_boxes_bundle_fkey"
        FOREIGN KEY ("tenant_id", "bundle_id")
        REFERENCES "money_kernel"."bill_bundles"("tenant_id", "id") ON DELETE CASCADE
);

ALTER TABLE "public"."pp_bundle_boxes" OWNER TO "postgres";

CREATE UNIQUE INDEX IF NOT EXISTS "pp_bundle_boxes_uidx"
    ON "public"."pp_bundle_boxes" ("tenant_id", "bundle_id", "box_no")
    WHERE ("deleted_at" IS NULL);

CREATE INDEX IF NOT EXISTS "pp_bundle_boxes_bundle_idx"
    ON "public"."pp_bundle_boxes" ("tenant_id", "bundle_id")
    WHERE ("deleted_at" IS NULL);

CREATE OR REPLACE TRIGGER "trg_pp_bundle_boxes_updated_at"
    BEFORE UPDATE ON "public"."pp_bundle_boxes"
    FOR EACH ROW EXECUTE FUNCTION "public"."set_updated_at"();

ALTER TABLE "public"."pp_bundle_boxes" ENABLE ROW LEVEL SECURITY;

CREATE POLICY "pp_bundle_boxes_select" ON "public"."pp_bundle_boxes"
    FOR SELECT TO "authenticated"
    USING ("public"."has_active_tenant_membership"("tenant_id"));

CREATE TABLE IF NOT EXISTS "public"."pp_bundle_box_lines" (
    "id" bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    "tenant_id" bigint NOT NULL REFERENCES "public"."tenants"("id") ON DELETE CASCADE,
    "box_id" bigint NOT NULL REFERENCES "public"."pp_bundle_boxes"("id") ON DELETE CASCADE,
    "order_line_id" bigint NOT NULL REFERENCES "public"."pp_order_lines"("id") ON DELETE CASCADE,
    "packed_qty" numeric NOT NULL,
    "delivered_qty" numeric DEFAULT 0 NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "deleted_at" timestamp with time zone,
    CONSTRAINT "pp_bundle_box_lines_packed_qty_positive" CHECK (("packed_qty" > (0)::numeric)),
    CONSTRAINT "pp_bundle_box_lines_delivered_qty_bounds" CHECK (
        ("delivered_qty" >= (0)::numeric) AND ("delivered_qty" <= "packed_qty")
    )
);

ALTER TABLE "public"."pp_bundle_box_lines" OWNER TO "postgres";

CREATE UNIQUE INDEX IF NOT EXISTS "pp_bundle_box_lines_uidx"
    ON "public"."pp_bundle_box_lines" ("tenant_id", "box_id", "order_line_id")
    WHERE ("deleted_at" IS NULL);

CREATE INDEX IF NOT EXISTS "pp_bundle_box_lines_order_line_idx"
    ON "public"."pp_bundle_box_lines" ("tenant_id", "order_line_id")
    WHERE ("deleted_at" IS NULL);

CREATE OR REPLACE TRIGGER "trg_pp_bundle_box_lines_updated_at"
    BEFORE UPDATE ON "public"."pp_bundle_box_lines"
    FOR EACH ROW EXECUTE FUNCTION "public"."set_updated_at"();

ALTER TABLE "public"."pp_bundle_box_lines" ENABLE ROW LEVEL SECURITY;

CREATE POLICY "pp_bundle_box_lines_select" ON "public"."pp_bundle_box_lines"
    FOR SELECT TO "authenticated"
    USING ("public"."has_active_tenant_membership"("tenant_id"));

GRANT ALL ON TABLE "public"."pp_bundle_boxes" TO "anon", "authenticated", "service_role";
GRANT ALL ON TABLE "public"."pp_bundle_box_lines" TO "anon", "authenticated", "service_role";

CREATE TABLE IF NOT EXISTS "public"."pp_report_shipment_snapshot" (
    "tenant_id" bigint NOT NULL,
    "shipment_id" bigint NOT NULL,
    "shipment_code" text NOT NULL,
    "shipment_name" text NOT NULL,
    "status" text NOT NULL,
    "cargo_partner_name" text,
    "source_currency" text DEFAULT 'GBP' NOT NULL,
    "settlement_fx_rate" numeric(18,6) DEFAULT 164 NOT NULL,
    "actual_weight_kg" numeric(12,3) DEFAULT 0 NOT NULL,
    "boxed_weight_kg" numeric(12,3) DEFAULT 0 NOT NULL,
    "billed_weight_kg" numeric(12,3) DEFAULT 0 NOT NULL,
    "total_units" numeric DEFAULT 0 NOT NULL,
    "local_received_units" numeric DEFAULT 0 NOT NULL,
    "billed_units" numeric DEFAULT 0 NOT NULL,
    "unbilled_units" numeric DEFAULT 0 NOT NULL,
    "loss_units" numeric DEFAULT 0 NOT NULL,
    "ar_items_bdt" numeric(18,4) DEFAULT 0 NOT NULL,
    "ar_extras_bdt" numeric(18,4) DEFAULT 0 NOT NULL,
    "ar_cargo_bdt" numeric(18,4) DEFAULT 0 NOT NULL,
    "total_revenue_bdt" numeric(18,4) DEFAULT 0 NOT NULL,
    "collected_bdt" numeric(18,4) DEFAULT 0 NOT NULL,
    "ap_items_bdt" numeric(18,4) DEFAULT 0 NOT NULL,
    "ap_extras_bdt" numeric(18,4) DEFAULT 0 NOT NULL,
    "ap_cargo_bdt" numeric(18,4) DEFAULT 0 NOT NULL,
    "total_cost_bdt" numeric(18,4) DEFAULT 0 NOT NULL,
    "loss_damage_cost_bdt" numeric(18,4) DEFAULT 0 NOT NULL,
    "net_profit_bdt" numeric(18,4) DEFAULT 0 NOT NULL,
    "margin_pct" numeric(10,4) DEFAULT 0 NOT NULL,
    "unbilled_potential_bdt" numeric(18,4) DEFAULT 0 NOT NULL,
    "lines_json" jsonb DEFAULT '[]'::jsonb NOT NULL,
    "bills_json" jsonb DEFAULT '[]'::jsonb NOT NULL,
    "is_stale" boolean DEFAULT true NOT NULL,
    "refreshed_at" timestamp with time zone,
    "refreshed_by" uuid,
    CONSTRAINT "pp_report_shipment_snapshot_pkey" PRIMARY KEY ("tenant_id", "shipment_id"),
    CONSTRAINT "pp_report_shipment_snapshot_tenant_fkey" FOREIGN KEY ("tenant_id") REFERENCES "public"."tenants"("id") ON DELETE CASCADE,
    CONSTRAINT "pp_report_shipment_snapshot_shipment_fkey" FOREIGN KEY ("shipment_id") REFERENCES "public"."pp_shipment"("id") ON DELETE CASCADE
);

ALTER TABLE "public"."pp_report_shipment_snapshot" OWNER TO "postgres";
ALTER TABLE "public"."pp_report_shipment_snapshot" ENABLE ROW LEVEL SECURITY;

CREATE POLICY "pp_report_shipment_snapshot_select" ON "public"."pp_report_shipment_snapshot"
    FOR SELECT TO "authenticated"
    USING ("public"."has_active_tenant_membership"("tenant_id"));

GRANT ALL ON TABLE "public"."pp_report_shipment_snapshot" TO "anon", "authenticated", "service_role";
