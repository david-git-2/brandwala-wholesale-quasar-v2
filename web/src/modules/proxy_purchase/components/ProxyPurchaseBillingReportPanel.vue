<template>
  <div class="column no-wrap full-width full-height report-panel">
    <!-- Header bar -->
    <div class="row items-center justify-between q-gutter-sm wrap flex-shrink-0">
      <div class="row items-center q-gutter-sm wrap">
        <div class="text-subtitle1 text-weight-semibold">Billing &amp; Profit Report</div>
        <span class="text-caption text-grey-7">
          Last updated:
          <strong class="text-weight-medium">{{ formattedRefreshedAt }}</strong>
        </span>
        <q-badge
          v-if="meta?.is_stale"
          color="warning"
          text-color="dark"
          label="New changes — click Refresh"
        />
      </div>
      <TfBtn
        variant="primary"
        icon="ph ph-arrows-clockwise"
        label="Refresh Report"
        :loading="refreshMutation.isPending.value"
        :disable="tenantId == null"
        @click="onRefresh"
      />
    </div>

    <TfSkeletonRows v-if="reportQuery.isPending.value" :rows="6" :cols="1" />

    <TfEmptyState
      v-else-if="reportQuery.isError.value"
      title="Could not load billing report"
      :message="reportQuery.error.value?.message ?? 'Try again later.'"
      icon="ph ph-warning-circle"
    />

    <template v-else>
      <!-- Top KPI Strip -->
      <div class="kpi-strip flex-shrink-0">
        <q-card flat bordered class="kpi-card">
          <q-card-section class="q-py-xs q-px-sm">
            <div class="text-caption text-grey-7">Paid to Stores (AP)</div>
            <div v-if="!kpis.paid_to_stores_by_currency.length" class="text-subtitle1 text-weight-bold q-mt-xs">
              0.00
            </div>
            <div v-else class="column q-gutter-y-xs q-mt-xs">
              <div
                v-for="ccy in kpis.paid_to_stores_by_currency"
                :key="ccy.currency_code"
              >
                <div class="text-subtitle2 text-weight-bold text-positive">
                  Paid {{ ccy.currency_code }} {{ fmt(ccy.paid_amount) }}
                </div>
                <div class="text-caption text-grey-7">
                  <span :class="ccy.due_amount > 0 ? 'text-negative text-weight-medium' : ''">
                    Due {{ fmt(ccy.due_amount) }}
                  </span>
                  · Total {{ fmt(ccy.total_amount) }} ({{ ccy.bill_count }})
                </div>
              </div>
            </div>
          </q-card-section>
        </q-card>

        <q-card flat bordered class="kpi-card">
          <q-card-section class="q-py-xs q-px-sm">
            <div class="text-caption text-grey-7">Billed to Customers</div>
            <div class="text-subtitle1 text-weight-bold q-mt-xs">
              BDT {{ fmt(kpis.total_billed_bdt, 0) }}
            </div>
            <div class="text-caption text-grey-7 q-mt-xs">
              Items {{ fmt(kpis.items_billed_bdt, 0) }} · Store {{ fmt(kpis.store_charges_billed_bdt, 0) }} · Cargo {{ fmt(kpis.cargo_billed_bdt, 0) }}
            </div>
          </q-card-section>
        </q-card>

        <q-card flat bordered class="kpi-card">
          <q-card-section class="q-py-xs q-px-sm">
            <div class="text-caption text-grey-7">Store Extras Net</div>
            <div v-if="!kpis.paid_to_stores_by_currency.length" class="text-subtitle1 text-weight-bold q-mt-xs">
              0.00
            </div>
            <div v-else class="column q-gutter-y-xs q-mt-xs">
              <div
                v-for="ccy in kpis.paid_to_stores_by_currency"
                :key="`net-${ccy.currency_code}`"
                class="text-subtitle2 text-weight-bold"
                :class="ccy.net_extras_profit >= 0 ? 'text-positive' : 'text-negative'"
              >
                {{ ccy.currency_code }} {{ ccy.net_extras_profit >= 0 ? '+' : '' }}{{ fmt(ccy.net_extras_profit) }}
              </div>
            </div>
            <div v-if="kpis.total_unbilled_store_charges > 0" class="text-caption text-warning-9 q-mt-xs">
              Unbilled extras: {{ fmt(kpis.total_unbilled_store_charges) }}
            </div>
          </q-card-section>
        </q-card>

        <q-card flat bordered class="kpi-card">
          <q-card-section class="q-py-xs q-px-sm">
            <div class="text-caption text-grey-7">Total Due (AR)</div>
            <div class="text-subtitle1 text-weight-bold q-mt-xs" :class="kpis.total_due_bdt > 0 ? 'text-negative' : 'text-positive'">
              BDT {{ fmt(kpis.total_due_bdt, 0) }}
            </div>
            <div class="text-caption text-grey-7 q-mt-xs">
              Paid: BDT {{ fmt(kpis.total_paid_bdt, 0) }}
            </div>
          </q-card-section>
        </q-card>
      </div>

      <!-- Empty snapshot hint -->
      <TfEmptyState
        v-if="!meta?.refreshed_at"
        title="Snapshot not generated yet"
        message="Click Refresh Report to compute the billing and profit snapshot."
        icon="ph ph-chart-bar"
      />

      <template v-else>
        <!-- Search & Filter Bar -->
        <div class="row items-center justify-between q-gutter-sm wrap flex-shrink-0">
          <q-input
            v-model="search"
            dense
            outlined
            clearable
            placeholder="Search customer, store, supplier, product, cargo, or invoice..."
            style="min-width: 240px"
          >
            <template #prepend>
              <q-icon name="ph ph-magnifying-glass" />
            </template>
          </q-input>

          <div class="row items-center q-gutter-sm wrap">
            <TfDrawerSectionTabs
              v-if="activeTab === 'by_customer'"
              v-model="customerStatusFilter"
              :tabs="customerStatusFilterTabs"
              aria-label="Customer payment status filter"
            />
            <TfDrawerSectionTabs
              v-else
              v-model="apStatusFilter"
              :tabs="apStatusFilterTabs"
              aria-label="AP bill status filter"
            />

            <TfDrawerSectionTabs
              v-if="activeTab === 'by_customer' || activeTab === 'by_ap_bill'"
              v-model="extrasFilter"
              :tabs="extrasFilterTabs"
              aria-label="Unbilled extras filter"
            />
          </div>
        </div>

        <!-- Tabs: By Customer | By AP Store Bill | AP Bills Product | Cargo AP Bills -->
        <q-tabs
          v-model="activeTab"
          dense
          align="left"
          active-color="primary"
          indicator-color="primary"
          class="text-grey-7 flex-shrink-0"
        >
          <q-tab name="by_customer" :label="`By Customer (${filteredCustomers.length})`" />
          <q-tab name="by_ap_bill" :label="`By AP Store Bill (${filteredApBills.length})`" />
          <q-tab name="by_ap_product" :label="`AP Bills Product (${filteredApProducts.length})`" />
          <q-tab name="by_cargo_ap_bill" :label="`Cargo AP Bills (${filteredCargoApBills.length})`" />
        </q-tabs>

        <q-tab-panels v-model="activeTab" animated class="col bg-transparent report-tab-panels">
          <!-- By Customer -->
          <q-tab-panel name="by_customer" class="q-pa-none column no-wrap full-height">
            <q-table
              flat
              bordered
              row-key="pp_customer_group_id"
              class="col report-table"
              :rows="filteredCustomers"
              :columns="customerColumns"
              :pagination="{ rowsPerPage: 25 }"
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
                      :aria-label="props.expand ? 'Collapse row' : 'Expand row'"
                      @click="props.expand = !props.expand"
                    />
                  </q-td>
                  <q-td key="customer_name" :props="props">
                    <span class="text-weight-medium">{{ props.row.customer_name }}</span>
                    <q-badge
                      v-if="props.row.unbilled_store_charges_remaining > 0"
                      color="warning"
                      text-color="dark"
                      class="q-ml-xs"
                      :label="`Unbilled ${fmt(props.row.unbilled_store_charges_remaining)}`"
                    />
                  </q-td>
                  <q-td key="status" :props="props">
                    <TfStatusBadge
                      :status="customerPayStatus(props.row)"
                      :label="customerPayStatusLabel(props.row)"
                    />
                  </q-td>
                  <q-td key="items_count" :props="props">{{ props.row.items_count }}</q-td>
                  <q-td key="items_source_cost" :props="props">{{ fmt(props.row.items_source_cost) }}</q-td>
                  <q-td key="items_billed_bdt" :props="props">{{ fmt(props.row.items_billed_bdt, 0) }}</q-td>
                  <q-td key="store_charges_billed_bdt" :props="props">{{ fmt(props.row.store_charges_billed_bdt, 0) }}</q-td>
                  <q-td key="cargo_billed_bdt" :props="props">{{ fmt(props.row.cargo_billed_bdt, 0) }}</q-td>
                  <q-td key="total_billed_bdt" :props="props" class="text-weight-medium">
                    {{ fmt(props.row.total_billed_bdt, 0) }}
                  </q-td>
                  <q-td key="paid_bdt" :props="props">{{ fmt(props.row.paid_bdt, 0) }}</q-td>
                  <q-td key="due_bdt" :props="props" :class="props.row.due_bdt > 0 ? 'text-negative text-weight-medium' : ''">
                    {{ fmt(props.row.due_bdt, 0) }}
                  </q-td>
                </q-tr>

                <q-tr v-show="props.expand" :props="props">
                  <q-td colspan="100%" class="q-pa-sm bg-grey-1">
                    <div class="text-caption text-weight-medium q-mb-xs">
                      Customer AR Bills
                    </div>
                    <div v-if="!props.row.bills_json.length" class="text-caption text-grey-7 q-mb-sm">
                      No issued AR bills for this customer yet.
                    </div>
                    <q-markup-table v-else dense flat bordered class="q-mb-sm">
                      <thead>
                        <tr>
                          <th class="text-left">Invoice</th>
                          <th class="text-left">Date</th>
                          <th class="text-left">Type</th>
                          <th class="text-left">Status</th>
                          <th class="text-right">Total</th>
                          <th class="text-right">Paid</th>
                          <th class="text-right">Due</th>
                        </tr>
                      </thead>
                      <tbody>
                        <tr v-for="b in props.row.bills_json" :key="b.bill_id">
                          <td>{{ b.invoice_no || `Bill #${b.bill_id}` }}</td>
                          <td>{{ fmtDate(b.invoice_date) }}</td>
                          <td>{{ b.kind === 'proxy_purchase_ar_cargo' ? 'Cargo' : 'Items / Store' }}</td>
                          <td><TfStatusBadge :status="b.status" :label="b.status" /></td>
                          <td class="text-right">{{ b.currency_code }} {{ fmt(b.total_amount, 0) }}</td>
                          <td class="text-right text-positive">{{ b.currency_code }} {{ fmt(b.paid_amount, 0) }}</td>
                          <td class="text-right" :class="b.due_amount > 0 ? 'text-negative text-weight-medium' : ''">
                            {{ b.currency_code }} {{ fmt(b.due_amount, 0) }}
                          </td>
                        </tr>
                      </tbody>
                    </q-markup-table>

                    <div class="text-caption text-weight-medium q-mb-xs">
                      AP Store Bills Breakdown
                    </div>
                    <div v-if="!props.row.ap_breakdown_json.length" class="text-caption text-grey-7">
                      No AP bills linked to this customer yet.
                    </div>
                    <q-markup-table v-else dense flat bordered>
                      <thead>
                        <tr>
                          <th class="text-left">AP Bill</th>
                          <th class="text-left">Store</th>
                          <th class="text-right">Items</th>
                          <th class="text-right">Source Cost</th>
                          <th class="text-right">Expected Extras</th>
                          <th class="text-right">Billed Extras</th>
                          <th class="text-right">Remaining</th>
                        </tr>
                      </thead>
                      <tbody>
                        <tr v-for="ap in props.row.ap_breakdown_json" :key="ap.ap_bill_id">
                          <td>{{ ap.invoice_no || `Bill #${ap.ap_bill_id}` }}</td>
                          <td>{{ ap.store_host || '—' }}</td>
                          <td class="text-right">{{ ap.items_count }}</td>
                          <td class="text-right">{{ ap.currency_code }} {{ fmt(ap.items_source_cost) }}</td>
                          <td class="text-right">{{ ap.currency_code }} {{ fmt(ap.expected_extras_share) }}</td>
                          <td class="text-right">{{ ap.currency_code }} {{ fmt(ap.billed_extras) }}</td>
                          <td class="text-right" :class="ap.remaining_extras > 0 ? 'text-warning-9 text-weight-medium' : ''">
                            {{ ap.currency_code }} {{ fmt(ap.remaining_extras) }}
                          </td>
                        </tr>
                      </tbody>
                    </q-markup-table>
                  </q-td>
                </q-tr>
              </template>
            </q-table>
          </q-tab-panel>

          <!-- By AP Store Bill -->
          <q-tab-panel name="by_ap_bill" class="q-pa-none column no-wrap full-height">
            <q-table
              flat
              bordered
              row-key="ap_bill_id"
              class="col report-table"
              :rows="filteredApBills"
              :columns="apBillColumns"
              :pagination="{ rowsPerPage: 25 }"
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
                      :aria-label="props.expand ? 'Collapse row' : 'Expand row'"
                      @click="props.expand = !props.expand"
                    />
                  </q-td>
                  <q-td key="invoice_no" :props="props">
                    <span class="text-weight-medium">{{ props.row.invoice_no || `Bill #${props.row.ap_bill_id}` }}</span>
                  </q-td>
                  <q-td key="invoice_date" :props="props">{{ fmtDate(props.row.invoice_date) }}</q-td>
                  <q-td key="status" :props="props">
                    <TfStatusBadge :status="props.row.status" :label="props.row.status" />
                  </q-td>
                  <q-td key="store_host" :props="props">{{ props.row.store_host || '—' }}</q-td>
                  <q-td key="supplier_name" :props="props">{{ props.row.supplier_name || '—' }}</q-td>
                  <q-td key="items_paid" :props="props">{{ props.row.currency_code }} {{ fmt(props.row.items_paid) }}</q-td>
                  <q-td key="total_extras_paid" :props="props">{{ props.row.currency_code }} {{ fmt(props.row.total_extras_paid) }}</q-td>
                  <q-td key="total_amount" :props="props">{{ props.row.currency_code }} {{ fmt(props.row.total_amount) }}</q-td>
                  <q-td key="paid_amount" :props="props" class="text-positive">
                    {{ props.row.currency_code }} {{ fmt(props.row.paid_amount) }}
                  </q-td>
                  <q-td
                    key="due_amount"
                    :props="props"
                    :class="props.row.due_amount > 0 ? 'text-negative text-weight-medium' : ''"
                  >
                    {{ props.row.currency_code }} {{ fmt(props.row.due_amount) }}
                  </q-td>
                  <q-td key="total_extras_collected_ar" :props="props">{{ props.row.currency_code }} {{ fmt(props.row.total_extras_collected_ar) }}</q-td>
                  <q-td
                    key="net_extras_profit"
                    :props="props"
                    :class="props.row.net_extras_profit >= 0 ? 'text-positive text-weight-medium' : 'text-negative text-weight-medium'"
                  >
                    {{ props.row.currency_code }} {{ props.row.net_extras_profit >= 0 ? '+' : '' }}{{ fmt(props.row.net_extras_profit) }}
                  </q-td>
                </q-tr>

                <q-tr v-show="props.expand" :props="props">
                  <q-td colspan="100%" class="q-pa-sm bg-grey-1">
                    <div class="text-caption text-weight-medium q-mb-xs">
                      Customer Extras Recovery Status (Ship: {{ fmt(props.row.shipping_paid) }}, Tax: {{ fmt(props.row.tax_paid) }}, Other: {{ fmt(props.row.other_paid) }})
                    </div>
                    <div v-if="!props.row.customer_status_json.length" class="text-caption text-grey-7">
                      No customer order lines linked to this AP bill.
                    </div>
                    <q-markup-table v-else dense flat bordered>
                      <thead>
                        <tr>
                          <th class="text-left">Customer</th>
                          <th class="text-right">Items</th>
                          <th class="text-right">Source Cost</th>
                          <th class="text-right">Expected Extras</th>
                          <th class="text-right">Billed Ship</th>
                          <th class="text-right">Billed Tax</th>
                          <th class="text-right">Billed Other</th>
                          <th class="text-right">Remaining</th>
                        </tr>
                      </thead>
                      <tbody>
                        <tr v-for="cs in props.row.customer_status_json" :key="cs.pp_customer_group_id">
                          <td>{{ cs.customer_name }}</td>
                          <td class="text-right">{{ cs.items_count }}</td>
                          <td class="text-right">{{ props.row.currency_code }} {{ fmt(cs.items_source_cost) }}</td>
                          <td class="text-right">{{ props.row.currency_code }} {{ fmt(cs.expected_extras_share) }}</td>
                          <td class="text-right">{{ props.row.currency_code }} {{ fmt(cs.billed_shipping) }}</td>
                          <td class="text-right">{{ props.row.currency_code }} {{ fmt(cs.billed_tax) }}</td>
                          <td class="text-right">{{ props.row.currency_code }} {{ fmt(cs.billed_other) }}</td>
                          <td class="text-right" :class="cs.remaining_extras > 0 ? 'text-warning-9 text-weight-medium' : ''">
                            {{ props.row.currency_code }} {{ fmt(cs.remaining_extras) }}
                          </td>
                        </tr>
                      </tbody>
                    </q-markup-table>
                  </q-td>
                </q-tr>
              </template>
            </q-table>
          </q-tab-panel>

          <!-- AP Bills Product -->
          <q-tab-panel name="by_ap_product" class="q-pa-none column no-wrap full-height">
            <q-table
              flat
              bordered
              row-key="row_key"
              class="col report-table"
              :rows="filteredApProducts"
              :columns="apProductColumns"
              :pagination="{ rowsPerPage: 25 }"
            >
              <template #body-cell-invoice_no="props">
                <q-td :props="props">
                  <span class="text-weight-medium">{{ props.row.invoice_no || `Bill #${props.row.ap_bill_id}` }}</span>
                </q-td>
              </template>
              <template #body-cell-invoice_date="props">
                <q-td :props="props">{{ fmtDate(props.row.invoice_date) }}</q-td>
              </template>
              <template #body-cell-status="props">
                <q-td :props="props">
                  <TfStatusBadge :status="props.row.status" :label="props.row.status" />
                </q-td>
              </template>
              <template #body-cell-store_host="props">
                <q-td :props="props">{{ props.row.store_host || '—' }}</q-td>
              </template>
              <template #body-cell-supplier_name="props">
                <q-td :props="props">{{ props.row.supplier_name || '—' }}</q-td>
              </template>
              <template #body-cell-unit_price="props">
                <q-td :props="props">{{ props.row.currency_code }} {{ fmt(props.row.unit_price) }}</q-td>
              </template>
              <template #body-cell-line_total="props">
                <q-td :props="props" class="text-weight-medium">
                  {{ props.row.currency_code }} {{ fmt(props.row.line_total) }}
                </q-td>
              </template>
            </q-table>
          </q-tab-panel>

          <!-- Cargo AP Bills -->
          <q-tab-panel name="by_cargo_ap_bill" class="q-pa-none column no-wrap full-height">
            <q-table
              flat
              bordered
              row-key="ap_bill_id"
              class="col report-table"
              :rows="filteredCargoApBills"
              :columns="cargoApBillColumns"
              :pagination="{ rowsPerPage: 25 }"
            >
              <template #body-cell-invoice_no="props">
                <q-td :props="props">
                  <span class="text-weight-medium">{{ props.row.invoice_no || `Bill #${props.row.ap_bill_id}` }}</span>
                </q-td>
              </template>
              <template #body-cell-cargo_invoice_no="props">
                <q-td :props="props">{{ props.row.cargo_invoice_no || '—' }}</q-td>
              </template>
              <template #body-cell-invoice_date="props">
                <q-td :props="props">{{ fmtDate(props.row.invoice_date) }}</q-td>
              </template>
              <template #body-cell-status="props">
                <q-td :props="props">
                  <TfStatusBadge :status="props.row.status" :label="props.row.status" />
                </q-td>
              </template>
              <template #body-cell-cargo_partner_name="props">
                <q-td :props="props">{{ props.row.cargo_partner_name || '—' }}</q-td>
              </template>
              <template #body-cell-shipment_code="props">
                <q-td :props="props">{{ props.row.shipment_code || '—' }}</q-td>
              </template>
              <template #body-cell-total_weight_kg="props">
                <q-td :props="props">
                  {{ props.row.total_weight_kg != null ? fmt(props.row.total_weight_kg) : '—' }}
                </q-td>
              </template>
              <template #body-cell-total_amount="props">
                <q-td :props="props">{{ props.row.currency_code }} {{ fmt(props.row.total_amount) }}</q-td>
              </template>
              <template #body-cell-paid_amount="props">
                <q-td :props="props" class="text-positive">
                  {{ props.row.currency_code }} {{ fmt(props.row.paid_amount) }}
                </q-td>
              </template>
              <template #body-cell-due_amount="props">
                <q-td
                  :props="props"
                  :class="props.row.due_amount > 0 ? 'text-negative text-weight-medium' : ''"
                >
                  {{ props.row.currency_code }} {{ fmt(props.row.due_amount) }}
                </q-td>
              </template>
            </q-table>
          </q-tab-panel>
        </q-tab-panels>
      </template>
    </template>
  </div>
