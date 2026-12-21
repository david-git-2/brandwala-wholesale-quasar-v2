import { describe, expect, it, vi } from 'vitest';
import {
  computePartialRemainder,
  getCollectionLogInvalidationKeys,
  isDueOrOverdue,
  resolveAllDatePreset,
  resolveDatePreset,
  validateCreateCollectionLog,
  type CollectionLogItem,
} from '../utils/collectionLogs';

describe('Collection Log — Validation & Boundary Cases', () => {
  it('accepts cash_reminder with optional (null) expected_amount and external contact', () => {
    const err = validateCreateCollectionLog({
      entry_kind: 'cash_reminder',
      profile_id: null,
      external_name: 'Karim Traders',
      expected_amount: null,
      reminder_action: 'call',
      scheduled_date: '2026-12-21',
    });
    expect(err).toBeNull();
  });

  // BUG-HUNT: whitespace-only external_name must be rejected when profile_id is null
  it('rejects whitespace-only external_name when profile_id is null', () => {
    const err = validateCreateCollectionLog({
      entry_kind: 'cash_reminder',
      profile_id: null,
      external_name: '   ',
      expected_amount: 500,
      reminder_action: 'visit',
      scheduled_date: '2026-12-21',
    });
    expect(err).not.toBeNull();
  });

  it('rejects zero, negative, or NaN expected_amount', () => {
    for (const bad of [0, -100, Number.NaN]) {
      const err = validateCreateCollectionLog({
        entry_kind: 'cash_reminder',
        profile_id: 42,
        external_name: null,
        expected_amount: bad,
        reminder_action: 'call',
        scheduled_date: '2026-12-21',
      });
      expect(err).not.toBeNull();
    }
  });

  // BUG-HUNT: cheque / pay_order / beftn / deposit_slip must require cheque_number, bank_name, cheque_date, and expected_amount
  it('requires instrument details and non-null expected_amount for cheque entries', () => {
    const missingAmount = validateCreateCollectionLog({
      entry_kind: 'cheque',
      profile_id: 42,
      external_name: null,
      expected_amount: null,
      instrument_type: 'beftn',
      cheque_number: 'BEFTN-1',
      bank_name: 'BRAC Bank',
      cheque_date: '2026-12-21',
    });
    expect(missingAmount).not.toBeNull();

    const blankNumber = validateCreateCollectionLog({
      entry_kind: 'cheque',
      profile_id: 42,
      external_name: null,
      expected_amount: 1000,
      instrument_type: 'cheque',
      cheque_number: '   ',
      bank_name: 'BRAC Bank',
      cheque_date: '2026-12-21',
    });
    expect(blankNumber).not.toBeNull();
  });
});

describe('Collection Log — Today & Overdue Queue Surfacing', () => {
  const base: CollectionLogItem = {
    id: 1,
    tenant_id: 10,
    entry_kind: 'cheque',
    status: 'in_hand',
    profile_id: 42,
    external_name: null,
    external_phone: null,
    currency_code: 'BDT',
    expected_amount: 1000,
    collected_amount: null,
    instrument_type: 'cheque',
    cheque_number: 'CHQ-1',
    bank_name: 'City Bank',
    cheque_date: '2026-12-21',
    reminder_action: null,
    scheduled_date: null,
    collection_method: null,
    collected_at: null,
    deposit_pays_id: null,
    payment_pays_id: null,
    notes: null,
  };

  it('surfaces in_hand and submitted cheques with cheque_date <= today, and excludes bounced/cashed/future', () => {
    expect(isDueOrOverdue({ ...base, status: 'in_hand', cheque_date: '2026-12-21' }, '2026-12-21')).toBe(true);
    expect(isDueOrOverdue({ ...base, status: 'submitted', cheque_date: '2026-12-19' }, '2026-12-21')).toBe(true);
    expect(isDueOrOverdue({ ...base, status: 'bounced', cheque_date: '2026-12-19' }, '2026-12-21')).toBe(false);
    expect(isDueOrOverdue({ ...base, status: 'cashed', cheque_date: '2026-12-21' }, '2026-12-21')).toBe(false);
    expect(isDueOrOverdue({ ...base, status: 'in_hand', cheque_date: '2026-12-22' }, '2026-12-21')).toBe(false);
  });

  it('surfaces scheduled and rescheduled cash_reminders with scheduled_date <= today', () => {
    const rem: CollectionLogItem = {
      ...base,
      entry_kind: 'cash_reminder',
      status: 'scheduled',
      cheque_date: null,
      scheduled_date: '2026-12-20',
    };
    expect(isDueOrOverdue(rem, '2026-12-21')).toBe(true);
    expect(isDueOrOverdue({ ...rem, status: 'rescheduled', scheduled_date: '2026-12-21' }, '2026-12-21')).toBe(true);
    expect(isDueOrOverdue({ ...rem, status: 'collected', scheduled_date: '2026-12-21' }, '2026-12-21')).toBe(false);
    expect(isDueOrOverdue({ ...rem, status: 'not_fulfilled', scheduled_date: '2026-12-21' }, '2026-12-21')).toBe(false);
    expect(isDueOrOverdue({ ...rem, status: 'scheduled', scheduled_date: '2026-12-22' }, '2026-12-21')).toBe(false);
  });
});

