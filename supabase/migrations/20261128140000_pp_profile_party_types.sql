-- Proxy purchase profile party enum labels (must commit before use in functions).

ALTER TYPE public.profile_party_type ADD VALUE IF NOT EXISTS 'pp_customer';
ALTER TYPE public.profile_party_type ADD VALUE IF NOT EXISTS 'pp_supplier';