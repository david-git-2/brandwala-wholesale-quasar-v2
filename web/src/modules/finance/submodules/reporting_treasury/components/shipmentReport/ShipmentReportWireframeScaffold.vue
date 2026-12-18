<template>
  <div class="paper-report">
    <!-- Wireframe Indicator + Scenario Switcher -->
    <div class="row items-center justify-between q-mb-md q-gutter-sm wrap">
      <div class="row items-center q-gutter-x-xs text-caption muted-text">
        <q-icon name="ph ph-blueprint" color="primary" size="15px" />
        <span>Wireframe · Interactive mock data (reconciled)</span>
      </div>

      <div class="row items-center q-gutter-sm">
        <TfDrawerSectionTabs
          v-model="scenario"
          aria-label="Wireframe scenario"
          :tabs="[
            { name: 'mature', label: 'Mature (96.6% sold)', activeColor: 'positive' },
            { name: 'early', label: 'Early Stage (28% sold)', activeColor: 'warning' },
          ]"
        />
        <span class="wireframe-pill text-caption font-mono">MOCK</span>
      </div>
    </div>

    <!-- 1. Header -->
    <header class="section-block hairline-b">
      <div class="header-grid">
        <div class="min-w-0">
          <div class="row items-center q-gutter-x-sm wrap">
            <h1 class="report-title q-ma-none">{{ activeData.name }}</h1>
            <span class="status-pill status-pill--positive">Received</span>
            <span
              class="status-pill"
              :class="activeData.netCash >= 0 ? 'status-pill--positive' : 'status-pill--warning'"
            >
              {{ activeData.netCash >= 0 ? 'Cash-Positive' : 'Recovering Cost' }}
            </span>
            <span v-if="activeData.daysOnFloor >= 45 && activeData.inStock > 0" class="status-pill status-pill--warning">
              {{ activeData.daysOnFloor }}d Aging Stock
            </span>
          </div>

          <div class="meta-line q-mt-sm">
            <span class="font-mono">{{ activeData.code }}</span>
            <span class="dot">·</span>
            <span>{{ activeData.route }}</span>
            <span class="dot">·</span>
            <span>Vendor: {{ activeData.vendor }}</span>
            <span class="dot">·</span>
            <span class="font-mono">FX: £1 = ৳{{ activeData.fxRate.toFixed(2) }}</span>
          </div>
        </div>

        <div class="header-right">
          <div class="timeline-meta">
            <div>
              Purchased {{ activeData.purchasedDate }} → Received {{ activeData.receivedDate }}
              <span class="muted-text">({{ activeData.transitDays }}d)</span>
            </div>
            <div class="muted-text q-mt-xs">
              {{ soldPctDisplay }}% sold · {{ activeData.daysOnFloor }} days on floor
            </div>
          </div>

          <div class="row items-center q-gutter-xs justify-end q-mt-sm">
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
          <div class="kpi-label">Net Spent (Landed)</div>
          <div class="kpi-value font-mono">{{ fmtBdt(activeData.netLanded) }}</div>
          <div class="kpi-sub">
            Gross {{ fmtBdt(activeData.grossSpend) }} − {{ fmtBdt(activeData.credits) }} credits
          </div>
        </div>

        <div class="kpi-item">
          <div class="kpi-label">Total Earned (Sales)</div>
          <div class="kpi-value font-mono">{{ fmtBdt(activeData.sales) }}</div>
          <div class="kpi-sub">
            <span :class="activeData.due > 0 ? 'text-warning' : 'text-positive'">
              {{ activeData.collectedPct }}% collected
            </span>
            <span> · </span>
            <button
              v-if="activeData.due > 0"
              type="button"
              class="inline-link font-mono text-warning"
              @click="filterDueSales"
            >
              {{ fmtBdt(activeData.due) }} due →
            </button>
            <span v-else class="font-mono">৳0 due</span>
          </div>
        </div>

        <div class="kpi-item">
          <div class="kpi-label">
            Net Cash Position
            <q-icon name="ph ph-info" size="13px" class="q-ml-xs muted-text cursor-pointer">
              <q-tooltip>
                Total sales minus total landed spend for all {{ activeData.totalPcs.toLocaleString() }} pcs.
                Unit profit on the {{ activeData.soldPcs.toLocaleString() }} sold pcs alone is
                +{{ fmtBdt(soldUnitProfit) }}.
              </q-tooltip>
            </q-icon>
          </div>
          <div
            class="kpi-value font-mono"
            :class="activeData.netCash >= 0 ? 'text-positive' : 'text-negative'"
          >
            {{ fmtSignedBdt(activeData.netCash) }}
          </div>
          <div class="kpi-sub">
            {{ costRecoveryPct }}% cost recovered · Sold unit profit
            <span class="font-mono text-positive">+{{ fmtBdt(soldUnitProfit) }}</span>
          </div>
        </div>

        <div class="kpi-item">
          <div class="kpi-label">Projected Final Profit</div>
          <div class="kpi-value font-mono text-primary">{{ fmtSignedBdt(projectedFinalProfit) }}</div>
          <div class="kpi-sub">
            If {{ activeData.inStock }} remaining pcs sell at avg ({{ projectedMarginPct }}% margin)
          </div>
        </div>
      </div>

      <!-- Reconciled Per-Piece Economics Strip -->
      <div class="unit-strip q-mt-lg">
        <span class="unit-strip__title">Per Piece ({{ activeData.totalPcs.toLocaleString() }} pcs)</span>
        <div class="unit-strip__items">
          <span>Goods <strong class="font-mono">{{ fmtBdtDec(unitGoods) }}</strong></span>
          <span class="muted-text">+</span>
          <span>Flight <strong class="font-mono">{{ fmtBdtDec(unitFlight) }}</strong></span>
          <span class="muted-text">−</span>
          <span>Credits <strong class="font-mono text-positive">{{ fmtBdtDec(unitCredits) }}</strong></span>
          <span class="muted-text">=</span>
          <span>Landed <strong class="font-mono">{{ fmtBdtDec(unitLanded) }}</strong></span>
          <span class="unit-sep" />
          <span>Avg Sell <strong class="font-mono">{{ fmtBdtDec(activeData.avgSell) }}</strong></span>
          <span>
            Avg Profit
            <strong class="font-mono" :class="unitProfit >= 0 ? 'text-positive' : 'text-negative'">
              {{ fmtSignedBdtDec(unitProfit) }} ({{ unitMarginPct }}%)
            </strong>
          </span>
        </div>
      </div>
    </section>

    <!-- 3. Charts: Waterfall Bridge + Inventory & Unit Margin -->
    <section class="section-block hairline-b">
      <div class="two-col-grid">
        <!-- Left: Interactive SVG Waterfall Bridge -->
        <div class="min-w-0">
          <div class="section-head q-mb-md">
            <div>
              <span class="section-title">From Sales to Cash Position</span>
              <span class="text-caption muted-text q-ml-sm">Click any bar to inspect ledger</span>
            </div>
            <span class="text-caption font-mono muted-text">
              {{
                hoveredBridge
                  ? `${hoveredBridge.label}: ${hoveredBridge.exact} (${hoveredBridge.pct})`
                  : `${cashMarginPct}% of sales`
              }}
            </span>
          </div>

          <svg
            viewBox="0 0 520 230"
            class="waterfall-svg"
            role="img"
            aria-label="Waterfall chart from sales to net cash position"
          >
            <!-- Subtle horizontal gridlines -->
            <line
              v-for="tick in waterfallTicks"
              :key="tick.y"
              x1="0"
              :y1="tick.y"
              x2="520"
              :y2="tick.y"
              class="wf-gridline"
            />

            <!-- Zero baseline when negative values exist -->
            <line
              x1="0"
              :y1="wfZeroY"
              x2="520"
              :y2="wfZeroY"
              class="wf-zeroline"
            />

            <!-- Step connector lines -->
            <line
              v-for="(conn, idx) in waterfallConnectors"
              :key="`conn-${idx}`"
              :x1="conn.x1"
              :y1="conn.y"
              :x2="conn.x2"
              :y2="conn.y"
              class="wf-connector"
            />

            <!-- Waterfall Bars -->
            <g
              v-for="bar in waterfallBars"
              :key="bar.id"
              class="wf-bar-group"
              :class="{
                'wf-bar-group--dim': hoveredBridge && hoveredBridge.id !== bar.id,
                'wf-bar-group--active': selectedSection === bar.section && bar.id !== 'profit',
              }"
              @mouseenter="hoveredBridgeId = bar.id"
              @mouseleave="hoveredBridgeId = null"
              @click="selectFromChart(bar.section)"
            >
              <rect :x="bar.x - 6" y="6" :width="bar.w + 12" height="196" fill="transparent" />

              <!-- Active selection ring -->
              <rect
                v-if="selectedSection === bar.section && bar.id !== 'profit'"
                :x="bar.x - 3"
                :y="bar.y - 3"
                :width="bar.w + 6"
                :height="Math.max(bar.h, 4) + 6"
                rx="6"
                class="wf-active-ring"
              />

              <!-- Value label above bar -->
              <text
                :x="bar.x + bar.w / 2"
                :y="bar.y - 8"
                text-anchor="middle"
                class="wf-val-label font-mono"
                :class="bar.textClass"
              >
                {{ bar.short }}
              </text>

              <!-- Bar -->
              <rect
                :x="bar.x"
                :y="bar.y"
                :width="bar.w"
                :height="Math.max(bar.h, 4)"
                rx="4"
                :class="bar.fillClass"
              />

              <!-- Axis label below -->
              <text :x="bar.x + bar.w / 2" y="206" text-anchor="middle" class="wf-axis-label">
                {{ bar.label }}
              </text>
              <text :x="bar.x + bar.w / 2" y="221" text-anchor="middle" class="wf-pct-label font-mono">
                {{ bar.pct }}
              </text>
            </g>
          </svg>
        </div>

        <!-- Right: Precision Ring Donut + Unit Spread -->
        <div class="min-w-0 two-col-right">
          <div class="section-head q-mb-md">
            <span class="section-title">Inventory &amp; Unit Margin</span>
            <span class="text-caption font-mono muted-text">{{ activeData.totalPcs.toLocaleString() }} pcs</span>
          </div>

          <div class="donut-layout">
            <div class="donut-wrap">
              <svg viewBox="0 0 140 140" class="donut-svg" role="img" aria-label="Piece reconciliation donut">
                <circle cx="70" cy="70" r="54" class="donut-track" />

                <circle
                  cx="70"
                  cy="70"
                  r="54"
                  class="donut-arc donut-arc--sold"
                  :class="{ 'donut-arc--dim': hoveredSlice === 'stock' }"
                  :stroke-dasharray="`${soldDash} ${circumference}`"
                  stroke-dashoffset="0"
                  @mouseenter="hoveredSlice = 'sold'"
                  @mouseleave="hoveredSlice = null"
                  @click="selectFromChart('sales')"
                />

                <circle
                  cx="70"
                  cy="70"
                  r="54"
                  class="donut-arc donut-arc--stock"
                  :class="{ 'donut-arc--dim': hoveredSlice === 'sold' }"
                  :stroke-dasharray="`${stockDash} ${circumference}`"
                  :stroke-dashoffset="`-${soldDash}`"
                  @mouseenter="hoveredSlice = 'stock'"
                  @mouseleave="hoveredSlice = null"
                  @click="selectFromChart('stock')"
                />
              </svg>

              <div class="donut-center">
                <div class="donut-center__pct font-mono">
                  {{ hoveredSlice === 'stock' ? `${stockPctDisplay}%` : `${soldPctDisplay}%` }}
                </div>
                <div class="donut-center__sub">
                  {{
                    hoveredSlice === 'stock'
                      ? `${activeData.inStock} in stock`
                      : `${activeData.soldPcs.toLocaleString()} sold`
                  }}
                </div>
              </div>
            </div>

            <!-- Legend + Unit Spread -->
            <div class="donut-stats">
              <div
                class="stat-row"
                @mouseenter="hoveredSlice = 'sold'"
                @mouseleave="hoveredSlice = null"
                @click="selectFromChart('sales')"
              >
                <div class="row items-center q-gutter-x-sm">
                  <span class="legend-dot legend-dot--sold" />
                  <span class="text-body2">Sold</span>
                </div>
                <div class="text-right">
                  <span class="font-mono text-weight-bold">{{ activeData.soldPcs.toLocaleString() }}</span>
                  <span class="text-caption muted-text q-ml-xs font-mono">({{ soldPctDisplay }}%)</span>
                </div>
              </div>

              <div
                class="stat-row"
                @mouseenter="hoveredSlice = 'stock'"
                @mouseleave="hoveredSlice = null"
                @click="selectFromChart('stock')"
              >
                <div class="row items-center q-gutter-x-sm">
                  <span class="legend-dot legend-dot--stock" />
                  <span class="text-body2">In Warehouse</span>
                </div>
                <div class="text-right">
                  <span class="font-mono text-weight-bold text-warning">{{ activeData.inStock }}</span>
                  <span class="text-caption muted-text q-ml-xs font-mono">
                    (Cost {{ fmtShort(warehouseCostValue) }} →)
                  </span>
                </div>
              </div>

              <div class="stat-row stat-row--static">
                <div class="row items-center q-gutter-x-sm">
                  <span class="legend-dot legend-dot--lost" />
                  <span class="text-body2 muted-text">Lost at Receive</span>
                </div>
                <span class="font-mono muted-text">{{ activeData.lostPcs }}</span>
              </div>

              <!-- Per-piece cost vs sell spread bar with inline legend -->
              <div class="spread-box q-mt-sm">
                <div class="row items-center justify-between text-caption q-mb-xs">
                  <span class="muted-text">Per-piece spread</span>
                  <span class="font-mono text-positive text-weight-bold">
                    {{ fmtSignedBdtDec(unitProfit) }} / pc
                  </span>
                </div>
                <div class="spread-bar">
                  <div
                    class="spread-bar__goods"
                    :style="{ width: `${spreadPct.goods}%` }"
                    :title="`Net Goods: ${fmtBdtDec(unitGoods - unitCredits)}`"
                  />
                  <div
                    class="spread-bar__flight"
                    :style="{ width: `${spreadPct.flight}%` }"
                    :title="`Flight: ${fmtBdtDec(unitFlight)}`"
                  />
                  <div
                    class="spread-bar__profit"
                    :style="{ width: `${spreadPct.profit}%` }"
                    :title="`Profit: ${fmtSignedBdtDec(unitProfit)}`"
                  />
                </div>
                <div class="row items-center justify-between text-caption muted-text q-mt-xs font-mono">
                  <span>Landed {{ fmtBdtDec(unitLanded) }}</span>
                  <span>Sell {{ fmtBdtDec(activeData.avgSell) }}</span>
                </div>
                <div class="row items-center q-gutter-x-md text-caption muted-text q-mt-xs">
                  <span class="row items-center q-gutter-x-xs">
                    <span class="legend-dot legend-dot--goods" />
                    <span>Goods</span>
                  </span>
                  <span class="row items-center q-gutter-x-xs">
                    <span class="legend-dot legend-dot--flight" />
                    <span>Flight</span>
                  </span>
                  <span class="row items-center q-gutter-x-xs">
                    <span class="legend-dot legend-dot--sold" />
                    <span>Profit</span>
                  </span>
                </div>
              </div>
            </div>
          </div>
        </div>
      </div>
    </section>

    <!-- 4. Navigable Functional Ledger -->
    <section ref="ledgerRef" class="section-block">
      <div class="q-mb-md">
        <TfDrawerSectionTabs
          v-model="selectedSection"
          :tabs="sectionTabs"
          aria-label="Shipment report sections"
        />
      </div>

      <!-- Ledger Header + Search & Quick Filters -->
      <div class="ledger-toolbar q-mb-md">
        <div class="min-w-0">
          <div class="section-title">{{ activeNav.title }}</div>
          <div class="text-caption muted-text q-mt-xs">{{ activeNav.subtitle }}</div>
        </div>

        <div class="row items-center q-gutter-sm wrap">
          <!-- Tab-specific quick filter tabs -->
          <TfDrawerSectionTabs
            v-if="selectedSection === 'sales'"
            v-model="salesFilter"
            aria-label="Filter SKUs"
            :tabs="[
              { name: 'all', label: 'All SKUs', activeColor: 'primary' },
              { name: 'due', label: 'Has Due', activeColor: 'warning' },
              { name: 'low', label: 'Loss / Low', activeColor: 'negative' },
            ]"
          />

          <q-input
            v-model="searchQuery"
            outlined
            dense
            hide-bottom-space
            rounded
            clearable
            placeholder="Filter SKU, PO, bill..."
            class="ledger-search"
          >
            <template #prepend>
              <q-icon name="ph ph-magnifying-glass" size="15px" />
            </template>
          </q-input>
        </div>
      </div>

      <!-- Full-width Reconciled Table -->
      <div class="table-wrap">
        <!-- SALES & SKUs -->
        <table v-if="selectedSection === 'sales'" class="ledger-table">
          <thead>
            <tr>
              <th class="sortable" @click="toggleSort('name')">
                SKU / Item <span class="sort-ind">{{ sortIcon('name') }}</span>
              </th>
              <th class="num sortable" @click="toggleSort('sold')">
                Sold <span class="sort-ind">{{ sortIcon('sold') }}</span>
              </th>
              <th class="num sortable" @click="toggleSort('revenue')">
                Revenue <span class="sort-ind">{{ sortIcon('revenue') }}</span>
              </th>
              <th class="num sortable" @click="toggleSort('profit')">
                Profit <span class="sort-ind">{{ sortIcon('profit') }}</span>
              </th>
              <th class="num sortable" @click="toggleSort('margin')">
                Margin <span class="sort-ind">{{ sortIcon('margin') }}</span>
              </th>
            </tr>
          </thead>
          <tbody>
            <tr v-for="row in filteredSalesRows" :key="row.sku">
              <td>
                <div class="text-weight-medium">{{ row.name }}</div>
                <div class="text-caption muted-text font-mono">
                  {{ row.sku }}
                  <span v-if="row.due > 0" class="text-warning q-ml-xs">· {{ fmtBdt(row.due) }} due</span>
                </div>
              </td>
              <td class="num font-mono">{{ row.sold.toLocaleString() }} / {{ row.total.toLocaleString() }}</td>
              <td class="num font-mono">{{ fmtBdt(row.revenue) }}</td>
              <td class="num font-mono" :class="row.profit >= 0 ? 'text-positive' : 'text-negative'">
                {{ fmtSignedBdt(row.profit) }}
              </td>
              <td class="num font-mono" :class="row.margin < 0 ? 'text-negative' : ''">
                {{ row.margin.toFixed(1) }}%
              </td>
            </tr>
            <tr v-if="filteredSalesRows.length === 0">
              <td colspan="5" class="text-center muted-text q-py-lg">No matching SKUs</td>
            </tr>
          </tbody>
          <tfoot v-if="filteredSalesRows.length > 0">
            <tr class="totals-row">
              <td>Total ({{ filteredSalesRows.length }} groups)</td>
              <td class="num font-mono">
                {{ salesTotals.sold.toLocaleString() }} / {{ salesTotals.total.toLocaleString() }}
              </td>
              <td class="num font-mono">{{ fmtBdt(salesTotals.revenue) }}</td>
              <td class="num font-mono text-positive">{{ fmtSignedBdt(salesTotals.profit) }}</td>
              <td class="num font-mono">{{ salesTotals.margin.toFixed(1) }}%</td>
            </tr>
          </tfoot>
        </table>

        <!-- GOODS -->
        <table v-else-if="selectedSection === 'goods'" class="ledger-table">
          <thead>
            <tr>
              <th>Reference</th>
              <th>Vendor</th>
              <th class="num">Pieces</th>
              <th class="num">Foreign (GBP)</th>
              <th class="num">BDT (@ {{ activeData.fxRate.toFixed(2) }})</th>
            </tr>
          </thead>
          <tbody>
            <tr v-for="row in filteredGoodsRows" :key="row.ref">
              <td class="font-mono text-weight-medium">{{ row.ref }}</td>
              <td>{{ row.vendor }}</td>
              <td class="num font-mono">{{ row.pieces.toLocaleString() }}</td>
              <td class="num font-mono">£{{ row.gbp.toLocaleString('en-US', { minimumFractionDigits: 2 }) }}</td>
              <td class="num font-mono">{{ fmtBdt(row.bdt) }}</td>
            </tr>
          </tbody>
          <tfoot>
            <tr class="totals-row">
              <td colspan="2">Total Goods</td>
              <td class="num font-mono">{{ activeData.totalPcs.toLocaleString() }}</td>
              <td class="num font-mono">£7,836.68</td>
              <td class="num font-mono">{{ fmtBdt(activeData.goods) }}</td>
            </tr>
          </tfoot>
        </table>

        <!-- FLIGHT -->
        <table v-else-if="selectedSection === 'flight'" class="ledger-table">
          <thead>
            <tr>
              <th>Charge</th>
              <th>Bill #</th>
              <th class="num">Basis</th>
              <th class="num">Amount</th>
            </tr>
          </thead>
          <tbody>
            <tr v-for="row in filteredFlightRows" :key="row.bill">
              <td class="text-weight-medium">{{ row.charge }}</td>
              <td class="font-mono">{{ row.bill }}</td>
              <td class="num font-mono">{{ row.basis }}</td>
              <td class="num font-mono">{{ fmtBdt(row.amount) }}</td>
            </tr>
          </tbody>
          <tfoot>
            <tr class="totals-row">
              <td colspan="3">Total Flight &amp; Logistics</td>
              <td class="num font-mono">{{ fmtBdt(activeData.flight) }}</td>
            </tr>
          </tfoot>
        </table>

        <!-- CREDITS -->
        <table v-else-if="selectedSection === 'credits'" class="ledger-table">
          <thead>
            <tr>
              <th>Credit Note</th>
              <th>Reason</th>
              <th>Applied To</th>
              <th class="num">Amount</th>
            </tr>
          </thead>
          <tbody>
            <tr v-for="row in filteredCreditRows" :key="row.note">
              <td class="font-mono text-weight-medium">{{ row.note }}</td>
              <td>{{ row.reason }}</td>
              <td class="font-mono">{{ row.appliedTo }}</td>
              <td class="num font-mono text-positive">+{{ fmtBdt(row.amount) }}</td>
            </tr>
          </tbody>
          <tfoot>
            <tr class="totals-row">
              <td colspan="3">Total Vendor Credits</td>
              <td class="num font-mono text-positive">+{{ fmtBdt(activeData.credits) }}</td>
            </tr>
          </tfoot>
        </table>

        <!-- WAREHOUSE STOCK -->
        <table v-else-if="selectedSection === 'stock'" class="ledger-table">
          <thead>
            <tr>
              <th>SKU / Item</th>
              <th class="num">In Stock</th>
              <th class="num">Landed / pc</th>
              <th class="num">Cost Value</th>
              <th class="num">Age</th>
              <th class="num">Action</th>
            </tr>
          </thead>
          <tbody>
            <tr v-for="row in filteredStockRows" :key="row.sku">
              <td>
                <div class="text-weight-medium">{{ row.name }}</div>
                <div class="text-caption muted-text font-mono">{{ row.sku }}</div>
              </td>
              <td class="num font-mono">{{ row.qty }}</td>
              <td class="num font-mono">{{ fmtBdtDec(unitLanded) }}</td>
              <td class="num font-mono">{{ fmtBdt(Math.round(row.qty * unitLanded)) }}</td>
              <td class="num font-mono" :class="activeData.daysOnFloor >= 45 ? 'text-warning' : ''">
                {{ activeData.daysOnFloor }}d
              </td>
              <td class="num">
                <TfBtn
                  variant="tertiary"
                  size="sm"
                  :label="flaggedClearance[row.sku] ? 'Flagged' : 'Mark Clearance'"
                  :color="flaggedClearance[row.sku] ? 'warning' : 'primary'"
                  @click="toggleClearance(row.sku)"
                />
              </td>
            </tr>
          </tbody>
          <tfoot>
            <tr class="totals-row">
              <td>Total Remaining Stock</td>
              <td class="num font-mono">{{ activeData.inStock }}</td>
              <td class="num font-mono">{{ fmtBdtDec(unitLanded) }}</td>
              <td class="num font-mono">{{ fmtBdt(warehouseCostValue) }}</td>
              <td colspan="2" />
            </tr>
          </tfoot>
        </table>
      </div>
    </section>
  </div>
