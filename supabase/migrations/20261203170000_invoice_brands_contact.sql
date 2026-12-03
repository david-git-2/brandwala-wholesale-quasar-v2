-- invoice_brands: optional contact fields for bill brand management (letterhead)
ALTER TABLE public.invoice_brands
  ADD COLUMN IF NOT EXISTS branch text,
  ADD COLUMN IF NOT EXISTS store text,
  ADD COLUMN IF NOT EXISTS phone text,
  ADD COLUMN IF NOT EXISTS whatsapp text,
  ADD COLUMN IF NOT EXISTS email text;