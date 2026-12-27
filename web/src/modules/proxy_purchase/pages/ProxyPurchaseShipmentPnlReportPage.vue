<template>
  <q-page class="q-pa-md paper-page">
    <div class="paper-report">
      <!-- 1. Header -->
      <header class="section-block hairline-b">
        <div class="header-grid">
          <div class="min-w-0">
            <div class="row items-center q-gutter-x-sm wrap">
              <h1 class="report-title q-ma-none">{{ shipmentHeader.name }}</h1>
              <TfStatusBadge
                :status="statusBadge(shipmentHeader.status)"
                :label="STATUS_LABELS[shipmentHeader.status] ?? shipmentHeader.status"
              />
              <span
                class="status-pill"
                :class="mockSummary.netProfitBdt >= 0 ? 'status-pill--positive' : 'status-pill--warning'"
              >
                {{ mockSummary.netProfitBdt >= 0 ? 'Net Profit' : 'Net Loss' }}
              </span>
              <span class="status-pill status-pill--warning">Mock Data</span>
            </div>

            <div class="meta-line q-mt-sm">
              <span class="font-mono">{{ shipmentHeader.code }}</span>
              <span>·</span>
              <span>Cargo: {{ shipmentHeader.cargoPartner }}</span>
              <span>·</span>
              <span class="font-mono">
                Weight: {{ shipmentHeader.totalWeightKg.toFixed(2) }} kg
              </span>
              <span>·</span>
              <span class="font-mono">
                FX: {{ mockSummary.sourceCurrency }} 1 = {{ fmtBdt(mockSummary.settlementFxRate) }}
              </span>
            </div>
          </div>

          <div class="header-right">
            <div class="timeline-meta">
              <div>
                Billed AR Weight:
                <strong class="font-mono">{{ mockSummary.billedWeightKg.toFixed(2) }} kg</strong>
                <span class="muted-text"> ({{ weightDeltaLabel }})</span>
              </div>
              <div class="muted-text q-mt-xs">
                {{ mockSummary.billedUnits }}/{{ mockSummary.totalUnits }} units AR-billed
                · {{ mockSummary.lossUnits }} lost/damaged
              </div>
            </div>

            <div class="row items-center q-gutter-xs justify-end q-mt-sm wrap">
              <TfBtn
                variant="secondary"
                size="sm"
                icon="ph ph-copy"
                :label="copiedSummary ? 'Copied!' : 'Copy Summary'"
                @click="copySummary"
              />
              <TfBtn
                variant="secondary"
                size="sm"
                icon="ph ph-download-simple"
                label="Export CSV"
                @click="exportActiveTabCsv"
              />
            </div>
          </div>
        </div>
      </header>

      <!-- 2. Headline P&L + Unit Economics -->
      <section class="section-block hairline-b">
        <div class="kpi-grid">
          <div class="kpi-item">
            <div class="kpi-label">Total Cost (AP + Loss)</div>
            <div class="kpi-value font-mono">{{ fmtBdt(mockSummary.totalCostBdt) }}</div>
            <div class="kpi-sub">
              Items {{ fmtBdt(mockSummary.apItemsBdt) }} · Extras {{ fmtBdt(mockSummary.apExtrasBdt) }}
            </div>
          </div>

          <div class="kpi-item">
            <div class="kpi-label">Total Revenue (AR)</div>
            <div class="kpi-value font-mono">{{ fmtBdt(mockSummary.totalRevenueBdt) }}</div>
            <div class="kpi-sub">
              <span class="text-positive">{{ collectedPct }}% collected</span>
              <span> · Cargo {{ fmtBdt(mockSummary.arCargoBdt) }}</span>
            </div>
          </div>

          <div class="kpi-item">
            <div class="kpi-label">Net Profit / Loss</div>
            <div
              class="kpi-value font-mono"
              :class="mockSummary.netProfitBdt >= 0 ? 'text-positive' : 'text-negative'"
            >
              {{ fmtSignedBdt(mockSummary.netProfitBdt) }}
            </div>
            <div class="kpi-sub">
              Margin {{ mockSummary.marginPct.toFixed(1) }}% · Loss {{ fmtBdt(mockSummary.lossDamageCostBdt) }}
            </div>
          </div>

          <div class="kpi-item">
            <div class="kpi-label">Unbilled Potential</div>
            <div class="kpi-value font-mono text-warning">
              {{ fmtBdt(mockSummary.unbilledPotentialBdt) }}
            </div>
            <div class="kpi-sub">
              {{ mockSummary.unbilledUnits }} local received units not yet AR-billed
            </div>
          </div>
        </div>

        <div class="unit-strip q-mt-md">
          <span class="unit-strip__title">Breakdown</span>
          <div class="unit-strip__items">
            <span>
              Items Net:
              <strong class="font-mono text-positive">
                {{ fmtSignedBdt(mockSummary.arItemsBdt - mockSummary.apItemsBdt) }}
              </strong>
            </span>
            <span class="unit-sep" />
            <span>
              Store Extras Net:
              <strong class="font-mono text-positive">
                {{ fmtSignedBdt(mockSummary.arExtrasBdt - mockSummary.apExtrasBdt) }}
              </strong>
            </span>
            <span class="unit-sep" />
            <span>
              Cargo Net:
              <strong class="font-mono text-positive">
                {{ fmtSignedBdt(mockSummary.arCargoBdt - mockSummary.apCargoBdt) }}
              </strong>
            </span>
            <span class="unit-sep" />
            <span>
              Unrecovered Loss:
              <strong class="font-mono text-negative">
                -{{ fmtBdt(mockSummary.lossDamageCostBdt) }}
              </strong>
            </span>
          </div>
        </div>
      </section>

      <!-- 3. Charts: Waterfall Bridge + Units Donut -->
      <section class="section-block hairline-b">
        <div class="two-col-grid">
          <div class="min-w-0">
            <div class="section-head q-mb-md">
              <div>
                <span class="section-title">From Revenue to Net P&amp;L</span>
                <span class="text-caption muted-text q-ml-sm">BDT bridge</span>
              </div>
              <span class="text-caption font-mono muted-text">
                {{
                  hoveredBar
                    ? `${hoveredBar.label}: ${hoveredBar.exact} (${hoveredBar.pct})`
                    : `Net margin ${mockSummary.marginPct.toFixed(1)}% of revenue`
                }}
              </span>
            </div>

            <svg viewBox="0 0 560 220" class="waterfall-svg" role="img" aria-label="Shipment P&L waterfall chart">
              <line
                v-for="tick in waterfallTicks"
                :key="tick"
                x1="0"
                :y1="tick"
                x2="560"
                :y2="tick"
                class="wf-gridline"
              />
              <line x1="0" :y1="wfZeroY" x2="560" :y2="wfZeroY" class="wf-zeroline" />
              <line
                v-for="(conn, idx) in waterfallConnectors"
                :key="`conn-${idx}`"
                :x1="conn.x1"
                :y1="conn.y"
                :x2="conn.x2"
                :y2="conn.y"
                class="wf-connector"
              />
              <g
                v-for="bar in waterfallBars"
                :key="bar.id"
                class="wf-bar-group"
                :class="{ 'wf-bar-group--dim': hoveredBar && hoveredBar.id !== bar.id }"
                @mouseenter="hoveredBarId = bar.id"
                @mouseleave="hoveredBarId = null"
              >
                <rect :x="bar.x - 6" y="6" :width="bar.w + 12" height="190" fill="transparent" />
                <text
                  :x="bar.x + bar.w / 2"
                  :y="bar.y - 7"
                  text-anchor="middle"
                  class="wf-val-label font-mono"
                  :class="bar.textClass"
                >
                  {{ bar.short }}
                </text>
                <rect
                  :x="bar.x"
                  :y="bar.y"
                  :width="bar.w"
                  :height="bar.h"
                  rx="4"
                  :class="bar.fillClass"
                />
                <text :x="bar.x + bar.w / 2" y="198" text-anchor="middle" class="wf-axis-label">
                  {{ bar.label }}
                </text>
                <text :x="bar.x + bar.w / 2" y="213" text-anchor="middle" class="wf-pct-label font-mono">
                  {{ bar.pct }}
                </text>
              </g>
            </svg>
          </div>

          <div class="min-w-0 two-col-right">
            <div class="section-head q-mb-md">
              <span class="section-title">Units &amp; Weight Reconciliation</span>
              <span class="text-caption font-mono muted-text">{{ mockSummary.totalUnits }} pcs</span>
            </div>

            <div class="donut-layout">
              <div class="donut-wrap">
                <svg viewBox="0 0 140 140" class="donut-svg" role="img" aria-label="Units reconciliation donut">
                  <circle cx="70" cy="70" r="54" class="donut-track" />
                  <circle
                    cx="70"
                    cy="70"
                    r="54"
                    class="donut-arc donut-arc--sold"
                    :class="{ 'donut-arc--dim': hoveredSlice === 'unbilled' }"
                    :stroke-dasharray="`${billedDash} ${circumference}`"
                    stroke-dashoffset="0"
                    @mouseenter="hoveredSlice = 'billed'"
                    @mouseleave="hoveredSlice = null"
                  />
                  <circle
                    cx="70"
                    cy="70"
                    r="54"
                    class="donut-arc donut-arc--stock"
                    :class="{ 'donut-arc--dim': hoveredSlice === 'billed' }"
                    :stroke-dasharray="`${unbilledDash} ${circumference}`"
                    :stroke-dashoffset="`-${billedDash}`"
                    @mouseenter="hoveredSlice = 'unbilled'"
                    @mouseleave="hoveredSlice = null"
                  />
                </svg>
                <div class="donut-center">
                  <div class="donut-center__pct font-mono">
                    {{ hoveredSlice === 'unbilled' ? `${unbilledPct}%` : `${billedPct}%` }}
                  </div>
                  <div class="donut-center__sub">
                    {{ hoveredSlice === 'unbilled' ? `${mockSummary.unbilledUnits} unbilled` : `${mockSummary.billedUnits} billed` }}
                  </div>
                </div>
              </div>

              <div class="donut-stats">
                <div class="stat-row">
                  <div class="row items-center q-gutter-x-sm">
                    <span class="legend-dot legend-dot--sold" />
                    <span>AR Billed</span>
                  </div>
                  <span class="font-mono text-weight-medium">{{ mockSummary.billedUnits }} pcs</span>
                </div>
                <div class="stat-row">
                  <div class="row items-center q-gutter-x-sm">
                    <span class="legend-dot legend-dot--stock" />
                    <span>Unbilled Local</span>
                  </div>
                  <span class="font-mono text-weight-medium">{{ mockSummary.unbilledUnits }} pcs</span>
                </div>
                <div class="stat-row">
                  <div class="row items-center q-gutter-x-sm">
                    <span class="legend-dot legend-dot--lost" />
                    <span>Lost / Damaged</span>
                  </div>
                  <span class="font-mono text-negative">{{ mockSummary.lossUnits }} pcs</span>
                </div>

                <div class="spread-box q-mt-xs">
                  <div class="row justify-between text-caption q-mb-xs">
                    <span class="muted-text">Cost vs Profit Share</span>
                    <span class="font-mono">{{ itemsSharePct }}% / {{ cargoSharePct }}% / {{ profitSharePct }}%</span>
                  </div>
                  <div class="spread-bar">
                    <div class="spread-bar__goods" :style="{ width: `${itemsSharePct}%` }" />
                    <div class="spread-bar__flight" :style="{ width: `${cargoSharePct}%` }" />
                    <div class="spread-bar__profit" :style="{ width: `${profitSharePct}%` }" />
                  </div>
                  <div class="row justify-between text-caption q-mt-xs">
                    <span class="muted-text">Weight (Actual / Billed)</span>
                    <span class="font-mono">
                      {{ shipmentHeader.totalWeightKg.toFixed(1) }} / {{ mockSummary.billedWeightKg.toFixed(1) }} kg
                    </span>
                  </div>
                </div>
              </div>
            </div>
          </div>
        </div>
      </section>

      <!-- 4. Detailed Ledger -->
      <section class="section-block">
        <div class="ledger-toolbar q-mb-md">
          <TfDrawerSectionTabs
            v-model="activeTab"
            :tabs="ledgerTabs"
            aria-label="Shipment P&L detail sections"
          />

          <q-input
            v-if="activeTab !== 'pnl'"
            v-model="ledgerSearch"
            dense
            outlined
            clearable
            placeholder="Filter rows..."
            class="ledger-search"
          >
            <template #prepend>
              <q-icon name="ph ph-magnifying-glass" size="16px" />
            </template>
          </q-input>
        </div>

        <div class="table-wrap">
          <table v-if="activeTab === 'pnl'" class="ledger-table">
            <thead>
              <tr>
                <th>Category</th>
                <th class="num">AR Revenue (BDT)</th>
                <th class="num">AP Cost / Loss (BDT)</th>
                <th class="num">Net (BDT)</th>
                <th>Accounting Rule</th>
              </tr>
            </thead>
            <tbody>
              <tr v-for="row in pnlBreakdownRows" :key="row.category">
                <td class="text-weight-medium">{{ row.category }}</td>
                <td class="num">{{ fmtBdt(row.ar_bdt) }}</td>
                <td class="num">{{ fmtBdt(row.ap_bdt) }}</td>
                <td class="num" :class="row.net_bdt >= 0 ? 'text-positive' : 'text-negative'">
                  {{ fmtSignedBdt(row.net_bdt) }}
                </td>
                <td class="muted-text">{{ row.note }}</td>
              </tr>
              <tr class="totals-row">
                <td>Total Shipment P&amp;L</td>
                <td class="num">{{ fmtBdt(mockSummary.totalRevenueBdt) }}</td>
                <td class="num">{{ fmtBdt(mockSummary.totalCostBdt + mockSummary.lossDamageCostBdt) }}</td>
                <td class="num" :class="mockSummary.netProfitBdt >= 0 ? 'text-positive' : 'text-negative'">
                  {{ fmtSignedBdt(mockSummary.netProfitBdt) }}
                </td>
                <td class="muted-text">Margin {{ mockSummary.marginPct.toFixed(1) }}%</td>
              </tr>
            </tbody>
          </table>

          <table v-else-if="activeTab === 'lines'" class="ledger-table">
            <thead>
              <tr>
                <th>Customer</th>
                <th>Item / Store</th>
                <th>Shipped / Placed</th>
                <th class="num">Local Recv</th>
                <th class="num">Lost/Dmg</th>
                <th class="num">AP Cost (BDT)</th>
                <th class="num">AR Billed (BDT)</th>
                <th class="num">Line Net (BDT)</th>
              </tr>
            </thead>
            <tbody>
              <tr v-for="row in filteredOrderLines" :key="row.id">
                <td class="text-weight-medium">{{ row.customer }}</td>
                <td>{{ row.item }}</td>
                <td class="font-mono">{{ row.qty_split }}</td>
                <td class="num">{{ row.received_qty }}</td>
                <td class="num" :class="row.damaged_lost_qty > 0 ? 'text-negative' : 'muted-text'">
                  {{ row.damaged_lost_qty }}
                </td>
                <td class="num">{{ fmtBdt(row.ap_cost_bdt) }}</td>
                <td class="num">{{ fmtBdt(row.ar_billed_bdt) }}</td>
                <td class="num" :class="row.net_bdt >= 0 ? 'text-positive' : 'text-negative'">
                  {{ fmtSignedBdt(row.net_bdt) }}
                </td>
              </tr>
            </tbody>
          </table>

          <table v-else class="ledger-table">
            <thead>
              <tr>
                <th>Bill Kind</th>
                <th>Invoice #</th>
                <th>Status</th>
                <th>Counterparty</th>
                <th class="num">Source</th>
                <th class="num">BDT</th>
                <th class="num">Payment</th>
              </tr>
            </thead>
            <tbody>
              <tr v-for="row in filteredBills" :key="row.id">
                <td class="font-mono">{{ row.kind }}</td>
                <td class="text-weight-medium font-mono">{{ row.invoice_no }}</td>
                <td>{{ row.status }}</td>
                <td>{{ row.counterparty }}</td>
                <td class="num">{{ row.amount_display }}</td>
                <td class="num">{{ row.bdt_display }}</td>
                <td class="num muted-text">{{ row.paid_due }}</td>
              </tr>
            </tbody>
          </table>
        </div>
      </section>
    </div>
  </q-page>
