<template>
  <div class="column no-wrap full-width full-height report-shell">
    <!-- Header bar -->
    <div class="row items-center justify-between q-gutter-sm wrap flex-shrink-0">
      <div class="row items-center q-gutter-sm wrap">
        <div>
          <div class="text-subtitle1 text-weight-semibold">Store</div>
          <div class="text-caption text-grey-7">
            Order value, paid, and due per store across AP bills. Expand a store to branch into bills and bill details.
          </div>
        </div>
        <q-badge outline color="primary" label="All AP bills · Month/Year paid" />
      </div>

      <div class="row items-center q-gutter-xs wrap">
        <q-btn-toggle
          v-model="periodMode"
          dense
          no-caps
          unelevated
          toggle-color="primary"
          color="grey-3"
          text-color="dark"
          :options="[
            { label: 'Month', value: 'month' },
            { label: 'Year', value: 'year' },
          ]"
          aria-label="Paid period granularity"
        />
        <q-input
          v-if="periodMode === 'month'"
          :model-value="periodMonth"
          :type="'month' as never"
          dense
          outlined
          aria-label="Select month"
          style="width: 155px"
          @update:model-value="periodMonth = String($event ?? '')"
        />
        <q-select
          v-else
          v-model="periodYear"
          :options="yearOptions"
          dense
          outlined
          aria-label="Select year"
          style="width: 105px"
        />
      </div>
    </div>

    <!-- KPI Strip -->
    <div class="kpi-strip flex-shrink-0">
      <q-card v-for="ccy in currencyTotals" :key="ccy.currency_code" flat bordered>
        <q-card-section class="q-py-xs q-px-sm">
          <div class="text-caption text-grey-7">
            {{ ccy.currency_code }} · Order Value
          </div>
          <div class="text-subtitle1 text-weight-bold font-mono q-mt-xs">
            {{ fmtCcy(ccy.currency_code, ccy.total_order_value) }}
          </div>
          <div class="text-caption text-grey-7">
            <span class="text-positive">Paid {{ fmtNum(ccy.total_paid) }}</span>
            <span> · </span>
            <span :class="ccy.total_due > 0 ? 'text-negative text-weight-medium' : ''">
              Due {{ fmtNum(ccy.total_due) }}
            </span>
          </div>
        </q-card-section>
      </q-card>

      <q-card v-if="!currencyTotals.length" flat bordered>
        <q-card-section class="q-py-xs q-px-sm">
          <div class="text-caption text-grey-7">Total Due</div>
          <div class="text-subtitle1 text-weight-bold font-mono q-mt-xs">0.00</div>
        </q-card-section>
      </q-card>

      <q-card v-if="currencyTotals.length" flat bordered>
        <q-card-section class="q-py-xs q-px-sm">
          <div class="text-caption text-grey-7">Paid ({{ periodLabel }})</div>
          <div
            v-for="ccy in currencyTotals"
            :key="`period-${ccy.currency_code}`"
            class="text-subtitle2 text-weight-bold text-positive font-mono q-mt-xs"
          >
            {{ fmtCcy(ccy.currency_code, ccy.paid_in_period) }}
          </div>
        </q-card-section>
      </q-card>
    </div>

    <!-- Search & Tree Controls -->
    <div class="row items-center justify-between q-gutter-sm wrap flex-shrink-0">
      <q-input
        v-model="search"
        dense
        outlined
        clearable
        placeholder="Search store host or currency..."
        style="min-width: 240px"
      >
        <template #prepend>
          <q-icon name="ph ph-magnifying-glass" />
        </template>
      </q-input>

      <q-btn
        v-if="filteredRows.length"
        flat
        dense
        no-caps
        size="sm"
        color="primary"
        :icon="allStoresExpanded ? 'ph ph-arrows-in-line-vertical' : 'ph ph-arrows-out-line-vertical'"
        :label="allStoresExpanded ? 'Collapse all stores' : 'Expand all stores'"
        @click="toggleAllStores"
      />
    </div>

    <!-- Store Tree List -->
    <q-card flat bordered class="col column no-wrap overflow-hidden">
      <div v-if="storeListQuery.isPending.value" class="q-pa-md">
        <TfSkeletonRows :rows="6" :cols="1" />
      </div>

      <div v-else-if="!filteredRows.length" class="q-pa-lg">
        <TfEmptyState
          title="No store bills yet"
          message="Stores with proxy purchase AP bills will appear here."
          icon="ph ph-storefront"
        />
      </div>

      <div v-else class="col scroll q-pa-sm pp-store-tree">
        <div
          v-for="row in filteredRows"
          :key="row.row_key"
          class="pp-store-tree__node q-mb-xs"
        >
          <div
            class="pp-store-tree__root row items-center justify-between q-gutter-x-sm wrap cursor-pointer"
            @click="toggleStore(row.row_key)"
          >
            <div class="row items-center q-gutter-x-xs wrap min-w-0">
              <q-btn
                size="sm"
                flat
                round
                dense
                :icon="isStoreExpanded(row.row_key) ? 'ph ph-caret-down' : 'ph ph-caret-right'"
                :aria-label="isStoreExpanded(row.row_key) ? 'Collapse store bills' : 'Expand store bills'"
                @click.stop="toggleStore(row.row_key)"
              />

              <q-icon name="ph ph-storefront" size="16px" color="primary" />

              <span class="text-body2 text-weight-bold">{{ row.store_host }}</span>

              <q-badge outline color="grey-7" :label="row.currency_code" class="font-mono" />

              <q-badge
                outline
                color="primary"
                :label="`${row.bill_count} ${row.bill_count === 1 ? 'bill' : 'bills'}`"
                class="font-mono"
              />
            </div>

            <div class="row items-center q-gutter-x-md text-caption font-mono wrap">
              <span>
                Order <strong class="text-body2">{{ fmtNum(row.total_order_value) }}</strong>
              </span>
              <span class="text-grey-7">
                Items {{ fmtNum(row.items_total) }}
              </span>
              <span class="text-grey-7">
                Extras {{ fmtNum(row.extras_total) }}
              </span>
              <span class="text-positive">
                Paid {{ fmtNum(row.total_paid) }}
              </span>
              <span :class="row.total_due > 0 ? 'text-negative text-weight-medium' : 'text-grey-7'">
                Due {{ fmtNum(row.total_due) }}
              </span>
              <span class="text-grey-7">
                {{ periodLabel }}: {{ fmtNum(row.paid_in_period) }}
              </span>
              <q-btn
                size="xs"
                flat
                round
                dense
                icon="ph ph-arrow-square-out"
                aria-label="Open store detail page"
                @click.stop="openStoreDetail(row)"
              >
                <q-tooltip>Open store report page</q-tooltip>
              </q-btn>
            </div>
          </div>

          <PpStoreReportBillsBranch
            v-if="isStoreExpanded(row.row_key) && tenantId != null"
            :tenant-id="tenantId"
            :store-host="row.store_host"
            :currency-code="row.currency_code"
          />
        </div>
      </div>
    </q-card>
  </div>
