<template>
  <q-page class="q-pa-md paper-page">
    <TfSkeletonRows v-if="pnlQuery.isPending.value" :rows="8" :cols="1" />

    <TfEmptyState
      v-else-if="pnlQuery.isError.value || !report"
      title="Unable to load shipment P&L report"
      :message="pnlErrorMessage"
      icon="ph ph-warning-circle"
    />

    <div v-else class="paper-report">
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
                :class="summary.netProfitBdt >= 0 ? 'status-pill--positive' : 'status-pill--warning'"
              >
                {{ summary.netProfitBdt >= 0 ? 'Net Profit' : 'Net Loss' }}
              </span>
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
              <span class="row items-center inline-flex q-gutter-xs">
                <span class="font-mono">
                  FX: {{ summary.sourceCurrency }} 1 = {{ fmtBdt(summary.settlementFxRate) }}
                </span>
                <TfBtn
                  variant="icon"
                  icon="ph ph-info"
                  size="sm"
                  aria-label="View FX rate breakdown"
                >
                  <q-tooltip>See weighted AP &amp; AR FX rates</q-tooltip>
                  <q-menu anchor="bottom left" self="top left" :offset="[0, 6]">
                    <div class="q-pa-sm" style="min-width: 320px; max-width: 400px">
                      <div class="text-caption text-weight-bold q-mb-xs">
                        FX Rate Breakdown ({{ summary.sourceCurrency }} → BDT)
                      </div>
                      <q-list dense separator>
                        <q-item v-if="fxBreakdown && fxBreakdown.store_ap_source > 0" dense>
                          <q-item-section>
                            <q-item-label class="text-caption">Store AP Bills</q-item-label>
                            <q-item-label caption class="font-mono">
                              {{ summary.sourceCurrency }} {{ fxBreakdown.store_ap_source.toFixed(2) }}
                              @ {{ fxBreakdown.store_ap_fx?.toFixed(2) ?? '—' }}
                            </q-item-label>
                          </q-item-section>
                          <q-item-section side class="font-mono text-caption text-weight-medium">
                            {{ fmtBdt(fxBreakdown.store_ap_bdt) }}
                          </q-item-section>
                        </q-item>
                        <q-item v-if="fxBreakdown && fxBreakdown.cargo_ap_source > 0" dense>
                          <q-item-section>
                            <q-item-label class="text-caption">Cargo AP Bill</q-item-label>
                            <q-item-label caption class="font-mono">
                              {{ summary.sourceCurrency }} {{ fxBreakdown.cargo_ap_source.toFixed(2) }}
                              @ {{ fxBreakdown.cargo_ap_fx?.toFixed(2) ?? '—' }}
                            </q-item-label>
                          </q-item-section>
                          <q-item-section side class="font-mono text-caption text-weight-medium">
                            {{ fmtBdt(fxBreakdown.cargo_ap_bdt) }}
                          </q-item-section>
                        </q-item>
                        <q-item dense>
                          <q-item-section>
                            <q-item-label class="text-caption text-weight-medium">Weighted AP FX</q-item-label>
                            <q-item-label v-if="fxBreakdown && fxBreakdown.total_ap_source > 0" caption class="font-mono">
                              {{ fmtBdt(fxBreakdown.total_ap_bdt) }} ÷ {{ summary.sourceCurrency }} {{ fxBreakdown.total_ap_source.toFixed(2) }}
                            </q-item-label>
                          </q-item-section>
                          <q-item-section side class="font-mono text-caption text-weight-bold text-primary">
                            {{ summary.settlementFxRate.toFixed(2) }}
                          </q-item-section>
                        </q-item>
                        <q-item v-if="fxBreakdown && fxBreakdown.ar_fx != null" dense>
                          <q-item-section>
                            <q-item-label class="text-caption">Customer AR FX</q-item-label>
                            <q-item-label
                              v-if="fxBreakdown.store_ap_fx != null && Math.abs(fxBreakdown.store_ap_fx - fxBreakdown.ar_fx) >= 0.01"
                              caption
                            >
                              Store AP paid {{ (fxBreakdown.store_ap_fx - fxBreakdown.ar_fx) >= 0 ? '+' : '' }}{{ (fxBreakdown.store_ap_fx - fxBreakdown.ar_fx).toFixed(2) }} vs AR rate
                            </q-item-label>
                          </q-item-section>
                          <q-item-section side class="font-mono text-caption text-weight-medium">
                            {{ fxBreakdown.ar_fx.toFixed(2) }}
                          </q-item-section>
                        </q-item>
                      </q-list>
                    </div>
                  </q-menu>
                </TfBtn>
              </span>
            </div>
          </div>

          <div class="header-right">
            <div class="timeline-meta">
              <div class="row items-center justify-end inline-flex q-gutter-xs">
                <span>
                  Billed AR Weight:
                  <strong class="font-mono">{{ summary.billedWeightKg.toFixed(2) }} kg</strong>
                  <span class="muted-text"> ({{ weightDeltaLabel }})</span>
                </span>
                <TfBtn
                  variant="icon"
                  icon="ph ph-info"
                  size="sm"
                  aria-label="View weight reconciliation"
                >
                  <q-tooltip>Compare actual, boxed &amp; billed weights</q-tooltip>
                  <q-menu anchor="bottom right" self="top right" :offset="[0, 6]">
                    <div class="q-pa-sm" style="min-width: 280px; max-width: 360px">
                      <div class="text-caption text-weight-bold q-mb-xs">
                        Weight Reconciliation
                      </div>
                      <q-list dense separator>
                        <q-item dense>
                          <q-item-section><q-item-label class="text-caption">Actual Cargo Weight</q-item-label></q-item-section>
                          <q-item-section side class="font-mono text-caption">{{ shipmentHeader.totalWeightKg.toFixed(2) }} kg</q-item-section>
                        </q-item>
                        <q-item dense>
                          <q-item-section><q-item-label class="text-caption">Packed Boxed Weight</q-item-label></q-item-section>
                          <q-item-section side class="font-mono text-caption">{{ summary.boxedWeightKg.toFixed(2) }} kg</q-item-section>
                        </q-item>
                        <q-item dense>
                          <q-item-section><q-item-label class="text-caption">Billed AR Cargo Weight</q-item-label></q-item-section>
                          <q-item-section side class="font-mono text-caption text-weight-bold">{{ summary.billedWeightKg.toFixed(2) }} kg</q-item-section>
                        </q-item>
                        <q-item dense>
                          <q-item-section>
                            <q-item-label class="text-caption">Delta (Actual − Billed)</q-item-label>
                            <q-item-label v-if="Math.abs(shipmentHeader.totalWeightKg - summary.billedWeightKg) >= 0.005" caption>
                              Billed weight differs from cargo partner weight
                            </q-item-label>
                          </q-item-section>
                          <q-item-section side class="font-mono text-caption">{{ weightDeltaLabel }}</q-item-section>
                        </q-item>
                      </q-list>
                    </div>
                  </q-menu>
                </TfBtn>
              </div>
              <div class="muted-text q-mt-xs">
                {{ summary.billedUnits }}/{{ summary.totalUnits }} units AR-billed
                · {{ summary.lossUnits }} lost/damaged
              </div>
            </div>

            <div class="row items-center q-gutter-xs justify-end q-mt-sm wrap">
              <TfBtn
                variant="secondary"
                size="sm"
                icon="ph ph-calculator"
                label="Recalculate"
                :loading="isRecalculating"
                @click="recalculateReport"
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
            <div class="kpi-label row items-center q-gutter-xs">
              <span>Total Cost (AP + Loss)</span>
              <TfBtn variant="icon" icon="ph ph-info" size="sm" aria-label="Explain total cost">
                <q-tooltip>See cost formula &amp; bill allocation</q-tooltip>
                <q-menu anchor="bottom left" self="top left" :offset="[0, 6]">
                  <div class="q-pa-sm" style="min-width: 300px; max-width: 380px">
                    <div class="text-caption text-weight-bold q-mb-xs">Total Cost Breakdown</div>
                    <q-list dense separator>
                      <q-item dense>
                        <q-item-section><q-item-label class="text-caption">AP Product Items</q-item-label></q-item-section>
                        <q-item-section side class="font-mono text-caption">{{ fmtBdt(summary.apItemsBdt) }}</q-item-section>
                      </q-item>
                      <q-item dense>
                        <q-item-section><q-item-label class="text-caption">AP Store Extras</q-item-label></q-item-section>
                        <q-item-section side class="font-mono text-caption">{{ fmtBdt(summary.apExtrasBdt) }}</q-item-section>
                      </q-item>
                      <q-item dense>
                        <q-item-section><q-item-label class="text-caption">AP Cargo</q-item-label></q-item-section>
                        <q-item-section side class="font-mono text-caption">{{ fmtBdt(summary.apCargoBdt) }}</q-item-section>
                      </q-item>
                      <q-item v-if="summary.lossDamageCostBdt > 0" dense>
                        <q-item-section><q-item-label class="text-caption">Unrecovered Loss / Damage</q-item-label></q-item-section>
                        <q-item-section side class="font-mono text-caption text-negative">{{ fmtBdt(summary.lossDamageCostBdt) }}</q-item-section>
                      </q-item>
                      <q-item dense>
                        <q-item-section><q-item-label class="text-caption text-weight-bold">Total Shipment Cost</q-item-label></q-item-section>
                        <q-item-section side class="font-mono text-caption text-weight-bold">{{ fmtBdt(summary.totalCostBdt + summary.lossDamageCostBdt) }}</q-item-section>
                      </q-item>
                    </q-list>
                    <div v-if="partialApDeltaBdt > 0.05" class="text-caption text-warning q-mt-xs">
                      Linked AP bills total {{ fmtBdt(fullLinkedApBdt) }} ({{ fmtBdt(partialApDeltaBdt) }} belongs to items outside this shipment).
                    </div>
                  </div>
                </q-menu>
              </TfBtn>
            </div>
            <div class="kpi-value font-mono">{{ fmtBdt(summary.totalCostBdt + summary.lossDamageCostBdt) }}</div>
            <div class="kpi-sub">
              Items {{ fmtBdt(summary.apItemsBdt) }} · Extras {{ fmtBdt(summary.apExtrasBdt) }} · Cargo {{ fmtBdt(summary.apCargoBdt) }}
            </div>
          </div>

          <div class="kpi-item">
            <div class="kpi-label row items-center q-gutter-xs">
              <span>Total Revenue (AR)</span>
              <TfBtn variant="icon" icon="ph ph-info" size="sm" aria-label="Explain total revenue">
                <q-tooltip>See AR revenue &amp; collection breakdown</q-tooltip>
                <q-menu anchor="bottom left" self="top left" :offset="[0, 6]">
                  <div class="q-pa-sm" style="min-width: 300px; max-width: 380px">
                    <div class="text-caption text-weight-bold q-mb-xs">Total Revenue Breakdown</div>
                    <q-list dense separator>
                      <q-item dense>
                        <q-item-section><q-item-label class="text-caption">AR Product Items</q-item-label></q-item-section>
                        <q-item-section side class="font-mono text-caption">{{ fmtBdt(summary.arItemsBdt) }}</q-item-section>
                      </q-item>
                      <q-item dense>
                        <q-item-section><q-item-label class="text-caption">AR Store Extras</q-item-label></q-item-section>
                        <q-item-section side class="font-mono text-caption">{{ fmtBdt(summary.arExtrasBdt) }}</q-item-section>
                      </q-item>
                      <q-item dense>
                        <q-item-section><q-item-label class="text-caption">AR Cargo</q-item-label></q-item-section>
                        <q-item-section side class="font-mono text-caption">{{ fmtBdt(summary.arCargoBdt) }}</q-item-section>
                      </q-item>
                      <q-item dense>
                        <q-item-section><q-item-label class="text-caption text-weight-bold">Total AR Billed</q-item-label></q-item-section>
                        <q-item-section side class="font-mono text-caption text-weight-bold">{{ fmtBdt(summary.totalRevenueBdt) }}</q-item-section>
                      </q-item>
                      <q-item dense>
                        <q-item-section><q-item-label class="text-caption text-positive">Collected</q-item-label></q-item-section>
                        <q-item-section side class="font-mono text-caption text-positive">{{ fmtBdt(summary.collectedBdt) }}</q-item-section>
                      </q-item>
                      <q-item dense>
                        <q-item-section><q-item-label class="text-caption">Outstanding Due</q-item-label></q-item-section>
                        <q-item-section side class="font-mono text-caption" :class="arDueBdt > 0.01 ? 'text-warning' : ''">
                          {{ fmtBdt(arDueBdt) }}
                        </q-item-section>
                      </q-item>
                    </q-list>
                  </div>
                </q-menu>
              </TfBtn>
            </div>
            <div class="kpi-value font-mono">{{ fmtBdt(summary.totalRevenueBdt) }}</div>
            <div class="kpi-sub">
              <span class="text-positive">{{ collectedPct }}% collected</span>
              <span> · Cargo {{ fmtBdt(summary.arCargoBdt) }}</span>
            </div>
          </div>

          <div class="kpi-item">
            <div class="kpi-label row items-center q-gutter-xs">
              <span>Net Profit / Loss</span>
              <TfBtn variant="icon" icon="ph ph-info" size="sm" aria-label="Explain net profit">
                <q-tooltip>See profit bridge formula</q-tooltip>
                <q-menu anchor="bottom left" self="top left" :offset="[0, 6]">
                  <div class="q-pa-sm" style="min-width: 300px; max-width: 380px">
                    <div class="text-caption text-weight-bold q-mb-xs">Net Profit Formula</div>
                    <q-list dense separator>
                      <q-item dense>
                        <q-item-section><q-item-label class="text-caption">Items Net (AR − AP)</q-item-label></q-item-section>
                        <q-item-section side class="font-mono text-caption">{{ fmtSignedBdt(summary.arItemsBdt - summary.apItemsBdt) }}</q-item-section>
                      </q-item>
                      <q-item dense>
                        <q-item-section><q-item-label class="text-caption">Extras Net (AR − AP)</q-item-label></q-item-section>
                        <q-item-section side class="font-mono text-caption">{{ fmtSignedBdt(summary.arExtrasBdt - summary.apExtrasBdt) }}</q-item-section>
                      </q-item>
                      <q-item dense>
                        <q-item-section><q-item-label class="text-caption">Cargo Net (AR − AP)</q-item-label></q-item-section>
                        <q-item-section side class="font-mono text-caption">{{ fmtSignedBdt(summary.arCargoBdt - summary.apCargoBdt) }}</q-item-section>
                      </q-item>
                      <q-item v-if="summary.lossDamageCostBdt > 0" dense>
                        <q-item-section><q-item-label class="text-caption">Loss / Damage</q-item-label></q-item-section>
                        <q-item-section side class="font-mono text-caption text-negative">-{{ fmtBdt(summary.lossDamageCostBdt) }}</q-item-section>
                      </q-item>
                      <q-item dense>
                        <q-item-section>
                          <q-item-label class="text-caption text-weight-bold">Net Profit</q-item-label>
                          <q-item-label caption>Margin = {{ summary.marginPct.toFixed(2) }}% of AR</q-item-label>
                        </q-item-section>
                        <q-item-section side class="font-mono text-caption text-weight-bold" :class="summary.netProfitBdt >= 0 ? 'text-positive' : 'text-negative'">
                          {{ fmtSignedBdt(summary.netProfitBdt) }}
                        </q-item-section>
                      </q-item>
                    </q-list>
                  </div>
                </q-menu>
              </TfBtn>
            </div>
            <div
              class="kpi-value font-mono"
              :class="summary.netProfitBdt >= 0 ? 'text-positive' : 'text-negative'"
            >
              {{ fmtSignedBdt(summary.netProfitBdt) }}
            </div>
            <div class="kpi-sub">
              Margin {{ summary.marginPct.toFixed(2) }}% · Loss {{ fmtBdt(summary.lossDamageCostBdt) }}
            </div>
          </div>

          <div class="kpi-item">
            <div class="kpi-label">Unbilled Potential</div>
            <div class="kpi-value font-mono text-warning">
              {{ fmtBdt(summary.unbilledPotentialBdt) }}
            </div>
            <div class="kpi-sub">
              {{ summary.unbilledUnits }} local received units not yet AR-billed
            </div>
          </div>
        </div>

        <div class="unit-strip q-mt-md">
          <span class="unit-strip__title">Breakdown</span>
          <div class="unit-strip__items">
            <span>
              Items Net:
              <strong class="font-mono" :class="summary.arItemsBdt - summary.apItemsBdt >= 0 ? 'text-positive' : 'text-negative'">
                {{ fmtSignedBdt(summary.arItemsBdt - summary.apItemsBdt) }}
              </strong>
            </span>
            <span class="unit-sep" />
            <span class="row items-center inline-flex q-gutter-xs">
              <span>
                Store Extras Net:
                <strong class="font-mono" :class="summary.arExtrasBdt - summary.apExtrasBdt >= 0 ? 'text-positive' : 'text-negative'">
                  {{ fmtSignedBdt(summary.arExtrasBdt - summary.apExtrasBdt) }}
                </strong>
              </span>
              <TfBtn
                variant="icon"
                icon="ph ph-list-magnifying-glass"
                size="sm"
                aria-label="View store extras by bill"
              >
                <q-tooltip>See which store bills have extras</q-tooltip>
                <q-menu anchor="bottom left" self="top left" :offset="[0, 6]">
                  <div class="q-pa-sm" style="min-width: 340px; max-width: 440px">
                    <div class="text-caption text-weight-bold q-mb-xs">
                      Store Extras by Bill
                    </div>
                    <div
                      v-if="storeExtrasRows.length === 0"
                      class="text-caption text-grey-7 q-py-xs"
                    >
                      No store extra fee lines on linked bills.
                    </div>
                    <q-list v-else dense separator>
                      <q-item
                        v-for="(ex, idx) in storeExtrasRows"
                        :key="`ex-${ex.bill_id}-${idx}`"
                        clickable
                        v-close-popup
                        dense
                        @click="openBill(ex.bill_id)"
                      >
                        <q-item-section>
                          <q-item-label class="row items-center q-gutter-xs">
                            <span class="font-mono text-primary text-weight-medium">
                              {{ ex.invoice_no }}
                            </span>
                            <q-badge
                              outline
                              :color="ex.kind === 'proxy_purchase_ar' ? 'positive' : 'warning'"
                              :label="ex.kind === 'proxy_purchase_ar' ? 'AR' : 'AP'"
                            />
                            <span class="text-caption text-grey-7">{{ ex.store_host }}</span>
                          </q-item-label>
                          <q-item-label caption>
                            {{ ex.description }}
                            <span v-if="ex.currency_code !== 'BDT'" class="font-mono">
                              · {{ ex.currency_code }} {{ ex.source_amount.toFixed(2) }} @ {{ ex.fx_rate.toFixed(0) }}
                            </span>
                          </q-item-label>
                        </q-item-section>
                        <q-item-section side class="text-right font-mono text-weight-medium">
                          <span :class="ex.kind === 'proxy_purchase_ar' ? 'text-positive' : 'text-negative'">
                            {{ ex.kind === 'proxy_purchase_ar' ? '+' : '-' }}{{ fmtBdt(ex.bdt_amount) }}
                          </span>
                        </q-item-section>
                      </q-item>
                    </q-list>
                  </div>
                </q-menu>
              </TfBtn>
            </span>
            <span class="unit-sep" />
            <span>
              Cargo Net:
              <strong class="font-mono" :class="summary.arCargoBdt - summary.apCargoBdt >= 0 ? 'text-positive' : 'text-negative'">
                {{ fmtSignedBdt(summary.arCargoBdt - summary.apCargoBdt) }}
              </strong>
            </span>
            <span class="unit-sep" />
            <span>
              Unrecovered Loss:
              <strong class="font-mono text-negative">
                -{{ fmtBdt(summary.lossDamageCostBdt) }}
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
                    : `Net margin ${summary.marginPct.toFixed(1)}% of revenue`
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
              <span class="text-caption font-mono muted-text">{{ summary.totalUnits }} pcs</span>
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
                    {{ hoveredSlice === 'unbilled' ? `${summary.unbilledUnits} unbilled` : `${summary.billedUnits} billed` }}
                  </div>
                </div>
              </div>

              <div class="donut-stats">
                <div class="stat-row">
                  <div class="row items-center q-gutter-x-sm">
                    <span class="legend-dot legend-dot--sold" />
                    <span>AR Billed</span>
                  </div>
                  <span class="font-mono text-weight-medium">{{ summary.billedUnits }} pcs</span>
                </div>
                <div class="stat-row">
                  <div class="row items-center q-gutter-x-sm">
                    <span class="legend-dot legend-dot--stock" />
                    <span>Unbilled Local</span>
                  </div>
                  <span class="font-mono text-weight-medium">{{ summary.unbilledUnits }} pcs</span>
                </div>
                <div class="stat-row">
                  <div class="row items-center q-gutter-x-sm">
                    <span class="legend-dot legend-dot--lost" />
                    <span>Lost / Damaged</span>
                  </div>
                  <span class="font-mono text-negative">{{ summary.lossUnits }} pcs</span>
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
                      {{ shipmentHeader.totalWeightKg.toFixed(1) }} / {{ summary.billedWeightKg.toFixed(1) }} kg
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

        <div class="row items-center justify-between wrap q-gutter-sm q-mb-sm q-px-xs">
          <div class="row items-center q-gutter-sm">
            <TfStatusBadge
              :status="
                activeTabSummary.totalCount > 0 && activeTabSummary.paidCount === activeTabSummary.totalCount
                  ? 'paid'
                  : activeTabSummary.paidCount > 0
                    ? 'partial'
                    : 'unpaid'
              "
              :label="`${activeTabSummary.paidCount} / ${activeTabSummary.totalCount} bills paid`"
            />
          </div>
          <div class="row items-center q-gutter-md text-caption tf-num">
            <span>
              {{ activeTabSummary.hasPartial ? 'Shipment Share:' : 'Total:' }}
              <strong class="text-weight-bold">{{ fmtBdt(activeTabSummary.allocatedBdt) }}</strong>
            </span>
            <span v-if="activeTabSummary.hasPartial" class="muted-text">
              (Full bills: <strong class="text-weight-medium">{{ fmtBdt(activeTabSummary.totalBdt) }}</strong>)
            </span>
            <span class="text-positive">
              Paid: <strong class="text-weight-bold">{{ fmtBdt(activeTabSummary.paidBdt) }}</strong>
            </span>
            <span :class="activeTabSummary.dueBdt > 0 ? 'text-warning' : 'text-grey-7'">
              Due: <strong class="text-weight-bold">{{ fmtBdt(activeTabSummary.dueBdt) }}</strong>
            </span>
          </div>
        </div>

        <div class="table-wrap">
          <table class="ledger-table">
            <thead>
              <tr>
                <th>Invoice #</th>
                <th>Status</th>
                <th>Counterparty</th>
                <th>
                  {{
                    activeTab === 'ap_product_bills' || activeTab === 'cargo_ap_bills'
                      ? 'Related AR'
                      : 'Related AP'
                  }}
                </th>
                <th v-if="activeTab === 'ar_cargo_bills'" class="num">Weight</th>
                <th class="num">Source</th>
                <th v-if="activeTab !== 'ar_product_bills'" class="num">
                  {{ activeTab === 'ar_cargo_bills' ? 'Rate / kg' : 'Rate' }}
                </th>
                <th class="num">BDT</th>
                <th class="num">Payment</th>
              </tr>
            </thead>
            <tbody>
              <tr
                v-for="row in displayedBills"
                :key="row.id"
                class="bill-row-clickable"
                tabindex="0"
                @click="openBill(row.id)"
                @keydown.enter="openBill(row.id)"
              >
                <td class="text-weight-medium font-mono text-primary">{{ row.invoice_no }}</td>
                <td>
                  <TfStatusBadge :status="row.status" :label="billStatusLabel(row.status)" />
                </td>
                <td>
                  <div>{{ row.counterparty }}</div>
                  <div
                    v-if="row.store_host && row.store_host !== row.counterparty"
                    class="text-caption muted-text"
                  >
                    {{ row.store_host }}
                  </div>
                </td>
                <td>
                  <div v-if="row.related_bills.length" class="row items-center q-gutter-xs wrap">
                    <q-badge
                      v-for="rel in row.related_bills"
                      :key="rel.id"
                      outline
                      color="primary"
                      class="cursor-pointer font-mono"
                      :label="rel.invoice_no"
                      @click.stop="openBill(rel.id)"
                    />
                  </div>
                  <span v-else class="muted-text">—</span>
                </td>
                <td v-if="activeTab === 'ar_cargo_bills'" class="num font-mono">
                  {{ row.weight_display }}
                </td>
                <td class="num">{{ row.amount_display }}</td>
                <td v-if="activeTab !== 'ar_product_bills'" class="num font-mono">
                  {{ row.rate_display }}
                </td>
                <td class="num">
                  <div class="row items-center justify-end inline-flex q-gutter-xs">
                    <span>{{ row.is_partial_shipment ? row.allocated_bdt_display : row.bdt_display }}</span>
                    <template v-if="row.is_partial_shipment">
                      <q-badge outline color="warning" label="Split" />
                      <TfBtn
                        variant="icon"
                        icon="ph ph-info"
                        size="sm"
                        aria-label="Explain split bill allocation"
                        @click.stop
                      >
                        <q-tooltip>Bill includes items outside this shipment</q-tooltip>
                        <q-menu anchor="bottom right" self="top right" :offset="[0, 6]">
                          <div class="q-pa-sm" style="min-width: 340px; max-width: 440px" @click.stop>
                            <div class="text-caption text-weight-bold q-mb-xs">
                              Split Bill Allocation · {{ row.invoice_no }}
                            </div>
                            <q-list dense separator>
                              <q-item dense>
                                <q-item-section><q-item-label class="text-caption">This Shipment Share</q-item-label></q-item-section>
                                <q-item-section side class="font-mono text-caption text-weight-bold">
                                  {{ row.allocated_source_display }} ({{ row.allocated_bdt_display }})
                                </q-item-section>
                              </q-item>
                              <q-item dense>
                                <q-item-section><q-item-label class="text-caption">Full Bill Total</q-item-label></q-item-section>
                                <q-item-section side class="font-mono text-caption">
                                  {{ row.amount_display }} ({{ row.bdt_display }})
                                </q-item-section>
                              </q-item>
                              <q-item dense>
                                <q-item-section><q-item-label class="text-caption text-warning">Outside This Shipment</q-item-label></q-item-section>
                                <q-item-section side class="font-mono text-caption text-warning">
                                  {{ row.outside_source_display }} ({{ row.outside_bdt_display }})
                                </q-item-section>
                              </q-item>
                            </q-list>

                            <template v-if="row.in_shipment_items.length">
                              <div class="text-caption text-weight-bold text-positive q-mt-sm q-mb-xs">
                                In This Shipment ({{ row.in_shipment_items.length }})
                              </div>
                              <q-list dense separator>
                                <q-item
                                  v-for="(item, idx) in row.in_shipment_items"
                                  :key="`in-${row.id}-${idx}`"
                                  :clickable="item.order_line_id != null"
                                  v-close-popup
                                  dense
                                  @click="openOrderLine(item.order_line_id)"
                                >
                                  <q-item-section v-if="item.image_url" avatar style="min-width: 40px; padding-right: 8px">
                                    <q-img
                                      :src="item.image_url"
                                      :alt="item.description"
                                      fit="contain"
                                      style="width: 32px; height: 32px; border-radius: 4px; background: #f1f5f9"
                                    />
                                  </q-item-section>
                                  <q-item-section>
                                    <q-item-label class="text-caption">
                                      <span v-if="item.sku" class="font-mono text-grey-7 q-mr-xs">{{ item.sku }}</span>
                                      <span>{{ item.description }}</span>
                                    </q-item-label>
                                    <q-item-label caption class="font-mono">
                                      Qty {{ item.qty }} · {{ row.currency_code }} {{ item.source_amount.toFixed(2) }}
                                    </q-item-label>
                                  </q-item-section>
                                  <q-item-section side class="font-mono text-caption text-weight-medium">
                                    {{ fmtBdt(item.bdt_amount) }}
                                  </q-item-section>
                                </q-item>
                              </q-list>
                            </template>

                            <template v-if="row.outside_shipment_items.length">
                              <div class="text-caption text-weight-bold text-warning q-mt-sm q-mb-xs">
                                Outside This Shipment ({{ row.outside_shipment_items.length }})
                              </div>
                              <q-list dense separator>
                                <q-item
                                  v-for="(item, idx) in row.outside_shipment_items"
                                  :key="`out-${row.id}-${idx}`"
                                  :clickable="item.order_line_id != null"
                                  v-close-popup
                                  dense
                                  @click="openOrderLine(item.order_line_id)"
                                >
                                  <q-item-section v-if="item.image_url" avatar style="min-width: 40px; padding-right: 8px">
                                    <q-img
                                      :src="item.image_url"
                                      :alt="item.description"
                                      fit="contain"
                                      style="width: 32px; height: 32px; border-radius: 4px; background: #f1f5f9"
                                    />
                                  </q-item-section>
                                  <q-item-section>
                                    <q-item-label class="text-caption">
                                      <span v-if="item.sku" class="font-mono text-grey-7 q-mr-xs">{{ item.sku }}</span>
                                      <span>{{ item.description }}</span>
                                    </q-item-label>
                                    <q-item-label caption class="font-mono">
                                      Qty {{ item.qty }} · {{ row.currency_code }} {{ item.source_amount.toFixed(2) }}
                                      <span v-if="item.status"> · {{ billStatusLabel(item.status) }}</span>
                                    </q-item-label>
                                  </q-item-section>
                                  <q-item-section side class="font-mono text-caption text-warning text-weight-medium">
                                    {{ fmtBdt(item.bdt_amount) }}
                                  </q-item-section>
                                </q-item>
                              </q-list>
                            </template>
                          </div>
                        </q-menu>
                      </TfBtn>
                    </template>
                  </div>
                </td>
                <td class="num">
                  <TfStatusBadge :status="row.payment_badge_status" :label="row.paid_due" />
                </td>
              </tr>
            </tbody>
          </table>
        </div>
      </section>
    </div>
  </q-page>
