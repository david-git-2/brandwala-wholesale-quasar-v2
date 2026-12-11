import { computed, nextTick, ref } from 'vue';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import type { GlobalInvoiceDetail, GlobalInvoiceItemRow } from '../types/invoice';
import type { BillAdjustmentRow } from '../types/billAdjustments';
import type { BillDetailBundle } from '../repositories/billsRepository';
import {
  booksAmountForAdjustmentLine,
  buildAdjustmentDraftRowsFromBill,
  draftRowsToRpcLines,
  extraLineTotalFromDraftRow,
  noteAmountFromRevised,
  parseNoteInputAmount,
  parseRevisedInputAmount,
  remainingAfterNotes,
} from '../utils/billAdjustmentParentLines';
import { useBillAdjustmentDraft } from '../composables/useBillAdjustmentDraft';
import { useBillVendorRefundPage } from '../composables/useBillVendorRefundPage';

const mockListBillLinesForInvoices = vi.hoisted(() => vi.fn());

vi.mock('../repositories/billLinesRepository', () => ({
  listBillLinesForInvoices: mockListBillLinesForInvoices,
}));

function makeBill(overrides: Partial<GlobalInvoiceDetail> = {}): GlobalInvoiceDetail {
  return {
    id: 101,
    invoice_no: 'BILL-101',
    invoice_date: '2026-12-01',
    invoice_type: 'ap',
    document_kind: 'standard',
    invoice_status: 'issued',
    total_amount: 1000,
    due_amount: 600,
    currency_code: 'BDT',
    shipping_charge: 0,
    wrapping_charge: 0,
    print_charge: 0,
    channel_meta: null,
    ...overrides,
  } as GlobalInvoiceDetail;
}

describe('billAdjustmentParentLines — boundary & rounding', () => {
  it('computes credit/debit note deltas and rounds to 2 decimals', () => {
    expect(noteAmountFromRevised({ original: 100, revised: 33.333, kind: 'credit_note' })).toBe(66.67);
    expect(noteAmountFromRevised({ original: 100, revised: 125.456, kind: 'debit_note' })).toBe(25.46);
    expect(noteAmountFromRevised({ original: 100, revised: 100, kind: 'credit_note' })).toBeNull();
    expect(noteAmountFromRevised({ original: 100, revised: 120, kind: 'credit_note' })).toBeNull();
    expect(noteAmountFromRevised({ original: 100, revised: 80, kind: 'debit_note' })).toBeNull();
  });

  it('allows 0 for revised amount (full credit) but rejects <= 0 for note amount', () => {
    expect(parseRevisedInputAmount(0)).toBe(0);
    expect(parseRevisedInputAmount(-1)).toBeNull();
    expect(parseRevisedInputAmount(NaN)).toBeNull();
    expect(parseNoteInputAmount(0)).toBeNull();
    expect(parseNoteInputAmount(-5)).toBeNull();
    expect(parseNoteInputAmount('')).toBeNull();
  });

  it('caps remainingAfterNotes at 0 when credits exceed original', () => {
    expect(remainingAfterNotes(100, 40)).toBe(60);
    expect(remainingAfterNotes(100, 120)).toBe(0);
  });

  // BUG-HUNT: booksAmountForAdjustmentLine silently falls back to fxRate=1 for non-BDT when fxRateBdtPerUnit is null/<=0
  it('does not treat missing FX rate as 1:1 BDT for foreign currency lines', () => {
    const result = booksAmountForAdjustmentLine('GBP', 100, null);
    expect(result).not.toBe(100);
  });

  // BUG-HUNT: draftRowsToRpcLines coerces quantity<=0 to 1 via `Number(r.quantity) || 1`
  it('does not silently coerce zero quantity to 1 in draftRowsToRpcLines', () => {
    const lines = draftRowsToRpcLines(
      [
        {
          key: 'extra-1',
          selected: true,
          lineKind: 'description',
          name: 'Damaged item',
          currencyCode: 'BDT',
          amount: 50,
          revisedAmount: 50,
          isExtra: true,
          quantity: 0,
          unitPrice: 50,
          reason: 'Damaged',
        },
      ],
      null,
    );
    expect(lines).toHaveLength(0);
  });

  it('builds AR stock + charge draft rows and ignores zero charges', () => {
    const bill = makeBill({
      invoice_type: 'wholesale',
      shipping_charge: 50,
      wrapping_charge: 0,
      print_charge: 25,
    });
    const stockLines: GlobalInvoiceItemRow[] = [
      {
        id: 11,
        invoice_id: 101,
        global_stock_id: 501,
        name_snapshot: 'Widget A',
        quantity: 2,
        unit_price: 150,
        line_total_amount: 300,
      } as unknown as GlobalInvoiceItemRow,
    ];
    const rows = buildAdjustmentDraftRowsFromBill({ isAp: false, bill, stockLines });
    expect(rows.map((r) => r.key)).toEqual(['stock-11', 'shipping', 'print']);
    expect(rows[0]?.originalAmount).toBe(300);
    expect(rows[1]?.originalAmount).toBe(50);
  });

  it('rounds qty * unitPrice to 2 decimals in extraLineTotalFromDraftRow', () => {
    const total = extraLineTotalFromDraftRow({
      key: 'extra-1',
      selected: true,
      lineKind: 'description',
      name: 'Item',
      currencyCode: 'GBP',
      amount: null,
      revisedAmount: null,
      isExtra: true,
      quantity: 3,
      unitPrice: 2.335,
      reason: 'Shortage',
    });
    expect(total).toBe(7.01);
  });
});

