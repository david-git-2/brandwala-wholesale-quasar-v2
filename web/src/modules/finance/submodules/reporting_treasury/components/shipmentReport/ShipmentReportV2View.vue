<template>
  <div class="paper-report">
    <!-- 1. Header -->
    <header class="section-block hairline-b">
      <div class="header-grid">
        <div class="min-w-0">
          <div class="row items-center q-gutter-x-sm wrap">
            <h1 class="report-title q-ma-none">{{ header.shipment_name }}</h1>
            <TfStatusBadge :status="header.status" />
            <span
              class="status-pill"
              :class="snap.net_cash_profit_bdt >= 0 ? 'status-pill--positive' : 'status-pill--warning'"
            >
              {{ snap.net_cash_profit_bdt >= 0 ? 'Cash-Positive' : 'Recovering Cost' }}
            </span>
            <span
              v-if="(header.days_on_floor ?? 0) >= 45 && snap.warehouse_remaining > 0"
              class="status-pill status-pill--warning"
            >
              {{ header.days_on_floor }}d Aging Stock
            </span>
            <span v-if="snap.is_stale" class="status-pill status-pill--warning">
              Stale · Recalculate
            </span>
          </div>

          <div class="meta-line q-mt-sm">
            <span class="font-mono">{{ header.shipment_no }}</span>
            <span>·</span>
            <span class="text-capitalize">{{ header.type }}</span>
            <template v-if="header.vendor_name">
              <span>·</span>
              <span>Vendor: {{ header.vendor_name }}</span>
            </template>
            <template v-if="snap.blended_fx_rate">
              <span>·</span>
              <span class="font-mono">
                FX: {{ snap.foreign_currency || 'FX' }} 1 = ৳{{ Number(snap.blended_fx_rate).toFixed(2) }}
              </span>
            </template>
          </div>
        </div>

        <div class="header-right">
          <div class="timeline-meta">
            <div>
              Flight {{ fmtDate(header.flight_boarded_date) }} → Received {{ fmtDate(header.received_date) }}
              <span v-if="header.transit_days != null" class="muted-text">({{ header.transit_days }}d)</span>
            </div>
            <div class="muted-text q-mt-xs">
              {{ soldPctDisplay }}% sold
              <template v-if="header.days_on_floor != null">
                · {{ header.days_on_floor }} days on floor
              </template>
              · Updated {{ fmtRelativeTime(snap.last_computed_at) }}
            </div>
          </div>

          <div class="row items-center q-gutter-xs justify-end q-mt-sm wrap">
            <TfBtn
              variant="secondary"
              size="sm"
              icon="ph ph-arrows-clockwise"
              :loading="isRecalculating"
              label="Recalculate"
              @click="onRecalculate"
            />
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
          <div class="kpi-value font-mono">{{ fmtBdt(snap.net_cost_bdt) }}</div>
          <div class="kpi-sub">
            Gross {{ fmtBdt(snap.gross_cost_bdt) }} − {{ fmtBdt(snap.vendor_credit_bdt) }} credits
          </div>
        </div>

        <div class="kpi-item">
          <div class="kpi-label">Total Earned (Sales)</div>
          <div class="kpi-value font-mono">{{ fmtBdt(snap.total_sell_bdt) }}</div>
          <div class="kpi-sub">
            <span :class="snap.unpaid_total_bdt > 0 ? 'text-warning' : 'text-positive'">
              {{ collectedPct }}% collected
            </span>
            <span> · </span>
            <button
              v-if="snap.unpaid_total_bdt > 0"
              type="button"
              class="inline-link font-mono text-warning"
              @click="filterDueSales"
            >
              {{ fmtBdt(snap.unpaid_total_bdt) }} due →
            </button>
            <span v-else class="font-mono">৳0 due</span>
          </div>
        </div>

        <div class="kpi-item">
          <div class="kpi-label">
            Net Cash Position
            <q-icon name="ph ph-info" size="13px" class="q-ml-xs muted-text cursor-pointer">
              <q-tooltip>
                Total sales minus net landed spend for all {{ snap.arrived_qty.toLocaleString() }} arrived pcs.
                Sold unit profit on the {{ snap.sold_qty.toLocaleString() }} sold pcs alone is
                {{ fmtSignedBdt(soldUnitProfit) }}.
              </q-tooltip>
            </q-icon>
          </div>
          <div
            class="kpi-value font-mono"
            :class="snap.net_cash_profit_bdt >= 0 ? 'text-positive' : 'text-negative'"
          >
            {{ fmtSignedBdt(snap.net_cash_profit_bdt) }}
          </div>
          <div class="kpi-sub">
            {{ costRecoveryPct }}% cost recovered · Sold unit profit
            <span class="font-mono" :class="soldUnitProfit >= 0 ? 'text-positive' : 'text-negative'">
              {{ fmtSignedBdt(soldUnitProfit) }}
            </span>
          </div>
        </div>

        <div class="kpi-item">
          <div class="kpi-label">Projected Final Profit</div>
          <div class="kpi-value font-mono text-primary">{{ fmtSignedBdt(projectedFinalProfit) }}</div>
          <div class="kpi-sub">
            If {{ snap.warehouse_remaining }} remaining pcs sell at avg ({{ projectedMarginPct }}% margin)
          </div>
        </div>
      </div>

      <!-- Reconciled Per-Piece Strip -->
      <div class="unit-strip q-mt-lg">
        <span class="unit-strip__title">Per Piece ({{ snap.arrived_qty.toLocaleString() }} pcs)</span>
        <div class="unit-strip__items">
          <span>Goods <strong class="font-mono">{{ fmtBdtDec(unitGoods) }}</strong></span>
          <span class="muted-text">+</span>
          <span>Flight <strong class="font-mono">{{ fmtBdtDec(unitFlight) }}</strong></span>
          <span class="muted-text">−</span>
          <span>Credits <strong class="font-mono text-positive">{{ fmtBdtDec(unitCredits) }}</strong></span>
          <span class="muted-text">=</span>
          <span>Landed <strong class="font-mono">{{ fmtBdtDec(unitLanded) }}</strong></span>
          <span class="unit-sep" />
          <span>Avg Sell <strong class="font-mono">{{ fmtBdtDec(avgSell) }}</strong></span>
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

          <svg viewBox="0 0 520 230" class="waterfall-svg" role="img" aria-label="Waterfall chart">
            <line v-for="tick in waterfallTicks" :key="tick.y" x1="0" :y1="tick.y" x2="520" :y2="tick.y" class="wf-gridline" />
            <line x1="0" :y1="wfZeroY" x2="520" :y2="wfZeroY" class="wf-zeroline" />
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
              :class="{ 'wf-bar-group--dim': hoveredBridge && hoveredBridge.id !== bar.id }"
              @mouseenter="hoveredBridgeId = bar.id"
              @mouseleave="hoveredBridgeId = null"
              @click="selectFromChart(bar.section)"
            >
              <rect :x="bar.x - 6" y="6" :width="bar.w + 12" height="196" fill="transparent" />
              <rect
                v-if="selectedSection === bar.section && bar.id !== 'profit'"
                :x="bar.x - 3"
                :y="bar.y - 3"
                :width="bar.w + 6"
                :height="Math.max(bar.h, 4) + 6"
                rx="6"
                class="wf-active-ring"
              />
              <text :x="bar.x + bar.w / 2" :y="bar.y - 8" text-anchor="middle" class="wf-val-label font-mono" :class="bar.textClass">
                {{ bar.short }}
              </text>
              <rect :x="bar.x" :y="bar.y" :width="bar.w" :height="Math.max(bar.h, 4)" rx="4" :class="bar.fillClass" />
              <text :x="bar.x + bar.w / 2" y="206" text-anchor="middle" class="wf-axis-label">{{ bar.label }}</text>
              <text :x="bar.x + bar.w / 2" y="221" text-anchor="middle" class="wf-pct-label font-mono">{{ bar.pct }}</text>
            </g>
          </svg>
        </div>

        <div class="min-w-0 two-col-right">
          <div class="section-head q-mb-md">
            <span class="section-title">Inventory &amp; Unit Margin</span>
            <span class="text-caption font-mono muted-text">{{ snap.should_arrive.toLocaleString() }} pcs</span>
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
                  {{ hoveredSlice === 'stock' ? `${snap.warehouse_remaining} in stock` : `${snap.sold_qty.toLocaleString()} sold` }}
                </div>
              </div>
            </div>

            <div class="donut-stats">
              <div class="stat-row" @mouseenter="hoveredSlice = 'sold'" @mouseleave="hoveredSlice = null" @click="selectFromChart('sales')">
                <div class="row items-center q-gutter-x-sm">
                  <span class="legend-dot legend-dot--sold" />
                  <span class="text-body2">Sold</span>
                </div>
                <div class="text-right">
                  <span class="font-mono text-weight-bold">{{ snap.sold_qty.toLocaleString() }}</span>
                  <span class="text-caption muted-text q-ml-xs font-mono">({{ soldPctDisplay }}%)</span>
                </div>
              </div>

              <div class="stat-row" @mouseenter="hoveredSlice = 'stock'" @mouseleave="hoveredSlice = null" @click="selectFromChart('stock')">
                <div class="row items-center q-gutter-x-sm">
                  <span class="legend-dot legend-dot--stock" />
                  <span class="text-body2">In Warehouse</span>
                </div>
                <div class="text-right">
                  <span class="font-mono text-weight-bold text-warning">{{ snap.warehouse_remaining }}</span>
                  <span class="text-caption muted-text q-ml-xs font-mono">(Cost {{ fmtShort(snap.warehouse_value_bdt) }} →)</span>
                </div>
              </div>

              <div class="stat-row stat-row--static">
                <div class="row items-center q-gutter-x-sm">
                  <span class="legend-dot legend-dot--lost" />
                  <span class="text-body2 muted-text">Lost at Receive</span>
                </div>
                <span class="font-mono muted-text">{{ snap.lost_qty }}</span>
              </div>

              <div class="spread-box q-mt-sm">
                <div class="row items-center justify-between text-caption q-mb-xs">
                  <span class="muted-text">Per-piece spread</span>
                  <span class="font-mono text-weight-bold" :class="unitProfit >= 0 ? 'text-positive' : 'text-negative'">
                    {{ fmtSignedBdtDec(unitProfit) }} / pc
                  </span>
                </div>
                <div class="spread-bar">
                  <div class="spread-bar__goods" :style="{ width: `${spreadPct.goods}%` }" />
                  <div class="spread-bar__flight" :style="{ width: `${spreadPct.flight}%` }" />
                  <div class="spread-bar__profit" :style="{ width: `${spreadPct.profit}%` }" />
                </div>
                <div class="row items-center justify-between text-caption muted-text q-mt-xs font-mono">
                  <span>Landed {{ fmtBdtDec(unitLanded) }}</span>
                  <span>Sell {{ fmtBdtDec(avgSell) }}</span>
                </div>
                <div class="row items-center q-gutter-x-md text-caption muted-text q-mt-xs">
                  <span class="row items-center q-gutter-x-xs"><span class="legend-dot legend-dot--goods" /><span>Goods</span></span>
                  <span class="row items-center q-gutter-x-xs"><span class="legend-dot legend-dot--flight" /><span>Flight</span></span>
                  <span class="row items-center q-gutter-x-xs"><span class="legend-dot legend-dot--sold" /><span>Profit</span></span>
                </div>
              </div>
            </div>
          </div>
        </div>
      </div>
    </section>

    <!-- 4. Navigable Ledger -->
    <section ref="ledgerRef" class="section-block">
      <div class="q-mb-md">
        <TfDrawerSectionTabs v-model="selectedSection" :tabs="sectionTabs" aria-label="Shipment report sections" />
      </div>

      <div class="ledger-toolbar q-mb-md">
        <div class="min-w-0">
          <div class="section-title">{{ activeNav.title }}</div>
          <div class="text-caption muted-text q-mt-xs">{{ activeNav.subtitle }}</div>
        </div>

        <div v-if="selectedSection !== 'dates'" class="row items-center q-gutter-sm wrap">
          <TfDrawerSectionTabs
            v-if="selectedSection === 'sales'"
            v-model="salesFilter"
            aria-label="Filter SKUs"
            :tabs="[
              { name: 'all', label: 'All SKUs', activeColor: 'primary' },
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
            <template #prepend><q-icon name="ph ph-magnifying-glass" size="15px" /></template>
          </q-input>
        </div>
      </div>

      <div v-if="isDetailLoading" class="q-py-lg text-center muted-text">Loading ledger lines...</div>

      <div v-else class="table-wrap">
        <!-- SALES & SKUs -->
        <table v-if="selectedSection === 'sales'" class="ledger-table">
          <thead>
            <tr>
              <th class="sortable" @click="toggleSort('name')">SKU / Item {{ sortIcon('name') }}</th>
              <th class="num sortable" @click="toggleSort('sold')">Sold {{ sortIcon('sold') }}</th>
              <th class="num sortable" @click="toggleSort('revenue')">Revenue {{ sortIcon('revenue') }}</th>
              <th class="num sortable" @click="toggleSort('profit')">Profit {{ sortIcon('profit') }}</th>
              <th class="num sortable" @click="toggleSort('margin')">Margin {{ sortIcon('margin') }}</th>
            </tr>
          </thead>
          <tbody>
            <tr v-for="row in filteredSalesRows" :key="row.sku">
              <td>
                <div class="text-weight-medium">{{ row.name }}</div>
                <div class="text-caption muted-text font-mono">{{ row.sku }}</div>
              </td>
              <td class="num font-mono">{{ row.sold.toLocaleString() }} / {{ row.total.toLocaleString() }}</td>
              <td class="num font-mono">{{ fmtBdt(row.revenue) }}</td>
              <td class="num font-mono" :class="row.profit >= 0 ? 'text-positive' : 'text-negative'">{{ fmtSignedBdt(row.profit) }}</td>
              <td class="num font-mono" :class="row.margin < 0 ? 'text-negative' : ''">{{ row.margin.toFixed(1) }}%</td>
            </tr>
            <tr v-if="filteredSalesRows.length === 0">
              <td colspan="5" class="text-center muted-text q-py-lg">No matching SKUs</td>
            </tr>
          </tbody>
          <tfoot v-if="filteredSalesRows.length > 0">
            <tr class="totals-row">
              <td>Total ({{ filteredSalesRows.length }} SKUs)</td>
              <td class="num font-mono">{{ salesTotals.sold.toLocaleString() }} / {{ salesTotals.total.toLocaleString() }}</td>
              <td class="num font-mono">{{ fmtBdt(salesTotals.revenue) }}</td>
              <td class="num font-mono" :class="salesTotals.profit >= 0 ? 'text-positive' : 'text-negative'">{{ fmtSignedBdt(salesTotals.profit) }}</td>
              <td class="num font-mono">{{ salesTotals.margin.toFixed(1) }}%</td>
            </tr>
          </tfoot>
        </table>

        <!-- GOODS -->
        <table v-else-if="selectedSection === 'goods'" class="ledger-table">
          <thead>
            <tr>
              <th>Bill #</th>
              <th>Status</th>
              <th class="num">Foreign</th>
              <th class="num">FX Rate</th>
              <th class="num">BDT</th>
            </tr>
          </thead>
          <tbody>
            <tr v-for="b in goodsBills" :key="b.id">
              <td class="font-mono text-weight-medium">{{ b.invoice_no }}</td>
              <td><TfStatusBadge :status="b.invoice_status" /></td>
              <td class="num font-mono">{{ b.txn_currency_code ?? '' }} {{ Number(b.txn_total_amount ?? 0).toLocaleString('en-US', { minimumFractionDigits: 2 }) }}</td>
              <td class="num font-mono">{{ b.books_exchange_rate ? Number(b.books_exchange_rate).toFixed(2) : '—' }}</td>
              <td class="num font-mono">{{ fmtBdt(Number(b.bdt_amount ?? b.total_amount)) }}</td>
            </tr>
          </tbody>
          <tfoot>
            <tr class="totals-row">
              <td colspan="4">Total Goods</td>
              <td class="num font-mono">{{ fmtBdt(snap.goods_cost_bdt) }}</td>
            </tr>
          </tfoot>
        </table>

        <!-- FLIGHT -->
        <table v-else-if="selectedSection === 'flight'" class="ledger-table">
          <thead>
            <tr>
              <th>Bill #</th>
              <th>Status</th>
              <th class="num">Foreign</th>
              <th class="num">BDT</th>
            </tr>
          </thead>
          <tbody>
            <tr v-for="b in freightBills" :key="b.id">
              <td class="font-mono text-weight-medium">{{ b.invoice_no }}</td>
              <td><TfStatusBadge :status="b.invoice_status" /></td>
              <td class="num font-mono">{{ b.txn_currency_code ?? '' }} {{ Number(b.txn_total_amount ?? 0).toLocaleString('en-US', { minimumFractionDigits: 2 }) }}</td>
              <td class="num font-mono">{{ fmtBdt(Number(b.bdt_amount ?? b.total_amount)) }}</td>
            </tr>
          </tbody>
          <tfoot>
            <tr class="totals-row">
              <td colspan="3">Total Flight &amp; Logistics</td>
              <td class="num font-mono">{{ fmtBdt(snap.freight_cost_bdt) }}</td>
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
              <th class="num">Foreign</th>
              <th class="num">BDT</th>
            </tr>
          </thead>
          <tbody>
            <tr v-for="cn in creditNotes" :key="cn.id">
              <td class="font-mono text-weight-medium">{{ cn.invoice_no }}</td>
              <td>{{ cn.reason || 'Post-invoice adjustment' }}</td>
              <td class="font-mono">{{ cn.parent_invoice_no || '—' }}</td>
              <td class="num font-mono">{{ cn.txn_currency_code }} {{ Number(cn.txn_amount).toFixed(2) }}</td>
              <td class="num font-mono text-positive">+{{ fmtBdt(cn.bdt_credit) }}</td>
            </tr>
            <tr v-if="creditNotes.length === 0">
              <td colspan="5" class="text-center muted-text q-py-lg">No vendor credits</td>
            </tr>
          </tbody>
          <tfoot v-if="creditNotes.length > 0">
            <tr class="totals-row">
              <td colspan="4">Total Vendor Credits</td>
              <td class="num font-mono text-positive">+{{ fmtBdt(snap.vendor_credit_bdt) }}</td>
            </tr>
          </tfoot>
        </table>

        <!-- WAREHOUSE -->
        <table v-else-if="selectedSection === 'stock'" class="ledger-table">
          <thead>
            <tr>
              <th>SKU / Item</th>
              <th class="num">In Stock</th>
              <th class="num">Landed / pc</th>
              <th class="num">Cost Value</th>
              <th class="num">Age</th>
            </tr>
          </thead>
          <tbody>
            <tr v-for="row in warehouseRows" :key="row.sku">
              <td>
                <div class="text-weight-medium">{{ row.name }}</div>
                <div class="text-caption muted-text font-mono">{{ row.sku }}</div>
              </td>
              <td class="num font-mono">{{ row.qty }}</td>
              <td class="num font-mono">{{ fmtBdtDec(unitLanded) }}</td>
              <td class="num font-mono">{{ fmtBdt(Math.round(row.qty * unitLanded)) }}</td>
              <td class="num font-mono">{{ header.days_on_floor != null ? `${header.days_on_floor}d` : '—' }}</td>
            </tr>
            <tr v-if="warehouseRows.length === 0">
              <td colspan="5" class="text-center muted-text q-py-lg">All stock sold</td>
            </tr>
          </tbody>
          <tfoot v-if="warehouseRows.length > 0">
            <tr class="totals-row">
              <td>Total Remaining Stock</td>
              <td class="num font-mono">{{ snap.warehouse_remaining }}</td>
              <td class="num font-mono">{{ fmtBdtDec(unitLanded) }}</td>
              <td class="num font-mono">{{ fmtBdt(snap.warehouse_value_bdt) }}</td>
              <td />
            </tr>
          </tfoot>
        </table>

        <!-- DATES TAB -->
        <div v-else-if="selectedSection === 'dates'" class="dates-panel">
          <div class="dates-grid q-mb-md">
            <div>
              <div class="text-caption muted-text q-mb-xs">Cargo Boarded to Flight</div>
              <q-input v-model="dateForm.flight_boarded_date" type="date" outlined dense hide-bottom-space />
            </div>
            <div>
              <div class="text-caption muted-text q-mb-xs">Received Date</div>
              <q-input v-model="dateForm.received_date" type="date" outlined dense hide-bottom-space />
            </div>
            <div>
              <div class="text-caption muted-text q-mb-xs">Close Date</div>
              <q-input v-model="dateForm.closed_at" type="date" outlined dense hide-bottom-space />
            </div>
          </div>

          <div v-if="dateError" class="text-negative text-caption q-mb-sm">{{ dateError }}</div>

          <table v-if="dateForm.bill_dates.length > 0" class="ledger-table q-mb-md">
            <thead>
              <tr>
                <th>Linked Bill #</th>
                <th>Type</th>
                <th class="num">Invoice Date</th>
              </tr>
            </thead>
            <tbody>
              <tr v-for="b in dateForm.bill_dates" :key="b.bill_id">
                <td class="font-mono text-weight-medium">{{ b.invoice_no }}</td>
                <td class="text-capitalize">{{ b.kind }}</td>
                <td class="num">
                  <q-input v-model="b.invoice_date" type="date" outlined dense hide-bottom-space class="bill-date-input" />
                </td>
              </tr>
            </tbody>
          </table>

          <div class="row items-center justify-between">
            <div class="text-caption muted-text font-mono">
              Created {{ fmtDate(header.created_at) }} · Updated {{ fmtDate(header.updated_at) }}
            </div>
            <TfBtn variant="primary" size="sm" :loading="isSavingDates" label="Save Dates" @click="onSaveDates" />
          </div>
        </div>
      </div>
    </section>
  </div>