</template>

<script setup lang="ts">
import { computed, reactive, ref } from 'vue';
import TfDrawerSectionTabs from 'src/components/ui/TfDrawerSectionTabs.vue';
import type { TfDrawerSectionTab } from 'src/components/ui/TfDrawerSectionTabs.vue';
import TfBtn from 'src/components/ui/TfBtn.vue';

type SectionId = 'sales' | 'goods' | 'flight' | 'credits' | 'stock';
type ScenarioId = 'mature' | 'early';

const scenario = ref<ScenarioId>('mature');
const selectedSection = ref<SectionId>('sales');
const ledgerRef = ref<HTMLElement | null>(null);
const hoveredBridgeId = ref<string | null>(null);
const hoveredSlice = ref<'sold' | 'stock' | null>(null);
const searchQuery = ref('');
const salesFilter = ref<'all' | 'due' | 'low'>('all');
const sortKey = ref<'name' | 'sold' | 'revenue' | 'profit' | 'margin'>('revenue');
const sortDir = ref<'asc' | 'desc'>('desc');
const copiedSummary = ref(false);
const flaggedClearance = reactive<Record<string, boolean>>({});

const SCENARIOS = {
  mature: {
    name: 'Shiplu Shipment 24',
    code: 'SHP-0046',
    route: 'International (UK → BD)',
    vendor: 'Price Check',
    fxRate: 116.38,
    purchasedDate: 'Oct 12',
    receivedDate: 'Oct 26',
    transitDays: 14,
    daysOnFloor: 54,
    totalPcs: 1770,
    soldPcs: 1709,
    inStock: 61,
    lostPcs: 0,
    goods: 912000,
    flight: 404178,
    credits: 23091,
    grossSpend: 1316178,
    netLanded: 1293087,
    sales: 1442470,
    due: 0,
    collectedPct: 100,
    netCash: 149383,
    avgSell: 844.04,
  },
  early: {
    name: 'Shiplu Shipment 27',
    code: 'SHP-0052',
    route: 'International (UK → BD)',
    vendor: 'Price Check',
    fxRate: 117.10,
    purchasedDate: 'Dec 01',
    receivedDate: 'Dec 13',
    transitDays: 12,
    daysOnFloor: 6,
    totalPcs: 1770,
    soldPcs: 496,
    inStock: 1274,
    lostPcs: 0,
    goods: 912000,
    flight: 404178,
    credits: 23091,
    grossSpend: 1316178,
    netLanded: 1293087,
    sales: 423584,
    due: 38200,
    collectedPct: 91,
    netCash: -869503,
    avgSell: 854.0,
  },
} as const;