describe('useBillAdjustmentDraft — composition, rounding & over-application', () => {
  beforeEach(() => {
    mockListBillLinesForInvoices.mockReset();
    mockListBillLinesForInvoices.mockResolvedValue([]);
  });

  // BUG-HUNT: BillAdjustmentComposePage passes active=ref(true), and watch(() => params.active.value) lacks { immediate: true }
  it('initializes extraDraftRows immediately when active starts as true in addLinesOnly mode', async () => {
    const bill = ref<GlobalInvoiceDetail | undefined>(makeBill());
    const active = ref(true);
    const mode = ref<'full' | 'addLinesOnly'>('addLinesOnly');
    const draft = useBillAdjustmentDraft({
      bill,
      booksTenantId: ref(1),
      stockLines: ref([]),
      isAp: ref(true),
      parentDueAmount: ref(600),
      siblingNotes: ref([]),
      active,
      lineEntryMode: mode,
    });

    await nextTick();
    expect(draft.extraDraftRows.value.length).toBeGreaterThan(0);
  });

  // BUG-HUNT: addExtraRow uses `extra-${Date.now()}` which collides when called twice in the same millisecond
  it('assigns unique keys when addExtraRow is called multiple times rapidly', async () => {
    const bill = ref<GlobalInvoiceDetail | undefined>(makeBill());
    const active = ref(false);
    const mode = ref<'full' | 'addLinesOnly'>('addLinesOnly');
    const draft = useBillAdjustmentDraft({
      bill,
      booksTenantId: ref(1),
      stockLines: ref([]),
      isAp: ref(true),
      parentDueAmount: ref(600),
      siblingNotes: ref([]),
      active,
      lineEntryMode: mode,
    });

    active.value = true;
    await nextTick();
    draft.addExtraRow('BDT');
    draft.addExtraRow('BDT');

    const keys = draft.extraDraftRows.value.map((r) => r.key);
    expect(new Set(keys).size).toBe(keys.length);
  });

  // BUG-HUNT: noteTotalBdt sums line totals without rounding, producing 0.1 + 0.2 = 0.30000000000000004
  it('rounds noteTotalBdt cleanly when summing fractional lines', async () => {
    const bill = ref<GlobalInvoiceDetail | undefined>(makeBill());
    const active = ref(false);
    const mode = ref<'full' | 'addLinesOnly'>('addLinesOnly');
    const draft = useBillAdjustmentDraft({
      bill,
      booksTenantId: ref(1),
      stockLines: ref([]),
      isAp: ref(true),
      parentDueAmount: ref(600),
      siblingNotes: ref([]),
      active,
      lineEntryMode: mode,
    });

    active.value = true;
    await nextTick();
    await nextTick();

    draft.reason.value = 'Rounding check';
    const row1 = draft.extraDraftRows.value[0]!;
    row1.name = 'Line 1';
    row1.reason = 'R1';
    row1.quantity = 1;
    row1.unitPrice = 0.1;
    draft.onExtraLineSync(row1);

    draft.addExtraRow('BDT');
    const row2 = draft.extraDraftRows.value[1]!;
    row2.name = 'Line 2';
    row2.reason = 'R2';
    row2.quantity = 1;
    row2.unitPrice = 0.2;
    draft.onExtraLineSync(row2);

    expect(draft.noteTotalBdt.value).toBe(0.3);
  });

  it('prevents credit note over-application against remaining parent line cap', async () => {
    const siblingNote: BillAdjustmentRow = {
      id: 201,
      invoice_no: 'CN-201',
      document_kind: 'credit_note',
      invoice_status: 'issued',
      total_amount: 200,
      due_amount: 0,
    } as BillAdjustmentRow;
    mockListBillLinesForInvoices.mockResolvedValue([
      {
        invoice_id: 201,
        name_snapshot: 'Widget A',
        currency_code: 'BDT',
        line_total_amount: 200,
      },
    ]);

    const bill = ref<GlobalInvoiceDetail | undefined>(
      makeBill({ invoice_type: 'wholesale', total_amount: 300, due_amount: 100 }),
    );
    const stockLines = ref<GlobalInvoiceItemRow[]>([
      {
        id: 11,
        invoice_id: 101,
        global_stock_id: 501,
        name_snapshot: 'Widget A',
        quantity: 1,
        unit_price: 300,
        line_total_amount: 300,
      } as unknown as GlobalInvoiceItemRow,
    ]);
    const active = ref(false);
    const draft = useBillAdjustmentDraft({
      bill,
      booksTenantId: ref(1),
      stockLines,
      isAp: ref(false),
      parentDueAmount: ref(100),
      siblingNotes: ref([siblingNote]),
      active,
      lineEntryMode: ref('addLinesOnly'),
    });

    active.value = true;
    await nextTick();
    await vi.waitFor(() => expect(mockListBillLinesForInvoices).toHaveBeenCalled());
    await nextTick();

    draft.reason.value = 'Over-credit check';
    const row = draft.extraDraftRows.value[0]!;
    row.name = 'Widget A';
    row.reason = 'Return';
    row.quantity = 1;
    row.unitPrice = 150; // Only 100 remaining (300 - 200)
    draft.onExtraLineSync(row);

    expect(draft.submitDisabledReason.value).toContain('cannot exceed');
  });

  it('blocks write-off exceeding parent due amount and requires reason', async () => {
    const bill = ref<GlobalInvoiceDetail | undefined>(makeBill({ due_amount: 250 }));
    const active = ref(false);
    const draft = useBillAdjustmentDraft({
      bill,
      booksTenantId: ref(1),
      stockLines: ref([]),
      isAp: ref(true),
      parentDueAmount: ref(250),
      siblingNotes: ref([]),
      active,
      lineEntryMode: ref('addLinesOnly'),
    });

    active.value = true;
    await nextTick();
    draft.kind.value = 'write_off';
    await nextTick();

    draft.writeOffAmount.value = 300;
    draft.reason.value = 'Bad debt';
    expect(draft.submitDisabledReason.value).toContain('Cannot exceed due');

    draft.writeOffAmount.value = 250;
    draft.reason.value = '   ';
    expect(draft.submitDisabledReason.value).toBe('Reason is required.');

    draft.reason.value = 'Agreed discount';
    expect(draft.submitDisabledReason.value).toBeNull();
    expect(draft.buildWriteOffPayload()).toEqual({
      billId: 101,
      tenantId: 1,
      amount: 250,
      reason: 'Agreed discount',
    });
  });
});