</template>

<script setup lang="ts">
import { computed, ref } from 'vue';
import { useMutation, useQuery, useQueryClient } from '@tanstack/vue-query';
import { date, Notify, type QTableColumn } from 'quasar';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfDrawerSectionTabs from 'src/components/ui/TfDrawerSectionTabs.vue';
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';
import TfSkeletonRows from 'src/components/ui/TfSkeletonRows.vue';
import TfStatusBadge from 'src/components/ui/TfStatusBadge.vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import {
  ppBillsRepository,
  type PpBillingReportCargoApBillRow,
  type PpBillingReportCustomerRow,
} from '../repositories/ppBillsRepository';
import { ppPurchaseQueryKeys } from '../shared/queryKeys/ppPurchaseQueryKeys';

type ReportTab = 'by_customer' | 'by_ap_bill' | 'by_ap_product' | 'by_cargo_ap_bill';
type ExtrasFilter = 'all' | 'unbilled';
type CustomerStatusFilter = 'all' | 'due' | 'paid';
type ApStatusFilter = 'all' | 'unpaid' | 'paid' | 'draft';

interface ApProductReportRow {
  row_key: string;
  ap_bill_id: number;
  line_id: number;
  invoice_no: string | null;
  invoice_date: string | null;
  status: string;
  store_host: string | null;
  supplier_name: string | null;
  currency_code: string;
  description: string;
  qty: number;
  unit_price: number;
  line_total: number;
}