const activeData = computed(() => SCENARIOS[scenario.value]);

// Reconciled unit economics
const unitGoods = computed(() => activeData.value.goods / activeData.value.totalPcs);
const unitFlight = computed(() => activeData.value.flight / activeData.value.totalPcs);
const unitCredits = computed(() => activeData.value.credits / activeData.value.totalPcs);
const unitLanded = computed(() => activeData.value.netLanded / activeData.value.totalPcs);
const unitProfit = computed(() => activeData.value.avgSell - unitLanded.value);
const unitMarginPct = computed(() => ((unitProfit.value / activeData.value.avgSell) * 100).toFixed(1));

const soldUnitProfit = computed(() => Math.round(activeData.value.soldPcs * unitProfit.value));
const warehouseCostValue = computed(() => Math.round(activeData.value.inStock * unitLanded.value));
const projectedFinalProfit = computed(() =>
  Math.round(activeData.value.netCash + activeData.value.inStock * activeData.value.avgSell),
);
const projectedMarginPct = computed(() => {
  const totalProjectedSales = activeData.value.sales + activeData.value.inStock * activeData.value.avgSell;
  return totalProjectedSales > 0 ? ((projectedFinalProfit.value / totalProjectedSales) * 100).toFixed(1) : '0.0';
});

const soldPctDisplay = computed(() => ((activeData.value.soldPcs / activeData.value.totalPcs) * 100).toFixed(1));
const stockPctDisplay = computed(() => ((activeData.value.inStock / activeData.value.totalPcs) * 100).toFixed(1));
const costRecoveryPct = computed(() => ((activeData.value.sales / activeData.value.netLanded) * 100).toFixed(1));
const cashMarginPct = computed(() =>
  activeData.value.sales > 0 ? ((activeData.value.netCash / activeData.value.sales) * 100).toFixed(1) : '0.0',
);