</template>

<script setup lang="ts">
import { useQuery } from '@tanstack/vue-query';
import { computed, ref } from 'vue';
import { useRoute } from 'vue-router';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfDrawerSectionTabs from 'src/components/ui/TfDrawerSectionTabs.vue';
import TfStatusBadge from 'src/components/ui/TfStatusBadge.vue';
import { usePageBreadcrumbs } from 'src/composables/useBreadcrumbs';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { ppShipmentRepository } from '../repositories/ppShipmentRepository';
import { ppShipmentQueryKeys } from '../shared/queryKeys/ppShipmentQueryKeys';
import type { PpShipmentStatus } from '../types/ppShipment';

const route = useRoute();
const authStore = useAuthStore();

const tenantId = computed(() => authStore.selectedTenant?.id ?? null);
const shipmentId = computed(() => {
  const raw = Number(route.params.shipmentId);
  return Number.isFinite(raw) && raw > 0 ? raw : null;
});

const shipmentQuery = useQuery({
  queryKey: computed(() =>
    ppShipmentQueryKeys.detail(tenantId.value, shipmentId.value ?? 0),
  ),
  queryFn: () => ppShipmentRepository.getShipment(tenantId.value!, shipmentId.value!),
  enabled: computed(() => tenantId.value != null && shipmentId.value != null),
});