const AP_FEE_LINE_KINDS = new Set([
  'store_shipping_fee',
  'store_tax_fee',
  'store_other_fee',
]);

const extrasFilterTabs = [
  { name: 'all', label: 'All' },
  { name: 'unbilled', label: 'Has Unbilled Extras' },
] as const satisfies readonly { name: ExtrasFilter; label: string }[];

const customerStatusFilterTabs = [
  { name: 'all', label: 'All' },
  { name: 'due', label: 'Has Due' },
  { name: 'paid', label: 'Paid' },
] as const satisfies readonly { name: CustomerStatusFilter; label: string }[];

const apStatusFilterTabs = [
  { name: 'all', label: 'All' },
  { name: 'unpaid', label: 'Issued / Partial' },
  { name: 'paid', label: 'Paid' },
  { name: 'draft', label: 'Draft' },
] as const satisfies readonly { name: ApStatusFilter; label: string }[];

const authStore = useAuthStore();
const queryClient = useQueryClient();

const tenantId = computed(() => {
  const tenant = authStore.selectedTenant;
  if (!tenant?.id) return null;
  return tenant.parent_id ?? tenant.id;
});

const search = ref('');
const extrasFilter = ref<ExtrasFilter>('all');
const customerStatusFilter = ref<CustomerStatusFilter>('all');
const apStatusFilter = ref<ApStatusFilter>('all');
const activeTab = ref<ReportTab>('by_customer');