const spreadPct = computed(() => {
  const sell = activeData.value.avgSell || 1;
  const netGoods = Math.max(unitGoods.value - unitCredits.value, 0);
  const g = (netGoods / sell) * 100;
  const f = (unitFlight.value / sell) * 100;
  const p = Math.max(100 - g - f, 0);
  return { goods: g.toFixed(1), flight: f.toFixed(1), profit: p.toFixed(1) };
});

// Formatting helpers
function fmtBdt(n: number) {
  return `৳${Math.round(n).toLocaleString('en-IN')}`;
}
function fmtSignedBdt(n: number) {
  const abs = Math.round(Math.abs(n)).toLocaleString('en-IN');
  return n >= 0 ? `+৳${abs}` : `-৳${abs}`;
}
function fmtBdtDec(n: number) {
  return `৳${n.toFixed(2)}`;
}
function fmtSignedBdtDec(n: number) {
  return n >= 0 ? `+৳${n.toFixed(2)}` : `-৳${Math.abs(n).toFixed(2)}`;
}
function fmtShort(n: number) {
  const abs = Math.abs(n);
  const sign = n < 0 ? '-' : '';
  if (abs >= 100000) return `${sign}৳${(abs / 100000).toFixed(2)}L`;
  if (abs >= 1000) return `${sign}৳${(abs / 1000).toFixed(1)}k`;
  return `${sign}৳${Math.round(abs)}`;
}

