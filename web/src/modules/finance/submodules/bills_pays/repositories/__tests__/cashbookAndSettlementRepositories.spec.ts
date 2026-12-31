import { beforeEach, describe, expect, it, vi } from 'vitest';

const { rpcMock, fromMock } = vi.hoisted(() => ({
  rpcMock: vi.fn(),
  fromMock: vi.fn(),
}));

vi.mock('src/boot/supabase', () => ({
  supabase: {
    rpc: rpcMock,
    from: fromMock,
  },
}));

import { cashbookEntityRowKey, cashbookRepository } from '../cashbookRepository';
import {
  moneyKernelRepository,
  parseDepositBatchRpcResult,
  parseDepositRpcResult,
} from '../moneyKernelRepository';

describe('cashbookRepository', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('builds uppercase entity row keys with BDT fallback', () => {
    expect(
      cashbookEntityRowKey({
        entity_id: 7,
        entity_type: 'customer',
        name: 'A',
        code: null,
        caption: null,
        available_balance: 0,
        pending_balance: 0,
        locked_balance: 0,
        total_balance: 0,
        currency_code: 'usd',
      }),
    ).toBe('customer-7-USD');
  });

  it('normalizes and deduplicates currency codes when syncing point pots and rejects empty list', async () => {
    await expect(cashbookRepository.syncCashbookPointPots(1, 10, ['  ', ''])).rejects.toThrow(
      'Add at least one currency pot.',
    );
    expect(rpcMock).not.toHaveBeenCalled();

    rpcMock.mockResolvedValueOnce({ data: { success: true }, error: null });
    await cashbookRepository.syncCashbookPointPots(1, 10, [' bdt ', 'USD', 'bdt', 'eur']);
    expect(rpcMock).toHaveBeenCalledWith('sync_cashbook_point_pots_for_staff', {
      p_tenant_id: 1,
      p_point_id: 10,
      p_currency_codes: ['BDT', 'USD', 'EUR'],
    });
  });

  it('throws domain error when deleteCashbookPoint or transferCashbookPoint returns success: false', async () => {
    rpcMock.mockResolvedValueOnce({
      data: { success: false, error: 'Point still has non-zero balance' },
      error: null,
    });
    await expect(cashbookRepository.deleteCashbookPoint(1, 44)).rejects.toThrow(
      'Point still has non-zero balance',
    );

    rpcMock.mockResolvedValueOnce({
      data: { success: false, error: 'Insufficient balance' },
      error: null,
    });
    await expect(
      cashbookRepository.transferCashbookPoint({
        tenantId: 1,
        fromPointId: 10,
        toPointId: 11,
        currencyCode: 'BDT',
        amount: 500,
      }),
    ).rejects.toThrow('Insufficient balance');
  });

  it('maps listLedger rows and coerces numeric fields', async () => {
    rpcMock.mockResolvedValueOnce({
      data: [
        {
          id: 99,
          type: 'deposit',
          amount: '250.5',
          balance_after: '1250.5',
          source_type: 'pay',
          source_id: '7',
          created_at: '2026-04-01T00:00:00Z',
          is_reversal: 0,
          metadata: { note: 'topup' },
          cashbook_point_id: '12',
          cashbook_point_name: 'Main',
        },
      ],
      error: null,
    });

    const rows = await cashbookRepository.listLedger({
      tenantId: 1,
      entityType: 'customer',
      entityId: 5,
    });
    expect(rows).toEqual([
      {
        id: '99',
        type: 'deposit',
        amount: 250.5,
        balance_after: 1250.5,
        source_type: 'pay',
        source_id: '7',
        created_at: '2026-04-01T00:00:00Z',
        is_reversal: false,
        metadata: { note: 'topup' },
        cashbook_point_id: 12,
        cashbook_point_name: 'Main',
      },
    ]);
  });

  it('parses getPaymentProfileForStaff bundle and throws on success: false', async () => {
    rpcMock.mockResolvedValueOnce({
      data: {
        success: true,
        entity: { name: 'Alpha Traders', code: 'AT', caption: 'VIP' },
        account: { available_balance: '100', pending_balance: '10', locked_balance: '0', total_balance: '110' },
        due_total: '450',
        ledger: [],
        pays: [{ id: '8', payment_date: '2026-04-01', amount: '100', unallocated_amount: '0', source: 'pay', direction: 'in' }],
      },
      error: null,
    });

    const bundle = await cashbookRepository.getPaymentProfileForStaff({
      tenantId: 1,
      entityType: 'customer',
      entityId: 5,
    });
    expect(bundle.detail.name).toBe('Alpha Traders');
    expect(bundle.detail.available_balance).toBe(100);
    expect(bundle.dueTotal).toBe(450);
    expect(bundle.pays[0]?.direction).toBe('in');

    rpcMock.mockResolvedValueOnce({ data: { success: false, error: 'Forbidden' }, error: null });
    await expect(
      cashbookRepository.getPaymentProfileForStaff({ tenantId: 1, entityType: 'customer', entityId: 5 }),
    ).rejects.toThrow('Forbidden');
  });
});

