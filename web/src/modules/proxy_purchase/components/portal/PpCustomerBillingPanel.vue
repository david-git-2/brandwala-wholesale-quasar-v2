<template>
  <div class="column q-gutter-y-md">
    <div class="row items-center justify-between q-gutter-sm wrap">
      <div>
        <div class="text-subtitle1 text-weight-semibold">Billing &amp; Charges</div>
        <div v-if="summary?.customer_name" class="text-caption text-grey-7">
          {{ summary.customer_name }}
        </div>
      </div>
      <span class="text-caption text-grey-7">
        Last updated: <strong class="text-weight-medium">{{ formattedRefreshedAt }}</strong>
      </span>
    </div>

    <TfSkeletonRows v-if="billingQuery.isPending.value" :rows="5" :cols="1" />

    <TfEmptyState
      v-else-if="billingQuery.isError.value"
      title="Could not load billing summary"
      :message="billingQuery.error.value?.message ?? 'Try again later.'"
      icon="ph ph-warning-circle"
    />

    <template v-else>
      <!-- 4 Summary Cards -->
      <div class="row q-col-gutter-sm">
        <div class="col-12 col-sm-6 col-md-3">
          <q-card flat bordered class="full-height">
            <q-card-section class="q-pa-sm">
              <div class="text-caption text-grey-7">Items Billed</div>
              <div class="text-h6 text-weight-bold q-mt-xs">
                BDT {{ fmt(summary?.items_billed_bdt, 0) }}
              </div>
              <div class="text-caption text-grey-7 q-mt-xs">
                {{ summary?.items_count ?? 0 }} item{{ (summary?.items_count ?? 0) === 1 ? '' : 's' }}
              </div>
            </q-card-section>
          </q-card>
        </div>

        <div class="col-12 col-sm-6 col-md-3">
          <q-card flat bordered class="full-height">
            <q-card-section class="q-pa-sm">
              <div class="text-caption text-grey-7">Store Charges</div>
              <div class="text-h6 text-weight-bold q-mt-xs">
                BDT {{ fmt(summary?.store_charges_billed_bdt, 0) }}
              </div>
              <div class="text-caption text-grey-7 q-mt-xs">
                Shipping, tax &amp; store fees
              </div>
            </q-card-section>
          </q-card>
        </div>

        <div class="col-12 col-sm-6 col-md-3">
          <q-card flat bordered class="full-height">
            <q-card-section class="q-pa-sm">
              <div class="text-caption text-grey-7">Cargo Charges</div>
              <div class="text-h6 text-weight-bold q-mt-xs">
                BDT {{ fmt(summary?.cargo_billed_bdt, 0) }}
              </div>
              <div class="text-caption text-grey-7 q-mt-xs">
                Total billed: BDT {{ fmt(summary?.total_billed_bdt, 0) }}
              </div>
            </q-card-section>
          </q-card>
        </div>

        <div class="col-12 col-sm-6 col-md-3">
          <q-card flat bordered class="full-height">
            <q-card-section class="q-pa-sm">
              <div class="text-caption text-grey-7">Balance Due</div>
              <div
                class="text-h6 text-weight-bold q-mt-xs"
                :class="(summary?.due_bdt ?? 0) > 0 ? 'text-negative' : 'text-positive'"
              >
                BDT {{ fmt(summary?.due_bdt, 0) }}
              </div>
              <div class="text-caption text-grey-7 q-mt-xs">
                Paid: BDT {{ fmt(summary?.paid_bdt, 0) }}
              </div>
            </q-card-section>
          </q-card>
        </div>
      </div>

      <!-- View Toggle -->
      <TfDrawerSectionTabs
        v-model="viewMode"
        :tabs="viewModeTabs"
        aria-label="Customer billing view mode"
      />

      <!-- Bills View -->
      <template v-if="viewMode === 'bills'">
        <TfEmptyState
          v-if="!bills.length"
          title="No issued bills yet"
          message="Your issued item and cargo bills will appear here."
          icon="ph ph-receipt"
        />

        <q-table
          v-else
          flat
          bordered
          row-key="bill_id"
          :rows="bills"
          :columns="billColumns"
          :pagination="{ rowsPerPage: 20 }"
        >
          <template #header="props">
            <q-tr :props="props">
              <q-th auto-width />
              <q-th v-for="col in props.cols" :key="col.name" :props="props">
                {{ col.label }}
              </q-th>
            </q-tr>
          </template>

          <template #body="props">
            <q-tr :props="props">
              <q-td auto-width>
                <q-btn
                  size="sm"
                  flat
                  round
                  dense
                  :icon="props.expand ? 'ph ph-caret-up' : 'ph ph-caret-down'"
                  :aria-label="props.expand ? 'Collapse bill' : 'Expand bill'"
                  @click="props.expand = !props.expand"
                />
              </q-td>
              <q-td key="invoice_no" :props="props">
                <span class="text-weight-medium">{{ props.row.invoice_no || `Bill #${props.row.bill_id}` }}</span>
              </q-td>
              <q-td key="kind" :props="props">
                {{ props.row.kind === 'proxy_purchase_ar_cargo' ? 'Cargo' : 'Items' }}
              </q-td>
              <q-td key="invoice_date" :props="props">{{ props.row.invoice_date || '—' }}</q-td>
              <q-td key="total_amount" :props="props" class="text-weight-medium">
                {{ props.row.currency_code }} {{ fmt(props.row.total_amount, 0) }}
              </q-td>
              <q-td key="paid_amount" :props="props">
                {{ props.row.currency_code }} {{ fmt(props.row.paid_amount, 0) }}
              </q-td>
              <q-td
                key="due_amount"
                :props="props"
                :class="props.row.due_amount > 0 ? 'text-negative text-weight-medium' : ''"
              >
                {{ props.row.currency_code }} {{ fmt(props.row.due_amount, 0) }}
              </q-td>
              <q-td key="status" :props="props">
                <TfStatusBadge :status="props.row.status" :label="props.row.status" />
              </q-td>
            </q-tr>

            <q-tr v-show="props.expand" :props="props">
              <q-td colspan="100%" class="q-pa-sm bg-grey-1">
                <q-markup-table dense flat bordered>
                  <thead>
                    <tr>
                      <th class="text-left">Description</th>
                      <th class="text-left">Type</th>
                      <th class="text-right">Qty</th>
                      <th class="text-right">Unit Price</th>
                      <th class="text-right">Line Total</th>
                    </tr>
                  </thead>
                  <tbody>
                    <tr v-for="ln in props.row.lines" :key="ln.line_id">
                      <td>{{ ln.description }}</td>
                      <td>{{ lineKindLabel(ln.kind) }}</td>
                      <td class="text-right">{{ ln.qty }}</td>
                      <td class="text-right">{{ props.row.currency_code }} {{ fmt(ln.unit_price) }}</td>
                      <td class="text-right text-weight-medium">{{ props.row.currency_code }} {{ fmt(ln.line_total, 0) }}</td>
                    </tr>
                  </tbody>
                </q-markup-table>
              </q-td>
            </q-tr>
          </template>
        </q-table>
      </template>

      <!-- Bundles View -->
      <template v-else>
        <TfEmptyState
          v-if="!bundles.length"
          title="No bill bundles yet"
          message="Grouped bill bundles will appear here once created."
          icon="ph ph-stack"
        />

        <q-table
          v-else
          flat
          bordered
          row-key="bundle_id"
          :rows="bundles"
          :columns="bundleColumns"
          :pagination="{ rowsPerPage: 20 }"
        >
          <template #header="props">
            <q-tr :props="props">
              <q-th auto-width />
              <q-th v-for="col in props.cols" :key="col.name" :props="props">
                {{ col.label }}
              </q-th>
            </q-tr>
          </template>

          <template #body="props">
            <q-tr :props="props">
              <q-td auto-width>
                <q-btn
                  size="sm"
                  flat
                  round
                  dense
                  :icon="props.expand ? 'ph ph-caret-up' : 'ph ph-caret-down'"
                  :aria-label="props.expand ? 'Collapse bundle' : 'Expand bundle'"
                  @click="props.expand = !props.expand"
                />
              </q-td>
              <q-td key="bundle_no" :props="props">
                <span class="text-weight-medium">{{ props.row.bundle_no || `Bundle #${props.row.bundle_id}` }}</span>
              </q-td>
              <q-td key="title" :props="props">{{ props.row.title || '—' }}</q-td>
              <q-td key="total_amount" :props="props" class="text-weight-medium">
                {{ props.row.currency_code }} {{ fmt(props.row.total_amount, 0) }}
              </q-td>
              <q-td key="paid_amount" :props="props">
                {{ props.row.currency_code }} {{ fmt(props.row.paid_amount, 0) }}
              </q-td>
              <q-td
                key="due_amount"
                :props="props"
                :class="props.row.due_amount > 0 ? 'text-negative text-weight-medium' : ''"
              >
                {{ props.row.currency_code }} {{ fmt(props.row.due_amount, 0) }}
              </q-td>
              <q-td key="status" :props="props">
                <TfStatusBadge :status="props.row.status" :label="props.row.status" />
              </q-td>
            </q-tr>

            <q-tr v-show="props.expand" :props="props">
              <q-td colspan="100%" class="q-pa-sm bg-grey-1">
                <div class="text-caption text-weight-medium q-mb-xs">
                  Included Bills ({{ props.row.bill_ids.length }})
                </div>
                <div class="row q-gutter-xs wrap">
                  <q-chip
                    v-for="bId in props.row.bill_ids"
                    :key="bId"
                    dense
                    outline
                    color="primary"
                    :label="billLabelById(bId)"
                  />
                </div>
              </q-td>
            </q-tr>
          </template>
        </q-table>
      </template>
    </template>
  </div>
