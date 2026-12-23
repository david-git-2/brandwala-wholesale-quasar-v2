<template>
  <q-page class="q-pa-sm page-fixed-layout column no-wrap">
    <header class="row items-center q-gutter-sm q-pb-sm flex-shrink-0">
      <span class="text-h6 col">
        {{ isEditMode ? 'Edit AP bill' : 'Create AP bill' }}{{ storeName ? ` — ${storeName}` : '' }}
      </span>
      <div
        v-if="storeName && displayLines.length"
        class="row items-center q-gutter-md q-mr-sm text-body2"
      >
        <span>
          Items: <strong class="font-mono">{{ currencyCode }} {{ selectedItemsTotal.toFixed(2) }}</strong>
        </span>
        <span v-if="normalizedShippingFee > 0">
          Shipping: <strong class="font-mono">{{ currencyCode }} {{ normalizedShippingFee.toFixed(2) }}</strong>
        </span>
        <span v-if="normalizedTaxFee > 0">
          Tax: <strong class="font-mono">{{ currencyCode }} {{ normalizedTaxFee.toFixed(2) }}</strong>
        </span>
        <span v-if="normalizedOtherFee > 0">
          Other: <strong class="font-mono">{{ currencyCode }} {{ normalizedOtherFee.toFixed(2) }}</strong>
        </span>
        <span class="text-subtitle1">
          Total: <strong class="font-mono">{{ currencyCode }} {{ grandTotal.toFixed(2) }}</strong>
        </span>
      </div>
      <TfBtn
        v-if="storeName && displayLines.length"
        variant="primary"
        size="md"
        icon="ph ph-receipt"
        :label="isEditMode ? 'Save draft bill' : 'Create draft bill'"
        :loading="saveMutation.isPending.value"
        :disable="!canSubmit"
        @click="onSubmitBill"
      />
    </header>

    <div v-if="isEditMode && billQuery.isPending.value" class="col flex flex-center">
      <q-spinner color="primary" size="32px" />
    </div>

    <TfEmptyState
      v-else-if="!storeName"
      class="col"
      title="No store selected"
      message="Go back to Store AP bills and select a store first."
      icon="ph ph-storefront"
    />

    <template v-else>
      <q-card flat bordered class="q-pa-md q-mb-sm flex-shrink-0">
        <div class="row items-center q-col-gutter-md">
          <q-select
            v-model="selectedSupplierId"
            class="pp-store-ap-bill-create__supplier col-auto"
            dense
            outlined
            options-dense
            emit-value
            map-options
            clearable
            option-value="id"
            option-label="name"
            label="Supplier"
            :options="supplierOptions"
            :loading="suppliersQuery.isPending.value"
          />
          <q-select
            v-model="currencyCode"
            class="pp-store-ap-bill-create__currency col-auto"
            dense
            outlined
            options-dense
            emit-value
            map-options
            label="Bill currency"
            :options="currencyOptions"
          />
          <q-input
            v-model.number="shippingFee"
            type="number"
            class="pp-store-ap-bill-create__shipping col-auto"
            dense
            outlined
            :min="0"
            step="any"
            input-class="text-right font-mono"
            label="Shipping fee"
          />
          <q-input
            v-model.number="taxFee"
            type="number"
            class="pp-store-ap-bill-create__shipping col-auto"
            dense
            outlined
            :min="0"
            step="any"
            input-class="text-right font-mono"
            label="Tax / VAT"
          />
          <q-input
            v-model.number="otherFee"
            type="number"
            class="pp-store-ap-bill-create__shipping col-auto"
            dense
            outlined
            :min="0"
            step="any"
            input-class="text-right font-mono"
            label="Other fee"
          />
          <q-input
            v-model="note"
            class="col min-width-0"
            dense
            outlined
            label="Note (shop URL / store)"
          />
        </div>
      </q-card>

      <div v-if="processingLinesQuery.isPending.value" class="col flex flex-center">
        <q-spinner color="primary" size="32px" />
      </div>

      <TfEmptyState
        v-else-if="!displayLines.length"
        class="col"
        title="No processing items"
        message="There are no items with status processing for this store."
        icon="ph ph-package"
      />

      <q-card v-else flat bordered class="col min-h-0 column no-wrap">
        <q-markup-table flat dense class="col-scroll">
          <thead>
            <tr>
              <th class="text-center pp-store-ap-bill-create__check-col">
                <q-checkbox
                  dense
                  :model-value="allSelected"
                  :indeterminate="someSelected"
                  aria-label="Select all items"
                  @update:model-value="toggleSelectAll"
                />
              </th>
              <th class="text-left">Item</th>
              <th class="text-right">Remaining qty</th>
              <th class="text-right">Bill qty</th>
              <th class="text-right">Customer order unit price</th>
              <th class="text-right">Web purchase price</th>
              <th class="text-right">Line total</th>
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="line in displayLines"
              :key="line.id"
              :class="{ 'pp-store-ap-bill-create__row--selected': isLineSelected(line.id) }"
            >
              <td class="text-center pp-store-ap-bill-create__check-col">
                <q-checkbox
                  dense
                  :model-value="isLineSelected(line.id)"
                  aria-label="Select item"
                  @update:model-value="() => toggleLineSelection(line)"
                />
              </td>
              <td>
                <div class="row items-center no-wrap q-gutter-sm">
                  <q-avatar v-if="line.image_url" class="pp-store-ap-bill-create__thumb" square>
                    <img :src="line.image_url" alt="" />
                  </q-avatar>
                  <div class="column">
                    <span class="text-body2">
                      {{ line.product_name || line.description || '—' }}
                    </span>
                    <span v-if="line.request_number" class="text-caption text-grey-7">
                      {{ line.request_number }}
                    </span>
                    <span v-if="partialBillMessage(line)" class="text-caption text-warning">
                      {{ partialBillMessage(line) }}
                    </span>
                  </div>
                </div>
              </td>
              <td class="text-right font-mono">{{ ppApBillableQty(line) }}</td>
              <td class="text-right">
                <q-input
                  :model-value="getLineQty(line)"
                  type="number"
                  dense
                  outlined
                  class="pp-store-ap-bill-create__qty"
                  input-class="text-right font-mono"
                  :min="0"
                  step="any"
                  aria-label="Added quantity"
                  @update:model-value="(val) => setLineQty(line.id, val)"
                />
              </td>
              <td class="text-right font-mono">{{ line.unit_price ?? '—' }}</td>
              <td class="text-right">
                <q-input
                  :model-value="getLineWebPrice(line)"
                  type="number"
                  dense
                  outlined
                  class="pp-store-ap-bill-create__price"
                  input-class="text-right font-mono"
                  :min="0"
                  step="any"
                  aria-label="Web purchase price"
                  @update:model-value="(val) => setLineWebPrice(line.id, val)"
                />
              </td>
              <td class="text-right font-mono text-weight-medium">
                {{ selectedLineTotal(line).toFixed(2) }}
              </td>
            </tr>
          </tbody>
        </q-markup-table>
      </q-card>
    </template>
  </q-page>
