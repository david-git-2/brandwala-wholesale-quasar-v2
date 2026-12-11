<template>
  <div class="column q-gutter-y-md">
    <div class="row items-center justify-between q-gutter-sm wrap">
      <div class="text-subtitle1 text-weight-semibold">Supplier Billing &amp; Store Purchases</div>
      <span class="text-caption text-grey-7">
        Last updated: <strong class="text-weight-medium">{{ formattedRefreshedAt }}</strong>
      </span>
    </div>

    <TfSkeletonRows v-if="billingQuery.isPending.value" :rows="5" :cols="1" />

    <TfEmptyState
      v-else-if="billingQuery.isError.value"
      title="Could not load supplier billing"
      :message="billingQuery.error.value?.message ?? 'Try again later.'"
      icon="ph ph-warning-circle"
    />

    <template v-else>
      <!-- 4 Summary KPI Cards (grouped by currency) -->
      <div class="row q-col-gutter-sm">
        <div class="col-12 col-sm-6 col-md-3">
          <q-card flat bordered class="full-height">
            <q-card-section class="q-pa-sm">
              <div class="text-caption text-grey-7">Items Purchased</div>
              <div v-if="!summary.length" class="text-h6 text-weight-bold q-mt-xs">0.00</div>
              <div v-else class="column q-gutter-y-xs q-mt-xs">
                <div v-for="s in summary" :key="`items-${s.currency_code}`" class="text-subtitle1 text-weight-bold">
                  {{ s.currency_code }} {{ fmt(s.items_paid) }}
                </div>
              </div>
            </q-card-section>
          </q-card>
        </div>

        <div class="col-12 col-sm-6 col-md-3">
          <q-card flat bordered class="full-height">
            <q-card-section class="q-pa-sm">
              <div class="text-caption text-grey-7">Store Charges (Ship/Tax/Other)</div>
              <div v-if="!summary.length" class="text-h6 text-weight-bold q-mt-xs">0.00</div>
              <div v-else class="column q-gutter-y-xs q-mt-xs">
                <div v-for="s in summary" :key="`ext-${s.currency_code}`" class="text-subtitle1 text-weight-bold">
                  {{ s.currency_code }} {{ fmt(s.store_extras_paid) }}
                </div>
              </div>
            </q-card-section>
          </q-card>
        </div>

        <div class="col-12 col-sm-6 col-md-3">
          <q-card flat bordered class="full-height">
            <q-card-section class="q-pa-sm">
              <div class="text-caption text-grey-7">Total Billed</div>
              <div v-if="!summary.length" class="text-h6 text-weight-bold q-mt-xs">0.00</div>
              <div v-else class="column q-gutter-y-xs q-mt-xs">
                <div v-for="s in summary" :key="`tot-${s.currency_code}`" class="text-subtitle1 text-weight-bold">
                  {{ s.currency_code }} {{ fmt(s.total_amount) }}
                  <span class="text-caption text-grey-7 text-weight-regular">({{ s.bill_count }} bills)</span>
                </div>
              </div>
            </q-card-section>
          </q-card>
        </div>

        <div class="col-12 col-sm-6 col-md-3">
          <q-card flat bordered class="full-height">
            <q-card-section class="q-pa-sm">
              <div class="text-caption text-grey-7">Paid / Due</div>
              <div v-if="!summary.length" class="text-h6 text-weight-bold q-mt-xs">0.00</div>
              <div v-else class="column q-gutter-y-xs q-mt-xs">
                <div v-for="s in summary" :key="`pd-${s.currency_code}`" class="text-body2">
                  <span class="text-positive text-weight-medium">{{ s.currency_code }} {{ fmt(s.paid_amount) }}</span>
                  <span class="text-grey-6"> / </span>
                  <span :class="s.due_amount > 0 ? 'text-negative text-weight-medium' : 'text-grey-7'">
                    {{ fmt(s.due_amount) }}
                  </span>
                </div>
              </div>
            </q-card-section>
          </q-card>
        </div>
      </div>

      <!-- Search, Status Filter & View Toggle -->
      <div class="row items-center justify-between q-gutter-sm wrap">
        <div class="row items-center q-gutter-sm wrap">
          <q-input
            v-model="search"
            dense
            outlined
            clearable
            placeholder="Search AP bill or store..."
            style="min-width: 220px"
          >
            <template #prepend>
              <q-icon name="ph ph-magnifying-glass" />
            </template>
          </q-input>

          <TfDrawerSectionTabs
            v-if="viewMode === 'ap_bills'"
            v-model="statusFilter"
            :tabs="statusTabs"
            aria-label="Supplier bill status filter"
          />
        </div>

        <TfDrawerSectionTabs
          v-model="viewMode"
          :tabs="viewModeTabs"
          aria-label="Supplier billing view mode"
        />
      </div>

      <!-- AP Bills View -->
      <template v-if="viewMode === 'ap_bills'">
        <TfEmptyState
          v-if="!filteredApBills.length"
          title="No AP bills found"
          message="Your store purchase bills will appear here."
          icon="ph ph-receipt"
        />

        <q-table
          v-else
          flat
          bordered
          row-key="ap_bill_id"
          :rows="filteredApBills"
          :columns="apBillColumns"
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
                  :aria-label="props.expand ? 'Collapse AP bill' : 'Expand AP bill'"
                  @click="props.expand = !props.expand"
                />
              </q-td>
              <q-td key="invoice_no" :props="props">
                <span class="text-weight-medium">{{ props.row.invoice_no || `Bill #${props.row.ap_bill_id}` }}</span>
              </q-td>
              <q-td key="store_host" :props="props">{{ props.row.store_host || '—' }}</q-td>
              <q-td key="invoice_date" :props="props">{{ props.row.invoice_date || '—' }}</q-td>
              <q-td key="items_paid" :props="props">{{ props.row.currency_code }} {{ fmt(props.row.items_paid) }}</q-td>
              <q-td key="shipping_paid" :props="props">{{ props.row.currency_code }} {{ fmt(props.row.shipping_paid) }}</q-td>
              <q-td key="tax_other" :props="props">
                {{ props.row.currency_code }} {{ fmt(props.row.tax_paid + props.row.other_paid) }}
              </q-td>
              <q-td key="total_amount" :props="props" class="text-weight-medium">
                {{ props.row.currency_code }} {{ fmt(props.row.total_amount) }}
              </q-td>
              <q-td key="paid_due" :props="props">
                <span class="text-positive">{{ fmt(props.row.paid_amount) }}</span>
                <span class="text-grey-6"> / </span>
                <span :class="props.row.due_amount > 0 ? 'text-negative text-weight-medium' : ''">
                  {{ fmt(props.row.due_amount) }}
                </span>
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
                      <td class="text-right text-weight-medium">{{ props.row.currency_code }} {{ fmt(ln.line_total) }}</td>
                    </tr>
                  </tbody>
                </q-markup-table>
              </q-td>
            </q-tr>
          </template>
        </q-table>
      </template>

      <!-- By Store View -->
      <template v-else>
        <TfEmptyState
          v-if="!filteredByStore.length"
          title="No store aggregates found"
          message="Store summaries will appear here once AP bills are generated."
          icon="ph ph-storefront"
        />

        <q-table
          v-else
          flat
          bordered
          :row-key="(r) => `${r.store_host}-${r.currency_code}`"
          :rows="filteredByStore"
          :columns="byStoreColumns"
          :pagination="{ rowsPerPage: 20 }"
        >
          <template #body-cell-items_paid="props">
            <q-td :props="props">{{ props.row.currency_code }} {{ fmt(props.row.items_paid) }}</q-td>
          </template>
          <template #body-cell-store_extras_paid="props">
            <q-td :props="props">{{ props.row.currency_code }} {{ fmt(props.row.store_extras_paid) }}</q-td>
          </template>
          <template #body-cell-total_amount="props">
            <q-td :props="props" class="text-weight-medium">
              {{ props.row.currency_code }} {{ fmt(props.row.total_amount) }}
            </q-td>
          </template>
          <template #body-cell-paid_due="props">
            <q-td :props="props">
              <span class="text-positive">{{ fmt(props.row.paid_amount) }}</span>
              <span class="text-grey-6"> / </span>
              <span :class="props.row.due_amount > 0 ? 'text-negative text-weight-medium' : ''">
                {{ fmt(props.row.due_amount) }}
              </span>
            </q-td>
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