</template>

<script setup lang="ts">
import { computed, reactive, ref, watch } from 'vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfDrawerSectionTabs from 'src/components/ui/TfDrawerSectionTabs.vue';
import type { TfDrawerSectionTab } from 'src/components/ui/TfDrawerSectionTabs.vue';
import TfStatusBadge from 'src/components/ui/TfStatusBadge.vue';
import type {
  ShipmentReportDetailPayload,
  ShipmentReportSummaryResponse,
  UpdateShipmentReportDatesInput,
} from '../../types/shipmentReportDetailTypes';

type SectionId = 'sales' | 'goods' | 'flight' | 'credits' | 'stock' | 'dates';

const props = defineProps<{
  summary: ShipmentReportSummaryResponse;
  detail: ShipmentReportDetailPayload | null;
  isDetailLoading?: boolean;
  isRecalculating?: boolean;
  isSavingDates?: boolean;
}>();

const emit = defineEmits<{
  recalculate: [];
  saveDates: [input: UpdateShipmentReportDatesInput];
}>();

const header = computed(() => props.summary.header);
const snap = computed(() => props.summary.snapshot);

const selectedSection = ref<SectionId>('sales');
const ledgerRef = ref<HTMLElement | null>(null);
const hoveredBridgeId = ref<string | null>(null);
const hoveredSlice = ref<'sold' | 'stock' | null>(null);
const searchQuery = ref('');
const salesFilter = ref<'all' | 'low'>('all');
const sortKey = ref<'name' | 'sold' | 'revenue' | 'profit' | 'margin'>('revenue');
const sortDir = ref<'asc' | 'desc'>('desc');
const copiedSummary = ref(false);
const dateError = ref<string | null>(null);