const reportQuery = useQuery({
  queryKey: computed(() => ppPurchaseQueryKeys.billingReport(tenantId.value)),
  queryFn: async () => {
    const id = tenantId.value;
    if (id == null) throw new Error('No tenant selected');
    return ppBillsRepository.getBillingReconciliationReport(id);
  },
  enabled: computed(() => tenantId.value != null),
});

const refreshMutation = useMutation({
  mutationFn: async () => {
    const id = tenantId.value;
    if (id == null) throw new Error('No tenant selected');
    return ppBillsRepository.refreshBillingSnapshots(id);
  },
  onSuccess: async () => {
    await queryClient.invalidateQueries({
      queryKey: ppPurchaseQueryKeys.billingReport(tenantId.value),
    });
    Notify.create({
      type: 'positive',
      message: 'Billing & profit report snapshot refreshed.',
    });
  },
  onError: (err) => {
    Notify.create({
      type: 'negative',
      message: err instanceof Error ? err.message : 'Failed to refresh report snapshot',
    });
  },
});

const onRefresh = () => {
  refreshMutation.mutate();
};

const meta = computed(() => reportQuery.data.value?.meta);
const kpis = computed(() => reportQuery.data.value?.kpis ?? {
  paid_to_stores_by_currency: [],
  items_billed_bdt: 0,
  store_charges_billed_bdt: 0,
  cargo_billed_bdt: 0,
  total_billed_bdt: 0,
  total_paid_bdt: 0,
  total_due_bdt: 0,
  total_unbilled_store_charges: 0,
  ap_bill_count: 0,
  customer_count: 0,
});