</template>

<script setup lang="ts">
import { computed, ref, watch } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useMutation, useQuery, useQueryClient } from '@tanstack/vue-query';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { showErrorNotification, showSuccessNotification } from 'src/utils/appFeedback';
import { ppBillsRepository, type PpApBillBundle } from '../repositories/ppBillsRepository';
import { ppPeopleRepository } from '../repositories/ppPeopleRepository';
import { ppPurchaseRequestRepository } from '../repositories/ppPurchaseRequestRepository';
import { ppPurchaseQueryKeys } from '../shared/queryKeys/ppPurchaseQueryKeys';
import { ppApBillableQty } from '../utils/ppApBillMath';
import { buildPpApBillQuantities } from '../utils/ppBillQuantities';
import type { PpOrderLine } from '../types/ppPurchaseRequest';

const route = useRoute();
const router = useRouter();
const authStore = useAuthStore();
const queryClient = useQueryClient();

const tenantId = computed(() => {
  const tenant = authStore.selectedTenant;
  if (!tenant?.id) return null;
  return tenant.parent_id ?? tenant.id;
});

const editBillId = computed(() => {
  const raw = route.params.billId;
  const parsed = typeof raw === 'string' ? Number(raw) : NaN;
  return Number.isFinite(parsed) && parsed > 0 ? parsed : null;
});

const isEditMode = computed(() => editBillId.value != null);

const billQuery = useQuery({
  queryKey: computed(() => ppPurchaseQueryKeys.editApBill(tenantId.value, editBillId.value)),
  queryFn: () => {
    const id = tenantId.value;
    const bId = editBillId.value;
    if (id == null || bId == null) throw new Error('Missing bill id');
    return ppBillsRepository.getApBill(id, bId);
  },
  enabled: computed(() => tenantId.value != null && editBillId.value != null),
});

const storeName = computed(() => {
  const raw = route.query.store;
  if (typeof raw === 'string' && raw.trim()) return raw.trim();
  const fromBill = billQuery.data.value?.bill.store_host;
  return typeof fromBill === 'string' && fromBill.trim() ? fromBill.trim() : null;
});