const STATUS_LABELS: Record<PpShipmentStatus, string> = {
  draft: 'Draft',
  cargo_warehouse: 'Cargo Warehouse',
  in_flight: 'In Flight',
  local_warehouse: 'Local Warehouse',
  cancelled: 'Cancelled',
};

const statusBadge = (status: PpShipmentStatus): string => {
  if (status === 'local_warehouse') return 'completed';
  if (status === 'cancelled') return 'cancelled';
  if (status === 'in_flight') return 'info';
  if (status === 'cargo_warehouse') return 'pending';
  return 'draft';
};

const shipmentHeader = computed(() => {
  const s = shipmentQuery.data.value;
  return {
    code: s?.shipment_code ?? `SHP-${shipmentId.value ?? '001'}`,
    name: s?.name ?? 'UK Air Batch (Sample)',
    status: s?.status ?? ('local_warehouse' as PpShipmentStatus),
    cargoPartner: 'DHL UK Cargo (Sample)',
    totalWeightKg: s?.total_weight_kg ?? 48.5,
  };
});

usePageBreadcrumbs(() => [
  { label: 'Proxy Purchase', to: { name: 'proxy-purchase-home-page' } },
  { label: 'Reports', to: { name: 'proxy-purchase-billing-report-page' } },
  { label: shipmentHeader.value.code },
]);