</template>

<script setup lang="ts">
import { useQuery, useQueryClient } from '@tanstack/vue-query';
import { computed, ref } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfDrawerSectionTabs from 'src/components/ui/TfDrawerSectionTabs.vue';
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';
import TfSkeletonRows from 'src/components/ui/TfSkeletonRows.vue';
import TfStatusBadge from 'src/components/ui/TfStatusBadge.vue';
import { formatAmountBdt, formatBdtTaka } from 'src/utils/currency';
import { showErrorNotification, showSuccessNotification } from 'src/utils/appFeedback';
import { usePageBreadcrumbs } from 'src/composables/useBreadcrumbs';
import { billDetailRoute } from 'src/modules/finance/submodules/bills_pays/utils/billRoutes';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { ppShipmentRepository } from '../repositories/ppShipmentRepository';
import { ppShipmentQueryKeys } from '../shared/queryKeys/ppShipmentQueryKeys';
import type {
  PpShipmentPnlBillAllocationItem,
  PpShipmentPnlBillRow,
  PpShipmentPnlRelatedBill,
  PpShipmentStatus,
} from '../types/ppShipment';

const route = useRoute();
const router = useRouter();
const authStore = useAuthStore();
const queryClient = useQueryClient();

const tenantId = computed(() => authStore.selectedTenant?.id ?? null);
const shipmentId = computed(() => {
  const raw = Number(route.params.shipmentId);
  return Number.isFinite(raw) && raw > 0 ? raw : null;
});