const currencyOptions = [
  { label: 'BDT', value: 'BDT' },
  { label: 'GBP', value: 'GBP' },
  { label: 'USD', value: 'USD' },
] as const;

const currencyCode = ref<string>('BDT');
const selectedSupplierId = ref<number | null>(null);
const shippingFee = ref<number>(0);
const taxFee = ref<number>(0);
const otherFee = ref<number>(0);
const note = ref(storeName.value ?? '');
const selectedLineIds = ref<number[]>([]);
const qtyByLineId = ref<Record<number, number>>({});
const webPriceByLineId = ref<Record<number, number>>({});
const initializedEditBillId = ref<number | null>(null);

const suppliersQuery = useQuery({
  queryKey: computed(() => ['pp-store-ap-bill-suppliers', tenantId.value] as const),
  queryFn: () => {
    const id = tenantId.value;
    if (id == null) return Promise.resolve([]);
    return ppPeopleRepository.listGroups(id, 'supplier');
  },
  enabled: computed(() => tenantId.value != null),
});

const supplierOptions = computed(() => suppliersQuery.data.value ?? []);

watch(
  storeName,
  (val) => {
    if (val && !note.value.trim()) {
      note.value = val;
    }
  },
  { immediate: true },
);

watch(
  () => billQuery.data.value,
  (bundle) => {
    if (!bundle || initializedEditBillId.value === bundle.bill.bill_id) return;
    initializedEditBillId.value = bundle.bill.bill_id;
    currencyCode.value = bundle.bill.currency_code || 'BDT';
    note.value = bundle.bill.note ?? storeName.value ?? '';
    shippingFee.value = Number(bundle.bill.shipping_fee ?? 0);
    taxFee.value = Number(bundle.bill.tax_fee ?? 0);
    otherFee.value = Number(bundle.bill.other_fee ?? 0);
    selectedSupplierId.value =
      bundle.bill.pp_supplier_group_id ?? bundle.lines[0]?.pp_supplier_group_id ?? null;

    const nextIds: number[] = [];
    const nextQty: Record<number, number> = { ...qtyByLineId.value };
    const nextPrice: Record<number, number> = { ...webPriceByLineId.value };
    for (const line of bundle.lines) {
      nextIds.push(line.id);
      nextQty[line.id] = Number(line.placed_qty ?? line.needed_qty ?? 0);
      nextPrice[line.id] = Number(line.web_purchase_price ?? line.unit_price ?? 0);
    }
    selectedLineIds.value = nextIds;
    qtyByLineId.value = nextQty;
    webPriceByLineId.value = nextPrice;
  },
  { immediate: true },
);

const processingLinesQuery = useQuery({
  queryKey: computed(
    () => ['pp-store-ap-bill-processing-lines', tenantId.value, storeName.value] as const,
  ),
  queryFn: () => {
    const id = tenantId.value;
    const store = storeName.value;
    if (id == null || !store) return Promise.resolve([] as PpOrderLine[]);
    return ppPurchaseRequestRepository.listLinesForStaff(id, {
      url_hosts: [store],
      placement_statuses: ['processing'],
    } as any);
  },
  enabled: computed(() => tenantId.value != null && storeName.value != null),
});

const displayLines = computed(() => {
  const proc = (processingLinesQuery.data.value ?? []).filter(
    (line) => ppApBillableQty(line) > 0,
  );
  if (!isEditMode.value) return proc;
  const billLines = billQuery.data.value?.lines ?? [];
  const byId = new Map<number, PpOrderLine>();
  for (const line of billLines) byId.set(line.id, line);
  for (const line of proc) {
    if (!byId.has(line.id)) byId.set(line.id, line);
  }
  return Array.from(byId.values());
});

function partialBillMessage(line: PpOrderLine): string | null {
  const billed = Number(line.ap_billed_qty ?? 0);
  if (billed <= 0) return null;
  const total = Number(line.placed_qty ?? line.needed_qty ?? 0);
  if (ppApBillableQty(line) >= total) return null;
  return `${billed} of ${total} already in another bill`;
}

watch(displayLines, (lines) => {
  const nextQty: Record<number, number> = { ...qtyByLineId.value };
  const nextPrice: Record<number, number> = { ...webPriceByLineId.value };
  for (const line of lines) {
    if (nextQty[line.id] == null) {
      const billable = ppApBillableQty(line);
      nextQty[line.id] = billable > 0 ? billable : Number(line.placed_qty ?? line.needed_qty ?? 0);
    }
    if (nextPrice[line.id] == null) {
      nextPrice[line.id] = Number(line.web_purchase_price ?? line.unit_price ?? 0);
    }
  }
  qtyByLineId.value = nextQty;
  webPriceByLineId.value = nextPrice;
});