const mockSummary = {
  sourceCurrency: 'GBP',
  settlementFxRate: 158.5,
  boxedWeightKg: 46.2,
  billedWeightKg: 45.0,
  totalUnits: 22,
  billedUnits: 17,
  unbilledUnits: 3,
  lossUnits: 2,
  arItemsBdt: 312000,
  arExtrasBdt: 18500,
  arCargoBdt: 81000,
  totalRevenueBdt: 411500,
  collectedBdt: 390500,
  apItemsBdt: 256000,
  apExtrasBdt: 15850,
  apCargoBdt: 68500,
  totalCostBdt: 340350,
  lossDamageCostBdt: 5000,
  netProfitBdt: 66150,
  marginPct: 16.1,
  unbilledPotentialBdt: 24500,
};

const collectedPct = computed(() =>
  Math.round((mockSummary.collectedBdt / mockSummary.totalRevenueBdt) * 100),
);

const itemsSharePct = computed(() =>
  Math.round(((mockSummary.apItemsBdt + mockSummary.apExtrasBdt) / mockSummary.totalRevenueBdt) * 100),
);
const cargoSharePct = computed(() =>
  Math.round((mockSummary.apCargoBdt / mockSummary.totalRevenueBdt) * 100),
);
const profitSharePct = computed(() =>
  Math.max(0, 100 - itemsSharePct.value - cargoSharePct.value),
);

const weightDeltaLabel = computed(() => {
  const delta = shipmentHeader.value.totalWeightKg - mockSummary.billedWeightKg;
  return `${delta >= 0 ? '+' : ''}${delta.toFixed(2)} kg`;
});

const fmtBdt = (val: number) =>
  `৳${Math.round(val).toLocaleString('en-US')}`;