type ViewMode = 'ap_bills' | 'by_store';
type StatusFilter = 'all' | 'draft' | 'issued' | 'paid';

const viewModeTabs = [
  { name: 'ap_bills', label: 'AP Bills' },
  { name: 'by_store', label: 'By Store' },
] as const satisfies readonly { name: ViewMode; label: string }[];

const statusTabs = [
  { name: 'all', label: 'All' },
  { name: 'draft', label: 'Draft' },
  { name: 'issued', label: 'Issued' },
  { name: 'paid', label: 'Paid' },
] as const satisfies readonly { name: StatusFilter; label: string }[];

const authStore = useAuthStore();

const tenantId = computed(() => {
  const tenant = authStore.selectedTenant;
  if (!tenant?.id) return null;
  return tenant.parent_id ?? tenant.id;
});

const viewMode = ref<ViewMode>('ap_bills');
const statusFilter = ref<StatusFilter>('all');
const search = ref('');

const billingQuery = useQuery({
  queryKey: computed(() => ppPurchaseQueryKeys.supplierBillingSummary(tenantId.value)),
  queryFn: async () => {
    const id = tenantId.value;
    if (id == null) throw new Error('No tenant selected');
    return ppBillsRepository.getSupplierBillingSummary(id);
  },
  enabled: computed(() => tenantId.value != null),
});