const formattedRefreshedAt = computed(() => {
  const iso = meta.value?.refreshed_at;
  if (!iso) return 'Not generated yet';
  const d = new Date(iso);
  return Number.isNaN(d.getTime()) ? iso : date.formatDate(d, 'YYYY-MM-DD HH:mm');
});

const fmtDate = (iso: string | null | undefined) => {
  if (!iso) return '—';
  const formatted = date.formatDate(iso, 'YYYY-MM-DD');
  return formatted || iso;
};

const fmt = (val: number | null | undefined, decimals = 2) =>
  Number(val ?? 0).toLocaleString(undefined, {
    minimumFractionDigits: decimals,
    maximumFractionDigits: decimals,
  });

const customerPayStatus = (row: PpBillingReportCustomerRow): string => {
  if (row.total_billed_bdt <= 0) return 'draft';
  if (row.due_bdt <= 0) return 'paid';
  if (row.paid_bdt > 0) return 'partial';
  return 'issued';
};

const customerPayStatusLabel = (row: PpBillingReportCustomerRow): string => {
  if (row.total_billed_bdt <= 0) return 'unbilled';
  if (row.due_bdt <= 0) return 'paid';
  if (row.paid_bdt > 0) return 'partial';
  return 'issued';
};

const filteredCustomers = computed(() => {
  const rows = reportQuery.data.value?.by_customer ?? [];
  const q = search.value.trim().toLowerCase();
  return rows.filter((r) => {
    if (customerStatusFilter.value === 'due' && r.due_bdt <= 0) return false;
    if (customerStatusFilter.value === 'paid' && !(r.total_billed_bdt > 0 && r.due_bdt <= 0)) {
      return false;
    }
    if (extrasFilter.value === 'unbilled' && r.unbilled_store_charges_remaining <= 0) {
      return false;
    }
    if (!q) return true;
    if (r.customer_name.toLowerCase().includes(q)) return true;
    return (
      r.bills_json.some((b) => (b.invoice_no ?? '').toLowerCase().includes(q)) ||
      r.ap_breakdown_json.some(
        (ap) =>
          (ap.store_host ?? '').toLowerCase().includes(q) ||
          (ap.invoice_no ?? '').toLowerCase().includes(q),
      )
    );
  });
});