const dateForm = reactive<{
  flight_boarded_date: string;
  received_date: string;
  closed_at: string;
  bill_dates: Array<{ bill_id: number; invoice_no: string; kind: string; invoice_date: string }>;
}>({
  flight_boarded_date: '',
  received_date: '',
  closed_at: '',
  bill_dates: [],
});

watch(
  () => [props.summary, props.detail] as const,
  ([sum, det]) => {
    dateForm.flight_boarded_date = sum.header.flight_boarded_date ?? '';
    dateForm.received_date = sum.header.received_date ?? '';
    dateForm.closed_at = sum.header.closed_at ? sum.header.closed_at.slice(0, 10) : '';
    const cb = (det?.customer_bills ?? []).map((b) => ({
      bill_id: b.id,
      invoice_no: b.invoice_no,
      kind: 'Customer Sale',
      invoice_date: b.invoice_date ? b.invoice_date.slice(0, 10) : '',
    }));
    dateForm.bill_dates = cb;
  },
  { immediate: true },
);

const arrivedDenom = computed(() => Math.max(snap.value.arrived_qty, 1));
const soldDenom = computed(() => Math.max(snap.value.sold_qty, 1));
const shouldDenom = computed(() => Math.max(snap.value.should_arrive, 1));

const unitGoods = computed(() => snap.value.goods_cost_bdt / arrivedDenom.value);
const unitFlight = computed(() => snap.value.freight_cost_bdt / arrivedDenom.value);
const unitCredits = computed(() => snap.value.vendor_credit_bdt / arrivedDenom.value);
const unitLanded = computed(() => snap.value.net_cost_bdt / arrivedDenom.value);
const avgSell = computed(() => (snap.value.sold_qty > 0 ? snap.value.total_sell_bdt / soldDenom.value : 0));
const unitProfit = computed(() => (snap.value.sold_qty > 0 ? avgSell.value - unitLanded.value : 0));
const unitMarginPct = computed(() => (avgSell.value > 0 ? ((unitProfit.value / avgSell.value) * 100).toFixed(1) : '0.0'));

