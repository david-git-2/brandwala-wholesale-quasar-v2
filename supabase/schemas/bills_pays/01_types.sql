-- bills_pays: enum types for bills, pays, profiles.

CREATE TYPE "public"."collection_source_type" AS ENUM (
    'billing_profile',
    'profile',
    'recipient'
);

ALTER TYPE "public"."collection_source_type" OWNER TO "postgres";

CREATE TYPE "public"."global_fulfillment_status" AS ENUM (
    'pending',
    'packed',
    'shipped',
    'delivered'
);

ALTER TYPE "public"."global_fulfillment_status" OWNER TO "postgres";

CREATE TYPE "public"."global_invoice_status" AS ENUM (
    'draft',
    'proforma_generated',
    'issued',
    'voided'
);

ALTER TYPE "public"."global_invoice_status" OWNER TO "postgres";

CREATE TYPE "public"."bill_document_kind" AS ENUM (
    'standard',
    'credit_note',
    'debit_note'
);

ALTER TYPE "public"."bill_document_kind" OWNER TO "postgres";

CREATE TYPE "public"."bill_settlement_kind" AS ENUM (
    'take',
    'condition'
);

ALTER TYPE "public"."bill_settlement_kind" OWNER TO "postgres";

CREATE TYPE "public"."global_invoice_type" AS ENUM (
    'wholesale',
    'retail',
    'dropship',
    'ap'
);

ALTER TYPE "public"."global_invoice_type" OWNER TO "postgres";

CREATE TYPE "public"."global_source_module" AS ENUM (
    'wholesale',
    'retail',
    'commerce'
);

ALTER TYPE "public"."global_source_module" OWNER TO "postgres";

CREATE TYPE "public"."invoice_charge_type" AS ENUM (
    'cod',
    'packing',
    'print',
    'delivery',
    'other'
);

ALTER TYPE "public"."invoice_charge_type" OWNER TO "postgres";

CREATE TYPE "public"."profile_party_type" AS ENUM (
    'tenant',
    'customer',
    'company',
    'vendor',
    'cargo',
    'courier',
    'investor',
    'pp_customer',
    'pp_supplier',
    'pp_cargo'
);

ALTER TYPE "public"."profile_party_type" OWNER TO "postgres";

CREATE TYPE "public"."retail_billing_mode" AS ENUM (
    'account',
    'direct'
);

ALTER TYPE "public"."retail_billing_mode" OWNER TO "postgres";

CREATE TYPE "public"."bill_brand_term_kind" AS ENUM (
    'warranty',
    'returns',
    'repair',
    'payment',
    'delivery',
    'other'
);

ALTER TYPE "public"."bill_brand_term_kind" OWNER TO "postgres";