// Waterfall geometry (supports positive & negative cashflow)
const WF_TOP = 28;
const WF_BOTTOM = 180;
const WF_HEIGHT = WF_BOTTOM - WF_TOP;

const wfBounds = computed(() => {
  const d = activeData.value;
  const afterGoods = d.sales - d.goods;
  const afterFlight = afterGoods - d.flight;
  const afterCredits = afterFlight + d.credits;
  const minVal = Math.min(0, afterGoods, afterFlight, afterCredits, d.netCash);
  const maxVal = Math.max(d.sales, 1);
  return { minVal, maxVal, span: Math.max(maxVal - minVal, 1) };
});

function yForVal(v: number) {
  const { minVal, span } = wfBounds.value;
  return WF_BOTTOM - ((v - minVal) / span) * WF_HEIGHT;
}

const wfZeroY = computed(() => yForVal(0));

const waterfallTicks = computed(() =>
  [0, 0.33, 0.66, 1].map((r) => ({ y: WF_BOTTOM - r * WF_HEIGHT })),
);

const waterfallBars = computed(() => {
  const d = activeData.value;
  const baseSales = d.sales || 1;
  const afterGoods = d.sales - d.goods;
  const afterFlight = afterGoods - d.flight;
  const afterCredits = afterFlight + d.credits;

  const rectFromRange = (v1: number, v2: number) => {
    const y1 = yForVal(v1);
    const y2 = yForVal(v2);
    return { y: Math.min(y1, y2), h: Math.abs(y2 - y1) };
  };

  return [
    {
      id: 'sales',
      label: 'Sales',
      short: fmtShort(d.sales),
      exact: fmtBdt(d.sales),
      pct: '100%',
      x: 24,
      w: 58,
      ...rectFromRange(0, d.sales),
      fillClass: 'wf-fill-sales',
      textClass: '',
      section: 'sales' as SectionId,
    },
    {
      id: 'goods',
      label: 'Goods',
      short: fmtShort(-d.goods),
      exact: fmtSignedBdt(-d.goods),
      pct: `${((-d.goods / baseSales) * 100).toFixed(1)}%`,
      x: 126,
      w: 58,
      ...rectFromRange(d.sales, afterGoods),
      fillClass: 'wf-fill-goods',
      textClass: '',
      section: 'goods' as SectionId,
    },
    {
      id: 'flight',
      label: 'Flight',
      short: fmtShort(-d.flight),
      exact: fmtSignedBdt(-d.flight),
      pct: `${((-d.flight / baseSales) * 100).toFixed(1)}%`,
      x: 228,
      w: 58,
      ...rectFromRange(afterGoods, afterFlight),
      fillClass: 'wf-fill-flight',
      textClass: '',
      section: 'flight' as SectionId,
    },
    {
      id: 'credits',
      label: 'Credits',
      short: `+${fmtShort(d.credits)}`,
      exact: fmtSignedBdt(d.credits),
      pct: `+${((d.credits / baseSales) * 100).toFixed(1)}%`,
      x: 330,
      w: 58,
      ...rectFromRange(afterFlight, afterCredits),
      fillClass: 'wf-fill-profit',
      textClass: 'wf-text-positive',
      section: 'credits' as SectionId,
    },
    {
      id: 'profit',
      label: 'Net Cash',
      short: fmtShort(d.netCash),
      exact: fmtSignedBdt(d.netCash),
      pct: `${((d.netCash / baseSales) * 100).toFixed(1)}%`,
      x: 432,
      w: 58,
      ...rectFromRange(0, d.netCash),
      fillClass: d.netCash >= 0 ? 'wf-fill-profit' : 'wf-fill-negative',
      textClass: d.netCash >= 0 ? 'wf-text-positive' : 'wf-text-negative',
      section: 'sales' as SectionId,
    },
  ];
});

const waterfallConnectors = computed(() => {
  const d = activeData.value;
  return [
    { x1: 82, x2: 126, y: yForVal(d.sales) },
    { x1: 184, x2: 228, y: yForVal(d.sales - d.goods) },
    { x1: 286, x2: 330, y: yForVal(d.sales - d.goods - d.flight) },
    { x1: 388, x2: 432, y: yForVal(d.netCash) },
  ];
});

const hoveredBridge = computed(
  () => waterfallBars.value.find((b) => b.id === hoveredBridgeId.value) ?? null,
);

// Donut geometry
const circumference = 2 * Math.PI * 54;
const soldDash = computed(() => circumference * (activeData.value.soldPcs / activeData.value.totalPcs));
const stockDash = computed(() => circumference * (activeData.value.inStock / activeData.value.totalPcs));

