-- Default order line currency_code to GBP
ALTER TABLE "public"."pp_order_lines"
  ALTER COLUMN "currency_code" SET DEFAULT 'GBP'::"text";
