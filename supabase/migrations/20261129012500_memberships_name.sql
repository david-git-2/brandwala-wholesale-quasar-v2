-- Add optional display name to public.memberships
ALTER TABLE "public"."memberships"
  ADD COLUMN IF NOT EXISTS "name" "text";
