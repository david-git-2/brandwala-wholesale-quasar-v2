<template>
  <q-page class="q-pa-sm page-fixed-layout column no-wrap overflow-hidden">
    <header class="row items-center justify-between q-pb-sm flex-shrink-0 q-gutter-sm">
      <div>
        <h1 class="text-h6 q-ma-none">AR Cargo Bills</h1>
        <p class="text-caption q-ma-none tf-ar-cargo__muted">
          Calculate customer cargo bills from weight (kg), cargo rate/kg, and conversion rate into BDT.
        </p>
      </div>
      <TfBtn
        variant="tertiary"
        size="sm"
        icon="ph ph-arrow-left"
        label="Back to Proxy Purchase"
        :to="{ name: 'proxy-purchase-home-page' }"
      />
    </header>

    <q-splitter
      v-model="splitterModel"
      :limits="[20, 45]"
      class="col overflow-hidden"
    >
      <template #before>
        <div class="q-pr-md full-height column no-wrap overflow-hidden">
          <div class="q-pb-sm column q-gutter-xs">
            <q-select
              v-model="selectedCustomerId"
              dense
              outlined
              options-dense
              clearable
              use-input
              input-debounce="0"
              emit-value
              map-options
              label="Filter by customer"
              :options="filteredCustomerOptions"
              :loading="filterOptionsQuery.isPending.value"
              @filter="onFilterCustomers"
            />
            <div class="row items-center justify-between q-pt-xs">
              <div class="row items-center q-gutter-xs">
                <span class="text-subtitle2">AR Cargo Bills</span>
                <span class="text-caption tf-ar-cargo__muted">({{ bills.length }})</span>
              </div>
              <TfBtn
                variant="primary"
                size="sm"
                icon="ph ph-plus"
                label="Create cargo bill"
                @click="enterCreateMode"
              />
            </div>
          </div>
          <q-separator />

          <TfSkeletonRows v-if="billsQuery.isPending.value" :rows="6" :cols="1" class="q-py-sm" />

          <q-list
            v-else-if="bills.length > 0"
            separator
            class="col overflow-auto"
          >
            <q-item
              v-for="b in bills"
              :key="b.bill_id"
              clickable
              :active="!isCreateMode && selectedBillId === b.bill_id"
              active-class="tf-ar-cargo__row--active"
              @click="selectBill(b.bill_id)"
            >
              <q-item-section>
                <q-item-label class="text-weight-medium font-mono">
                  {{ b.invoice_no || `#${b.bill_id}` }}
                </q-item-label>
                <q-item-label caption class="tf-ar-cargo__muted">
                  {{ b.customer_group_name || 'Customer' }}
                  <span v-if="b.meta?.weight_kg != null">· {{ b.meta.weight_kg }} kg</span>
                  · {{ b.currency_code }} {{ b.total_amount.toFixed(2) }}
                </q-item-label>
                <q-item-label v-if="b.bundles.length > 0" caption>
                  <q-badge
                    v-for="bnd in b.bundles"
                    :key="bnd.bundle_id"
                    outline
                    color="secondary"
                    class="q-mr-xs"
                    :label="bnd.bundle_no || `Bundle #${bnd.bundle_id}`"
                  />
                </q-item-label>
              </q-item-section>
              <q-item-section side>
                <TfStatusBadge :status="b.status" :label="b.status" />
              </q-item-section>
            </q-item>
          </q-list>

          <TfEmptyState
            v-else
            icon="ph ph-airplane-takeoff"
            title="No AR cargo bills"
            message="Click Create cargo bill to calculate a customer cargo bill in BDT."
            class="q-py-lg"
          />
        </div>
      </template>

      <template #after>
        <div class="q-pl-md full-height column no-wrap overflow-auto">
          <!-- CREATE MODE -->
          <template v-if="isCreateMode">
            <div class="row items-center justify-between q-gutter-sm q-pb-sm">
              <div>
                <div class="text-subtitle1 text-weight-medium">Create AR Cargo Bill</div>
                <div class="text-caption tf-ar-cargo__muted">
                  Weight (kg) × Cargo rate/kg × Conversion rate = Bill total (BDT).
                </div>
              </div>
              <div class="row items-center q-gutter-xs">
                <TfBtn variant="tertiary" size="sm" label="Cancel" @click="isCreateMode = false" />
                <TfBtn
                  variant="primary"
                  size="sm"
                  icon="ph ph-receipt"
                  label="Create draft cargo bill"
                  :loading="createMutation.isPending.value"
                  :disable="!canCreate"
                  @click="onCreateSubmit"
                />
              </div>
            </div>
            <q-separator />

            <div class="q-pt-md q-gutter-md">
              <q-card flat bordered class="q-pa-md">
                <div class="row q-col-gutter-md wrap">
                  <div class="col-12 col-sm-6">
                    <q-select
                      v-model="formCustomerId"
                      dense
                      outlined
                      options-dense
                      use-input
                      input-debounce="0"
                      emit-value
                      map-options
                      label="Customer"
                      :options="filteredCustomerOptions"
                      @filter="onFilterCustomers"
                    />
                  </div>
                  <div class="col-12 col-sm-3">
                    <q-input
                      v-model="formInvoiceDate"
                      type="date"
                      dense
                      outlined
                      label="Invoice date"
                    />
                  </div>
                  <div class="col-12 col-sm-3">
                    <q-select
                      v-model="formCurrency"
                      dense
                      outlined
                      options-dense
                      emit-value
                      map-options
                      label="Rate currency"
                      :options="currencyOptions"
                      :loading="loadingCurrencies"
                    />
                  </div>
                  <div class="col-12 col-sm-4">
                    <q-input
                      v-model.number="formWeightKg"
                      type="number"
                      dense
                      outlined
                      label="Weight"
                      suffix="kg"
                      :min="0"
                      step="any"
                    />
                  </div>
                  <div class="col-12 col-sm-4">
                    <q-input
                      v-model.number="formRatePerKg"
                      type="number"
                      dense
                      outlined
                      :label="`Cargo rate per kg (${formCurrency})`"
                      :min="0"
                      step="any"
                    />
                  </div>
                  <div class="col-12 col-sm-4">
                    <q-input
                      v-model.number="formFxRate"
                      type="number"
                      dense
                      outlined
                      :label="`BDT per 1 ${formCurrency}`"
                      :disable="formCurrency === 'BDT'"
                      :min="0"
                      step="any"
                    />
                  </div>
                  <div class="col-12">
                    <q-input v-model="formNote" dense outlined label="Note (optional)" />
                  </div>
                </div>

                <q-separator class="q-my-md" />
                <div class="row q-gutter-lg text-body2">
                  <span>
                    Cargo subtotal ({{ formCurrency }}):
                    <strong class="font-mono">
                      {{ txnSubtotal.toFixed(2) }} {{ formCurrency }}
                    </strong>
                  </span>
                  <span class="text-subtitle2">
                    Bill total (BDT):
                    <strong class="font-mono text-primary">
                      {{ bdtTotal.toFixed(2) }} BDT
                    </strong>
                  </span>
                </div>
              </q-card>
            </div>
          </template>

          <!-- EDIT / VIEW MODE -->
          <template v-else-if="selectedBillId != null">
            <TfSkeletonRows v-if="detailQuery.isPending.value" :rows="5" :cols="2" class="q-py-md" />

            <template v-else-if="detail">
              <div class="row items-center justify-between q-gutter-sm q-pb-sm">
                <div>
                  <div class="text-subtitle1 text-weight-medium font-mono">
                    {{ detail.bill.invoice_no || `Bill #${detail.bill.bill_id}` }}
                  </div>
                  <div class="row items-center q-gutter-xs q-mt-xs">
                    <TfStatusBadge :status="detail.bill.status" :label="detail.bill.status" />
                    <span class="text-caption tf-ar-cargo__muted">
                      · {{ detail.bill.customer_group_name || 'Customer' }}
                      · BDT {{ detail.bill.total_amount.toFixed(2) }}
                    </span>
                  </div>
                </div>
                <div class="row items-center q-gutter-xs">
                  <TfBtn
                    v-if="isEditDraft"
                    variant="primary"
                    size="sm"
                    icon="ph ph-floppy-disk"
                    label="Save draft"
                    :loading="updateMutation.isPending.value"
                    :disable="!canUpdate"
                    @click="onUpdateSubmit"
                  />
                  <TfBtn
                    variant="tertiary"
                    size="sm"
                    icon="ph ph-arrow-square-out"
                    label="Open in Bills"
                    @click="openInBills(detail.bill.bill_id)"
                  />
                </div>
              </div>
              <q-separator />

              <div class="q-pt-md q-gutter-md">
                <q-card flat bordered class="q-pa-md">
                  <div class="row q-col-gutter-md wrap">
                    <div class="col-12 col-sm-4">
                      <q-input
                        v-model.number="formWeightKg"
                        type="number"
                        dense
                        outlined
                        label="Weight"
                        suffix="kg"
                        :readonly="!isEditDraft"
                        :min="0"
                        step="any"
                      />
                    </div>
                    <div class="col-12 col-sm-4">
                      <q-select
                        v-model="formCurrency"
                        dense
                        outlined
                        options-dense
                        emit-value
                        map-options
                        label="Rate currency"
                        :options="currencyOptions"
                        :readonly="!isEditDraft"
                      />
                    </div>
                    <div class="col-12 col-sm-4">
                      <q-input
                        v-model.number="formRatePerKg"
                        type="number"
                        dense
                        outlined
                        :label="`Cargo rate per kg (${formCurrency})`"
                        :readonly="!isEditDraft"
                        :min="0"
                        step="any"
                      />
                    </div>
                    <div class="col-12 col-sm-4">
                      <q-input
                        v-model.number="formFxRate"
                        type="number"
                        dense
                        outlined
                        :label="`BDT per 1 ${formCurrency}`"
                        :readonly="!isEditDraft || formCurrency === 'BDT'"
                        :min="0"
                        step="any"
                      />
                    </div>
                    <div class="col-12 col-sm-4">
                      <q-input
                        v-model="formInvoiceDate"
                        type="date"
                        dense
                        outlined
                        label="Invoice date"
                        :readonly="!isEditDraft"
                      />
                    </div>
                    <div class="col-12 col-sm-4">
                      <q-input
                        v-model="formNote"
                        dense
                        outlined
                        label="Note"
                        :readonly="!isEditDraft"
                      />
                    </div>
                  </div>

                  <q-separator class="q-my-md" />
                  <div class="row q-gutter-lg text-body2">
                    <span>
                      Cargo subtotal ({{ formCurrency }}):
                      <strong class="font-mono">
                        {{ txnSubtotal.toFixed(2) }} {{ formCurrency }}
                      </strong>
                    </span>
                    <span class="text-subtitle2">
                      Bill total (BDT):
                      <strong class="font-mono text-primary">
                        {{ bdtTotal.toFixed(2) }} BDT
                      </strong>
                    </span>
                  </div>
                </q-card>

                <PpBillBundlePanel
                  v-if="tenantId != null"
                  :tenant-id="tenantId"
                  :bill-id="detail.bill.bill_id"
                  :counterparty-profile-id="detail.bill.counterparty_profile_id"
                  :customer-name="detail.bill.customer_group_name"
                  :initial-bundle-id="detail.bundles?.[0]?.bundle_id ?? null"
                />
              </div>
            </template>
          </template>

          <TfEmptyState
            v-else
            icon="ph ph-airplane-takeoff"
            title="Select an AR cargo bill or create a new one"
            message="Choose a cargo bill on the left or click Create cargo bill."
            class="col"
          />
        </div>
      </template>
    </q-splitter>
  </q-page>