const matchesApStatus = (status: string, filter: ApStatusFilter): boolean => {
  if (filter === 'unpaid') return status === 'issued' || status === 'partial';
  if (filter === 'paid') return status === 'paid' || status === 'written_off';
  if (filter === 'draft') return status === 'draft';
  return true;
};

const filteredApBills = computed(() => {
  const rows = reportQuery.data.value?.by_ap_bill ?? [];
  const q = search.value.trim().toLowerCase();
  return rows.filter((r) => {
    if (!matchesApStatus(r.status, apStatusFilter.value)) {
      return false;
    }
    if (
      extrasFilter.value === 'unbilled' &&
      !r.customer_status_json.some((cs) => cs.remaining_extras > 0)
    ) {
      return false;
    }
    if (!q) return true;
    return (
      (r.invoice_no ?? '').toLowerCase().includes(q) ||
      (r.store_host ?? '').toLowerCase().includes(q) ||
      (r.supplier_name ?? '').toLowerCase().includes(q) ||
      r.status.toLowerCase().includes(q) ||
      r.customer_status_json.some((cs) => cs.customer_name.toLowerCase().includes(q))
    );
  });
});

const apProductRows = computed<ApProductReportRow[]>(() => {
  const bills = reportQuery.data.value?.by_ap_bill ?? [];
  const out: ApProductReportRow[] = [];
  for (const bill of bills) {
    for (const line of bill.lines_json ?? []) {
      if (AP_FEE_LINE_KINDS.has(line.kind)) continue;
      out.push({
        row_key: `${bill.ap_bill_id}-${line.line_id}`,
        ap_bill_id: bill.ap_bill_id,
        line_id: line.line_id,
        invoice_no: bill.invoice_no,
        invoice_date: bill.invoice_date,
        status: bill.status,
        store_host: bill.store_host,
        supplier_name: bill.supplier_name,
        currency_code: bill.currency_code,
        description: line.description,
        qty: line.qty,
        unit_price: line.unit_price,
        line_total: line.line_total,
      });
    }
  }
  return out;
});