const isLineSelected = (lineId: number) => selectedLineIds.value.includes(lineId);

const allSelected = computed(
  () =>
    displayLines.value.length > 0 &&
    displayLines.value.every((line) => selectedLineIds.value.includes(line.id)),
);

const someSelected = computed(
  () =>
    displayLines.value.some((line) => selectedLineIds.value.includes(line.id)) &&
    !allSelected.value,
);

const toggleSelectAll = (val: boolean) => {
  if (!val) {
    selectedLineIds.value = [];
    return;
  }
  selectedLineIds.value = displayLines.value.map((l) => l.id);
};

const toggleLineSelection = (line: PpOrderLine) => {
  if (isLineSelected(line.id)) {
    selectedLineIds.value = selectedLineIds.value.filter((id) => id !== line.id);
    return;
  }
  selectedLineIds.value = [...selectedLineIds.value, line.id];
  if (qtyByLineId.value[line.id] == null) {
    const billable = ppApBillableQty(line);
    qtyByLineId.value = {
      ...qtyByLineId.value,
      [line.id]: billable > 0 ? billable : Number(line.placed_qty ?? line.needed_qty ?? 0),
    };
  }
};

const getLineQty = (line: PpOrderLine) => qtyByLineId.value[line.id] ?? ppApBillableQty(line);

const setLineQty = (lineId: number, val: string | number | null) => {
  const parsed = Number(val ?? 0);
  qtyByLineId.value = {
    ...qtyByLineId.value,
    [lineId]: Number.isFinite(parsed) && parsed >= 0 ? parsed : 0,
  };
};

const getLineWebPrice = (line: PpOrderLine) =>
  webPriceByLineId.value[line.id] ?? Number(line.web_purchase_price ?? line.unit_price ?? 0);

const setLineWebPrice = (lineId: number, val: string | number | null) => {
  const parsed = Number(val ?? 0);
  webPriceByLineId.value = {
    ...webPriceByLineId.value,
    [lineId]: Number.isFinite(parsed) && parsed >= 0 ? parsed : 0,
  };
};

const selectedLineTotal = (line: PpOrderLine) => {
  const qty = getLineQty(line);
  const price = getLineWebPrice(line);
  return (Number.isFinite(price) ? price : 0) * (Number.isFinite(qty) ? qty : 0);
};

const selectedLines = computed(() =>
  displayLines.value.filter((l) => selectedLineIds.value.includes(l.id)),
);

const selectedItemsTotal = computed(() =>
  selectedLines.value.reduce((sum, line) => sum + selectedLineTotal(line), 0),
);

const normalizeFee = (raw: number | null | undefined) => {
  const val = Number(raw ?? 0);
  return Number.isFinite(val) && val > 0 ? val : 0;
};

const normalizedShippingFee = computed(() => normalizeFee(shippingFee.value));
const normalizedTaxFee = computed(() => normalizeFee(taxFee.value));
const normalizedOtherFee = computed(() => normalizeFee(otherFee.value));

const grandTotal = computed(
  () =>
    selectedItemsTotal.value +
    normalizedShippingFee.value +
    normalizedTaxFee.value +
    normalizedOtherFee.value,
);

const canSubmit = computed(() => {
  if (!selectedLines.value.length) return false;
  if (
    Number(shippingFee.value ?? 0) < 0 ||
    Number(taxFee.value ?? 0) < 0 ||
    Number(otherFee.value ?? 0) < 0
  ) {
    return false;
  }
  return selectedLines.value.every((line) => getLineQty(line) > 0 && getLineWebPrice(line) > 0);
});

const goBack = () => {
  void router.push({
    name: 'proxy-purchase-store-ap-bill-page',
    query: storeName.value ? { store: storeName.value } : undefined,
  });
};

let latestSaveSeq = 0;