const pnlQuery = useQuery({
  queryKey: computed(() =>
    ppShipmentQueryKeys.pnlReport(tenantId.value, shipmentId.value ?? 0),
  ),
  queryFn: () => ppShipmentRepository.getShipmentPnlReport(tenantId.value!, shipmentId.value!),
  enabled: computed(() => tenantId.value != null && shipmentId.value != null),
});

const isRecalculating = ref(false);
const recalculateReport = async () => {
  if (tenantId.value == null || shipmentId.value == null || isRecalculating.value) return;
  isRecalculating.value = true;
  try {
    const fresh = await ppShipmentRepository.getShipmentPnlReport(
      tenantId.value,
      shipmentId.value,
      true,
    );
    queryClient.setQueryData(
      ppShipmentQueryKeys.pnlReport(tenantId.value, shipmentId.value),
      fresh,
    );
    showSuccessNotification('Report recalculated.');
  } catch (err) {
    showErrorNotification(
      err instanceof Error ? err.message : 'Could not recalculate report.',
    );
  } finally {
    isRecalculating.value = false;
  }
};

const report = computed(() => pnlQuery.data.value ?? null);
const pnlErrorMessage = computed(() => {
  const err = pnlQuery.error.value;
  if (err instanceof Error && err.message) return err.message;
  return 'Could not load shipment P&L data.';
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
  const r = report.value;
  return {
    code: r?.shipment_code ?? `SHP-${shipmentId.value ?? ''}`,
    name: r?.shipment_name ?? 'Shipment Report',
    status: r?.status ?? ('draft' as PpShipmentStatus),
    cargoPartner: r?.cargo_partner_name ?? '—',
    totalWeightKg: r?.actual_weight_kg ?? 0,
  };
});