// Reconciled mock ledger datasets
const salesRows = computed(() => {
  if (scenario.value === 'early') {
    return [
      { sku: 'SKU-3980', name: 'Cargo Utility Pant — Olive', sold: 180, total: 410, revenue: 180000, profit: 48499, margin: 26.9, due: 18000 },
      { sku: 'SKU-4001', name: 'Heavyweight Crewneck', sold: 166, total: 520, revenue: 141100, profit: 19827, margin: 14.1, due: 12200 },
      { sku: 'SKU-4012', name: 'Winter Fleece Hoodie', sold: 90, total: 150, revenue: 67500, profit: 1750, margin: 2.6, due: 8000 },
      { sku: 'SKU-4088', name: 'Denim Overshirt — Navy', sold: 60, total: 690, revenue: 34984, profit: -8850, margin: -25.3, due: 0 },
    ];
  }
  return [
    { sku: 'SKU-3980', name: 'Cargo Utility Pant — Olive', sold: 410, total: 410, revenue: 410000, profit: 110470, margin: 26.9, due: 0 },
    { sku: 'SKU-4001', name: 'Heavyweight Crewneck', sold: 520, total: 520, revenue: 442000, profit: 62109, margin: 14.1, due: 0 },
    { sku: 'SKU-4012', name: 'Winter Fleece Hoodie', sold: 118, total: 150, revenue: 88500, profit: -4120, margin: -4.7, due: 0 },
    { sku: 'SKU-4088', name: 'Denim Overshirt — Navy', sold: 661, total: 690, revenue: 501970, profit: 25478, margin: 5.1, due: 0 },
  ];
});

const goodsRows = [
  { ref: 'PO-2026-0114', vendor: 'Price Check (UK)', pieces: 1120, gbp: 4950.0, bdt: 576081 },
  { ref: 'PO-2026-0118', vendor: 'Price Check (UK)', pieces: 650, gbp: 2886.68, bdt: 335919 },
];

const flightRows = [
  { charge: 'Air Cargo Freight (UK → DAC)', bill: 'BILL-0190', basis: '385 kg', amount: 346500 },
  { charge: 'Customs & Local Clearance', bill: 'BILL-0194', basis: 'Flat', amount: 57678 },
];

const creditRows = [
  { note: 'CN-0041', reason: 'Price Check — post-invoice adjustment', appliedTo: 'BILL-0182', amount: 23091 },
];

const stockRows = computed(() => {
  if (scenario.value === 'early') {
    return [
      { sku: 'SKU-4088', name: 'Denim Overshirt — Navy', qty: 630 },
      { sku: 'SKU-4001', name: 'Heavyweight Crewneck', qty: 354 },
      { sku: 'SKU-3980', name: 'Cargo Utility Pant — Olive', qty: 230 },
      { sku: 'SKU-4012', name: 'Winter Fleece Hoodie (Assorted)', qty: 60 },
    ];
  }
  return [
    { sku: 'SKU-4012', name: 'Winter Fleece Hoodie (Assorted)', qty: 32 },
    { sku: 'SKU-4088', name: 'Denim Overshirt — Navy', qty: 19 },
    { sku: 'SKU-4105', name: 'Cotton Polo Pack (3-pc)', qty: 10 },
  ];
});

// Filtering & sorting
const qLower = computed(() => (searchQuery.value || '').trim().toLowerCase());

const filteredSalesRows = computed(() => {
  let rows = salesRows.value.filter((r) => {
    if (salesFilter.value === 'due' && r.due <= 0) return false;
    if (salesFilter.value === 'low' && r.margin >= 10) return false;
    if (!qLower.value) return true;
    return r.name.toLowerCase().includes(qLower.value) || r.sku.toLowerCase().includes(qLower.value);
  });

  rows = [...rows].sort((a, b) => {
    const av = a[sortKey.value];
    const bv = b[sortKey.value];
    const cmp = typeof av === 'string' && typeof bv === 'string' ? av.localeCompare(bv) : Number(av) - Number(bv);
    return sortDir.value === 'asc' ? cmp : -cmp;
  });
  return rows;
});

const salesTotals = computed(() => {
  const sold = filteredSalesRows.value.reduce((s, r) => s + r.sold, 0);
  const total = filteredSalesRows.value.reduce((s, r) => s + r.total, 0);
  const revenue = filteredSalesRows.value.reduce((s, r) => s + r.revenue, 0);
  const profit = filteredSalesRows.value.reduce((s, r) => s + r.profit, 0);
  const margin = revenue > 0 ? (profit / revenue) * 100 : 0;
  return { sold, total, revenue, profit, margin };
});

const filteredGoodsRows = computed(() =>
  goodsRows.filter(
    (r) =>
      !qLower.value ||
      r.ref.toLowerCase().includes(qLower.value) ||
      r.vendor.toLowerCase().includes(qLower.value),
  ),
);

const filteredFlightRows = computed(() =>
  flightRows.filter(
    (r) =>
      !qLower.value ||
      r.charge.toLowerCase().includes(qLower.value) ||
      r.bill.toLowerCase().includes(qLower.value),
  ),
);

const filteredCreditRows = computed(() =>
  creditRows.filter(
    (r) =>
      !qLower.value ||
      r.note.toLowerCase().includes(qLower.value) ||
      r.reason.toLowerCase().includes(qLower.value),
  ),
);

const filteredStockRows = computed(() =>
  stockRows.value.filter(
    (r) =>
      !qLower.value ||
      r.name.toLowerCase().includes(qLower.value) ||
      r.sku.toLowerCase().includes(qLower.value),
  ),
);

function toggleSort(key: typeof sortKey.value) {
  if (sortKey.value === key) {
    sortDir.value = sortDir.value === 'asc' ? 'desc' : 'asc';
  } else {
    sortKey.value = key;
    sortDir.value = key === 'name' ? 'asc' : 'desc';
  }
}

function sortIcon(key: typeof sortKey.value) {
  if (sortKey.value !== key) return '';
  return sortDir.value === 'asc' ? '↑' : '↓';
}

function selectFromChart(section: SectionId) {
  selectedSection.value = section;
  ledgerRef.value?.scrollIntoView({ behavior: 'smooth', block: 'start' });
}

function filterDueSales() {
  selectedSection.value = 'sales';
  salesFilter.value = 'due';
  ledgerRef.value?.scrollIntoView({ behavior: 'smooth', block: 'start' });
}

function toggleClearance(sku: string) {
  flaggedClearance[sku] = !flaggedClearance[sku];
}