const soldUnitProfit = computed(() => Math.round(snap.value.total_sell_bdt - snap.value.sold_cogs_bdt));
const projectedFinalProfit = computed(() =>
  Math.round(snap.value.net_cash_profit_bdt + snap.value.warehouse_remaining * avgSell.value),
);
const projectedMarginPct = computed(() => {
  const projSales = snap.value.total_sell_bdt + snap.value.warehouse_remaining * avgSell.value;
  return projSales > 0 ? ((projectedFinalProfit.value / projSales) * 100).toFixed(1) : '0.0';
});

const collectedPct = computed(() =>
  snap.value.total_sell_bdt > 0
    ? Math.round(((snap.value.total_sell_bdt - snap.value.unpaid_total_bdt) / snap.value.total_sell_bdt) * 100)
    : 100,
);
const soldPctDisplay = computed(() => ((snap.value.sold_qty / shouldDenom.value) * 100).toFixed(1));
const stockPctDisplay = computed(() => ((snap.value.warehouse_remaining / shouldDenom.value) * 100).toFixed(1));
const costRecoveryPct = computed(() =>
  snap.value.net_cost_bdt > 0 ? ((snap.value.total_sell_bdt / snap.value.net_cost_bdt) * 100).toFixed(1) : '0.0',
);
const cashMarginPct = computed(() =>
  snap.value.total_sell_bdt > 0 ? ((snap.value.net_cash_profit_bdt / snap.value.total_sell_bdt) * 100).toFixed(1) : '0.0',
);