usePageBreadcrumbs(() => [
  { label: 'Proxy Purchase', to: { name: 'proxy-purchase-home-page' } },
  { label: 'Reports', to: { name: 'proxy-purchase-billing-report-page' } },
  { label: shipmentHeader.value.code },
]);

const summary = computed(() => {
  const r = report.value;
  return {
    sourceCurrency: r?.source_currency ?? 'GBP',
    settlementFxRate: r?.settlement_fx_rate ?? 0,
    boxedWeightKg: r?.boxed_weight_kg ?? 0,
    billedWeightKg: r?.billed_weight_kg ?? 0,
    totalUnits: r?.total_units ?? 0,
    billedUnits: r?.billed_units ?? 0,
    unbilledUnits: r?.unbilled_units ?? 0,
    lossUnits: r?.loss_units ?? 0,
    arItemsBdt: r?.ar_items_bdt ?? 0,
    arExtrasBdt: r?.ar_extras_bdt ?? 0,
    arCargoBdt: r?.ar_cargo_bdt ?? 0,
    totalRevenueBdt: r?.total_revenue_bdt ?? 0,
    collectedBdt: r?.collected_bdt ?? 0,
    apItemsBdt: r?.ap_items_bdt ?? 0,
    apExtrasBdt: r?.ap_extras_bdt ?? 0,
    apCargoBdt: r?.ap_cargo_bdt ?? 0,
    totalCostBdt: r?.total_cost_bdt ?? 0,
    lossDamageCostBdt: r?.loss_damage_cost_bdt ?? 0,
    netProfitBdt: r?.net_profit_bdt ?? 0,
    marginPct: r?.margin_pct ?? 0,
    unbilledPotentialBdt: r?.unbilled_potential_bdt ?? 0,
  };
});

