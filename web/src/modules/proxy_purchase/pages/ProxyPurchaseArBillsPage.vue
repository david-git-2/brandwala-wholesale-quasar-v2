<template>
  <q-page class="q-pa-sm page-fixed-layout column no-wrap overflow-hidden">
    <header class="row items-center justify-between q-pb-sm flex-shrink-0 q-gutter-sm">
      <div>
        <h1 class="text-h6 q-ma-none">AR Product Bills</h1>
        <p class="text-caption q-ma-none tf-ar-bills__muted">
          Filter by customer to create or edit draft AR product bills from local warehouse items.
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
                <span class="text-subtitle2">AR Bills</span>
                <span class="text-caption tf-ar-bills__muted">({{ bills.length }})</span>
              </div>
              <TfBtn
                variant="primary"
                size="sm"
                icon="ph ph-plus"
                label="Create AR bill"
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
              active-class="tf-ar-bills__row--active"
              @click="selectBill(b.bill_id)"
            >
              <q-item-section>
                <q-item-label class="text-weight-medium font-mono">
                  {{ b.invoice_no || `#${b.bill_id}` }}
                </q-item-label>
                <q-item-label caption class="tf-ar-bills__muted">
                  {{ b.customer_group_name || 'Customer' }} · {{ b.currency_code }}
                  {{ b.total_amount.toFixed(2) }}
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
            icon="ph ph-receipt"
            title="No AR product bills"
            message="Select a customer and click Create AR bill to bill local warehouse items."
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
                <div class="text-subtitle1 text-weight-medium">Create AR Product Bill</div>
                <div class="text-caption tf-ar-bills__muted">
                  Select local warehouse items for a customer to create a draft AR bill.
                </div>
              </div>
              <div class="row items-center q-gutter-xs">
                <TfBtn variant="tertiary" size="sm" label="Cancel" @click="isCreateMode = false" />
                <TfBtn
                  variant="primary"
                  size="sm"
                  icon="ph ph-receipt"
                  label="Create draft AR bill"
                  :loading="createMutation.isPending.value"
                  :disable="!canCreateSubmit"
                  @click="onCreateSubmit"
                />
              </div>
            </div>
            <q-separator />

            <div class="q-pt-md q-gutter-md">
              <q-card flat bordered class="q-pa-md">
                <div class="row items-end q-col-gutter-md wrap">
                  <div class="col-12 col-sm-4">
                    <q-select
                      v-model="createCustomerId"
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
                  <q-input
                    v-model.number="createProfitPct"
                    class="col-auto tf-ar-bills__field"
                    type="number"
                    dense
                    outlined
                    label="Profit %"
                    suffix="%"
                    :min="0"
                    step="any"
                  />
                  <q-input
                    v-model.number="createRate"
                    class="col-auto tf-ar-bills__field-wide"
                    type="number"
                    dense
                    outlined
                    :label="`Conversion rate (BDT per 1 ${createSourceCurrency})`"
                    :disable="createSourceCurrency === 'BDT'"
                    :min="0"
                    step="any"
                  />
                  <q-input
                    v-model="createNote"
                    class="col min-width-0"
                    dense
                    outlined
                    label="Note"
                  />
                </div>
                <q-separator class="q-my-sm" />
                <div class="row items-center q-gutter-x-lg q-gutter-y-xs text-body2">
                  <span>
                    Selected items:
                    <strong class="font-mono">{{ createSelectedLines.length }}</strong>
                  </span>
                  <span>
                    Order lines total ({{ createSourceCurrency }}):
                    <strong class="font-mono">
                      {{ createSourceSubtotal.toFixed(2) }} {{ createSourceCurrency }}
                    </strong>
                  </span>
                  <span>
                    Profit ({{ Number(createProfitPct || 0) }}%):
                    <strong class="font-mono">
                      +{{ createProfitAmount.toFixed(2) }} {{ createSourceCurrency }}
                    </strong>
                    <span class="tf-ar-bills__muted font-mono">
                      ({{ createAfterProfitSubtotal.toFixed(2) }} {{ createSourceCurrency }})
                    </span>
                  </span>
                  <span v-if="createSourceCurrency !== 'BDT'" class="tf-ar-bills__muted">
                    Rate: <strong class="font-mono">× {{ createEffectiveRate }}</strong>
                  </span>
                  <span class="text-subtitle2">
                    Bill total (BDT):
                    <strong class="font-mono text-primary">{{ createBdtTotal.toFixed(0) }} BDT</strong>
                  </span>
                </div>
                <PpArStoreExtrasCard
                  v-if="createSelectedLines.length > 0"
                  :summaries="createApExtrasSummary"
                  :source-currency="createSourceCurrency"
                  :profit-pct="Number(createProfitPct || 0)"
                  :books-exchange-rate="createEffectiveRate"
                  v-model:shipping-fee="createShippingFee"
                  v-model:tax-fee="createTaxFee"
                  v-model:other-fee="createOtherFee"
                  v-model:apply-profit-on-fees="createApplyProfitOnFees"
                  @update:allocations="createApFeeAllocations = $event"
                />
                <div v-if="!createGate.ok && createSelectedLines.length > 0" class="text-negative text-caption q-mt-xs">
                  {{ createGate.reason }}
                </div>
              </q-card>

              <TfEmptyState
                v-if="createCustomerId == null"
                icon="ph ph-user"
                title="Select a customer"
                message="Choose a customer above to see their items in the local warehouse."
              />

              <TfSkeletonRows
                v-else-if="billableLinesQuery.isPending.value"
                :rows="5"
                :cols="4"
              />

              <TfEmptyState
                v-else-if="createWorkingLines.length === 0"
                icon="ph ph-package"
                title="No billable local warehouse items"
                message="This customer has no unbilled items in the local warehouse."
              />

              <q-card v-else flat bordered>
                <q-markup-table flat dense>
                  <thead>
                    <tr>
                      <th class="text-center" style="width: 40px">
                        <q-checkbox
                          :model-value="allCreateSelected"
                          dense
                          @update:model-value="toggleAllCreateLines"
                        />
                      </th>
                      <th class="text-left">Item</th>
                      <th class="text-right">Avail</th>
                      <th class="text-right">Bill Qty</th>
                      <th class="text-right">Source Price</th>
                      <th class="text-right">After Profit</th>
                      <th class="text-right">Line (BDT)</th>
                    </tr>
                  </thead>
                  <tbody>
                    <tr v-for="line in createWorkingLines" :key="line.id">
                      <td class="text-center">
                        <q-checkbox v-model="createSelectedIds" :val="line.id" dense />
                      </td>
                      <td>
                        <div class="row items-center no-wrap q-gutter-xs">
                          <q-avatar v-if="line.image_url" class="tf-ar-bills__thumb" square>
                            <img :src="line.image_url" alt="" />
                          </q-avatar>
                          <div>
                            <div>{{ line.product_name || line.description || '—' }}</div>
                            <div v-if="line.request_number" class="text-caption tf-ar-bills__muted font-mono">
                              {{ line.request_number }}
                            </div>
                          </div>
                        </div>
                      </td>
                      <td class="text-right font-mono">
                        {{ line.ar_billable_qty }}
                      </td>
                      <td class="text-right">
                        <q-input
                          v-model.number="line.ar_bill_qty"
                          type="number"
                          dense
                          outlined
                          class="tf-ar-bills__qty"
                          input-class="text-right font-mono"
                          :min="0"
                          step="any"
                        />
                      </td>
                      <td class="text-right font-mono">
                        <q-badge
                          dense
                          class="q-mr-xs"
                          :style="ppOrderLineCurrencyStyle(line.currency_code)"
                          :label="(line.currency_code || 'BDT').toUpperCase()"
                        />
                        <span>{{ Number(line.unit_price ?? 0).toFixed(2) }}</span>
                        <span class="tf-ar-bills__muted">
                          (={{ (Number(line.unit_price ?? 0) * ppArBillWorkingQty(line)).toFixed(2) }})
                        </span>
                      </td>
                      <td class="text-right font-mono">
                        {{ ppArBilledUnitSource(Number(line.unit_price ?? 0), createProfitPct).toFixed(4) }}
                        {{ (line.currency_code || 'BDT').toUpperCase() }}
                      </td>
                      <td class="text-right font-mono text-weight-medium">
                        {{
                          ppArLineTotalBdt(
                            line,
                            createProfitPct,
                            createEffectiveRate,
                            ppArBillWorkingQty(line),
                          ).toFixed(0)
                        }}
                      </td>
                    </tr>
                  </tbody>
                </q-markup-table>
              </q-card>
            </div>
          </template>

          <!-- EDIT / VIEW MODE -->
          <template v-else-if="selectedBillId != null">
            <TfSkeletonRows v-if="editBillQuery.isPending.value" :rows="6" :cols="2" class="q-py-md" />

            <template v-else-if="editBundle">
              <div class="row items-center justify-between q-gutter-sm q-pb-sm">
                <div>
                  <div class="text-subtitle1 text-weight-medium font-mono">
                    {{ editBundle.bill.invoice_no || `Bill #${editBundle.bill.bill_id}` }}
                  </div>
                  <div class="row items-center q-gutter-xs q-mt-xs">
                    <TfStatusBadge :status="editBundle.bill.status" :label="editBundle.bill.status" />
                    <span class="text-caption tf-ar-bills__muted">
                      · {{ selectedListRow?.customer_group_name || 'Customer' }}
                      · {{ editBundle.bill.currency_code }} {{ editBundle.bill.total_amount.toFixed(2) }}
                    </span>
                  </div>
                </div>
                <div class="row items-center q-gutter-xs">
                  <TfBtn
                    v-if="isEditDraft"
                    variant="secondary"
                    size="sm"
                    icon="ph ph-plus"
                    label="Add local items"
                    :disable="editCandidates.length === 0"
                    @click="showAddItemsDialog = true"
                  />
                  <TfBtn
                    v-if="isEditDraft"
                    variant="primary"
                    size="sm"
                    icon="ph ph-floppy-disk"
                    label="Save draft"
                    :loading="updateMutation.isPending.value"
                    :disable="!canEditSave"
                    @click="onEditSave"
                  />
                  <TfBtn
                    variant="tertiary"
                    size="sm"
                    icon="ph ph-arrow-square-out"
                    label="Open in Bills"
                    @click="openInBills(editBundle.bill.bill_id)"
                  />
                </div>
              </div>
              <q-separator />

              <div class="q-pt-md q-gutter-md">
                <q-card flat bordered class="q-pa-md">
                  <div class="row items-end q-col-gutter-md wrap">
                    <q-input
                      v-model.number="editProfitPct"
                      class="col-auto tf-ar-bills__field"
                      type="number"
                      dense
                      outlined
                      label="Profit %"
                      suffix="%"
                      :readonly="!isEditDraft"
                      :min="0"
                      step="any"
                    />
                    <q-input
                      v-model.number="editRate"
                      class="col-auto tf-ar-bills__field-wide"
                      type="number"
                      dense
                      outlined
                      :label="`Conversion rate (BDT per 1 ${editSourceCurrency})`"
                      :readonly="!isEditDraft || editSourceCurrency === 'BDT'"
                      :min="0"
                      step="any"
                    />
                    <q-input
                      v-model="editInvoiceDate"
                      class="col-auto tf-ar-bills__field"
                      type="date"
                      dense
                      outlined
                      label="Invoice date"
                      :readonly="!isEditDraft"
                    />
                    <q-input
                      v-model="editNote"
                      class="col min-width-0"
                      dense
                      outlined
                      label="Note"
                      :readonly="!isEditDraft"
                    />
                  </div>
                  <q-separator class="q-my-sm" />
                  <div class="row items-center q-gutter-x-lg q-gutter-y-xs text-body2">
                    <span>
                      Order lines total ({{ editSourceCurrency }}):
                      <strong class="font-mono">
                        {{ editSourceSubtotal.toFixed(2) }} {{ editSourceCurrency }}
                      </strong>
                    </span>
                    <span>
                      Profit ({{ Number(editProfitPct || 0) }}%):
                      <strong class="font-mono">
                        +{{ editProfitAmount.toFixed(2) }} {{ editSourceCurrency }}
                      </strong>
                      <span class="tf-ar-bills__muted font-mono">
                        ({{ editAfterProfitSubtotal.toFixed(2) }} {{ editSourceCurrency }})
                      </span>
                    </span>
                    <span v-if="editSourceCurrency !== 'BDT'" class="tf-ar-bills__muted">
                      Rate: <strong class="font-mono">× {{ editEffectiveRate }}</strong>
                    </span>
                    <span class="text-subtitle2">
                      Bill total (BDT):
                      <strong class="font-mono text-primary">{{ editBdtTotal.toFixed(0) }} BDT</strong>
                    </span>
                  </div>
                  <PpArStoreExtrasCard
                    :summaries="editApExtrasSummary"
                    :source-currency="editSourceCurrency"
                    :profit-pct="Number(editProfitPct || 0)"
                    :books-exchange-rate="editEffectiveRate"
                    :readonly="!isEditDraft"
                    v-model:shipping-fee="editShippingFee"
                    v-model:tax-fee="editTaxFee"
                    v-model:other-fee="editOtherFee"
                    v-model:apply-profit-on-fees="editApplyProfitOnFees"
                    @update:allocations="editApFeeAllocations = $event"
                  />
                </q-card>

                <q-card flat bordered>
                  <q-markup-table flat dense>
                    <thead>
                      <tr>
                        <th class="text-left">Item</th>
                        <th class="text-right">Qty</th>
                        <th class="text-right">Source Price</th>
                        <th class="text-right">After Profit</th>
                        <th class="text-right">Line (BDT)</th>
                        <th v-if="isEditDraft" class="text-center" />
                      </tr>
                    </thead>
                    <tbody>
                      <tr v-for="line in editWorkingLines" :key="line.id">
                        <td>
                          <div class="row items-center no-wrap q-gutter-xs">
                            <q-avatar v-if="line.image_url" class="tf-ar-bills__thumb" square>
                              <img :src="line.image_url" alt="" />
                            </q-avatar>
                            <span>{{ line.product_name || line.description || '—' }}</span>
                          </div>
                        </td>
                        <td class="text-right">
                          <q-input
                            v-if="isEditDraft"
                            v-model.number="line.ar_bill_qty"
                            type="number"
                            dense
                            outlined
                            class="tf-ar-bills__qty"
                            input-class="text-right font-mono"
                            :min="0"
                            step="any"
                          />
                          <span v-else class="font-mono">{{ ppArBillWorkingQty(line) }}</span>
                        </td>
                        <td class="text-right font-mono">
                          <q-badge
                            dense
                            class="q-mr-xs"
                            :style="ppOrderLineCurrencyStyle(line.currency_code)"
                            :label="(line.currency_code || 'BDT').toUpperCase()"
                          />
                          <span>{{ Number(line.unit_price ?? 0).toFixed(2) }} × {{ ppArBillWorkingQty(line) }}</span>
                          <span class="tf-ar-bills__muted">
                            (={{ (Number(line.unit_price ?? 0) * ppArBillWorkingQty(line)).toFixed(2) }})
                          </span>
                        </td>
                        <td class="text-right font-mono">
                          {{ ppArBilledUnitSource(Number(line.unit_price ?? 0), editProfitPct).toFixed(4) }}
                          {{ (line.currency_code || 'BDT').toUpperCase() }}
                        </td>
                        <td class="text-right font-mono text-weight-medium">
                          {{
                            ppArLineTotalBdt(
                              line,
                              editProfitPct,
                              editEffectiveRate,
                              ppArBillWorkingQty(line),
                            ).toFixed(0)
                          }}
                        </td>
                        <td v-if="isEditDraft" class="text-center">
                          <TfBtn
                            variant="tertiary"
                            size="sm"
                            icon="ph ph-trash"
                            aria-label="Remove line"
                            :disable="editWorkingLines.length <= 1"
                            @click="removeEditLine(line.id)"
                          />
                        </td>
                      </tr>
                    </tbody>
                  </q-markup-table>
                </q-card>

                <PpBillBundlePanel
                  v-if="tenantId != null"
                  :tenant-id="tenantId"
                  :bill-id="editBundle.bill.bill_id"
                  :counterparty-profile-id="selectedListRow?.counterparty_profile_id ?? null"
                  :customer-name="selectedListRow?.customer_group_name ?? null"
                  :initial-bundle-id="selectedListRow?.bundles?.[0]?.bundle_id ?? null"
                />
              </div>
            </template>
          </template>

          <TfEmptyState
            v-else
            icon="ph ph-receipt"
            title="Select an AR bill or create a new one"
            message="Choose a bill on the left or click Create AR bill to bill local warehouse items."
            class="col"
          />
        </div>
      </template>
    </q-splitter>

    <q-dialog v-model="showAddItemsDialog">
      <q-card class="tf-ar-bills__dialog">
        <q-card-section>
          <div class="text-h6">Add local warehouse items</div>
          <div class="text-caption tf-ar-bills__muted">
            Remaining billable local warehouse items for this customer.
          </div>
        </q-card-section>
        <q-card-section class="q-pt-none">
          <q-list separator bordered class="rounded-borders">
            <q-item
              v-for="cand in editCandidates"
              :key="cand.id"
              tag="label"
              clickable
            >
              <q-item-section avatar>
                <q-checkbox v-model="addCandidateIds" :val="cand.id" />
              </q-item-section>
              <q-item-section>
                <q-item-label>{{ cand.product_name || cand.description || '—' }}</q-item-label>
                <q-item-label caption class="font-mono">
                  Avail: {{ ppArBillableQty(cand) }} · {{ cand.unit_price ?? 0 }}
                  {{ cand.currency_code || 'BDT' }}
                </q-item-label>
              </q-item-section>
            </q-item>
          </q-list>
        </q-card-section>
        <q-card-actions align="right">
          <TfBtn variant="tertiary" label="Cancel" @click="showAddItemsDialog = false" />
          <TfBtn
            variant="primary"
            label="Add selected"
            :disable="addCandidateIds.length === 0"
            @click="confirmAddCandidates"
          />
        </q-card-actions>
      </q-card>
    </q-dialog>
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
import { billDetailRoute } from 'src/modules/finance/submodules/bills_pays/utils/billRoutes';
import { showErrorNotification, showSuccessNotification } from 'src/utils/appFeedback';
import PpBillBundlePanel from '../components/PpBillBundlePanel.vue';
import PpArStoreExtrasCard from '../components/PpArStoreExtrasCard.vue';
import { usePpStaffOrderLineFilterOptionsQuery } from '../composables/usePpStaffOrderLineFilterOptionsQuery';
import type { PpOrderLine } from '../types/ppPurchaseRequest';
import {
  ppBillsRepository,
  type PpApExtrasSummaryRow,
  type PpArApFeeAllocation,
  type PpArBillableLine,
} from '../repositories/ppBillsRepository';
import { ppPurchaseQueryKeys } from '../shared/queryKeys/ppPurchaseQueryKeys';
import {
  ppArAfterProfitSubtotal,
  ppArBdtGrandTotal,
  ppArBillableQty,
  ppArBilledUnitSource,
  ppArExtrasBdtTotal,
  ppArLineTotalBdt,
  ppArProfitAmount,
  ppArSourceSubtotal,
} from '../utils/ppArBillMath';
import { ppOrderLineCurrencyStyle } from '../utils/ppOrderLineCurrencies';
import { gatePpArBillSelection } from '../utils/ppArBillSelection';
import {
  buildPpArBillQuantities,
  normalizePpArBillWorkingLine,
  ppArBillWorkingQty,
  ppBillQuantitiesAllPositive,
  type PpArBillWorkingLine,
} from '../utils/ppBillQuantities';

