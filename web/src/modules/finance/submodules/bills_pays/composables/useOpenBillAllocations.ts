import { computed, ref, watch, type Ref } from 'vue';
import { billsRepository } from '../repositories/billsRepository';
import { fifoFillByOldest } from '../utils/fifoBillAlloc';

export type OpenBillAllocRow = {
  id: number;
  invoice_no: string;
  due_amount: number;
  invoice_date: string | null;
  selected: boolean;
  allocAmount: number;
};

export function useOpenBillAllocations(
  booksTenantId: Ref<number>,
  profileId: Ref<number | null>,
  invoiceType: Ref<'ar' | 'ap' | null>,
  enabled: Ref<boolean>,
) {
  const loading = ref(false);
  const rows = ref<OpenBillAllocRow[]>([]);

  const load = async () => {
    const pid = profileId.value;
    const parentId = booksTenantId.value;
    if (!pid || !parentId || !enabled.value) {
      rows.value = [];
      return;
    }
    loading.value = true;
    try {
      const { data } = await billsRepository.listBills({
        tenantId: parentId,
        profileId: pid,
        invoiceStatus: 'issued',
        quickFilter: 'unpaid',
        invoiceType: invoiceType.value === 'ap' ? 'ap' : undefined,
        arSide: invoiceType.value === 'ap' ? 'we_owe' : 'they_owe',
        orderBy: 'invoice_date ASC, id ASC',
        pageSize: 100,
      });
      rows.value = data.map((b) => ({
        id: b.id,
        invoice_no: b.invoice_no ?? `#${b.id}`,
        due_amount: Number(b.due_amount) || 0,
        invoice_date: b.invoice_date || null,
        selected: false,
        allocAmount: Number(b.due_amount) || 0,
      }));
    } finally {
      loading.value = false;
    }
  };

  watch([profileId, invoiceType, enabled], () => {
    void load();
  });

  const selectedAllocations = computed(() =>
    rows.value
      .filter((b) => b.selected && (Number(b.allocAmount) || 0) > 0)
      .map((b) => ({ bill_id: b.id, amount: Number(b.allocAmount) || 0 })),
  );

  const allocTotal = computed(() =>
    selectedAllocations.value.reduce((s, a) => s + a.amount, 0),
  );

  const fillOldestFirst = (cashTotal: number) => {
    const filled = fifoFillByOldest(rows.value, cashTotal);
    for (const bill of rows.value) {
      const take = filled.get(bill.id) ?? 0;
      bill.selected = take > 0;
      bill.allocAmount = take;
    }
  };

  return {
    loading,
    rows,
    load,
    selectedAllocations,
    allocTotal,
    fillOldestFirst,
  };
}
