-- Proxy purchase: cargo people, shipment cargo FK, split shipment lines, cargo bill kind

ALTER TYPE public.profile_party_type ADD VALUE IF NOT EXISTS 'pp_cargo';

ALTER TABLE public.pp_people_group DROP CONSTRAINT IF EXISTS pp_people_group_type_check;
ALTER TABLE public.pp_people_group
  ADD CONSTRAINT pp_people_group_type_check
  CHECK (type = ANY (ARRAY['customer'::text, 'supplier'::text, 'cargo'::text]));

ALTER TABLE public.pp_shipment
  ADD COLUMN IF NOT EXISTS pp_cargo_group_id bigint,
  ADD COLUMN IF NOT EXISTS cargo_bill_id bigint;

ALTER TABLE public.pp_shipment DROP CONSTRAINT IF EXISTS pp_shipment_pp_cargo_group_id_fkey;
ALTER TABLE public.pp_shipment
  ADD CONSTRAINT pp_shipment_pp_cargo_group_id_fkey
  FOREIGN KEY (pp_cargo_group_id) REFERENCES public.pp_people_group(id) ON DELETE SET NULL;

CREATE TABLE IF NOT EXISTS public.pp_shipment_line (
  id bigint NOT NULL,
  tenant_id bigint NOT NULL,
  shipment_id bigint NOT NULL,
  order_line_id bigint NOT NULL,
  qty numeric NOT NULL,
  created_at timestamptz DEFAULT now() NOT NULL,
  updated_at timestamptz DEFAULT now() NOT NULL,
  deleted_at timestamptz,
  CONSTRAINT pp_shipment_line_qty_positive CHECK (qty > 0::numeric)
);

CREATE SEQUENCE IF NOT EXISTS public.pp_shipment_line_id_seq START WITH 1 INCREMENT BY 1;
ALTER SEQUENCE public.pp_shipment_line_id_seq OWNED BY public.pp_shipment_line.id;
ALTER TABLE ONLY public.pp_shipment_line ALTER COLUMN id SET DEFAULT nextval('public.pp_shipment_line_id_seq'::regclass);

ALTER TABLE public.pp_shipment_line DROP CONSTRAINT IF EXISTS pp_shipment_line_pkey;
ALTER TABLE ONLY public.pp_shipment_line ADD CONSTRAINT pp_shipment_line_pkey PRIMARY KEY (id);

ALTER TABLE public.pp_shipment_line DROP CONSTRAINT IF EXISTS pp_shipment_line_tenant_id_fkey;
ALTER TABLE ONLY public.pp_shipment_line
  ADD CONSTRAINT pp_shipment_line_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES public.tenants(id) ON DELETE CASCADE;

ALTER TABLE public.pp_shipment_line DROP CONSTRAINT IF EXISTS pp_shipment_line_shipment_id_fkey;
ALTER TABLE ONLY public.pp_shipment_line
  ADD CONSTRAINT pp_shipment_line_shipment_id_fkey FOREIGN KEY (shipment_id) REFERENCES public.pp_shipment(id) ON DELETE CASCADE;

ALTER TABLE public.pp_shipment_line DROP CONSTRAINT IF EXISTS pp_shipment_line_order_line_id_fkey;
ALTER TABLE ONLY public.pp_shipment_line
  ADD CONSTRAINT pp_shipment_line_order_line_id_fkey FOREIGN KEY (order_line_id) REFERENCES public.pp_order_lines(id) ON DELETE CASCADE;

CREATE UNIQUE INDEX IF NOT EXISTS pp_shipment_line_shipment_line_active_uidx
  ON public.pp_shipment_line (shipment_id, order_line_id) WHERE deleted_at IS NULL;

CREATE INDEX IF NOT EXISTS pp_shipment_line_order_line_active_idx
  ON public.pp_shipment_line (order_line_id) WHERE deleted_at IS NULL;

DROP TRIGGER IF EXISTS trg_pp_shipment_line_updated_at ON public.pp_shipment_line;
CREATE TRIGGER trg_pp_shipment_line_updated_at
  BEFORE UPDATE ON public.pp_shipment_line
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

INSERT INTO money_kernel.bill_kind_registry (kind, numbering_prefix, required_meta, can_be_paid, description)
VALUES ('proxy_purchase_cargo', 'AP-PC', '{}', true, 'Proxy purchase cargo AP bill')
ON CONFLICT (kind) DO NOTHING;