const spreadPct = computed(() => {
  const sell = avgSell.value || 1;
  const netGoods = Math.max(unitGoods.value - unitCredits.value, 0);
  const g = Math.min((netGoods / sell) * 100, 100);
  const f = Math.min((unitFlight.value / sell) * 100, 100 - g);
  const p = Math.max(100 - g - f, 0);
  return { goods: g.toFixed(1), flight: f.toFixed(1), profit: p.toFixed(1) };
});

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
function fmtDate(d: string | null | undefined) {
  if (!d) return '—';
  return d.slice(0, 10);
}
function fmtRelativeTime(ts: string) {
  const diffMin = Math.max(0, Math.round((Date.now() - new Date(ts).getTime()) / 60000));
  if (diffMin < 1) return 'just now';
  if (diffMin < 60) return `${diffMin}m ago`;
  const hrs = Math.round(diffMin / 60);
  return hrs < 24 ? `${hrs}h ago` : `${Math.round(hrs / 24)}d ago`;
}

// Waterfall SVG
const WF_TOP = 28;
const WF_BOTTOM = 180;
const WF_HEIGHT = WF_BOTTOM - WF_TOP;

const wfBounds = computed(() => {
  const s = snap.value;
  const afterGoods = s.total_sell_bdt - s.goods_cost_bdt;
  const afterFlight = afterGoods - s.freight_cost_bdt;
  const afterCredits = afterFlight + s.vendor_credit_bdt;
  const minVal = Math.min(0, afterGoods, afterFlight, afterCredits, s.net_cash_profit_bdt);
  const maxVal = Math.max(s.total_sell_bdt, 1);
  return { minVal, span: Math.max(maxVal - minVal, 1) };
});
function yForVal(v: number) {
  return WF_BOTTOM - ((v - wfBounds.value.minVal) / wfBounds.value.span) * WF_HEIGHT;
}
const wfZeroY = computed(() => yForVal(0));
const waterfallTicks = computed(() => [0, 0.33, 0.66, 1].map((r) => ({ y: WF_BOTTOM - r * WF_HEIGHT })));

