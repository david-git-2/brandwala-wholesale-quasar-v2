CREATE OR REPLACE FUNCTION public._desk_kernel_payment_history_json(
  p_tenant_id bigint,
  p_bill_id bigint
)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
  SELECT COALESCE(jsonb_agg(row_obj ORDER BY sort_at DESC, entry_id DESC), '[]'::jsonb)
  FROM (
    SELECT
      jsonb_build_object(
        'entry_type', 'payment',
        'entry_id', bs.id,
        'payment_id', bs.pays_id,
        'payment_date', COALESCE(p.payment_date, bs.created_at::date),
        'amount', COALESCE(NULLIF(bs.allocated_books_amount, 0), bs.allocated_amount),
        'receipt_amount', COALESCE(
          NULLIF(p.books_amount, 0),
          NULLIF(bs.allocated_books_amount, 0),
          bs.allocated_amount
        ),
        'voided_at', CASE WHEN p.status = 'voided' THEN p.updated_at ELSE NULL END,
        'method', NULL,
        'note', p.meta->>'note',
        'write_off_reason', NULL,
        'settlement_currency_code', p.currency_code,
        'foreign_amount', p.amount,
        'exchange_rate', CASE
          WHEN upper(coalesce(p.currency_code, 'BDT')) <> 'BDT'
            THEN COALESCE(NULLIF(p.books_rate, 0), NULLIF(p.exchange_rate, 0), 1)
          ELSE p.exchange_rate
        END,
        'instruments', '[]'::jsonb,
        'payment_source', 'kernel',
        'related_invoice_no', NULL,
        'related_document_kind', NULL
      ) AS row_obj,
      bs.created_at AS sort_at,
      bs.id AS entry_id
    FROM money_kernel.bill_settlements bs
    LEFT JOIN money_kernel.pays p ON p.id = bs.pays_id
    WHERE bs.bill_id = p_bill_id
      AND bs.tenant_id = p_tenant_id
      AND bs.settlement_kind = 'pay'

    UNION ALL

    SELECT
      jsonb_build_object(
        'entry_type', 'write_off',
        'entry_id', b.id,
        'payment_id', NULL,
        'payment_date', COALESCE(
          NULLIF(trim(b.meta->>'last_write_off_at'), '')::date,
          b.updated_at::date
        ),
        'amount', b.written_off_amount,
        'receipt_amount', 0,
        'voided_at', NULL,
        'method', 'write_off',
        'note', b.meta->>'last_write_off_reason',
        'write_off_reason', b.meta->>'last_write_off_reason',
        'settlement_currency_code', b.currency_code,
        'foreign_amount', NULL,
        'exchange_rate', 1,
        'instruments', '[]'::jsonb,
        'payment_source', 'kernel',
        'related_invoice_no', NULL,
        'related_document_kind', NULL
      ) AS row_obj,
      COALESCE(
        NULLIF(trim(b.meta->>'last_write_off_at'), '')::timestamptz,
        b.updated_at
      ) AS sort_at,
      b.id AS entry_id
    FROM money_kernel.bills b
    WHERE b.id = p_bill_id
      AND b.tenant_id = p_tenant_id
      AND COALESCE(b.written_off_amount, 0) > 0
  ) hist;
$$;
