<template>
  <q-page class="q-pa-sm page-fixed-layout column no-wrap overflow-hidden">
    <div class="col row no-wrap overflow-hidden report-layout">
      <nav class="report-nav column flex-shrink-0" aria-label="Proxy purchase reports">
        <div class="text-overline text-grey-7 q-px-sm q-pb-xs">Reports</div>
        <q-list padding class="q-pa-none report-nav__list">
          <q-item
            v-for="item in reportItems"
            :key="item.key"
            v-ripple
            clickable
            :active="activeReport === item.key"
            active-class="report-nav__item--active"
            class="report-nav__item rounded-borders"
            @click="activeReport = item.key"
          >
            <q-item-section avatar class="report-nav__avatar">
              <q-icon :name="item.icon" size="18px" />
            </q-item-section>
            <q-item-section>
              <q-item-label class="text-body2">{{ item.label }}</q-item-label>
              <q-item-label caption class="text-caption">{{ item.scope }}</q-item-label>
            </q-item-section>
          </q-item>
        </q-list>
      </nav>

      <q-separator vertical class="q-mx-sm" />

      <section
        v-if="activeReport === 'shipment-pnl'"
        class="col column no-wrap overflow-hidden report-panel"
      >
        <PpShipmentPnlReportPanel />
      </section>
      <section
        v-else-if="activeReport === 'store'"
        class="col column no-wrap overflow-hidden report-panel"
      >
        <PpStoreReportPanel />
      </section>
      <section
        v-else-if="activeReport === 'cargo'"
        class="col column no-wrap overflow-hidden report-panel"
      >
        <PpCargoDuePaidReportPanel />
      </section>
      <section
        v-else-if="activeReport === 'supplier'"
        class="col column no-wrap overflow-hidden report-panel"
      >
        <PpSupplierDuePaidReportPanel />
      </section>
      <section
        v-else
        class="col column no-wrap overflow-hidden report-panel"
      >
        <ProxyPurchaseBillingReportPanel />
      </section>
    </div>
  </q-page>
</template>

<script setup lang="ts">
import { onMounted, ref, watch } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import ProxyPurchaseBillingReportPanel from '../components/ProxyPurchaseBillingReportPanel.vue';
import PpCargoDuePaidReportPanel from '../components/reports/PpCargoDuePaidReportPanel.vue';
import PpShipmentPnlReportPanel from '../components/reports/PpShipmentPnlReportPanel.vue';
import PpStoreReportPanel from '../components/reports/PpStoreReportPanel.vue';
import PpSupplierDuePaidReportPanel from '../components/reports/PpSupplierDuePaidReportPanel.vue';

type ReportKey = 'shipment-pnl' | 'store' | 'cargo' | 'supplier' | 'billing';

interface ReportNavItem {
  key: ReportKey;
  label: string;
  scope: string;
  icon: string;
}

const REPORT_ITEMS: readonly ReportNavItem[] = [
  {
    key: 'shipment-pnl',
    label: 'Shipment P&L',
    scope: 'Per shipment',
    icon: 'ph ph-package',
  },
  {
    key: 'store',
    label: 'Store',
    scope: 'Total due · Month/Year paid',
    icon: 'ph ph-storefront',
  },
  {
    key: 'cargo',
    label: 'Cargo Due & Paid',
    scope: 'Total due · Month/Year paid',
    icon: 'ph ph-truck',
  },
  {
    key: 'supplier',
    label: 'Supplier Due & Paid',
    scope: 'Total due · Month/Year paid',
    icon: 'ph ph-buildings',
  },
  {
    key: 'billing',
    label: 'Customer & AP Billing',
    scope: 'Customer & AP snapshot',
    icon: 'ph ph-chart-bar',
  },
];

const REPORT_KEYS: readonly ReportKey[] = REPORT_ITEMS.map((item) => item.key);

const isReportKey = (value: string): value is ReportKey =>
  (REPORT_KEYS as readonly string[]).includes(value);

const route = useRoute();
const router = useRouter();

const reportItems = REPORT_ITEMS;
const activeReport = ref<ReportKey>('shipment-pnl');

const reportQueryValue = (key: ReportKey): string | undefined =>
  key === 'shipment-pnl' ? undefined : key;

const syncReportFromQuery = () => {
  const raw = route.query.report;
  const next = typeof raw === 'string' && isReportKey(raw) ? raw : 'shipment-pnl';
  if (activeReport.value !== next) {
    activeReport.value = next;
  }
};

watch(() => route.query.report, () => syncReportFromQuery());

watch(activeReport, (key) => {
  const desired = reportQueryValue(key);
  const current = typeof route.query.report === 'string' ? route.query.report : undefined;
  if (current === desired || (desired === undefined && !current)) {
    return;
  }
  void router.replace({
    name: route.name ?? 'proxy-purchase-billing-report-page',
    query: {
      ...route.query,
      report: desired,
    },
  });
});

onMounted(() => {
  syncReportFromQuery();
});
</script>

<style scoped>
.page-fixed-layout {
  height: calc(100vh - 55px);
  width: 100%;
}

.report-layout {
  min-height: 0;
  width: 100%;
}

.report-nav {
  width: 210px;
}

.report-nav__list :deep(.q-item) {
  min-height: 48px;
  padding: 8px 10px;
}

.report-nav__avatar {
  min-width: 28px;
  padding-right: 8px;
}

.report-nav__item--active {
  color: var(--q-primary);
  background: color-mix(in srgb, var(--q-primary) 12%, transparent);
  font-weight: 600;
}

.report-panel {
  min-width: 0;
  height: 100%;
  padding-top: 2px;
}
</style>