const fmtSignedBdt = (val: number) =>
  `${val >= 0 ? '+' : '-'}৳${Math.abs(Math.round(val)).toLocaleString('en-US')}`;

const fmtShortBdt = (val: number) => {
  const abs = Math.abs(val);
  const sign = val < 0 ? '-' : '';
  if (abs >= 1000) return `${sign}৳${(abs / 1000).toFixed(1)}k`;
  return `${sign}৳${Math.round(abs)}`;
};

// Waterfall SVG Chart
const wfTopY = 26;
const wfZeroY = 176;
const wfHeight = wfZeroY - wfTopY;
const waterfallTicks = [26, 63.5, 101, 138.5];
const hoveredBarId = ref<string | null>(null);

interface WaterfallBar {
  id: string;
  label: string;
  x: number;
  w: number;
  y: number;
  h: number;
  short: string;
  exact: string;
  pct: string;
  fillClass: string;
  textClass: string;
}

const waterfallData = computed(() => {
  const rev = mockSummary.totalRevenueBdt;
  const steps = [
    { id: 'rev', label: 'Revenue', val: rev, type: 'start' as const, fill: 'wf-fill-sales', text: '' },
    { id: 'items', label: 'AP Items', val: -mockSummary.apItemsBdt, type: 'delta' as const, fill: 'wf-fill-goods', text: '' },
    { id: 'extras', label: 'Extras', val: -mockSummary.apExtrasBdt, type: 'delta' as const, fill: 'wf-fill-goods', text: '' },
    { id: 'cargo', label: 'AP Cargo', val: -mockSummary.apCargoBdt, type: 'delta' as const, fill: 'wf-fill-flight', text: '' },
    { id: 'loss', label: 'Loss/Dmg', val: -mockSummary.lossDamageCostBdt, type: 'delta' as const, fill: 'wf-fill-negative', text: 'wf-text-negative' },
    { id: 'profit', label: 'Net P&L', val: mockSummary.netProfitBdt, type: 'total' as const, fill: 'wf-fill-profit', text: 'wf-text-positive' },
  ];

  const barW = 54;
  const gap = 36;
  const startX = 28;
  const scale = (v: number) => (v / rev) * wfHeight;

  let running = 0;
  const bars: WaterfallBar[] = [];
  const connectors: { x1: number; x2: number; y: number }[] = [];

  steps.forEach((s, idx) => {
    const x = startX + idx * (barW + gap);
    let yTopVal = 0;
    let yBotVal = 0;
    if (s.type === 'start') {
      running = s.val;
      yTopVal = running;
      yBotVal = 0;
    } else if (s.type === 'delta') {
      const prev = running;
      running += s.val;
      yTopVal = Math.max(prev, running);
      yBotVal = Math.min(prev, running);
    } else {
      yTopVal = Math.max(0, running);
      yBotVal = Math.min(0, running);
    }

    const y = wfZeroY - scale(yTopVal);
    const h = Math.max(4, scale(yTopVal - yBotVal));
    const pct = `${((Math.abs(s.val) / rev) * 100).toFixed(0)}%`;

    bars.push({
      id: s.id,
      label: s.label,
      x,
      w: barW,
      y,
      h,
      short: s.type === 'total' ? fmtShortBdt(s.val) : fmtShortBdt(s.val),
      exact: s.type === 'total' ? fmtSignedBdt(s.val) : fmtBdt(Math.abs(s.val)),
      pct,
      fillClass: s.fill,
      textClass: s.text,
    });

    if (idx < steps.length - 1) {
      const connY = wfZeroY - scale(running);
      connectors.push({ x1: x + barW, x2: x + barW + gap, y: connY });
    }
  });

  return { bars, connectors };
});

const waterfallBars = computed(() => waterfallData.value.bars);
const waterfallConnectors = computed(() => waterfallData.value.connectors);
const hoveredBar = computed(() =>
  waterfallBars.value.find((b) => b.id === hoveredBarId.value) ?? null,
);

// Donut SVG Chart
const circumference = 2 * Math.PI * 54;
const hoveredSlice = ref<'billed' | 'unbilled' | null>(null);
const billedPct = computed(() => Math.round((mockSummary.billedUnits / mockSummary.totalUnits) * 100));
const unbilledPct = computed(() => Math.round((mockSummary.unbilledUnits / mockSummary.totalUnits) * 100));
const billedDash = computed(() => (mockSummary.billedUnits / mockSummary.totalUnits) * circumference);
const unbilledDash = computed(() => (mockSummary.unbilledUnits / mockSummary.totalUnits) * circumference);

// Ledger Tabs & Data
const activeTab = ref<'pnl' | 'lines' | 'bills'>('pnl');
const ledgerSearch = ref('');
const copiedSummary = ref(false);

interface PnlBreakdownRow {
  category: string;
  ar_bdt: number;
  ap_bdt: number;
  net_bdt: number;
  note: string;
}