async function copySummary() {
  const d = activeData.value;
  const text = [
    `${d.name} (${d.code}) · ${d.route}`,
    `Sold: ${d.soldPcs}/${d.totalPcs} (${soldPctDisplay.value}%) · In Stock: ${d.inStock}`,
    `Landed Spend: ${fmtBdt(d.netLanded)} · Sales: ${fmtBdt(d.sales)}`,
    `Net Cash Position: ${fmtSignedBdt(d.netCash)} · Projected Final: ${fmtSignedBdt(projectedFinalProfit.value)}`,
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

  if (selectedSection.value === 'sales') {
    headers = ['SKU', 'Item', 'Sold', 'Total', 'Revenue', 'Profit', 'Margin%'];
    lines = filteredSalesRows.value.map((r) => [
      r.sku,
      r.name,
      String(r.sold),
      String(r.total),
      String(r.revenue),
      String(r.profit),
      r.margin.toFixed(1),
    ]);
  } else if (selectedSection.value === 'stock') {
    headers = ['SKU', 'Item', 'In Stock', 'Landed/pc', 'Cost Value', 'Days on Floor'];
    lines = filteredStockRows.value.map((r) => [
      r.sku,
      r.name,
      String(r.qty),
      unitLanded.value.toFixed(2),
      String(Math.round(r.qty * unitLanded.value)),
      String(activeData.value.daysOnFloor),
    ]);
  } else if (selectedSection.value === 'goods') {
    headers = ['PO', 'Vendor', 'Pieces', 'GBP', 'BDT'];
    lines = filteredGoodsRows.value.map((r) => [r.ref, r.vendor, String(r.pieces), String(r.gbp), String(r.bdt)]);
  } else if (selectedSection.value === 'flight') {
    headers = ['Charge', 'Bill', 'Basis', 'Amount'];
    lines = filteredFlightRows.value.map((r) => [r.charge, r.bill, r.basis, String(r.amount)]);
  } else {
    headers = ['Credit Note', 'Reason', 'Applied To', 'Amount'];
    lines = filteredCreditRows.value.map((r) => [r.note, r.reason, r.appliedTo, String(r.amount)]);
  }

  const csv = [headers, ...lines]
    .map((row) => row.map((cell) => `"${String(cell).replace(/"/g, '""')}"`).join(','))
    .join('\n');

  const blob = new Blob([csv], { type: 'text/csv;charset=utf-8;' });
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = `${activeData.value.code}-${selectedSection.value}.csv`;
  a.click();
  URL.revokeObjectURL(url);
}

const navItems = computed(() => {
  const d = activeData.value;
  return [
    {
      id: 'sales' as SectionId,
      label: 'Sales & SKUs',
      icon: 'ph ph-receipt',
      count: salesRows.value.length,
      activeColor: 'primary',
      shortAmount: fmtShort(d.sales),
      title: `Sales & SKU Performance · ${fmtBdt(d.sales)}`,
      subtitle: `${d.soldPcs.toLocaleString()} pcs sold · ${d.collectedPct}% collected (${fmtBdt(d.due)} due)`,
    },
    {
      id: 'goods' as SectionId,
      label: 'Goods',
      icon: 'ph ph-package',
      count: goodsRows.length,
      activeColor: '#64748b',
      shortAmount: fmtShort(d.goods),
      title: `Goods Purchase · ${fmtBdt(d.goods)}`,
      subtitle: `£7,836.68 @ ৳${d.fxRate.toFixed(2)}/GBP · ${((d.goods / d.grossSpend) * 100).toFixed(1)}% of gross cost`,
    },
    {
      id: 'flight' as SectionId,
      label: 'Flight',
      icon: 'ph ph-airplane-tilt',
      count: flightRows.length,
      activeColor: '#ea580c',
      shortAmount: fmtShort(d.flight),
      title: `Flight & Logistics · ${fmtBdt(d.flight)}`,
      subtitle: `${((d.flight / d.grossSpend) * 100).toFixed(1)}% of gross cost · Avg ${fmtBdtDec(unitFlight.value)}/pc`,
    },
    {
      id: 'credits' as SectionId,
      label: 'Credits',
      icon: 'ph ph-coins',
      count: creditRows.length,
      activeColor: 'positive',
      shortAmount: `+${fmtShort(d.credits)}`,
      title: `Vendor Credits · ${fmtBdt(d.credits)}`,
      subtitle: `Reduced net batch cost from ${fmtBdt(d.grossSpend)} to ${fmtBdt(d.netLanded)}`,
    },
    {
      id: 'stock' as SectionId,
      label: 'Warehouse',
      icon: 'ph ph-warehouse',
      count: d.inStock,
      activeColor: 'warning',
      shortAmount: `${d.inStock} pcs`,
      title: `Remaining Warehouse Stock · ${d.inStock} pcs (Cost ${fmtBdt(warehouseCostValue.value)})`,
      subtitle: `Unsold items sitting in warehouse for ${d.daysOnFloor} days`,
    },
  ];
});

const sectionTabs = computed<TfDrawerSectionTab[]>(() =>
  navItems.value.map((item) => ({
    name: item.id,
    label: `${item.label} (${item.shortAmount})`,
    icon: item.icon,
    count: item.count,
    activeColor: item.activeColor,
  })),
);

const activeNav = computed(
  () => navItems.value.find((item) => item.id === selectedSection.value) ?? navItems.value[0],
);
</script>

<style scoped>
.paper-report {
  width: 100%;
  max-width: 100%;
  box-sizing: border-box;
  padding: 4px 0 32px;
}

.muted-text {
  color: var(--tf-neutral-chrome-text);
}

.min-w-0 {
  min-width: 0;
}

.wireframe-pill {
  padding: 2px 8px;
  border-radius: 999px;
  border: 1px solid var(--q-primary);
  color: var(--q-primary);
  font-size: 11px;
}

.section-block {
  padding: 24px 0;
}

.hairline-b {
  border-bottom: 1px solid var(--tf-neutral-border, rgba(128, 128, 128, 0.2));
}

/* Header */
.header-grid {
  display: flex;
  flex-wrap: wrap;
  align-items: flex-start;
  justify-content: space-between;
  gap: 16px 32px;
}

.report-title {
  font-size: 20px;
  font-weight: 700;
  line-height: 1.25;
  letter-spacing: -0.01em;
}

.meta-line {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 6px 10px;
  font-size: 13px;
  color: var(--tf-neutral-chrome-text);
}

.header-right {
  text-align: right;
}

.timeline-meta {
  font-size: 13px;
  line-height: 1.45;
}

@media (max-width: 640px) {
  .header-right {
    text-align: left;
  }
}

.status-pill {
  display: inline-flex;
  align-items: center;
  padding: 2px 10px;
  border-radius: 999px;
  font-size: 12px;
  font-weight: 600;
}

.status-pill--positive {
  background: rgba(33, 186, 69, 0.14);
  color: var(--tf-success, #16a34a);
}

.status-pill--warning {
  background: rgba(245, 158, 11, 0.14);
  color: var(--tf-warning, #d97706);
}

/* KPI Grid */
.kpi-grid {
  display: grid;
  grid-template-columns: repeat(4, minmax(0, 1fr));
  gap: 24px 32px;
}

@media (max-width: 960px) {
  .kpi-grid {
    grid-template-columns: repeat(2, minmax(0, 1fr));
  }
}

@media (max-width: 540px) {
  .kpi-grid {
    grid-template-columns: minmax(0, 1fr);
  }
}

.kpi-label {
  font-size: 12px;
  color: var(--tf-neutral-chrome-text);
  margin-bottom: 4px;
  display: flex;
  align-items: center;
}

.kpi-value {
  font-size: 24px;
  font-weight: 700;
  line-height: 1.2;
  letter-spacing: -0.02em;
  font-variant-numeric: tabular-nums;
}

.kpi-sub {
  font-size: 12px;
  color: var(--tf-neutral-chrome-text);
  margin-top: 6px;
}

.inline-link {
  background: none;
  border: none;
  padding: 0;
  font: inherit;
  cursor: pointer;
  text-decoration: underline;
}

/* Unit Economics Strip */
.unit-strip {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 10px 20px;
  padding-top: 16px;
  border-top: 1px dashed var(--tf-neutral-border, rgba(128, 128, 128, 0.22));
  font-size: 13px;
}

.unit-strip__title {
  font-size: 11px;
  font-weight: 700;
  text-transform: uppercase;
  letter-spacing: 0.06em;
  color: var(--tf-neutral-chrome-text);
}

.unit-strip__items {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 8px 10px;
}

.unit-sep {
  width: 1px;
  height: 14px;
  background: var(--tf-neutral-border, rgba(128, 128, 128, 0.3));
  margin: 0 6px;
}

/* Two-Column Proportions */
.two-col-grid {
  display: grid;
  grid-template-columns: minmax(0, 1fr) minmax(0, 1fr);
  gap: 32px 48px;
}

.two-col-right {
  padding-left: 48px;
  border-left: 1px solid var(--tf-neutral-border, rgba(128, 128, 128, 0.18));
}

@media (max-width: 900px) {
  .two-col-grid {
    grid-template-columns: minmax(0, 1fr);
  }

  .two-col-right {
    padding-left: 0;
    padding-top: 24px;
    border-left: none;
    border-top: 1px solid var(--tf-neutral-border, rgba(128, 128, 128, 0.18));
  }
}

.section-head {
  display: flex;
  align-items: baseline;
  justify-content: space-between;
  gap: 12px;
}

.section-title {
  font-size: 14px;
  font-weight: 700;
}

/* Waterfall SVG */
.waterfall-svg {
  width: 100%;
  height: auto;
  display: block;
  overflow: visible;
}

.wf-gridline {
  stroke: var(--tf-neutral-border, rgba(128, 128, 128, 0.14));
  stroke-width: 1;
}

.wf-zeroline {
  stroke: var(--tf-neutral-chrome-text, #94a3b8);
  stroke-width: 1;
  opacity: 0.45;
}

.wf-connector {
  stroke: var(--tf-neutral-chrome-text, #94a3b8);
  stroke-width: 1;
  stroke-dasharray: 3 3;
  opacity: 0.55;
}

.wf-bar-group {
  cursor: pointer;
  transition: opacity 0.15s ease;
}

.wf-bar-group--dim {
  opacity: 0.35;
}

.wf-active-ring {
  fill: none;
  stroke: var(--q-primary, #1976d2);
  stroke-width: 1.5;
  stroke-dasharray: 3 2;
}

.wf-fill-sales {
  fill: var(--q-primary, #1976d2);
}

.wf-fill-goods {
  fill: #64748b;
}

.wf-fill-flight {
  fill: #ea580c;
}

.wf-fill-profit {
  fill: #16a34a;
}

.wf-fill-negative {
  fill: #dc2626;
}

.wf-val-label {
  font-size: 11px;
  font-weight: 700;
  fill: currentColor;
}

.wf-text-positive {
  fill: #16a34a;
}

.wf-text-negative {
  fill: #dc2626;
}

.wf-axis-label {
  font-size: 11px;
  font-weight: 600;
  fill: currentColor;
}

.wf-pct-label {
  font-size: 10px;
  fill: var(--tf-neutral-chrome-text, #64748b);
}

/* Precision Ring Donut */
.donut-layout {
  display: flex;
  align-items: center;
  gap: 28px;
}

@media (max-width: 540px) {
  .donut-layout {
    flex-direction: column;
    align-items: flex-start;
  }
}

.donut-wrap {
  position: relative;
  width: 136px;
  height: 136px;
  flex-shrink: 0;
}

.donut-svg {
  width: 100%;
  height: 100%;
  transform: rotate(-90deg);
}

.donut-track {
  fill: none;
  stroke: rgba(128, 128, 128, 0.14);
  stroke-width: 11;
}

.donut-arc {
  fill: none;
  stroke-width: 11;
  cursor: pointer;
  transition: opacity 0.15s ease, stroke-width 0.15s ease;
}

.donut-arc:hover {
  stroke-width: 13;
}

.donut-arc--dim {
  opacity: 0.35;
}

.donut-arc--sold {
  stroke: #16a34a;
}

.donut-arc--stock {
  stroke: #f59e0b;
}

.donut-center {
  position: absolute;
  inset: 0;
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  pointer-events: none;
}

.donut-center__pct {
  font-size: 20px;
  font-weight: 700;
  line-height: 1.1;
}

.donut-center__sub {
  font-size: 11px;
  color: var(--tf-neutral-chrome-text);
  margin-top: 2px;
}

.donut-stats {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 8px;
}

.stat-row {
  display: flex;
  align-items: center;
  justify-content: space-between;
  padding: 4px 6px;
  border-radius: 6px;
  cursor: pointer;
  transition: background 0.12s ease;
}

.stat-row:hover {
  background: rgba(128, 128, 128, 0.08);
}

.stat-row--static {
  cursor: default;
}

.stat-row--static:hover {
  background: transparent;
}

.legend-dot {
  width: 8px;
  height: 8px;
  border-radius: 999px;
}

.legend-dot--sold {
  background: #16a34a;
}

.legend-dot--stock {
  background: #f59e0b;
}

.legend-dot--lost {
  background: rgba(128, 128, 128, 0.4);
}

.legend-dot--goods {
  background: #64748b;
}

.legend-dot--flight {
  background: #ea580c;
}

/* Per-Piece Spread Bar */
.spread-box {
  padding-top: 10px;
  border-top: 1px dashed var(--tf-neutral-border, rgba(128, 128, 128, 0.22));
}

.spread-bar {
  display: flex;
  height: 6px;
  border-radius: 999px;
  overflow: hidden;
  gap: 2px;
}

.spread-bar__goods {
  background: #64748b;
  border-radius: 999px 0 0 999px;
}

.spread-bar__flight {
  background: #ea580c;
}

.spread-bar__profit {
  background: #16a34a;
  border-radius: 0 999px 999px 0;
}

/* Ledger Toolbar & Table */
.ledger-toolbar {
  display: flex;
  flex-wrap: wrap;
  align-items: flex-end;
  justify-content: space-between;
  gap: 12px 24px;
}

.ledger-search {
  width: 220px;
}

.table-wrap {
  width: 100%;
  overflow-x: auto;
}

.ledger-table {
  width: 100%;
  border-collapse: collapse;
  font-size: 13px;
}

.ledger-table th {
  text-align: left;
  font-size: 11px;
  font-weight: 600;
  text-transform: uppercase;
  letter-spacing: 0.05em;
  color: var(--tf-neutral-chrome-text);
  padding: 10px 12px;
  border-bottom: 1px solid var(--tf-neutral-border, rgba(128, 128, 128, 0.22));
}

.ledger-table th.sortable {
  cursor: pointer;
  user-select: none;
}

.ledger-table th.sortable:hover {
  color: var(--q-primary);
}

.sort-ind {
  margin-left: 2px;
}

.ledger-table td {
  padding: 12px;
  border-bottom: 1px solid var(--tf-neutral-border, rgba(128, 128, 128, 0.12));
  vertical-align: middle;
}

.ledger-table tbody tr:hover {
  background: rgba(128, 128, 128, 0.04);
}

.totals-row td {
  font-weight: 700;
  border-top: 1px solid var(--tf-neutral-border, rgba(128, 128, 128, 0.3));
  border-bottom: none;
  padding-top: 14px;
}

.ledger-table th.num,
.ledger-table td.num {
  text-align: right;
  font-variant-numeric: tabular-nums;
}
</style>