const filteredApProducts = computed(() => {
  const q = search.value.trim().toLowerCase();
  return apProductRows.value.filter((r) => {
    if (!matchesApStatus(r.status, apStatusFilter.value)) {
      return false;
    }
    if (!q) return true;
    return (
      r.description.toLowerCase().includes(q) ||
      (r.invoice_no ?? '').toLowerCase().includes(q) ||
      (r.store_host ?? '').toLowerCase().includes(q) ||
      (r.supplier_name ?? '').toLowerCase().includes(q) ||
      r.status.toLowerCase().includes(q)
    );
  });
});

const filteredCargoApBills = computed<PpBillingReportCargoApBillRow[]>(() => {
  const rows = reportQuery.data.value?.by_cargo_ap_bill ?? [];
  const q = search.value.trim().toLowerCase();
  return rows.filter((r) => {
    if (!matchesApStatus(r.status, apStatusFilter.value)) {
      return false;
    }
    if (!q) return true;
    return (
      (r.invoice_no ?? '').toLowerCase().includes(q) ||
      (r.cargo_invoice_no ?? '').toLowerCase().includes(q) ||
      (r.cargo_partner_name ?? '').toLowerCase().includes(q) ||
      (r.shipment_code ?? '').toLowerCase().includes(q) ||
      (r.shipment_name ?? '').toLowerCase().includes(q) ||
      (r.note ?? '').toLowerCase().includes(q) ||
      r.status.toLowerCase().includes(q)
    );
  });
});

const customerColumns: QTableColumn[] = [
  { name: 'customer_name', label: 'Customer', field: 'customer_name', align: 'left', sortable: true },
  { name: 'status', label: 'Status', field: (r: PpBillingReportCustomerRow) => customerPayStatusLabel(r), align: 'left', sortable: true },
  { name: 'items_count', label: 'Items', field: 'items_count', align: 'right', sortable: true },
  { name: 'items_source_cost', label: 'Source Cost', field: 'items_source_cost', align: 'right', sortable: true },
  { name: 'items_billed_bdt', label: 'Items (BDT)', field: 'items_billed_bdt', align: 'right', sortable: true },
  { name: 'store_charges_billed_bdt', label: 'Store Fees (BDT)', field: 'store_charges_billed_bdt', align: 'right', sortable: true },
  { name: 'cargo_billed_bdt', label: 'Cargo (BDT)', field: 'cargo_billed_bdt', align: 'right', sortable: true },
  { name: 'total_billed_bdt', label: 'Total Billed', field: 'total_billed_bdt', align: 'right', sortable: true },
  { name: 'paid_bdt', label: 'Paid', field: 'paid_bdt', align: 'right', sortable: true },
  { name: 'due_bdt', label: 'Due', field: 'due_bdt', align: 'right', sortable: true },
];