const pnlBreakdownRows: PnlBreakdownRow[] = [
  {
    category: 'Items (Product)',
    ar_bdt: mockSummary.arItemsBdt,
    ap_bdt: mockSummary.apItemsBdt,
    net_bdt: mockSummary.arItemsBdt - mockSummary.apItemsBdt,
    note: 'Includes unit_price vs web_purchase_price variance & profit %',
  },
  {
    category: 'Store Extras (Shipping / Tax / Other)',
    ar_bdt: mockSummary.arExtrasBdt,
    ap_bdt: mockSummary.apExtrasBdt,
    net_bdt: mockSummary.arExtrasBdt - mockSummary.apExtrasBdt,
    note: 'Pro-rated across shipments sharing the same store AP bill',
  },
  {
    category: 'Cargo Freight',
    ar_bdt: mockSummary.arCargoBdt,
    ap_bdt: mockSummary.apCargoBdt,
    net_bdt: mockSummary.arCargoBdt - mockSummary.apCargoBdt,
    note: 'Requires pp_shipment_id link on proxy_purchase_ar_cargo',
  },
  {
    category: 'Loss / Damage Write-Offs',
    ar_bdt: 0,
    ap_bdt: mockSummary.lossDamageCostBdt,
    net_bdt: -mockSummary.lossDamageCostBdt,
    note: 'Unrecovered lost/damaged units after supplier refunds',
  },
];

interface MockOrderLineRow {
  id: number;
  customer: string;
  item: string;
  qty_split: string;
  received_qty: number;
  damaged_lost_qty: number;
  ap_cost_bdt: number;
  ar_billed_bdt: number;
  net_bdt: number;
}

const mockOrderLines: MockOrderLineRow[] = [
  {
    id: 1,
    customer: 'Dhaka Style Hub',
    item: 'Next Kids Denim Jacket (next.co.uk)',
    qty_split: '6 / 10 (Split)',
    received_qty: 6,
    damaged_lost_qty: 0,
    ap_cost_bdt: 76000,
    ar_billed_bdt: 94200,
    net_bdt: 18200,
  },
  {
    id: 2,
    customer: 'Urban Closet BD',
    item: 'ASOS Leather Chelsea Boots (asos.com)',
    qty_split: '4 / 4',
    received_qty: 3,
    damaged_lost_qty: 1,
    ap_cost_bdt: 64500,
    ar_billed_bdt: 58000,
    net_bdt: -6500,
  },
  {
    id: 3,
    customer: 'GulshanMart',
    item: 'Zara Wool Blend Coat (zara.com)',
    qty_split: '8 / 8',
    received_qty: 8,
    damaged_lost_qty: 0,
    ap_cost_bdt: 115500,
    ar_billed_bdt: 159800,
    net_bdt: 44300,
  },
];

interface MockBillRow {
  id: number;
  kind: string;
  invoice_no: string;
  status: string;
  counterparty: string;
  amount_display: string;
  bdt_display: string;
  paid_due: string;
}

const mockBills: MockBillRow[] = [
  {
    id: 101,
    kind: 'proxy_purchase_ap',
    invoice_no: 'AP-NEXT-4421',
    status: 'confirmed',
    counterparty: 'UK Buyer Team (next.co.uk)',
    amount_display: 'GBP 1,180.00',
    bdt_display: '৳187,030',
    paid_due: 'Paid 100%',
  },
  {
    id: 102,
    kind: 'proxy_purchase_ap',
    invoice_no: 'AP-ASOS-1189',
    status: 'draft',
    counterparty: 'UK Buyer Team (asos.com)',
    amount_display: 'GBP 535.14',
    bdt_display: '৳84,820',
    paid_due: 'Draft (Unpaid)',
  },
  {
    id: 103,
    kind: 'proxy_purchase_cargo',
    invoice_no: 'CRG-DHL-908',
    status: 'confirmed',
    counterparty: 'DHL UK Cargo',
    amount_display: 'GBP 432.18',
    bdt_display: '৳68,500',
    paid_due: 'Due GBP 132.18',
  },
  {
    id: 104,
    kind: 'proxy_purchase_ar',
    invoice_no: 'AR-2026-0812',
    status: 'confirmed',
    counterparty: 'Dhaka Style Hub',
    amount_display: '৳102,400',
    bdt_display: '৳102,400',
    paid_due: 'Paid 100%',
  },
  {
    id: 105,
    kind: 'proxy_purchase_ar_cargo',
    invoice_no: 'ARC-2026-0309',
    status: 'confirmed',
    counterparty: 'Dhaka Style Hub (45 kg)',
    amount_display: '৳81,000',
    bdt_display: '৳81,000',
    paid_due: 'Due ৳21,000',
  },
];

const filteredOrderLines = computed(() => {
  const q = ledgerSearch.value.trim().toLowerCase();
  if (!q) return mockOrderLines;
  return mockOrderLines.filter(
    (r) => r.customer.toLowerCase().includes(q) || r.item.toLowerCase().includes(q),
  );
});

const filteredBills = computed(() => {
  const q = ledgerSearch.value.trim().toLowerCase();
  if (!q) return mockBills;
  return mockBills.filter(
    (r) =>
      r.invoice_no.toLowerCase().includes(q) ||
      r.kind.toLowerCase().includes(q) ||
      r.counterparty.toLowerCase().includes(q),
  );
});

const ledgerTabs = computed(() => [
  { value: 'pnl', label: 'P&L Statement' },
  { value: 'lines', label: `Order Lines (${filteredOrderLines.value.length})` },
  { value: 'bills', label: `Linked Bills (${filteredBills.value.length})` },
]);