</template>

<script setup lang="ts">
import { useQuery } from '@tanstack/vue-query';
import { computed, ref } from 'vue';
import { useRouter } from 'vue-router';
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';
import TfSkeletonRows from 'src/components/ui/TfSkeletonRows.vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { ppBillsRepository, type PpStoreReportRow } from '../../repositories/ppBillsRepository';
import { ppPurchaseQueryKeys } from '../../shared/queryKeys/ppPurchaseQueryKeys';
import type { ReportPeriodMode } from './PpReportListShell.vue';
import PpStoreReportBillsBranch from './PpStoreReportBillsBranch.vue';

const router = useRouter();
const authStore = useAuthStore();
const tenantId = computed(() => authStore.selectedTenant?.id ?? null);

const now = new Date();
const search = ref('');
const periodMode = ref<ReportPeriodMode>('month');
const periodMonth = ref(`${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}`);
const periodYear = ref(now.getFullYear());
const expandedStores = ref<Record<string, boolean>>({});

const yearOptions = computed(() => {
  const current = new Date().getFullYear();
  return [current, current - 1, current - 2, current - 3];
});

const periodLabel = computed(() =>
  periodMode.value === 'month' ? periodMonth.value : String(periodYear.value),
);

const storeListQuery = useQuery({
  queryKey: computed(() =>
    ppPurchaseQueryKeys.storeReportList(
      tenantId.value,
      periodMode.value,
      periodMonth.value,
      periodYear.value,
    ),
  ),
  queryFn: () =>
    ppBillsRepository.getStoreReportList(tenantId.value!, {
      periodMode: periodMode.value,
      periodMonth: periodMonth.value,
      periodYear: periodYear.value,
    }),
  enabled: computed(() => tenantId.value != null),
});