</template>

<script setup lang="ts">
import { computed, ref } from 'vue';
import { useQuery } from '@tanstack/vue-query';
import type { QTableColumn } from 'quasar';
import TfDrawerSectionTabs from 'src/components/ui/TfDrawerSectionTabs.vue';
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';
import TfSkeletonRows from 'src/components/ui/TfSkeletonRows.vue';
import TfStatusBadge from 'src/components/ui/TfStatusBadge.vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { ppBillsRepository } from '../../repositories/ppBillsRepository';
import { ppPurchaseQueryKeys } from '../../shared/queryKeys/ppPurchaseQueryKeys';

type ViewMode = 'bills' | 'bundles';

const viewModeTabs = [
  { name: 'bills', label: 'Bills' },
  { name: 'bundles', label: 'Bundles' },
] as const satisfies readonly { name: ViewMode; label: string }[];

const authStore = useAuthStore();

const tenantId = computed(() => {
  const tenant = authStore.selectedTenant;
  if (!tenant?.id) return null;
  return tenant.parent_id ?? tenant.id;
});

const viewMode = ref<ViewMode>('bills');

const billingQuery = useQuery({
  queryKey: computed(() => ppPurchaseQueryKeys.customerBillingSummary(tenantId.value)),
  queryFn: async () => {
    const id = tenantId.value;
    if (id == null) throw new Error('No tenant selected');
    return ppBillsRepository.getCustomerBillingSummary(id);
  },
  enabled: computed(() => tenantId.value != null),
});