const collectedPct = computed(() => {
  const rev = summary.value.totalRevenueBdt;
  return rev > 0 ? Math.round((summary.value.collectedBdt / rev) * 100) : 0;
});

const fxBreakdown = computed(() => report.value?.fx_breakdown ?? null);

const arDueBdt = computed(() =>
  Math.max(0, summary.value.totalRevenueBdt - summary.value.collectedBdt),
);

const fullLinkedApBdt = computed(() =>
  bills.value
    .filter((r) => r.kind === 'proxy_purchase_ap' || r.kind === 'proxy_purchase_cargo')
    .reduce((acc, r) => acc + r.total_bdt, 0),
);

const partialApDeltaBdt = computed(() =>
  Math.max(0, fullLinkedApBdt.value - summary.value.totalCostBdt),
);

const itemsSharePct = computed(() => {
  const rev = summary.value.totalRevenueBdt;
  if (rev <= 0) return 0;
  return Math.round(((summary.value.apItemsBdt + summary.value.apExtrasBdt) / rev) * 100);
});
const cargoSharePct = computed(() => {
  const rev = summary.value.totalRevenueBdt;
  if (rev <= 0) return 0;
  return Math.round((summary.value.apCargoBdt / rev) * 100);
});
const profitSharePct = computed(() =>
  Math.max(0, 100 - itemsSharePct.value - cargoSharePct.value),
);

