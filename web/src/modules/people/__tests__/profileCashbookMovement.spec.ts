import type { QueryClient } from '@tanstack/vue-query';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import type { MoneyPaySubmitPayload } from 'src/modules/finance/submodules/bills_pays/types/moneyPayDialog';
import {
  afterProfileCashMovementSuccess,
  executeProfileCashMovement,
} from '../utils/executeProfileCashMovement';
import { ProfileDepositPartialError } from '../utils/profileDepositPartialError';

const mockDeposit = vi.hoisted(() => vi.fn());
const mockWithdraw = vi.hoisted(() => vi.fn());
const mockCreatePayIdempotencyKey = vi.hoisted(() => vi.fn());
const mockApplyDepositCacheUpdate = vi.hoisted(() => vi.fn());
const mockInvalidateProfileCashbookStaffQueries = vi.hoisted(() => vi.fn());

vi.mock('src/modules/finance/submodules/bills_pays/repositories/moneyKernelRepository', () => ({
  moneyKernelRepository: {
    deposit: mockDeposit,
    withdraw: mockWithdraw,
  },
}));

vi.mock('src/modules/finance/submodules/bills_pays/repositories/paysRepository', () => ({
  createPayIdempotencyKey: mockCreatePayIdempotencyKey,
}));

vi.mock('src/modules/finance/submodules/bills_pays/composables/applyDepositCacheUpdate', () => ({
  applyDepositCacheUpdate: mockApplyDepositCacheUpdate,
  invalidateProfileCashbookStaffQueries: mockInvalidateProfileCashbookStaffQueries,
}));

function makeQueryClient(): QueryClient {
  return {
    invalidateQueries: vi.fn(),
  } as unknown as QueryClient;
}

function basePayload(overrides: Partial<MoneyPaySubmitPayload> = {}): MoneyPaySubmitPayload {
  return {
    amount: 500,
    paymentDate: '2026-12-09',
    methodCode: 'cash',
    fromPotId: null,
    toPotId: null,
    reference: null,
    note: null,
    allocations: [],
    legCurrencyCode: 'BDT',
    legLocationPointId: 10,
    legLocationCode: 'dhaka',
    legBooksRate: null,
    ...overrides,
  } as MoneyPaySubmitPayload;
}