async function copySummary() {
  const text = [
    `${shipmentHeader.value.name} (${shipmentHeader.value.code})`,
    `Revenue: ${fmtBdt(mockSummary.totalRevenueBdt)} · Cost: ${fmtBdt(mockSummary.totalCostBdt)}`,
    `Net Profit: ${fmtSignedBdt(mockSummary.netProfitBdt)} (${mockSummary.marginPct.toFixed(1)}%)`,
  ].join('\n');
  try {
    await navigator.clipboard.writeText(text);
    copiedSummary.value = true;
    setTimeout(() => {
      copiedSummary.value = false;
    }, 1800);
  } catch {
    copiedSummary.value = false;
  }
}

function exportActiveTabCsv() {
  let headers: string[] = [];
  let lines: string[][] = [];
  if (activeTab.value === 'pnl') {
    headers = ['Category', 'AR Revenue (BDT)', 'AP Cost / Loss (BDT)', 'Net (BDT)', 'Note'];
    lines = pnlBreakdownRows.map((r) => [
      r.category,
      String(r.ar_bdt),
      String(r.ap_bdt),
      String(r.net_bdt),
      r.note,
    ]);
  } else if (activeTab.value === 'lines') {
    headers = ['Customer', 'Item', 'Shipped/Placed', 'Local Recv', 'Lost/Dmg', 'AP Cost', 'AR Billed', 'Net'];
    lines = filteredOrderLines.value.map((r) => [
      r.customer,
      r.item,
      r.qty_split,
      String(r.received_qty),
      String(r.damaged_lost_qty),
      String(r.ap_cost_bdt),
      String(r.ar_billed_bdt),
      String(r.net_bdt),
    ]);
  } else {
    headers = ['Bill Kind', 'Invoice #', 'Status', 'Counterparty', 'Source', 'BDT', 'Payment'];
    lines = filteredBills.value.map((r) => [
      r.kind,
      r.invoice_no,
      r.status,
      r.counterparty,
      r.amount_display,
      r.bdt_display,
      r.paid_due,
    ]);
  }
  const csv = [headers, ...lines]
    .map((row) => row.map((c) => `"${String(c).replace(/"/g, '""')}"`).join(','))
    .join('\n');
  const blob = new Blob([csv], { type: 'text/csv;charset=utf-8;' });
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = `${shipmentHeader.value.code}-${activeTab.value}.csv`;
  a.click();
  URL.revokeObjectURL(url);
}
</script>