</template>

<script setup lang="ts">
import { computed, ref, watch } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useMutation, useQuery, useQueryClient } from '@tanstack/vue-query';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';
import TfSkeletonRows from 'src/components/ui/TfSkeletonRows.vue';
import TfStatusBadge from 'src/components/ui/TfStatusBadge.vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { useGlobalCurrenciesQuery } from 'src/modules/tenant/submodules/global_reference/composables/useGlobalReferenceQuery';
import { billDetailRoute } from 'src/modules/finance/submodules/bills_pays/utils/billRoutes';
import { showErrorNotification, showSuccessNotification } from 'src/utils/appFeedback';
import PpBillBundlePanel from '../components/PpBillBundlePanel.vue';
import { usePpStaffOrderLineFilterOptionsQuery } from '../composables/usePpStaffOrderLineFilterOptionsQuery';
import { ppBillsRepository } from '../repositories/ppBillsRepository';
import { ppPurchaseQueryKeys } from '../shared/queryKeys/ppPurchaseQueryKeys';

const route = useRoute();
const router = useRouter();
const authStore = useAuthStore();
const queryClient = useQueryClient();

const splitterModel = ref(30);
const selectedCustomerId = ref<number | null>(null);
const customerSearch = ref('');
const selectedBillId = ref<number | null>(null);
const isCreateMode = ref(false);