const rows = computed(() => storeListQuery.data.value ?? []);

const filteredRows = computed(() => {
  const q = search.value.trim().toLowerCase();
  if (!q) return rows.value;
  return rows.value.filter(
    (row) =>
      row.store_host.toLowerCase().includes(q) ||
      row.currency_code.toLowerCase().includes(q),
  );
});

const isStoreExpanded = (rowKey: string) => Boolean(expandedStores.value[rowKey]);

const allStoresExpanded = computed(
  () =>
    filteredRows.value.length > 0 &&
    filteredRows.value.every((r) => Boolean(expandedStores.value[r.row_key])),
);

const toggleStore = (rowKey: string) => {
  expandedStores.value = {
    ...expandedStores.value,
    [rowKey]: !expandedStores.value[rowKey],
  };
};

const toggleAllStores = () => {
  const next = !allStoresExpanded.value;
  const updated: Record<string, boolean> = { ...expandedStores.value };
  for (const row of filteredRows.value) {
    updated[row.row_key] = next;
  }
  expandedStores.value = updated;
};

const currencyTotals = computed(() => {
  const map = new Map<
    string,
    {
      currency_code: string;
      total_order_value: number;
      total_paid: number;
      total_due: number;
      paid_in_period: number;
    }
  >();
  for (const row of filteredRows.value) {
    const existing = map.get(row.currency_code) ?? {
      currency_code: row.currency_code,
      total_order_value: 0,
      total_paid: 0,
      total_due: 0,
      paid_in_period: 0,
    };
    existing.total_order_value += row.total_order_value;
    existing.total_paid += row.total_paid;
    existing.total_due += row.total_due;
    existing.paid_in_period += row.paid_in_period;
    map.set(row.currency_code, existing);
  }
  return Array.from(map.values());
});

const fmtNum = (val: number) =>
  Number(val ?? 0).toLocaleString('en-US', {
    minimumFractionDigits: 2,
    maximumFractionDigits: 2,
  });

const fmtCcy = (ccy: string, val: number) => `${ccy} ${fmtNum(val)}`;

const openStoreDetail = (row: PpStoreReportRow) => {
  void router.push({
    name: 'proxy-purchase-store-report-detail-page',
    params: { storeHost: row.store_host },
  });
};
</script>

<style scoped>
.report-shell {
  gap: 10px;
  min-width: 0;
  min-height: 0;
}

.kpi-strip {
  display: grid;
  grid-template-columns: repeat(auto-fit, minmax(170px, 220px));
  gap: 8px;
}

@media (max-width: 599px) {
  .kpi-strip {
    grid-template-columns: repeat(2, minmax(0, 1fr));
  }
}

.pp-store-tree__root {
  padding: 8px 10px;
  border: 1px solid var(--tf-neutral-border, rgba(128, 128, 128, 0.28));
  border-radius: 8px;
  transition: background-color 0.15s ease;
}

.pp-store-tree__root:hover {
  background: var(--tf-disabled-bg, rgba(128, 128, 128, 0.08));
}
</style>