<style scoped>
.paper-page {
  min-height: calc(100vh - 55px);
  background: var(--tf-theme-base, var(--tf-neutral-canvas));
}
.paper-report {
  width: 100%;
  max-width: 100%;
  box-sizing: border-box;
  padding: 4px 0 32px;
}
.muted-text { color: var(--tf-neutral-chrome-text); }
.min-w-0 { min-width: 0; }
.section-block { padding: 20px 0; }
.hairline-b { border-bottom: 1px solid var(--tf-neutral-border, rgba(128, 128, 128, 0.2)); }
.header-grid { display: flex; flex-wrap: wrap; align-items: flex-start; justify-content: space-between; gap: 16px 32px; }
.report-title { font-size: 20px; font-weight: 700; line-height: 1.25; }
.meta-line { display: flex; flex-wrap: wrap; align-items: center; gap: 6px 10px; font-size: 13px; color: var(--tf-neutral-chrome-text); }
.header-right { text-align: right; }
.timeline-meta { font-size: 13px; line-height: 1.45; }
@media (max-width: 640px) { .header-right { text-align: left; } }
.status-pill { display: inline-flex; align-items: center; padding: 2px 10px; border-radius: 999px; font-size: 12px; font-weight: 600; }
.status-pill--positive { background: rgba(33, 186, 69, 0.14); color: var(--tf-success, #16a34a); }
.status-pill--warning { background: rgba(245, 158, 11, 0.14); color: var(--tf-warning, #d97706); }
.kpi-grid { display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); gap: 24px 32px; }
@media (max-width: 960px) { .kpi-grid { grid-template-columns: repeat(2, minmax(0, 1fr)); } }
@media (max-width: 540px) { .kpi-grid { grid-template-columns: minmax(0, 1fr); } }
.kpi-label { font-size: 12px; color: var(--tf-neutral-chrome-text); margin-bottom: 4px; }
.kpi-value { font-size: 24px; font-weight: 700; line-height: 1.2; font-variant-numeric: tabular-nums; }
.kpi-sub { font-size: 12px; color: var(--tf-neutral-chrome-text); margin-top: 6px; }
.unit-strip { display: flex; flex-wrap: wrap; align-items: center; gap: 10px 20px; padding-top: 16px; border-top: 1px dashed var(--tf-neutral-border, rgba(128, 128, 128, 0.22)); font-size: 13px; }
.unit-strip__title { font-size: 11px; font-weight: 700; text-transform: uppercase; letter-spacing: 0.06em; color: var(--tf-neutral-chrome-text); }
.unit-strip__items { display: flex; flex-wrap: wrap; align-items: center; gap: 8px 10px; }
.unit-sep { width: 1px; height: 14px; background: var(--tf-neutral-border, rgba(128, 128, 128, 0.3)); margin: 0 6px; }
.two-col-grid { display: grid; grid-template-columns: minmax(0, 1fr) minmax(0, 1fr); gap: 32px 48px; }
.two-col-right { padding-left: 48px; border-left: 1px solid var(--tf-neutral-border, rgba(128, 128, 128, 0.18)); }
@media (max-width: 900px) { .two-col-grid { grid-template-columns: minmax(0, 1fr); } .two-col-right { padding-left: 0; padding-top: 24px; border-left: none; border-top: 1px solid var(--tf-neutral-border, rgba(128, 128, 128, 0.18)); } }
.section-head { display: flex; align-items: baseline; justify-content: space-between; gap: 12px; }
.section-title { font-size: 14px; font-weight: 700; }
.waterfall-svg { width: 100%; height: auto; display: block; overflow: visible; }
.wf-gridline { stroke: var(--tf-neutral-border, rgba(128, 128, 128, 0.14)); stroke-width: 1; }
.wf-zeroline { stroke: var(--tf-neutral-chrome-text, #94a3b8); stroke-width: 1; opacity: 0.45; }
.wf-connector { stroke: var(--tf-neutral-chrome-text, #94a3b8); stroke-width: 1; stroke-dasharray: 3 3; opacity: 0.55; }
.wf-bar-group { cursor: pointer; transition: opacity 0.15s ease; }
.wf-bar-group--dim { opacity: 0.35; }
.wf-fill-sales { fill: var(--q-primary, #1976d2); }
.wf-fill-goods { fill: #64748b; }
.wf-fill-flight { fill: #ea580c; }
.wf-fill-profit { fill: #16a34a; }
.wf-fill-negative { fill: #dc2626; }
.wf-val-label { font-size: 10.5px; font-weight: 700; fill: currentColor; }
.wf-text-positive { fill: #16a34a; }
.wf-text-negative { fill: #dc2626; }
.wf-axis-label { font-size: 11px; font-weight: 600; fill: currentColor; }
.wf-pct-label { font-size: 10px; fill: var(--tf-neutral-chrome-text, #64748b); }
.donut-layout { display: flex; align-items: center; gap: 28px; }
@media (max-width: 540px) { .donut-layout { flex-direction: column; align-items: flex-start; } }
.donut-wrap { position: relative; width: 136px; height: 136px; flex-shrink: 0; }
.donut-svg { width: 100%; height: 100%; transform: rotate(-90deg); }
.donut-track { fill: none; stroke: rgba(128, 128, 128, 0.14); stroke-width: 11; }
.donut-arc { fill: none; stroke-width: 11; cursor: pointer; transition: opacity 0.15s ease, stroke-width 0.15s ease; }
.donut-arc:hover { stroke-width: 13; }
.donut-arc--dim { opacity: 0.35; }
.donut-arc--sold { stroke: #16a34a; }
.donut-arc--stock { stroke: #f59e0b; }
.donut-center { position: absolute; inset: 0; display: flex; flex-direction: column; align-items: center; justify-content: center; pointer-events: none; }
.donut-center__pct { font-size: 20px; font-weight: 700; line-height: 1.1; }
.donut-center__sub { font-size: 11px; color: var(--tf-neutral-chrome-text); margin-top: 2px; }
.donut-stats { flex: 1; min-width: 0; display: flex; flex-direction: column; gap: 8px; }
.stat-row { display: flex; align-items: center; justify-content: space-between; padding: 4px 6px; border-radius: 6px; }
.legend-dot { width: 8px; height: 8px; border-radius: 999px; }
.legend-dot--sold { background: #16a34a; }
.legend-dot--stock { background: #f59e0b; }
.legend-dot--lost { background: rgba(128, 128, 128, 0.4); }
.spread-box { padding-top: 10px; border-top: 1px dashed var(--tf-neutral-border, rgba(128, 128, 128, 0.22)); }
.spread-bar { display: flex; height: 6px; border-radius: 999px; overflow: hidden; gap: 2px; }
.spread-bar__goods { background: #64748b; border-radius: 999px 0 0 999px; }
.spread-bar__flight { background: #ea580c; }
.spread-bar__profit { background: #16a34a; border-radius: 0 999px 999px 0; }
.ledger-toolbar { display: flex; flex-wrap: wrap; align-items: flex-end; justify-content: space-between; gap: 12px 24px; }
.ledger-search { width: 230px; }
.table-wrap { width: 100%; overflow-x: auto; }
.ledger-table { width: 100%; border-collapse: collapse; font-size: 13px; }
.ledger-table th { text-align: left; font-size: 11px; font-weight: 600; text-transform: uppercase; letter-spacing: 0.05em; color: var(--tf-neutral-chrome-text); padding: 10px 12px; border-bottom: 1px solid var(--tf-neutral-border, rgba(128, 128, 128, 0.22)); }
.ledger-table td { padding: 12px; border-bottom: 1px solid var(--tf-neutral-border, rgba(128, 128, 128, 0.12)); vertical-align: middle; }
.totals-row td { font-weight: 700; border-top: 1px solid var(--tf-neutral-border, rgba(128, 128, 128, 0.3)); border-bottom: none; padding-top: 14px; }
.ledger-table th.num, .ledger-table td.num { text-align: right; font-variant-numeric: tabular-nums; }
</style>