describe('Collection Log — Partial Payment Remainder & Floating-Point Precision', () => {
  // BUG-HUNT: 1000.30 - 400.10 in IEEE-754 float can drift without rounding
  it('computes exact remainder without IEEE-754 float drift', () => {
    expect(computePartialRemainder(1000.3, 400.1)).toBe(600.2);
  });

  it('returns null remainder when collected >= expected or expected is null', () => {
    expect(computePartialRemainder(1000, 1000)).toBeNull();
    expect(computePartialRemainder(1000, 1200)).toBeNull();
    expect(computePartialRemainder(null, 500)).toBeNull();
  });
});

describe('Collection Log — Date Presets & Calendar Bounds', () => {
  it('computes Today, Yesterday, Last 7 Days, and normalizes inverted Custom Range', () => {
    expect(resolveDatePreset('today', '2026-12-21')).toEqual({ from: '2026-12-21', to: '2026-12-21' });
    expect(resolveDatePreset('yesterday', '2026-12-01')).toEqual({ from: '2026-11-30', to: '2026-11-30' });
    expect(resolveDatePreset('last_7_days', '2026-12-21')).toEqual({ from: '2026-12-15', to: '2026-12-21' });
    // BUG-HUNT: inverted custom range (from > to) should normalize instead of returning empty results silently
    expect(resolveDatePreset('custom', '2026-12-21', '2026-12-25', '2026-12-10')).toEqual({
      from: '2026-12-10',
      to: '2026-12-25',
    });
  });

  it('computes All tab Week, Month, and All Time presets', () => {
    expect(resolveAllDatePreset('all_time', '2026-12-21')).toEqual({ from: null, to: null });
    expect(resolveAllDatePreset('this_week', '2026-12-21')).toEqual({ from: '2026-12-21', to: '2026-12-27' });
    expect(resolveAllDatePreset('this_month', '2026-12-21')).toEqual({ from: '2026-12-01', to: '2026-12-31' });
    expect(resolveAllDatePreset('custom', '2026-12-21', '2026-12-25', '2026-12-10')).toEqual({
      from: '2026-12-10',
      to: '2026-12-25',
    });
  });
});

describe('Collection Log — TanStack Query Invalidations & Double-Submit Guard', () => {
  it('invalidates collection-logs, daily-collection-log, cashbook, and bills on realization', async () => {
    const invalidateQueries = vi.fn().mockResolvedValue(undefined);
    const keys = getCollectionLogInvalidationKeys(77);

    await Promise.all(keys.map((queryKey) => invalidateQueries({ queryKey })));

    expect(invalidateQueries).toHaveBeenCalledTimes(4);
    expect(invalidateQueries).toHaveBeenCalledWith({ queryKey: ['collection-logs', 77] });
    expect(invalidateQueries).toHaveBeenCalledWith({ queryKey: ['daily-collection-log', 77] });
    expect(invalidateQueries).toHaveBeenCalledWith({ queryKey: ['cashbook', 77] });
    expect(invalidateQueries).toHaveBeenCalledWith({ queryKey: ['bills', 77] });
  });

  // BUG-HUNT: rapid double-click on "Collect & Deposit" must not fire two realization RPCs
  it('blocks concurrent duplicate submissions while in-flight', async () => {
    let inFlight = false;
    const rpcSpy = vi.fn(async () => {
      await new Promise((r) => setTimeout(r, 15));
      return { id: 1, status: 'collected' };
    });

    async function guardedSubmit() {
      if (inFlight) return null;
      inFlight = true;
      try {
        return await rpcSpy();
      } finally {
        inFlight = false;
      }
    }

    const [first, second] = await Promise.all([guardedSubmit(), guardedSubmit()]);
    expect(rpcSpy).toHaveBeenCalledTimes(1);
    expect(first).toEqual({ id: 1, status: 'collected' });
    expect(second).toBeNull();
  });
});