const saveMutation = useMutation({
  mutationFn: async () => {
    const id = tenantId.value;
    if (id == null) throw new Error('No active tenant');
    const seq = ++latestSaveSeq;
    const working = selectedLines.value.map((line) => ({
      ...line,
      placed_qty: getLineQty(line),
    }));
    const lineIds = working.map((l) => l.id);
    if (selectedSupplierId.value != null) {
      await ppPurchaseRequestRepository.bulkUpdateLinesForStaff(id, lineIds, {
        pp_supplier_group_id: selectedSupplierId.value,
      });
    }
    const quantities = buildPpApBillQuantities(working);
    const webPurchasePrices: Record<string, number> = {};
    for (const line of working) {
      webPurchasePrices[String(line.id)] = getLineWebPrice(line);
    }
    const currency = currencyCode.value;
    const noteText = note.value;
    const shipping = normalizedShippingFee.value;
    const tax = normalizedTaxFee.value;
    const other = normalizedOtherFee.value;
    const supplierId = selectedSupplierId.value;

    const res =
      editBillId.value != null
        ? await ppBillsRepository.updateApBillDraft(
            id,
            editBillId.value,
            lineIds,
            currency,
            noteText,
            null,
            quantities,
            webPurchasePrices,
            shipping,
            tax,
            other,
          )
        : await ppBillsRepository.createApBillFromLines(
            id,
            lineIds,
            currency,
            noteText,
            quantities,
            webPurchasePrices,
            shipping,
            tax,
            other,
          );
    return { res, tId: id, seq, currency, noteText, shipping, tax, other, supplierId, working };
  },
  onSuccess: async ({
    res,
    tId,
    seq,
    currency,
    noteText,
    shipping,
    tax,
    other,
    supplierId,
    working,
  }) => {
    if (seq !== latestSaveSeq) return;
    if (!res || typeof res !== 'object' || res.bill_id == null) {
      if (editBillId.value != null) {
        // bandwidth-ok: fallback refetch when save returns empty response
        await queryClient.invalidateQueries({
          queryKey: ppPurchaseQueryKeys.editApBill(tId, editBillId.value),
        });
      }
      return;
    }
    const actionLabel = isEditMode.value ? 'updated' : 'created';
    showSuccessNotification(`Draft bill ${res.invoice_no || `#${res.bill_id}`} ${actionLabel}.`);
    queryClient.setQueryData<PpApBillBundle | undefined>(
      ppPurchaseQueryKeys.editApBill(tId, res.bill_id),
      (prev) =>
        prev
          ? {
              ...prev,
              bill: {
                ...prev.bill,
                bill_id: res.bill_id,
                invoice_no: res.invoice_no ?? prev.bill.invoice_no,
                status: res.status ?? prev.bill.status,
                currency_code: currency,
                note: noteText.trim() || null,
                total_amount: res.total_amount ?? prev.bill.total_amount,
                due_amount: res.due_amount ?? prev.bill.due_amount,
                pp_supplier_group_id:
                  res.pp_supplier_group_id ?? supplierId ?? prev.bill.pp_supplier_group_id ?? null,
                shipping_fee: res.shipping_fee ?? shipping,
                tax_fee: res.tax_fee ?? tax,
                other_fee: res.other_fee ?? other,
              },
              lines: working,
            }
          : prev,
    );
    await Promise.all([
      queryClient.invalidateQueries({
        queryKey: ['pp-purchase-config-ap-bills'],
        refetchType: 'none',
      }),
      queryClient.invalidateQueries({
        queryKey: ['pp-purchase-edit-ap-bill'],
        refetchType: 'none',
      }),
      queryClient.invalidateQueries({
        queryKey: ['pp-store-ap-bill-store-lines'],
        refetchType: 'none',
      }),
      queryClient.invalidateQueries({
        queryKey: ['pp-store-ap-bill-processing-lines'],
        refetchType: 'none',
      }),
    ]);
    goBack();
  },
  onError: (err) => {
    showErrorNotification(err instanceof Error ? err.message : 'Failed to save AP bill');
  },
});

const onSubmitBill = () => {
  if (!canSubmit.value || saveMutation.isPending.value) return;
  saveMutation.mutate();
};
</script>

<style scoped>
.pp-store-ap-bill-create__supplier {
  min-width: 200px;
}

.pp-store-ap-bill-create__currency {
  min-width: 120px;
}

.pp-store-ap-bill-create__shipping {
  width: 140px;
}

.pp-store-ap-bill-create__check-col {
  width: 44px;
}

.pp-store-ap-bill-create__thumb {
  width: 1in;
  height: 1in;
  border-radius: 6px;
  flex-shrink: 0;
}

.pp-store-ap-bill-create__thumb :deep(img) {
  object-fit: cover;
}

.pp-store-ap-bill-create__qty,
.pp-store-ap-bill-create__price {
  width: 96px;
  margin-left: auto;
}

.pp-store-ap-bill-create__row--selected {
  background: rgba(var(--q-primary-rgb, 25, 118, 210), 0.06);
}
</style>