describe('executeProfileCashMovement & profileDepositPartialError', () => {
  beforeEach(() => {
    mockDeposit.mockReset();
    mockWithdraw.mockReset();
    mockCreatePayIdempotencyKey.mockReset();
    mockApplyDepositCacheUpdate.mockReset();
    mockInvalidateProfileCashbookStaffQueries.mockReset();
    let seq = 0;
    mockCreatePayIdempotencyKey.mockImplementation(() => `idem-${++seq}`);
  });

  it('executes single-line deposit and returns batch: false', async () => {
    const qc = makeQueryClient();
    const depositResult = { pay_id: 901, pot_id: 55, amount: 500 };
    mockDeposit.mockResolvedValue(depositResult);

    const res = await executeProfileCashMovement(
      {
        kind: 'deposit',
        profileId: 42,
        booksTenantId: 1,
        payload: basePayload({ amount: 500 }),
      },
      qc,
    );

    expect(mockDeposit).toHaveBeenCalledWith(
      expect.objectContaining({
        tenantId: 1,
        profileId: 42,
        amount: 500,
        currencyCode: 'BDT',
        potId: null,
        locationCode: 'dhaka',
        idempotencyKey: 'idem-1',
      }),
    );
    expect(res).toEqual(
      expect.objectContaining({
        kind: 'deposit',
        batch: false,
        deposit: depositResult,
      }),
    );
  });

  it('executes multi-line batch deposit, updates cache per line, and passes unique idempotency keys', async () => {
    const qc = makeQueryClient();
    mockDeposit
      .mockResolvedValueOnce({ pay_id: 1, pot_id: 77 })
      .mockResolvedValueOnce({ pay_id: 2, pot_id: 77 });

    const res = await executeProfileCashMovement(
      {
        kind: 'deposit',
        profileId: 42,
        booksTenantId: 1,
        payload: basePayload({
          amount: 300,
          toPotId: 77,
          depositLines: [
            { amount: 100, methodCode: 'cash', reference: null, note: null, instrumentFields: {} as any },
            { amount: 200, methodCode: 'bank_transfer', reference: 'REF-2', note: 'Second', instrumentFields: {} as any },
          ],
        }),
      },
      qc,
    );

    expect(mockDeposit).toHaveBeenCalledTimes(2);
    expect(mockDeposit.mock.calls[0]?.[0]?.idempotencyKey).toBe('idem-1');
    expect(mockDeposit.mock.calls[1]?.[0]?.idempotencyKey).toBe('idem-2');
    // When potId > 0, locationCode is omitted (null)
    expect(mockDeposit.mock.calls[0]?.[0]?.potId).toBe(77);
    expect(mockDeposit.mock.calls[0]?.[0]?.locationCode).toBeNull();
    expect(mockApplyDepositCacheUpdate).toHaveBeenCalledTimes(2);
    expect(res).toEqual(
      expect.objectContaining({
        kind: 'deposit',
        batch: true,
        postedCount: 2,
        totalBooksAmount: 300,
      }),
    );
  });

  it('throws ProfileDepositPartialError when batch deposit fails mid-way', async () => {
    const qc = makeQueryClient();
    mockDeposit
      .mockResolvedValueOnce({ pay_id: 1, pot_id: 77 })
      .mockRejectedValueOnce(new Error('Insufficient network'));

    let caught: unknown;
    try {
      await executeProfileCashMovement(
        {
          kind: 'deposit',
          profileId: 42,
          booksTenantId: 1,
          payload: basePayload({
            depositLines: [
              { amount: 100, methodCode: 'cash', instrumentFields: {} as any },
              { amount: 200, methodCode: 'cash', instrumentFields: {} as any },
              { amount: 300, methodCode: 'cash', instrumentFields: {} as any },
            ],
          }),
        },
        qc,
      );
    } catch (e) {
      caught = e;
    }

    expect(caught).toBeInstanceOf(ProfileDepositPartialError);
    const err = caught as ProfileDepositPartialError;
    expect(err.postedCount).toBe(1);
    expect(err.totalCount).toBe(3);
    expect(err.message).toBe('Posted 1 of 3. Insufficient network');
    expect(mockApplyDepositCacheUpdate).toHaveBeenCalledTimes(1);
  });

  it('rethrows raw error (not ProfileDepositPartialError) when first line fails', async () => {
    const qc = makeQueryClient();
    mockDeposit.mockRejectedValueOnce(new Error('RPC timeout'));

    await expect(
      executeProfileCashMovement(
        {
          kind: 'deposit',
          profileId: 42,
          booksTenantId: 1,
          payload: basePayload({
            depositLines: [
              { amount: 100, methodCode: 'cash', instrumentFields: {} as any },
              { amount: 200, methodCode: 'cash', instrumentFields: {} as any },
            ],
          }),
        },
        qc,
      ),
    ).rejects.toThrow('RPC timeout');
  });

  // BUG-HUNT: executeProfileCashMovement checks `if (amount <= 0)` which is false for NaN
  it('rejects NaN amount on single deposit and withdrawal instead of calling RPC', async () => {
    const qc = makeQueryClient();
    await expect(
      executeProfileCashMovement(
        {
          kind: 'deposit',
          profileId: 42,
          booksTenantId: 1,
          payload: basePayload({ amount: Number.NaN }),
        },
        qc,
      ),
    ).rejects.toThrow('Enter an amount greater than zero.');
    expect(mockDeposit).not.toHaveBeenCalled();

    await expect(
      executeProfileCashMovement(
        {
          kind: 'withdrawal',
          profileId: 42,
          booksTenantId: 1,
          payload: basePayload({ amount: Number.NaN, fromPotId: 12 }),
        },
        qc,
      ),
    ).rejects.toThrow('Enter an amount greater than zero.');
    expect(mockWithdraw).not.toHaveBeenCalled();
  });

  // BUG-HUNT: batch deposit totalBooks sums line.amount without cent rounding (0.1 + 0.2 = 0.30000000000000004)
  it('rounds totalBooksAmount cleanly on multi-line batch deposit', async () => {
    const qc = makeQueryClient();
    mockDeposit.mockResolvedValue({ pay_id: 1, pot_id: 10 });

    const res = await executeProfileCashMovement(
      {
        kind: 'deposit',
        profileId: 42,
        booksTenantId: 1,
        payload: basePayload({
          depositLines: [
            { amount: 0.1, methodCode: 'cash', instrumentFields: {} as any },
            { amount: 0.2, methodCode: 'cash', instrumentFields: {} as any },
          ],
        }),
      },
      qc,
    );

    expect(res.kind === 'deposit' && res.batch ? res.totalBooksAmount : null).toBe(0.3);
  });

  it('validates deposit location, bundle id, and withdrawal pot id', async () => {
    const qc = makeQueryClient();

    await expect(
      executeProfileCashMovement(
        {
          kind: 'deposit',
          profileId: 42,
          booksTenantId: 1,
          payload: basePayload({ legLocationPointId: null }),
        },
        qc,
      ),
    ).rejects.toThrow('Choose a deposit location.');

    await expect(
      executeProfileCashMovement(
        {
          kind: 'deposit',
          profileId: 42,
          booksTenantId: 1,
          payload: basePayload({ toPotId: 0 }),
        },
        qc,
      ),
    ).rejects.toThrow('Choose a bundle.');

    await expect(
      executeProfileCashMovement(
        {
          kind: 'withdrawal',
          profileId: 42,
          booksTenantId: 1,
          payload: basePayload({ amount: 100, fromPotId: null }),
        },
        qc,
      ),
    ).rejects.toThrow('Choose which bundle to withdraw from.');
  });

  it('handles afterProfileCashMovementSuccess cache updates and invalidation', () => {
    const qc = makeQueryClient();

    afterProfileCashMovementSuccess(qc, {
      kind: 'deposit',
      result: {
        kind: 'deposit',
        batch: false,
        deposit: { pay_id: 1 } as never,
        booksTenantId: 1,
        profileId: 42,
        locationCode: 'dhaka',
        legLocationPointId: 10,
        legBooksRate: null,
      },
      operatingTenantId: 1,
      booksTenantId: 1,
      entityType: 'customer',
      entityId: 9,
      profileId: 42,
    });

    expect(mockApplyDepositCacheUpdate).toHaveBeenCalledTimes(1);
    expect(mockInvalidateProfileCashbookStaffQueries).toHaveBeenCalledWith(qc, {
      operatingTenantId: 1,
      booksTenantId: 1,
      entityType: 'customer',
      entityId: 9,
      profileId: 42,
    });

    mockApplyDepositCacheUpdate.mockReset();
    mockInvalidateProfileCashbookStaffQueries.mockReset();

    // Missing profileId falls back to root invalidation
    afterProfileCashMovementSuccess(qc, {
      kind: 'withdrawal',
      result: { kind: 'withdrawal' },
      operatingTenantId: 1,
      booksTenantId: 1,
      entityType: 'customer',
      entityId: 9,
      profileId: null,
    });
    expect(mockApplyDepositCacheUpdate).not.toHaveBeenCalled();
    expect(qc.invalidateQueries).toHaveBeenCalledTimes(1);
  });
});