const formCustomerId = ref<number | null>(null);
const formWeightKg = ref<number>(0);
const formCurrency = ref<string>('GBP');
const formRatePerKg = ref<number>(0);
const formFxRate = ref<number>(1);
const formInvoiceDate = ref<string>(new Date().toISOString().slice(0, 10));
const formNote = ref<string>('');

const tenantId = computed(() => {
  const tenant = authStore.selectedTenant;
  if (!tenant?.id) return null;
  return tenant.parent_id ?? tenant.id;
});

const filterOptionsQuery = usePpStaffOrderLineFilterOptionsQuery(
  computed(() => tenantId.value != null),
);
const { data: currencies, isLoading: loadingCurrencies } = useGlobalCurrenciesQuery();

const currencyOptions = computed(() =>
  (currencies.value ?? []).map((c) => ({
    value: c.code,
    label: `${c.code} — ${c.name}`,
  })),
);

const allCustomerOptions = computed(() =>
  (filterOptionsQuery.data.value?.customer_groups ?? []).map((g) => ({
    label: g.name,
    value: g.id,
  })),
);

const filteredCustomerOptions = computed(() => {
  const needle = customerSearch.value.trim().toLowerCase();
  if (!needle) return allCustomerOptions.value;
  return allCustomerOptions.value.filter((o) => o.label.toLowerCase().includes(needle));
});