describe('useBillVendorRefundPage — open credit note resolution', () => {
  it('enables vendor refund when AP bill has open credit note and blocks when none', () => {
    const routeBillId = computed(() => 101);
    const creditNoteIdFromQuery = computed(() => null);
    const bill = computed(() => makeBill({ id: 101, invoice_type: 'ap', document_kind: 'standard' }));
    const bundle = computed<BillDetailBundle | undefined>(() => ({
      bill: bill.value,
      adjustments: [
        {
          id: 301,
          invoice_no: 'CN-301',
          document_kind: 'credit_note',
          due_amount: 450,
          to_profile_id: 99,
        } as BillAdjustmentRow,
      ],
    } as unknown as BillDetailBundle));

    const state = useBillVendorRefundPage({
      routeBillId,
      creditNoteIdFromQuery,
      bill,
      bundle,
    });

    expect(state.canRecordVendorRefund.value).toBe(true);
    expect(state.selectedCreditNoteId.value).toBe(301);
    expect(state.openCreditBooks.value).toBe(450);
    expect(state.tenantReceiveProfileId.value).toBe(99);
  });

  it('disables vendor refund on AR bills or when open credit is 0', () => {
    const routeBillId = computed(() => 102);
    const creditNoteIdFromQuery = computed(() => null);
    const bill = computed(() =>
      makeBill({ id: 102, invoice_type: 'wholesale', document_kind: 'standard' }),
    );
    const bundle = computed<BillDetailBundle | undefined>(() => ({
      bill: bill.value,
      adjustments: [
        {
          id: 302,
          invoice_no: 'CN-302',
          document_kind: 'credit_note',
          due_amount: 0,
        } as BillAdjustmentRow,
      ],
    } as unknown as BillDetailBundle));

    const state = useBillVendorRefundPage({
      routeBillId,
      creditNoteIdFromQuery,
      bill,
      bundle,
    });

    expect(state.canRecordVendorRefund.value).toBe(false);
    expect(state.openCreditNoteOptions.value).toHaveLength(0);
  });
});