describe('moneyKernelRepository — settlement, cash location, and deposit parsers', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('parses deposit and deposit batch RPC results and rejects malformed responses', () => {
    expect(() => parseDepositRpcResult({})).toThrow('Deposit response missing bundle id.');
    expect(() => parseDepositRpcResult({ pot_id: 5 })).toThrow('Deposit response missing balance.');

    const single = parseDepositRpcResult({
      pays_id: 11,
      pot_id: 5,
      amount: '150.25',
      currency_code: ' usd ',
      balance_after: '350.25',
      idempotent: true,
    });
    expect(single).toMatchObject({
      pays_id: 11,
      pot_id: 5,
      cash_bundle_id: 5,
      amount: 150.25,
      currency_code: 'USD',
      balance_after: 350.25,
      idempotent: true,
    });

    expect(() => parseDepositBatchRpcResult({ deposits: [] })).toThrow(
      'Deposit batch response missing lines.',
    );

    const batch = parseDepositBatchRpcResult({
      posted_count: 2,
      deposits: [
        { pot_id: 5, amount: 50, balance_after: 50, currency_code: 'BDT' },
        { pot_id: 5, amount: 75, balance_after: 125, currency_code: 'BDT' },
      ],
    });
    expect(batch.postedCount).toBe(2);
    expect(batch.lastDeposit.balance_after).toBe(125);
  });

  it('calls applyDocumentSettlement, writeOffBill, updateDraftBillDiscounts, updateCashLocation, and deleteCashLocation', async () => {
    rpcMock.mockResolvedValue({ data: { ok: true }, error: null });

    await moneyKernelRepository.applyDocumentSettlement({
      tenantId: 1,
      sourceBillId: 10,
      targetBillId: 20,
      amount: 75,
      idempotencyKey: 'settle-1',
    });
    expect(rpcMock).toHaveBeenCalledWith('rpc_apply_document_settlement', {
      p_tenant_id: 1,
      p_source_bill_id: 10,
      p_target_bill_id: 20,
      p_amount: 75,
      p_idempotency_key: 'settle-1',
    });

    await moneyKernelRepository.writeOffBill({
      tenantId: 1,
      billId: 20,
      amount: 25,
      reason: 'Small balance write-off',
    });
    expect(rpcMock).toHaveBeenCalledWith('rpc_write_off_bill', {
      p_tenant_id: 1,
      p_bill_id: 20,
      p_amount: 25,
      p_reason: 'Small balance write-off',
    });

    await moneyKernelRepository.updateDraftBillDiscounts(1, 20, {
      billDiscountAmount: 15,
      lineDiscounts: [{ line_id: 1, line_discount_amount: 5 }],
    });
    expect(rpcMock).toHaveBeenCalledWith('rpc_update_draft_bill_discounts', {
      p_tenant_id: 1,
      p_bill_id: 20,
      p_bill_discount_amount: 15,
      p_line_discounts: [{ line_id: 1, line_discount_amount: 5 }],
    });

    await moneyKernelRepository.updateCashLocation({
      tenantId: 1,
      locationId: 3,
      name: 'Dhaka Safe',
      defaultCurrencyCode: ' usd ',
    });
    expect(rpcMock).toHaveBeenCalledWith('rpc_update_cash_location', {
      p_tenant_id: 1,
      p_location_id: 3,
      p_name: 'Dhaka Safe',
      p_default_currency_code: 'USD',
    });

    await moneyKernelRepository.deleteCashLocation({ tenantId: 1, locationId: 3 });
    expect(rpcMock).toHaveBeenCalledWith('rpc_delete_cash_location', {
      p_tenant_id: 1,
      p_location_id: 3,
    });
  });
});
