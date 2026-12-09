-- Restore public.v_kernel_bill_summaries over money_kernel.bills.
-- It was cascade-dropped when 20261114250000_drop_public_bills_kernel_views.sql
-- ran `DROP TABLE IF EXISTS public.bills CASCADE;`, breaking list_open_on_profile
-- and list_profile_activity_for_staff(p_kind = 'bills').

CREATE OR REPLACE VIEW public.v_kernel_bill_summaries
WITH (security_invoker = true)
AS
SELECT
  kb.id AS bill_id,
  kb.tenant_id,
  kb.tenant_id AS issued_by_tenant_id,
  kb.source_type,
  kb.source_id,
  kb.source_key,
  public._kernel_bill_document_kind_enum(kb.kind) AS document_kind,
  CASE
    WHEN kb.kind IN ('credit_note', 'debit_note') AND kb.parent_bill_id IS NOT NULL
    THEN public._kernel_bill_invoice_type_enum(
      (SELECT pk.kind FROM money_kernel.bills pk WHERE pk.id = kb.parent_bill_id)
    )
    ELSE public._kernel_bill_invoice_type_enum(kb.kind)
  END AS invoice_type,
  COALESCE(kb.invoice_no, 'DRAFT-' || kb.id::text) AS invoice_no,
  COALESCE(kb.invoice_date, CURRENT_DATE) AS invoice_date,
  CASE
    WHEN kb.status = 'voided' THEN 'voided'
    WHEN kb.status = 'draft' THEN 'draft'
    ELSE 'issued'
  END AS lifecycle_status,
  public._desk_kernel_status_payment(kb.status, kb.due_amount) AS settlement_status,
  public._desk_kernel_status_payment(kb.status, kb.due_amount) AS payment_status,
  COALESCE(NULLIF(kb.meta->>'txn_currency_code', ''), kb.currency_code, 'BDT') AS txn_currency_code,
  COALESCE((kb.meta->>'txn_total_amount')::numeric(18, 4), kb.total_amount) AS txn_total_amount,
  COALESCE(kb.currency_code, 'BDT') AS currency_code,
  kb.total_amount,
  CASE
    WHEN kb.kind NOT IN ('credit_note', 'debit_note')
      AND kb.status NOT IN ('draft', 'voided')
    THEN COALESCE(oc.open_books, kb.due_amount, 0)
    ELSE COALESCE(kb.due_amount, 0)
  END AS open_books,
  CASE
    WHEN kb.kind NOT IN ('credit_note', 'debit_note')
      AND kb.status NOT IN ('draft', 'voided')
    THEN COALESCE(oc.open_txn, oc.open_books, kb.due_amount, 0)
    ELSE COALESCE(kb.due_amount, 0)
  END AS open_txn,
  kb.due_date,
  kb.from_profile_id,
  kb.to_profile_id,
  COALESCE(kb.counterparty_profile_id, kb.to_profile_id, kb.from_profile_id) AS profile_id,
  kb.parent_bill_id
FROM money_kernel.bills kb
LEFT JOIN LATERAL public._kernel_bill_open_components(COALESCE(kb.parent_bill_id, kb.id)) oc ON true;

GRANT SELECT ON public.v_kernel_bill_summaries TO authenticated;
GRANT SELECT ON public.v_kernel_bill_summaries TO service_role;