const summary = computed(() => billingQuery.data.value?.summary ?? []);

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
  return 'Item';
};

const filteredApBills = computed(() => {
  const rows = billingQuery.data.value?.ap_bills ?? [];
  const q = search.value.trim().toLowerCase();
  return rows.filter((r) => {
    if (statusFilter.value === 'draft' && r.status !== 'draft') return false;
    if (statusFilter.value === 'issued' && r.status !== 'issued' && r.status !== 'partial') return false;
    if (statusFilter.value === 'paid' && r.status !== 'paid' && r.status !== 'written_off') return false;
    if (!q) return true;
    return (
      (r.invoice_no ?? '').toLowerCase().includes(q) ||
      (r.store_host ?? '').toLowerCase().includes(q)
    );
  });
});

const filteredByStore = computed(() => {
  const rows = billingQuery.data.value?.by_store ?? [];
  const q = search.value.trim().toLowerCase();
  if (!q) return rows;
  return rows.filter((r) => r.store_host.toLowerCase().includes(q));
});

const apBillColumns: QTableColumn[] = [
  { name: 'invoice_no', label: 'AP Bill', field: 'invoice_no', align: 'left', sortable: true },
  { name: 'store_host', label: 'Store', field: 'store_host', align: 'left', sortable: true },
  { name: 'invoice_date', label: 'Date', field: 'invoice_date', align: 'left', sortable: true },
  { name: 'items_paid', label: 'Items', field: 'items_paid', align: 'right', sortable: true },
  { name: 'shipping_paid', label: 'Shipping', field: 'shipping_paid', align: 'right', sortable: true },
  { name: 'tax_other', label: 'Tax / Other', field: (r) => r.tax_paid + r.other_paid, align: 'right', sortable: true },
  { name: 'total_amount', label: 'Total', field: 'total_amount', align: 'right', sortable: true },
  { name: 'paid_due', label: 'Paid / Due', field: 'due_amount', align: 'right', sortable: true },
  { name: 'status', label: 'Status', field: 'status', align: 'left', sortable: true },
];

const byStoreColumns: QTableColumn[] = [
  { name: 'store_host', label: 'Store Host', field: 'store_host', align: 'left', sortable: true },
  { name: 'bill_count', label: 'AP Bills', field: 'bill_count', align: 'right', sortable: true },
  { name: 'items_paid', label: 'Items Paid', field: 'items_paid', align: 'right', sortable: true },
  { name: 'store_extras_paid', label: 'Store Charges', field: 'store_extras_paid', align: 'right', sortable: true },
  { name: 'total_amount', label: 'Total', field: 'total_amount', align: 'right', sortable: true },
  { name: 'paid_due', label: 'Paid / Due', field: 'due_amount', align: 'right', sortable: true },
];
</script>