const waterfallBars = computed(() => {
  const s = snap.value;
  const base = s.total_sell_bdt || 1;
  const afterGoods = s.total_sell_bdt - s.goods_cost_bdt;
  const afterFlight = afterGoods - s.freight_cost_bdt;
  const afterCredits = afterFlight + s.vendor_credit_bdt;
  const rect = (v1: number, v2: number) => ({
    y: Math.min(yForVal(v1), yForVal(v2)),
    h: Math.abs(yForVal(v2) - yForVal(v1)),
  });
  return [
    { id: 'sales', label: 'Sales', short: fmtShort(s.total_sell_bdt), exact: fmtBdt(s.total_sell_bdt), pct: '100%', x: 24, w: 58, ...rect(0, s.total_sell_bdt), fillClass: 'wf-fill-sales', textClass: '', section: 'sales' as SectionId },
    { id: 'goods', label: 'Goods', short: fmtShort(-s.goods_cost_bdt), exact: fmtSignedBdt(-s.goods_cost_bdt), pct: `${((-s.goods_cost_bdt / base) * 100).toFixed(1)}%`, x: 126, w: 58, ...rect(s.total_sell_bdt, afterGoods), fillClass: 'wf-fill-goods', textClass: '', section: 'goods' as SectionId },
    { id: 'flight', label: 'Flight', short: fmtShort(-s.freight_cost_bdt), exact: fmtSignedBdt(-s.freight_cost_bdt), pct: `${((-s.freight_cost_bdt / base) * 100).toFixed(1)}%`, x: 228, w: 58, ...rect(afterGoods, afterFlight), fillClass: 'wf-fill-flight', textClass: '', section: 'flight' as SectionId },
    { id: 'credits', label: 'Credits', short: `+${fmtShort(s.vendor_credit_bdt)}`, exact: fmtSignedBdt(s.vendor_credit_bdt), pct: `+${((s.vendor_credit_bdt / base) * 100).toFixed(1)}%`, x: 330, w: 58, ...rect(afterFlight, afterCredits), fillClass: 'wf-fill-profit', textClass: 'wf-text-positive', section: 'credits' as SectionId },
    { id: 'profit', label: 'Net Cash', short: fmtShort(s.net_cash_profit_bdt), exact: fmtSignedBdt(s.net_cash_profit_bdt), pct: `${((s.net_cash_profit_bdt / base) * 100).toFixed(1)}%`, x: 432, w: 58, ...rect(0, s.net_cash_profit_bdt), fillClass: s.net_cash_profit_bdt >= 0 ? 'wf-fill-profit' : 'wf-fill-negative', textClass: s.net_cash_profit_bdt >= 0 ? 'wf-text-positive' : 'wf-text-negative', section: 'sales' as SectionId },
  ];
});
const waterfallConnectors = computed(() => {
  const s = snap.value;
  return [
    { x1: 82, x2: 126, y: yForVal(s.total_sell_bdt) },
    { x1: 184, x2: 228, y: yForVal(s.total_sell_bdt - s.goods_cost_bdt) },
    { x1: 286, x2: 330, y: yForVal(s.total_sell_bdt - s.goods_cost_bdt - s.freight_cost_bdt) },
    { x1: 388, x2: 432, y: yForVal(s.net_cash_profit_bdt) },
  ];
});
const hoveredBridge = computed(() => waterfallBars.value.find((b) => b.id === hoveredBridgeId.value) ?? null);

const circumference = 2 * Math.PI * 54;
const soldDash = computed(() => circumference * (snap.value.sold_qty / shouldDenom.value));
const stockDash = computed(() => circumference * (snap.value.warehouse_remaining / shouldDenom.value));