const summary = computed(() => billingQuery.data.value?.summary);
const bills = computed(() => billingQuery.data.value?.bills ?? []);
const bundles = computed(() => billingQuery.data.value?.bundles ?? []);

const formattedRefreshedAt = computed(() => {
  const iso = billingQuery.data.value?.refreshed_at;
  if (!iso) return 'Pending refresh';
  const d = new Date(iso);
  return Number.isNaN(d.getTime()) ? iso : d.toLocaleString();
});

const fmt = (val: number | null | undefined, decimals = 2) =>
  Number(val ?? 0).toLocaleString(undefined, {
    minimumFractionDigits: decimals,
    maximumFractionDigits: decimals,
  });

const lineKindLabel = (kind: string) => {
  if (kind === 'store_shipping_fee') return 'Store shipping';
  if (kind === 'store_tax_fee') return 'Store tax';
  if (kind === 'store_other_fee') return 'Store fee';
  if (kind === 'cargo') return 'Cargo';
  return 'Item';
};

const billLabelById = (billId: number) => {
  const found = bills.value.find((b) => b.bill_id === billId);
  return found?.invoice_no || `Bill #${billId}`;
};

const billColumns: QTableColumn[] = [
  { name: 'invoice_no', label: 'Bill #', field: 'invoice_no', align: 'left', sortable: true },
  { name: 'kind', label: 'Type', field: 'kind', align: 'left', sortable: true },
  { name: 'invoice_date', label: 'Date', field: 'invoice_date', align: 'left', sortable: true },
  { name: 'total_amount', label: 'Total', field: 'total_amount', align: 'right', sortable: true },
  { name: 'paid_amount', label: 'Paid', field: 'paid_amount', align: 'right', sortable: true },
  { name: 'due_amount', label: 'Due', field: 'due_amount', align: 'right', sortable: true },
  { name: 'status', label: 'Status', field: 'status', align: 'left', sortable: true },
];

const bundleColumns: QTableColumn[] = [
  { name: 'bundle_no', label: 'Bundle #', field: 'bundle_no', align: 'left', sortable: true },
  { name: 'title', label: 'Title', field: 'title', align: 'left', sortable: true },
  { name: 'total_amount', label: 'Total', field: 'total_amount', align: 'right', sortable: true },
  { name: 'paid_amount', label: 'Paid', field: 'paid_amount', align: 'right', sortable: true },
  { name: 'due_amount', label: 'Due', field: 'due_amount', align: 'right', sortable: true },
  { name: 'status', label: 'Status', field: 'status', align: 'left', sortable: true },
];
</script>