const weightDeltaLabel = computed(() => {
  const delta = shipmentHeader.value.totalWeightKg - summary.value.billedWeightKg;
  return `${delta >= 0 ? '+' : ''}${delta.toFixed(2)} kg`;
});

const fmtBdt = (val: number) => formatBdtTaka(val);

const fmtSignedBdt = (val: number) =>
  `${val >= 0 ? '+' : '-'}৳${formatAmountBdt(Math.abs(val))}`;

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
  const s0 = summary.value;
  const rev = s0.totalRevenueBdt > 0 ? s0.totalRevenueBdt : 1;
  const steps = [
    { id: 'rev', label: 'Revenue', val: s0.totalRevenueBdt, type: 'start' as const, fill: 'wf-fill-sales', text: '' },
    { id: 'items', label: 'AP Items', val: -s0.apItemsBdt, type: 'delta' as const, fill: 'wf-fill-goods', text: '' },
    { id: 'extras', label: 'Extras', val: -s0.apExtrasBdt, type: 'delta' as const, fill: 'wf-fill-goods', text: '' },
    { id: 'cargo', label: 'AP Cargo', val: -s0.apCargoBdt, type: 'delta' as const, fill: 'wf-fill-flight', text: '' },
    { id: 'loss', label: 'Loss/Dmg', val: -s0.lossDamageCostBdt, type: 'delta' as const, fill: 'wf-fill-negative', text: 'wf-text-negative' },
    { id: 'profit', label: 'Net P&L', val: s0.netProfitBdt, type: 'total' as const, fill: s0.netProfitBdt >= 0 ? 'wf-fill-profit' : 'wf-fill-negative', text: s0.netProfitBdt >= 0 ? 'wf-text-positive' : 'wf-text-negative' },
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
const billedPct = computed(() => {
  const t = summary.value.totalUnits;
  return t > 0 ? Math.round((summary.value.billedUnits / t) * 100) : 0;
});
const unbilledPct = computed(() => {
  const t = summary.value.totalUnits;
  return t > 0 ? Math.round((summary.value.unbilledUnits / t) * 100) : 0;
});
const billedDash = computed(() => {
  const t = summary.value.totalUnits;
  return t > 0 ? (summary.value.billedUnits / t) * circumference : 0;
});
const unbilledDash = computed(() => {
  const t = summary.value.totalUnits;
  return t > 0 ? (summary.value.unbilledUnits / t) * circumference : 0;
});

// Ledger Tabs & Data
const activeTab = ref<'ap_product_bills' | 'cargo_ap_bills' | 'ar_product_bills' | 'ar_cargo_bills'>(
  'ap_product_bills',
);
const ledgerSearch = ref('');
const copiedSummary = ref(false);

interface DisplayBillRow {
  id: number;
  kind: string;
  invoice_no: string;
  status: string;
  counterparty: string;
  store_host: string | null;
  currency_code: string;
  weight_display: string;
  amount_display: string;
  rate_display: string;
  bdt_display: string;
  allocated_source_display: string;
  allocated_bdt_display: string;
  outside_source_display: string;
  outside_bdt_display: string;
  is_partial_shipment: boolean;
  in_shipment_items: PpShipmentPnlBillAllocationItem[];
  outside_shipment_items: PpShipmentPnlBillAllocationItem[];
  paid_due: string;
  payment_badge_status: string;
  related_bills: PpShipmentPnlRelatedBill[];
  total_bdt: number;
  allocated_bdt: number;
  paid_bdt: number;
  due_bdt: number;
  is_paid: boolean;
}

const billStatusLabel = (raw: string): string => {
  const s = (raw || '').trim().toLowerCase();
  if (!s) return '—';
  return s.charAt(0).toUpperCase() + s.slice(1).replace(/_/g, ' ');
};

const formatBillRow = (b: PpShipmentPnlBillRow): DisplayBillRow => {
  const isArCargo = b.kind === 'proxy_purchase_ar_cargo';
  const weightKg = b.weight_kg != null && Number.isFinite(Number(b.weight_kg)) ? Number(b.weight_kg) : null;
  const cargoRate =
    b.cargo_rate_per_kg != null && Number.isFinite(Number(b.cargo_rate_per_kg))
      ? Number(b.cargo_rate_per_kg)
      : null;
  const txnCcy = (b.txn_currency_code || '').trim().toUpperCase();
  const weightDisplay = weightKg != null ? `${weightKg.toFixed(2)} kg` : '—';

  const amtFmt =
    b.currency_code === 'BDT'
      ? fmtBdt(b.total_amount)
      : `${b.currency_code} ${b.total_amount.toFixed(2)}`;
  const rate = b.fx_rate ?? null;

  let rateDisplay = '—';
  if (isArCargo && cargoRate != null) {
    rateDisplay = txnCcy ? `${txnCcy} ${cargoRate.toFixed(2)}/kg` : `${cargoRate.toFixed(2)}/kg`;
  } else if (b.currency_code !== 'BDT' && rate != null && rate > 0) {
    rateDisplay = rate.toFixed(2);
  }
  const paidPct = b.total_amount > 0 ? Math.round((b.paid_amount / b.total_amount) * 100) : 0;
  let paidDue = `${paidPct}% paid`;
  let paymentBadgeStatus = 'partial';
  if (b.status === 'voided' || b.status === 'cancelled') {
    paidDue = billStatusLabel(b.status);
    paymentBadgeStatus = b.status;
  } else if (b.due_amount <= 0.01 && b.total_amount > 0) {
    paidDue = 'Paid 100%';
    paymentBadgeStatus = 'paid';
  } else if (b.paid_amount <= 0) {
    paidDue = 'Unpaid';
    paymentBadgeStatus = 'unpaid';
  } else {
    const dueStr =
      b.currency_code === 'BDT' ? fmtBdt(b.due_amount) : `${b.currency_code} ${b.due_amount.toFixed(2)}`;
    paidDue = `Due ${dueStr}`;
    paymentBadgeStatus = 'partial';
  }
  const paidRatio =
    b.total_amount > 0 ? Math.min(1, Math.max(0, b.paid_amount / b.total_amount)) : 0;
  const paidBdt = b.bdt_amount * paidRatio;
  const dueBdt = Math.max(0, b.bdt_amount - paidBdt);
  const isPaid =
    b.status !== 'voided' && b.status !== 'cancelled' && b.due_amount <= 0.01 && b.total_amount > 0;

  const allocatedSource = b.allocated_source_amount ?? b.total_amount;
  const allocatedBdt = b.allocated_bdt_amount ?? b.bdt_amount;
  const outsideSource = Math.max(0, b.total_amount - allocatedSource);
  const outsideBdt = Math.max(0, b.bdt_amount - allocatedBdt);
  const allocatedSourceDisplay =
    b.currency_code === 'BDT'
      ? fmtBdt(allocatedSource)
      : `${b.currency_code} ${allocatedSource.toFixed(2)}`;
  const outsideSourceDisplay =
    b.currency_code === 'BDT'
      ? fmtBdt(outsideSource)
      : `${b.currency_code} ${outsideSource.toFixed(2)}`;

  return {
    id: b.id,
    kind: b.kind,
    invoice_no: b.invoice_no,
    status: b.status,
    counterparty: b.counterparty,
    store_host: b.store_host ?? null,
    currency_code: b.currency_code,
    weight_display: weightDisplay,
    amount_display: amtFmt,
    rate_display: rateDisplay,
    bdt_display: fmtBdt(b.bdt_amount),
    allocated_source_display: allocatedSourceDisplay,
    allocated_bdt_display: fmtBdt(allocatedBdt),
    outside_source_display: outsideSourceDisplay,
    outside_bdt_display: fmtBdt(outsideBdt),
    is_partial_shipment: Boolean(b.is_partial_shipment),
    in_shipment_items: (b.allocation_items ?? []).filter((it) => it.in_shipment),
    outside_shipment_items: (b.allocation_items ?? []).filter((it) => !it.in_shipment),
    paid_due: paidDue,
    payment_badge_status: paymentBadgeStatus,
    related_bills: b.related_bills ?? [],
    total_bdt: b.bdt_amount,
    allocated_bdt: allocatedBdt,
    paid_bdt: paidBdt,
    due_bdt: dueBdt,
    is_paid: isPaid,
  };
};

const bills = computed<DisplayBillRow[]>(() => (report.value?.bills_json ?? []).map(formatBillRow));
const storeExtrasRows = computed(() => report.value?.store_extras_json ?? []);

const filterBillRows = (list: DisplayBillRow[], q: string): DisplayBillRow[] => {
  if (!q) return list;
  return list.filter(
    (r) =>
      r.invoice_no.toLowerCase().includes(q) ||
      r.counterparty.toLowerCase().includes(q) ||
      r.kind.toLowerCase().includes(q) ||
      r.status.toLowerCase().includes(q),
  );
};

const filteredApProductBills = computed(() =>
  filterBillRows(
    bills.value.filter((r) => r.kind === 'proxy_purchase_ap'),
    ledgerSearch.value.trim().toLowerCase(),
  ),
);

const filteredCargoApBills = computed(() =>
  filterBillRows(
    bills.value.filter((r) => r.kind === 'proxy_purchase_cargo'),
    ledgerSearch.value.trim().toLowerCase(),
  ),
);

const filteredArProductBills = computed(() =>
  filterBillRows(
    bills.value.filter((r) => r.kind === 'proxy_purchase_ar'),
    ledgerSearch.value.trim().toLowerCase(),
  ),
);

const filteredArCargoBills = computed(() =>
  filterBillRows(
    bills.value.filter((r) => r.kind === 'proxy_purchase_ar_cargo'),
    ledgerSearch.value.trim().toLowerCase(),
  ),
);

const displayedBills = computed(() => {
  if (activeTab.value === 'cargo_ap_bills') return filteredCargoApBills.value;
  if (activeTab.value === 'ar_product_bills') return filteredArProductBills.value;
  if (activeTab.value === 'ar_cargo_bills') return filteredArCargoBills.value;
  return filteredApProductBills.value;
});

const activeTabSummary = computed(() => {
  const rows = displayedBills.value;
  return rows.reduce(
    (acc, r) => {
      acc.totalCount += 1;
      if (r.is_paid) acc.paidCount += 1;
      acc.totalBdt += r.total_bdt;
      acc.allocatedBdt += r.allocated_bdt;
      acc.paidBdt += r.paid_bdt;
      acc.dueBdt += r.due_bdt;
      if (r.is_partial_shipment) acc.hasPartial = true;
      return acc;
    },
    { totalCount: 0, paidCount: 0, totalBdt: 0, allocatedBdt: 0, paidBdt: 0, dueBdt: 0, hasPartial: false },
  );
});

const openBill = (billId: number) => {
  const slug =
    typeof route.params.tenantSlug === 'string' ? route.params.tenantSlug : undefined;
  const resolved = router.resolve(billDetailRoute(billId, slug));
  window.open(resolved.href, '_blank', 'noopener,noreferrer');
};

const openOrderLine = (orderLineId: number | null) => {
  if (orderLineId == null || orderLineId <= 0) return;
  const resolved = router.resolve({
    name: 'proxy-purchase-home-page',
    query: { tab: 'lines', line: String(orderLineId) },
  });
  window.open(resolved.href, '_blank', 'noopener,noreferrer');
};

const ledgerTabs = computed(() => [
  { name: 'ap_product_bills', label: `AP Bills Product (${filteredApProductBills.value.length})` },
  { name: 'cargo_ap_bills', label: `Cargo AP Bills (${filteredCargoApBills.value.length})` },
  { name: 'ar_product_bills', label: `Customer AR Product (${filteredArProductBills.value.length})` },
  { name: 'ar_cargo_bills', label: `Customer AR Cargo (${filteredArCargoBills.value.length})` },
]);

async function copySummary() {
  const s0 = summary.value;
  const text = [
    `${shipmentHeader.value.name} (${shipmentHeader.value.code})`,
    `Revenue: ${fmtBdt(s0.totalRevenueBdt)} · Cost: ${fmtBdt(s0.totalCostBdt + s0.lossDamageCostBdt)}`,
    `Net Profit: ${fmtSignedBdt(s0.netProfitBdt)} (${s0.marginPct.toFixed(1)}%)`,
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
  const headers = ['Bill Kind', 'Invoice #', 'Status', 'Counterparty', 'Source', 'Rate', 'BDT', 'Payment'];
  const lines = displayedBills.value.map((r) => [
    r.kind,
    r.invoice_no,
    r.status,
    r.counterparty,
    r.amount_display,
    r.rate_display,
    r.bdt_display,
    r.paid_due,
  ]);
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
.bill-row-clickable { cursor: pointer; }
.bill-row-clickable:hover { background: rgba(128, 128, 128, 0.08); }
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