const apBillColumns: QTableColumn[] = [
  { name: 'invoice_no', label: 'AP Bill', field: 'invoice_no', align: 'left', sortable: true },
  { name: 'invoice_date', label: 'Date', field: 'invoice_date', align: 'left', sortable: true },
  { name: 'status', label: 'Status', field: 'status', align: 'left', sortable: true },
  { name: 'store_host', label: 'Store', field: 'store_host', align: 'left', sortable: true },
  { name: 'supplier_name', label: 'Supplier', field: 'supplier_name', align: 'left', sortable: true },
  { name: 'items_paid', label: 'Items', field: 'items_paid', align: 'right', sortable: true },
  { name: 'total_extras_paid', label: 'Extras', field: 'total_extras_paid', align: 'right', sortable: true },
  { name: 'total_amount', label: 'Total', field: 'total_amount', align: 'right', sortable: true },
  { name: 'paid_amount', label: 'Paid', field: 'paid_amount', align: 'right', sortable: true },
  { name: 'due_amount', label: 'AP Due', field: 'due_amount', align: 'right', sortable: true },
  { name: 'total_extras_collected_ar', label: 'AR Collected', field: 'total_extras_collected_ar', align: 'right', sortable: true },
  { name: 'net_extras_profit', label: 'Net Extras', field: 'net_extras_profit', align: 'right', sortable: true },
];

const apProductColumns: QTableColumn<ApProductReportRow>[] = [
  { name: 'invoice_no', label: 'AP Bill', field: 'invoice_no', align: 'left', sortable: true },
  { name: 'invoice_date', label: 'Date', field: 'invoice_date', align: 'left', sortable: true },
  { name: 'status', label: 'Status', field: 'status', align: 'left', sortable: true },
  { name: 'store_host', label: 'Store', field: 'store_host', align: 'left', sortable: true },
  { name: 'supplier_name', label: 'Supplier', field: 'supplier_name', align: 'left', sortable: true },
  { name: 'description', label: 'Product', field: 'description', align: 'left', sortable: true },
  { name: 'qty', label: 'Qty', field: 'qty', align: 'right', sortable: true },
  { name: 'unit_price', label: 'Unit Price', field: 'unit_price', align: 'right', sortable: true },
  { name: 'line_total', label: 'Total', field: 'line_total', align: 'right', sortable: true },
];

const cargoApBillColumns: QTableColumn<PpBillingReportCargoApBillRow>[] = [
  { name: 'invoice_no', label: 'Cargo AP Bill', field: 'invoice_no', align: 'left', sortable: true },
  { name: 'cargo_invoice_no', label: 'Cargo Inv #', field: 'cargo_invoice_no', align: 'left', sortable: true },
  { name: 'invoice_date', label: 'Date', field: 'invoice_date', align: 'left', sortable: true },
  { name: 'status', label: 'Status', field: 'status', align: 'left', sortable: true },
  { name: 'cargo_partner_name', label: 'Cargo Partner', field: 'cargo_partner_name', align: 'left', sortable: true },
  { name: 'shipment_code', label: 'Shipment', field: 'shipment_code', align: 'left', sortable: true },
  { name: 'total_weight_kg', label: 'Weight (kg)', field: 'total_weight_kg', align: 'right', sortable: true },
  { name: 'total_amount', label: 'Total', field: 'total_amount', align: 'right', sortable: true },
  { name: 'paid_amount', label: 'Paid', field: 'paid_amount', align: 'right', sortable: true },
  { name: 'due_amount', label: 'AP Due', field: 'due_amount', align: 'right', sortable: true },
];
</script>

<style scoped>
.report-panel {
  gap: 10px;
  min-width: 0;
  min-height: 0;
}

.kpi-strip {
  display: grid;
  grid-template-columns: repeat(auto-fit, minmax(175px, 225px));
  gap: 8px;
}

@media (max-width: 599px) {
  .kpi-strip {
    grid-template-columns: repeat(2, minmax(0, 1fr));
  }
}

.report-tab-panels {
  min-height: 0;
}

.report-tab-panels :deep(.q-panel) {
  height: 100%;
  overflow: hidden;
}

.report-table {
  min-height: 240px;
  height: 100%;
  display: flex;
  flex-direction: column;
}

.report-table :deep(.q-table__middle) {
  flex: 1 1 auto;
  min-height: 0;
}

.report-table :deep(thead tr th) {
  position: sticky;
  top: 0;
  z-index: 1;
  background: var(--q-light, #ffffff);
}

:global(body.body--dark) .report-table :deep(thead tr th) {
  background: var(--q-dark, #1d1d1d);
}
</style>