const onFilterCustomers = (val: string, update: (fn: () => void) => void) => {
  update(() => {
    customerSearch.value = val;
  });
};

const effectiveFxRate = computed(() =>
  formCurrency.value === 'BDT' ? 1 : Math.max(0, Number(formFxRate.value) || 0),
);

const txnSubtotal = computed(() => {
  const w = Math.max(0, Number(formWeightKg.value) || 0);
  const r = Math.max(0, Number(formRatePerKg.value) || 0);
  return w * r;
});

const bdtTotal = computed(() => txnSubtotal.value * effectiveFxRate.value);

const billsQuery = useQuery({
  queryKey: computed(() =>
    ppPurchaseQueryKeys.arBillsList(
      tenantId.value,
      selectedCustomerId.value,
      'proxy_purchase_ar_cargo',
    ),
  ),
  queryFn: async () => {
    const id = tenantId.value;
    if (id == null) return [];
    return ppBillsRepository.listArBills(
      id,
      selectedCustomerId.value,
      null,
      'proxy_purchase_ar_cargo',
    );
  },
  enabled: computed(() => tenantId.value != null),
});

const bills = computed(() => billsQuery.data.value ?? []);

const selectBill = (billId: number) => {
  isCreateMode.value = false;
  selectedBillId.value = billId;
};

const enterCreateMode = () => {
  isCreateMode.value = true;
  formCustomerId.value = selectedCustomerId.value;
  formWeightKg.value = 0;
  formCurrency.value = 'GBP';
  formRatePerKg.value = 0;
  formFxRate.value = 1;
  formInvoiceDate.value = new Date().toISOString().slice(0, 10);
  formNote.value = '';
};

const detailQuery = useQuery({
  queryKey: computed(() => ppPurchaseQueryKeys.arCargoBill(tenantId.value, selectedBillId.value)),
  queryFn: async () => {
    const id = tenantId.value;
    if (id == null || selectedBillId.value == null) return null;
    return ppBillsRepository.getArCargoBill(id, selectedBillId.value);
  },
  enabled: computed(
    () => !isCreateMode.value && tenantId.value != null && selectedBillId.value != null,
  ),
});

const detail = computed(() => detailQuery.data.value ?? null);
const isEditDraft = computed(() => detail.value?.bill.status === 'draft');