// Detail rows
const qLower = computed(() => (searchQuery.value || '').trim().toLowerCase());
const salesRows = computed(() =>
  (props.detail?.pnl?.items ?? []).map((it) => {
    const rev = Number(it.sold_revenue ?? 0);
    const prof = Number(it.gross_profit ?? 0);
    return {
      sku: it.barcode || String(it.item_id),
      name: it.product_name,
      sold: Number(it.sold_qty ?? 0),
      total: Number(it.inbound_qty ?? 0),
      revenue: rev,
      profit: prof,
      margin: rev > 0 ? (prof / rev) * 100 : 0,
    };
  }),
);
const filteredSalesRows = computed(() => {
  let rows = salesRows.value.filter((r) => {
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
  return { sold, total, revenue, profit, margin: revenue > 0 ? (profit / revenue) * 100 : 0 };
});

const goodsBills = computed(() => (props.detail?.ap_bills ?? []).filter((b) => b.ap_kind === 'material'));
const freightBills = computed(() => (props.detail?.ap_bills ?? []).filter((b) => b.ap_kind === 'freight'));
const creditNotes = computed(() => props.detail?.vendor_credit_notes ?? []);
const warehouseRows = computed(() =>
  (props.detail?.pnl?.items ?? [])
    .map((it) => ({
      sku: it.barcode || String(it.item_id),
      name: it.product_name,
      qty: Math.max(0, Number(it.inbound_qty ?? 0) - Number(it.sold_qty ?? 0)),
    }))
    .filter((r) => r.qty > 0 && (!qLower.value || r.name.toLowerCase().includes(qLower.value) || r.sku.toLowerCase().includes(qLower.value))),
);

const sectionTabs = computed<TfDrawerSectionTab[]>(() => [
  { name: 'sales', label: `Sales & SKUs (${fmtShort(snap.value.total_sell_bdt)})`, icon: 'ph ph-receipt', count: salesRows.value.length, activeColor: 'primary' },
  { name: 'goods', label: `Goods (${fmtShort(snap.value.goods_cost_bdt)})`, icon: 'ph ph-package', count: goodsBills.value.length, activeColor: '#64748b' },
  { name: 'flight', label: `Flight (${fmtShort(snap.value.freight_cost_bdt)})`, icon: 'ph ph-airplane-tilt', count: freightBills.value.length, activeColor: '#ea580c' },
  { name: 'credits', label: `Credits (+${fmtShort(snap.value.vendor_credit_bdt)})`, icon: 'ph ph-coins', count: creditNotes.value.length, activeColor: 'positive' },
  { name: 'stock', label: `Warehouse (${snap.value.warehouse_remaining} pcs)`, icon: 'ph ph-warehouse', count: snap.value.warehouse_remaining, activeColor: 'warning' },
  { name: 'dates', label: 'Dates', icon: 'ph ph-calendar', activeColor: 'primary' },
]);

const activeNav = computed(() => {
  const map: Record<SectionId, { title: string; subtitle: string }> = {
    sales: { title: `Sales & SKU Performance · ${fmtBdt(snap.value.total_sell_bdt)}`, subtitle: `${snap.value.sold_qty.toLocaleString()} pcs sold · ${collectedPct.value}% collected` },
    goods: { title: `Goods Purchase · ${fmtBdt(snap.value.goods_cost_bdt)}`, subtitle: 'Material AP bills in foreign currency & BDT' },
    flight: { title: `Flight & Logistics · ${fmtBdt(snap.value.freight_cost_bdt)}`, subtitle: `Avg ${fmtBdtDec(unitFlight.value)}/pc` },
    credits: { title: `Vendor Credits · ${fmtBdt(snap.value.vendor_credit_bdt)}`, subtitle: `Reduced net batch cost to ${fmtBdt(snap.value.net_cost_bdt)}` },
    stock: { title: `Remaining Warehouse Stock · ${snap.value.warehouse_remaining} pcs`, subtitle: `Cost basis ${fmtBdt(snap.value.warehouse_value_bdt)}` },
    dates: { title: 'Shipment & Bill Dates', subtitle: 'Review and adjust flight, receive, close, and bill dates' },
  };
  return map[selectedSection.value];
});

function toggleSort(key: typeof sortKey.value) {
  if (sortKey.value === key) sortDir.value = sortDir.value === 'asc' ? 'desc' : 'asc';
  else {
    sortKey.value = key;
    sortDir.value = key === 'name' ? 'asc' : 'desc';
  }
}
function sortIcon(key: typeof sortKey.value) {
  return sortKey.value === key ? (sortDir.value === 'asc' ? '↑' : '↓') : '';
}
function selectFromChart(section: SectionId) {
  selectedSection.value = section;
  ledgerRef.value?.scrollIntoView({ behavior: 'smooth', block: 'start' });
}
function filterDueSales() {
  selectedSection.value = 'sales';
  ledgerRef.value?.scrollIntoView({ behavior: 'smooth', block: 'start' });
}
function onRecalculate() {
  emit('recalculate');
}
function onSaveDates() {
  dateError.value = null;
  if (dateForm.flight_boarded_date && dateForm.received_date && dateForm.received_date < dateForm.flight_boarded_date) {
    dateError.value = 'Received date cannot be earlier than flight boarded date.';
    return;
  }
  emit('saveDates', {
    flight_boarded_date: dateForm.flight_boarded_date || null,
    received_date: dateForm.received_date || null,
    closed_at: dateForm.closed_at ? `${dateForm.closed_at}T00:00:00Z` : null,
    bill_dates: dateForm.bill_dates
      .filter((b) => b.invoice_date)
      .map((b) => ({ bill_id: b.bill_id, invoice_date: b.invoice_date })),
  });
}
async function copySummary() {
  const text = [
    `${header.value.shipment_name} (${header.value.shipment_no})`,
    `Sold: ${snap.value.sold_qty}/${snap.value.should_arrive} (${soldPctDisplay.value}%) · In Stock: ${snap.value.warehouse_remaining}`,
    `Landed Spend: ${fmtBdt(snap.value.net_cost_bdt)} · Sales: ${fmtBdt(snap.value.total_sell_bdt)}`,
    `Net Cash Position: ${fmtSignedBdt(snap.value.net_cash_profit_bdt)} · Projected Final: ${fmtSignedBdt(projectedFinalProfit.value)}`,
  ].join('\n');
  try {
    await navigator.clipboard.writeText(text);
    copiedSummary.value = true;
    setTimeout(() => { copiedSummary.value = false; }, 1800);
  } catch {
    copiedSummary.value = false;
  }
}
function exportActiveTabCsv() {
  const headers = ['SKU', 'Item', 'Sold', 'Total', 'Revenue', 'Profit', 'Margin%'];
  const lines = filteredSalesRows.value.map((r) => [r.sku, r.name, String(r.sold), String(r.total), String(r.revenue), String(r.profit), r.margin.toFixed(1)]);
  const csv = [headers, ...lines].map((row) => row.map((c) => `"${String(c).replace(/"/g, '""')}"`).join(',')).join('\n');
  const blob = new Blob([csv], { type: 'text/csv;charset=utf-8;' });
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = `${header.value.shipment_no}-${selectedSection.value}.csv`;
  a.click();
  URL.revokeObjectURL(url);
}
</script>

<style scoped>
.paper-report { width: 100%; max-width: 100%; box-sizing: border-box; padding: 4px 0 32px; }
.muted-text { color: var(--tf-neutral-chrome-text); }
.min-w-0 { min-width: 0; }
.section-block { padding: 24px 0; }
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
.kpi-label { font-size: 12px; color: var(--tf-neutral-chrome-text); margin-bottom: 4px; display: flex; align-items: center; }
.kpi-value { font-size: 24px; font-weight: 700; line-height: 1.2; font-variant-numeric: tabular-nums; }
.kpi-sub { font-size: 12px; color: var(--tf-neutral-chrome-text); margin-top: 6px; }
.inline-link { background: none; border: none; padding: 0; font: inherit; cursor: pointer; text-decoration: underline; }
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
.wf-active-ring { fill: none; stroke: var(--q-primary, #1976d2); stroke-width: 1.5; stroke-dasharray: 3 2; }
.wf-fill-sales { fill: var(--q-primary, #1976d2); }
.wf-fill-goods { fill: #64748b; }
.wf-fill-flight { fill: #ea580c; }
.wf-fill-profit { fill: #16a34a; }
.wf-fill-negative { fill: #dc2626; }
.wf-val-label { font-size: 11px; font-weight: 700; fill: currentColor; }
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
.stat-row { display: flex; align-items: center; justify-content: space-between; padding: 4px 6px; border-radius: 6px; cursor: pointer; }
.stat-row:hover { background: rgba(128, 128, 128, 0.08); }
.stat-row--static { cursor: default; }
.stat-row--static:hover { background: transparent; }
.legend-dot { width: 8px; height: 8px; border-radius: 999px; }
.legend-dot--sold { background: #16a34a; }
.legend-dot--stock { background: #f59e0b; }
.legend-dot--lost { background: rgba(128, 128, 128, 0.4); }
.legend-dot--goods { background: #64748b; }
.legend-dot--flight { background: #ea580c; }
.spread-box { padding-top: 10px; border-top: 1px dashed var(--tf-neutral-border, rgba(128, 128, 128, 0.22)); }
.spread-bar { display: flex; height: 6px; border-radius: 999px; overflow: hidden; gap: 2px; }
.spread-bar__goods { background: #64748b; border-radius: 999px 0 0 999px; }
.spread-bar__flight { background: #ea580c; }
.spread-bar__profit { background: #16a34a; border-radius: 0 999px 999px 0; }
.ledger-toolbar { display: flex; flex-wrap: wrap; align-items: flex-end; justify-content: space-between; gap: 12px 24px; }
.ledger-search { width: 220px; }
.table-wrap { width: 100%; overflow-x: auto; }
.ledger-table { width: 100%; border-collapse: collapse; font-size: 13px; }
.ledger-table th { text-align: left; font-size: 11px; font-weight: 600; text-transform: uppercase; letter-spacing: 0.05em; color: var(--tf-neutral-chrome-text); padding: 10px 12px; border-bottom: 1px solid var(--tf-neutral-border, rgba(128, 128, 128, 0.22)); }
.ledger-table th.sortable { cursor: pointer; user-select: none; }
.ledger-table td { padding: 12px; border-bottom: 1px solid var(--tf-neutral-border, rgba(128, 128, 128, 0.12)); vertical-align: middle; }
.totals-row td { font-weight: 700; border-top: 1px solid var(--tf-neutral-border, rgba(128, 128, 128, 0.3)); border-bottom: none; padding-top: 14px; }
.ledger-table th.num, .ledger-table td.num { text-align: right; font-variant-numeric: tabular-nums; }
.dates-grid { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 16px; }
@media (max-width: 640px) { .dates-grid { grid-template-columns: minmax(0, 1fr); } }
.bill-date-input { max-width: 170px; margin-left: auto; }
</style>