const route = useRoute();
const router = useRouter();
const authStore = useAuthStore();
const queryClient = useQueryClient();

const splitterModel = ref(30);
const selectedCustomerId = ref<number | null>(null);
const customerSearch = ref('');
const selectedBillId = ref<number | null>(null);
const isCreateMode = ref(false);

const tenantId = computed(() => {
  const tenant = authStore.selectedTenant;
  if (!tenant?.id) return null;
  return tenant.parent_id ?? tenant.id;
});

const filterOptionsQuery = usePpStaffOrderLineFilterOptionsQuery(
  computed(() => tenantId.value != null),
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

const billsQuery = useQuery({
  queryKey: computed(() =>
    ppPurchaseQueryKeys.arBillsList(tenantId.value, selectedCustomerId.value, 'proxy_purchase_ar'),
  ),
  queryFn: async () => {
    const id = tenantId.value;
    if (id == null) return [];
    return ppBillsRepository.listArBills(id, selectedCustomerId.value, null, 'proxy_purchase_ar');
  },
  enabled: computed(() => tenantId.value != null),
});

const bills = computed(() => billsQuery.data.value ?? []);

const selectedListRow = computed(
  () => bills.value.find((b) => b.bill_id === selectedBillId.value) ?? null,
);

const selectBill = (billId: number) => {
  isCreateMode.value = false;
  selectedBillId.value = billId;
};

// ---------------- CREATE MODE ----------------
const createCustomerId = ref<number | null>(null);
const createProfitPct = ref<number>(0);
const createRate = ref<number>(1);
const createNote = ref('');
const createShippingFee = ref<number>(0);
const createTaxFee = ref<number>(0);
const createOtherFee = ref<number>(0);
const createApplyProfitOnFees = ref<boolean>(false);
const createApFeeAllocations = ref<PpArApFeeAllocation[]>([]);
const createWorkingLines = ref<(PpArBillWorkingLine & { ar_billable_qty: number })[]>([]);
const createSelectedIds = ref<number[]>([]);

const enterCreateMode = () => {
  isCreateMode.value = true;
  createCustomerId.value = selectedCustomerId.value;
  createProfitPct.value = 0;
  createRate.value = 1;
  createNote.value = '';
  createShippingFee.value = 0;
  createTaxFee.value = 0;
  createOtherFee.value = 0;
  createApplyProfitOnFees.value = false;
  createApFeeAllocations.value = [];
  createSelectedIds.value = [];
};

const billableLinesQuery = useQuery({
  queryKey: computed(() =>
    ppPurchaseQueryKeys.arBillableLines(tenantId.value, createCustomerId.value),
  ),
  queryFn: async () => {
    const id = tenantId.value;
    if (id == null || createCustomerId.value == null) return [] as PpArBillableLine[];
    return ppBillsRepository.listArBillableLines(id, createCustomerId.value);
  },
  enabled: computed(
    () => isCreateMode.value && tenantId.value != null && createCustomerId.value != null,
  ),
});

watch(
  () => billableLinesQuery.data.value,
  (rows) => {
    const list = rows ?? [];
    createWorkingLines.value = list.map((l) => ({
      ...normalizePpArBillWorkingLine(l),
      ar_bill_qty: l.ar_billable_qty,
      ar_billable_qty: l.ar_billable_qty,
    }));
    createSelectedIds.value = list.map((l) => l.id);
  },
  { immediate: true },
);

const createSelectedLines = computed(() => {
  const set = new Set(createSelectedIds.value);
  return createWorkingLines.value.filter((l) => set.has(l.id));
});

const allCreateSelected = computed(
  () =>
    createWorkingLines.value.length > 0 &&
    createSelectedLines.value.length === createWorkingLines.value.length,
);

const toggleAllCreateLines = (val: boolean) => {
  createSelectedIds.value = val ? createWorkingLines.value.map((l) => l.id) : [];
};

const createSourceCurrency = computed(
  () => createSelectedLines.value[0]?.currency_code?.trim().toUpperCase() || 'BDT',
);

const createEffectiveRate = computed(() =>
  createSourceCurrency.value === 'BDT' ? 1 : Math.max(0, Number(createRate.value) || 0),
);

const createBillQty = (line: PpOrderLine) =>
  ppArBillWorkingQty(line as PpArBillWorkingLine);

const createSourceSubtotal = computed(() =>
  ppArSourceSubtotal(createSelectedLines.value, createBillQty),
);

const createProfitAmount = computed(() =>
  ppArProfitAmount(createSourceSubtotal.value, Number(createProfitPct.value) || 0),
);

const createAfterProfitSubtotal = computed(() =>
  ppArAfterProfitSubtotal(createSourceSubtotal.value, Number(createProfitPct.value) || 0),
);

const createApExtrasSummaryQuery = useQuery({
  queryKey: computed(() => [
    'pp-ar-ap-extras-summary',
    tenantId.value,
    createCustomerId.value,
    createSelectedIds.value.join(','),
  ]),
  queryFn: async () => {
    const id = tenantId.value;
    if (id == null || createSelectedIds.value.length === 0) {
      return [] as PpApExtrasSummaryRow[];
    }
    return ppBillsRepository.getArApExtrasSummary(
      id,
      createCustomerId.value,
      createSelectedIds.value,
    );
  },
  enabled: computed(
    () => isCreateMode.value && tenantId.value != null && createSelectedIds.value.length > 0,
  ),
});

const createApExtrasSummary = computed(() => createApExtrasSummaryQuery.data.value ?? []);

const createBdtTotal = computed(
  () =>
    ppArBdtGrandTotal(
      createSelectedLines.value,
      createProfitPct.value,
      createEffectiveRate.value,
      createBillQty,
    ) +
    ppArExtrasBdtTotal(
      createShippingFee.value,
      createTaxFee.value,
      createOtherFee.value,
      createProfitPct.value,
      createApplyProfitOnFees.value,
      createEffectiveRate.value,
    ),
);

const createGate = computed(() => gatePpArBillSelection(createSelectedLines.value));

const canCreateSubmit = computed(
  () =>
    tenantId.value != null &&
    createCustomerId.value != null &&
    createSelectedLines.value.length > 0 &&
    createGate.value.ok &&
    ppBillQuantitiesAllPositive(createSelectedLines.value, createBillQty) &&
    createEffectiveRate.value > 0,
);

const createMutation = useMutation({
  mutationFn: async () => {
    const id = tenantId.value;
    if (id == null) throw new Error('No tenant');
    return ppBillsRepository.createArBillFromLines(
      id,
      createSelectedLines.value.map((l) => l.id),
      createProfitPct.value,
      createEffectiveRate.value,
      createNote.value,
      buildPpArBillQuantities(createSelectedLines.value),
      {
        shippingFee: createShippingFee.value,
        taxFee: createTaxFee.value,
        otherFee: createOtherFee.value,
        applyProfitOnFees: createApplyProfitOnFees.value,
        apFeeAllocations: createApFeeAllocations.value,
      },
    );
  },
  onSuccess: async (res) => {
    showSuccessNotification(`Created draft AR bill ${res.invoice_no ?? `#${res.bill_id}`}.`);
    isCreateMode.value = false;
    selectedBillId.value = res.bill_id;
    await Promise.all([
      queryClient.invalidateQueries({ queryKey: ['pp-purchase-ar-bills-list', tenantId.value] }),
      queryClient.invalidateQueries({
        queryKey: ['pp-purchase-ar-billable-lines', tenantId.value],
      }),
    ]);
  },
  onError: (err: unknown) => {
    showErrorNotification(err instanceof Error ? err.message : 'Could not create AR bill.');
  },
});

const onCreateSubmit = () => {
  void createMutation.mutateAsync();
};

// ---------------- EDIT / VIEW MODE ----------------
const editBillQuery = useQuery({
  queryKey: computed(() => ppPurchaseQueryKeys.editArBill(tenantId.value, selectedBillId.value)),
  queryFn: async () => {
    const id = tenantId.value;
    if (id == null || selectedBillId.value == null) return null;
    return ppBillsRepository.getArBill(id, selectedBillId.value);
  },
  enabled: computed(
    () => !isCreateMode.value && tenantId.value != null && selectedBillId.value != null,
  ),
});

const editBundle = computed(() => editBillQuery.data.value ?? null);
const isEditDraft = computed(() => editBundle.value?.bill.status === 'draft');

const editProfitPct = ref<number>(0);
const editRate = ref<number>(1);
const editNote = ref('');
const editInvoiceDate = ref('');
const editShippingFee = ref<number>(0);
const editTaxFee = ref<number>(0);
const editOtherFee = ref<number>(0);
const editApplyProfitOnFees = ref<boolean>(false);
const editApFeeAllocations = ref<PpArApFeeAllocation[]>([]);
const editWorkingLines = ref<PpArBillWorkingLine[]>([]);
const showAddItemsDialog = ref(false);
const addCandidateIds = ref<number[]>([]);

watch(
  () => editBundle.value,
  (bundle) => {
    if (!bundle) return;
    editProfitPct.value = Number(bundle.bill.profit_pct ?? 0);
    editRate.value = Number(bundle.bill.books_exchange_rate ?? 1);
    editNote.value = bundle.bill.note ?? '';
    editInvoiceDate.value = bundle.bill.invoice_date ?? '';
    editShippingFee.value = Number(bundle.bill.shipping_fee ?? 0);
    editTaxFee.value = Number(bundle.bill.tax_fee ?? 0);
    editOtherFee.value = Number(bundle.bill.other_fee ?? 0);
    editApplyProfitOnFees.value = Boolean(bundle.bill.apply_profit_on_fees ?? false);
    editApFeeAllocations.value = [];
    editWorkingLines.value = bundle.lines.map((l) =>
      normalizePpArBillWorkingLine({ ...l, ar_bill_id: bundle.bill.bill_id }),
    );
  },
  { immediate: true },
);

const editSourceCurrency = computed(
  () =>
    editWorkingLines.value[0]?.currency_code?.trim().toUpperCase() ||
    editBundle.value?.bill.txn_currency_code?.trim().toUpperCase() ||
    'BDT',
);

const editEffectiveRate = computed(() =>
  editSourceCurrency.value === 'BDT' ? 1 : Math.max(0, Number(editRate.value) || 0),
);

const editSourceSubtotal = computed(() =>
  ppArSourceSubtotal(editWorkingLines.value, createBillQty),
);

const editProfitAmount = computed(() =>
  ppArProfitAmount(editSourceSubtotal.value, Number(editProfitPct.value) || 0),
);

const editAfterProfitSubtotal = computed(() =>
  ppArAfterProfitSubtotal(editSourceSubtotal.value, Number(editProfitPct.value) || 0),
);

const editApExtrasSummary = computed(() => editBundle.value?.ap_extras_summary ?? []);

const editBdtTotal = computed(
  () =>
    ppArBdtGrandTotal(
      editWorkingLines.value,
      editProfitPct.value,
      editEffectiveRate.value,
      createBillQty,
    ) +
    ppArExtrasBdtTotal(
      editShippingFee.value,
      editTaxFee.value,
      editOtherFee.value,
      editProfitPct.value,
      editApplyProfitOnFees.value,
      editEffectiveRate.value,
    ),
);

const editCandidates = computed(() => {
  const presentIds = new Set(editWorkingLines.value.map((l) => l.id));
  return (editBundle.value?.candidates ?? []).filter((c) => !presentIds.has(c.id));
});

const removeEditLine = (lineId: number) => {
  if (editWorkingLines.value.length <= 1) return;
  editWorkingLines.value = editWorkingLines.value.filter((l) => l.id !== lineId);
};

const confirmAddCandidates = () => {
  const idSet = new Set(addCandidateIds.value);
  const toAdd = editCandidates.value.filter((c) => idSet.has(c.id));
  const bid = editBundle.value?.bill.bill_id;
  editWorkingLines.value = [
    ...editWorkingLines.value,
    ...toAdd.map((l) => normalizePpArBillWorkingLine({ ...l, ar_bill_id: bid ?? null })),
  ];
  addCandidateIds.value = [];
  showAddItemsDialog.value = false;
};

const editGate = computed(() =>
  gatePpArBillSelection(editWorkingLines.value, { allowArBillId: selectedBillId.value }),
);

const canEditSave = computed(
  () =>
    isEditDraft.value &&
    tenantId.value != null &&
    selectedBillId.value != null &&
    editWorkingLines.value.length > 0 &&
    editGate.value.ok &&
    ppBillQuantitiesAllPositive(editWorkingLines.value, createBillQty) &&
    editEffectiveRate.value > 0,
);

const updateMutation = useMutation({
  mutationFn: async () => {
    const id = tenantId.value;
    const bid = selectedBillId.value;
    if (id == null || bid == null) throw new Error('Missing bill');
    return ppBillsRepository.updateArBillDraft(
      id,
      bid,
      editWorkingLines.value.map((l) => l.id),
      editProfitPct.value,
      editEffectiveRate.value,
      editNote.value,
      editInvoiceDate.value || null,
      buildPpArBillQuantities(editWorkingLines.value),
      {
        shippingFee: editShippingFee.value,
        taxFee: editTaxFee.value,
        otherFee: editOtherFee.value,
        applyProfitOnFees: editApplyProfitOnFees.value,
        apFeeAllocations: editApFeeAllocations.value,
      },
    );
  },
  onSuccess: async () => {
    showSuccessNotification('Draft AR bill updated.');
    await Promise.all([
      queryClient.invalidateQueries({ queryKey: ['pp-purchase-ar-bills-list', tenantId.value] }),
      queryClient.invalidateQueries({
        queryKey: ppPurchaseQueryKeys.editArBill(tenantId.value, selectedBillId.value),
      }),
    ]);
  },
  onError: (err: unknown) => {
    showErrorNotification(err instanceof Error ? err.message : 'Could not update AR bill.');
  },
});

const onEditSave = () => {
  void updateMutation.mutateAsync();
};

const openInBills = (billId: number) => {
  const slug =
    typeof route.params.tenantSlug === 'string' ? route.params.tenantSlug : undefined;
  void router.push(billDetailRoute(billId, slug));
};
</script>

<style scoped>
.tf-ar-bills__muted {
  color: var(--tf-text-muted);
}

.tf-ar-bills__row--active {
  background-color: var(--tf-surface-selected, rgba(25, 118, 210, 0.08));
}

.tf-ar-bills__field {
  min-width: 7.5rem;
  max-width: 10rem;
}

.tf-ar-bills__field-wide {
  min-width: 13rem;
  max-width: 16rem;
}

.tf-ar-bills__qty {
  width: 5.5rem;
  margin-left: auto;
}

.tf-ar-bills__thumb {
  width: 48px;
  height: 48px;
  flex-shrink: 0;
}

.tf-ar-bills__thumb :deep(img) {
  object-fit: contain;
}

.tf-ar-bills__dialog {
  min-width: min(480px, 92vw);
}
</style>