watch(
  () => detail.value,
  (d) => {
    if (!d) return;
    const meta = d.bill.meta ?? {};
    formCustomerId.value = d.bill.pp_customer_group_id;
    formWeightKg.value = Number(meta.weight_kg ?? 0);
    formCurrency.value =
      typeof meta.txn_currency_code === 'string' ? meta.txn_currency_code : 'BDT';
    formRatePerKg.value = Number(meta.cargo_rate_per_kg ?? 0);
    formFxRate.value = Number(meta.books_exchange_rate ?? 1);
    formInvoiceDate.value = d.bill.invoice_date ?? '';
    formNote.value = d.bill.note ?? '';
  },
  { immediate: true },
);

const canCreate = computed(
  () =>
    tenantId.value != null &&
    formCustomerId.value != null &&
    Number(formWeightKg.value) > 0 &&
    Number(formRatePerKg.value) > 0 &&
    effectiveFxRate.value > 0,
);

const canUpdate = computed(
  () =>
    isEditDraft.value &&
    tenantId.value != null &&
    selectedBillId.value != null &&
    Number(formWeightKg.value) > 0 &&
    Number(formRatePerKg.value) > 0 &&
    effectiveFxRate.value > 0,
);

const createMutation = useMutation({
  mutationFn: async () => {
    const id = tenantId.value;
    const cid = formCustomerId.value;
    if (id == null || cid == null) throw new Error('Customer required');
    return ppBillsRepository.createArCargoBill({
      tenantId: id,
      customerGroupId: cid,
      weightKg: Number(formWeightKg.value),
      cargoRatePerKg: Number(formRatePerKg.value),
      txnCurrencyCode: formCurrency.value,
      booksExchangeRate: effectiveFxRate.value,
      note: formNote.value,
      invoiceDate: formInvoiceDate.value || null,
    });
  },
  onSuccess: async (res) => {
    showSuccessNotification(
      `Created draft AR cargo bill ${res.invoice_no ?? `#${res.bill_id}`}.`,
    );
    isCreateMode.value = false;
    selectedBillId.value = res.bill_id;
    await queryClient.invalidateQueries({
      queryKey: ['pp-purchase-ar-bills-list', tenantId.value],
    });
  },
  onError: (err: unknown) => {
    showErrorNotification(err instanceof Error ? err.message : 'Could not create cargo bill.');
  },
});

const updateMutation = useMutation({
  mutationFn: async () => {
    const id = tenantId.value;
    const bid = selectedBillId.value;
    if (id == null || bid == null) throw new Error('Missing bill');
    return ppBillsRepository.updateArCargoBillDraft({
      tenantId: id,
      billId: bid,
      weightKg: Number(formWeightKg.value),
      cargoRatePerKg: Number(formRatePerKg.value),
      txnCurrencyCode: formCurrency.value,
      booksExchangeRate: effectiveFxRate.value,
      note: formNote.value,
      invoiceDate: formInvoiceDate.value || null,
    });
  },
  onSuccess: async () => {
    showSuccessNotification('Draft AR cargo bill updated.');
    await Promise.all([
      queryClient.invalidateQueries({ queryKey: ['pp-purchase-ar-bills-list', tenantId.value] }),
      queryClient.invalidateQueries({
        queryKey: ppPurchaseQueryKeys.arCargoBill(tenantId.value, selectedBillId.value),
      }),
    ]);
  },
  onError: (err: unknown) => {
    showErrorNotification(err instanceof Error ? err.message : 'Could not update cargo bill.');
  },
});

const onCreateSubmit = () => {
  void createMutation.mutateAsync();
};

const onUpdateSubmit = () => {
  void updateMutation.mutateAsync();
};

const openInBills = (billId: number) => {
  const slug =
    typeof route.params.tenantSlug === 'string' ? route.params.tenantSlug : undefined;
  void router.push(billDetailRoute(billId, slug));
};
</script>

<style scoped>
.tf-ar-cargo__muted {
  color: var(--tf-text-muted);
}

.tf-ar-cargo__row--active {
  background-color: var(--tf-surface-selected, rgba(25, 118, 210, 0.08));
}
</style>
