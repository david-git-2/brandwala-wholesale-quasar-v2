<template>
  <div class="paper-report">
    <!-- 1. Header -->
    <header class="section-block hairline-b">
      <div class="header-grid">
        <div class="min-w-0">
          <div class="row items-center q-gutter-x-sm wrap">
            <h1 class="report-title q-ma-none">{{ header.group_name }}</h1>
            <TfStatusBadge :status="header.is_active ? 'active' : 'inactive'" />
            <span class="status-pill" :class="`status-pill--${health.tone}`">
              {{ health.label }}
            </span>
            <span v-if="header.is_stale" class="status-pill status-pill--warning">
              Stale · Recalculate
            </span>
          </div>

          <div class="meta-line q-mt-sm">
            <span class="font-mono">Group #{{ header.customer_group_id }}</span>
            <template v-if="header.profile_id">
              <span>·</span>
              <span class="font-mono">Profile #{{ header.profile_id }}</span>
            </template>
            <template v-if="header.phone">
              <span>·</span>
              <span>{{ header.phone }}</span>
            </template>
            <template v-if="header.email">
              <span>·</span>
              <span>{{ header.email }}</span>
            </template>
          </div>
          <div v-if="header.address" class="meta-line q-mt-xs">
            <q-icon name="ph ph-map-pin" size="14px" />
            <span>{{ header.address }}</span>
          </div>
        </div>

        <div class="header-right">
          <div class="timeline-meta">
            <div>
              Since {{ fmtDate(header.created_at) }}
              <template v-if="header.last_order_date">
                · Last order {{ header.last_order_date }}
              </template>
            </div>
            <div class="muted-text q-mt-xs">
              <template v-if="header.credit_limit != null && header.credit_limit > 0">
                Credit limit {{ formatAmountBdt(header.credit_limit) }} · {{ creditUtilizationPct }}% utilized
              </template>
              <template v-else>
                No credit limit set
              </template>
              <template v-if="header.last_computed_at">
                · Updated {{ fmtDate(header.last_computed_at) }}
              </template>
            </div>
          </div>

          <div class="row items-center q-gutter-xs justify-end q-mt-sm wrap">
            <TfBtn
              variant="secondary"
              size="sm"
              icon="ph ph-arrows-clockwise"
              :loading="isRecalculating"
              label="Recalculate"
              @click="emit('recalculate')"
            />
            <TfBtn
              variant="secondary"
              size="sm"
              icon="ph ph-copy"
              :label="copied ? 'Copied!' : 'Copy Summary'"
              @click="onCopySummary"
            />
          </div>
        </div>
      </div>
    </header>

    <!-- 2. Headline KPIs + Account Health Strip -->
    <section class="section-block hairline-b">
      <div class="kpi-grid">
        <div class="kpi-item">
          <div class="kpi-label">Still Due (AR)</div>
          <div
            class="kpi-value font-mono"
            :class="header.still_due > 0 ? 'text-negative' : ''"
          >
            {{ formatAmountBdt(header.still_due) }}
          </div>
          <div class="kpi-sub">
            {{ header.open_bill_count ?? 0 }} open bills ·
            <span :class="(header.overdue_amount ?? 0) > 0 ? 'text-warning text-weight-medium' : ''">
              {{ formatAmountBdt(header.overdue_amount ?? 0) }} overdue ({{ header.overdue_bill_count ?? 0 }})
            </span>
          </div>
        </div>

        <div class="kpi-item">
          <div class="kpi-label">Total Billed</div>
          <div class="kpi-value font-mono">{{ formatAmountBdt(header.total_billed) }}</div>
          <div class="kpi-sub">
            {{ header.paid_bill_count ?? 0 }} paid · {{ header.total_orders ?? 0 }} orders
            <template v-if="header.voided_bill_count">
              · {{ header.voided_bill_count }} voided
            </template>
          </div>
        </div>

        <div class="kpi-item">
          <div class="kpi-label">Cash Collected</div>
          <div class="kpi-value font-mono text-positive">
            {{ formatAmountBdt(header.collected_cash) }}
          </div>
          <div class="kpi-sub">
            {{ collectionRatePct }}% collected · {{ formatAmountBdt(header.settlement) }} write-off
          </div>
        </div>

        <div class="kpi-item">
          <div class="kpi-label">Store Credit &amp; Deposits</div>
          <div class="kpi-value font-mono">{{ formatAmountBdt(header.store_credit_balance) }}</div>
          <div class="kpi-sub">
            Unallocated pay {{ formatAmountBdt(header.unallocated_payments) }} ·
            Credit applied {{ formatAmountBdt(header.credit_applied ?? header.wallet_applied) }}
          </div>
        </div>
      </div>

      <div class="unit-strip q-mt-md">
        <span class="unit-strip__title">Account Health</span>
        <div class="unit-strip__items">
          <span>
            AOV <strong>{{ formatAmountBdt(header.avg_order_value ?? 0) }}</strong>
          </span>
          <span class="unit-sep" />
          <span>
            Avg days to pay
            <strong>{{ header.avg_days_to_pay != null ? `${header.avg_days_to_pay}d` : '—' }}</strong>
          </span>
          <span class="unit-sep" />
          <span>
            On-time pay
            <strong>{{ header.on_time_pay_rate != null ? `${header.on_time_pay_rate}%` : '—' }}</strong>
          </span>
          <span class="unit-sep" />
          <span>
            Available credit
            <strong :class="availableCredit != null && availableCredit < 0 ? 'text-negative' : ''">
              {{ availableCredit != null ? formatAmountBdt(availableCredit) : '—' }}
            </strong>
          </span>
          <span class="unit-sep" />
          <span>
            Members <strong>{{ header.members?.length ?? 0 }}</strong> · Shops
            <strong>{{ header.shop_access?.length ?? 0 }}</strong>
          </span>
        </div>
      </div>
    </section>

    <!-- 3. Two-Column Breakdown: AR Aging + Payment Mix & Credit -->
    <section class="section-block hairline-b">
      <div class="two-col-grid">
        <div>
          <div class="section-head q-mb-sm">
            <span class="section-title">Receivables Aging</span>
            <span class="text-caption muted-text font-mono">
              Total {{ formatAmountBdt(header.still_due) }}
            </span>
          </div>

          <div class="spread-bar q-mb-md">
            <div
              v-for="bucket in agingBuckets"
              :key="bucket.key"
              class="spread-bar__seg"
              :class="`tone-bg--${agingTone(bucket.key)}`"
              :style="{ width: agingPct(bucket.amount) + '%' }"
            />
          </div>

          <div class="column q-gutter-y-xs">
            <div v-for="bucket in agingBuckets" :key="bucket.key" class="stat-row">
              <div class="row items-center q-gutter-x-sm">
                <span class="legend-dot" :class="`tone-bg--${agingTone(bucket.key)}`" />
                <span class="text-body2">{{ bucket.label }}</span>
                <span class="text-caption muted-text">({{ bucket.bill_count }})</span>
              </div>
              <span class="font-mono text-body2 text-weight-medium">
                {{ formatAmountBdt(bucket.amount) }}
              </span>
            </div>
          </div>
        </div>

        <div class="two-col-right">
          <div class="section-head q-mb-sm">
            <span class="section-title">Payment Mix &amp; Credit</span>
            <span class="text-caption muted-text font-mono">
              {{ header.credit_limit ? `${creditUtilizationPct}% credit used` : 'No limit set' }}
            </span>
          </div>

          <div v-if="paymentMix.length" class="column q-gutter-y-xs q-mb-md">
            <div v-for="(pm, idx) in paymentMix" :key="pm.key" class="stat-row">
              <div class="row items-center q-gutter-x-sm">
                <span class="legend-dot" :class="`tone-bg--${mixTone(idx)}`" />
                <span class="text-body2">{{ pm.label }}</span>
              </div>
              <div class="row items-center q-gutter-x-sm font-mono text-body2">
                <span class="muted-text text-caption">{{ pm.pct }}%</span>
                <span class="text-weight-medium">{{ formatAmountBdt(pm.amount) }}</span>
              </div>
            </div>
          </div>
          <div v-else class="text-caption muted-text q-mb-md">
            No settled payments recorded yet.
          </div>

          <div class="credit-bar-box">
            <div class="row justify-between text-caption muted-text q-mb-xs">
              <span>Credit Limit Utilization</span>
              <span class="font-mono">
                <template v-if="header.credit_limit != null && header.credit_limit > 0">
                  {{ formatAmountBdt(header.still_due) }} / {{ formatAmountBdt(header.credit_limit) }}
                </template>
                <template v-else>
                  {{ formatAmountBdt(header.still_due) }} / No limit set
                </template>
              </span>
            </div>
            <q-linear-progress
              v-if="header.credit_limit != null && header.credit_limit > 0"
              :value="Math.min(creditUtilizationPct / 100, 1)"
              :color="creditUtilizationPct >= 90 ? 'negative' : creditUtilizationPct >= 70 ? 'warning' : 'primary'"
              rounded
              size="8px"
            />
          </div>
        </div>
      </div>
    </section>

    <!-- 4. Tabbed Detail Ledger -->
    <section class="section-block">
      <div class="ledger-toolbar q-mb-md">
        <TfDrawerSectionTabs
          v-model="activeTab"
          :tabs="sectionTabs"
          aria-label="Customer report sections"
        />

        <q-input
          v-model="search"
          outlined
          rounded
          dense
          hide-bottom-space
          placeholder="Filter loaded rows..."
          class="ledger-search"
        >
          <template #prepend>
            <q-icon name="ph ph-magnifying-glass" size="15px" />
          </template>
        </q-input>
      </div>

      <template v-if="activeTab === 'bills'">
        <q-table
          flat
          bordered
          dense
          :rows="filteredBills"
          :columns="billColumns"
          row-key="bill_id"
          :loading="bills.isLoading && !bills.rows.length"
          hide-pagination
          :pagination="{ rowsPerPage: 0 }"
          no-data-label="No bills yet"
        >
          <template #body-cell-payment_status="props">
            <q-td :props="props">
              <TfStatusBadge :status="props.row.payment_status" :label="props.row.payment_status" />
            </q-td>
          </template>
        </q-table>
        <div v-if="bills.hasMore" class="row justify-center q-mt-sm">
          <TfBtn flat dense no-caps label="Load more bills" :loading="bills.isLoadingMore" @click="bills.fetchNextPage()" />
        </div>
      </template>

      <template v-else-if="activeTab === 'orders'">
        <q-table
          flat
          bordered
          dense
          :rows="filteredOrders"
          :columns="orderColumns"
          row-key="order_id"
          :loading="orders.isLoading && !orders.rows.length"
          hide-pagination
          :pagination="{ rowsPerPage: 0 }"
          no-data-label="No orders yet"
        >
          <template #body-cell-status="props">
            <q-td :props="props">
              <TfStatusBadge :status="props.row.status" :label="props.row.status" />
            </q-td>
          </template>
        </q-table>
        <div v-if="orders.hasMore" class="row justify-center q-mt-sm">
          <TfBtn flat dense no-caps label="Load more orders" :loading="orders.isLoadingMore" @click="orders.fetchNextPage()" />
        </div>
      </template>

      <template v-else-if="activeTab === 'deposits'">
        <q-table
          flat
          bordered
          dense
          :rows="filteredDeposits"
          :columns="depositColumns"
          row-key="deposit_id"
          :loading="deposits.isLoading && !deposits.rows.length"
          hide-pagination
          :pagination="{ rowsPerPage: 0 }"
          no-data-label="No deposits yet"
        />
        <div v-if="deposits.hasMore" class="row justify-center q-mt-sm">
          <TfBtn flat dense no-caps label="Load more deposits" :loading="deposits.isLoadingMore" @click="deposits.fetchNextPage()" />
        </div>
      </template>

      <template v-else-if="activeTab === 'withdrawals'">
        <q-table
          flat
          bordered
          dense
          :rows="filteredWithdrawals"
          :columns="withdrawalColumns"
          row-key="withdrawal_id"
          :loading="withdrawals.isLoading && !withdrawals.rows.length"
          hide-pagination
          :pagination="{ rowsPerPage: 0 }"
          no-data-label="No withdrawals yet"
        />
        <div v-if="withdrawals.hasMore" class="row justify-center q-mt-sm">
          <TfBtn flat dense no-caps label="Load more withdrawals" :loading="withdrawals.isLoadingMore" @click="withdrawals.fetchNextPage()" />
        </div>
      </template>

      <template v-else-if="activeTab === 'payments'">
        <q-table
          flat
          bordered
          dense
          :rows="filteredPayments"
          :columns="paymentColumns"
          row-key="payment_id"
          :loading="payments.isLoading && !payments.rows.length"
          hide-pagination
          :pagination="{ rowsPerPage: 0 }"
          no-data-label="No payments yet"
        />
        <div v-if="payments.hasMore" class="row justify-center q-mt-sm">
          <TfBtn flat dense no-caps label="Load more payments" :loading="payments.isLoadingMore" @click="payments.fetchNextPage()" />
        </div>
      </template>

      <template v-else-if="activeTab === 'ledger'">
        <q-table
          flat
          bordered
          dense
          :rows="filteredLedger"
          :columns="ledgerColumns"
          row-key="entry_id"
          :loading="ledger.isLoading && !ledger.rows.length"
          hide-pagination
          :pagination="{ rowsPerPage: 0 }"
          no-data-label="No store credit entries yet"
        />
        <div v-if="ledger.hasMore" class="row justify-center q-mt-sm">
          <TfBtn flat dense no-caps label="Load more entries" :loading="ledger.isLoadingMore" @click="ledger.fetchNextPage()" />
        </div>
      </template>

      <div v-else class="two-col-grid">
        <div>
          <div class="section-title q-mb-sm">Group Members</div>
          <q-table
            flat
            bordered
            dense
            :rows="header.members ?? []"
            :columns="memberColumns"
            row-key="id"
            hide-pagination
            :pagination="{ rowsPerPage: 0 }"
            no-data-label="No members"
          />
        </div>
        <div>
          <div class="section-title q-mb-sm">Shop Access &amp; Limits</div>
          <q-table
            flat
            bordered
            dense
            :rows="header.shop_access ?? []"
            :columns="shopColumns"
            row-key="shop_id"
            hide-pagination
            :pagination="{ rowsPerPage: 0 }"
            no-data-label="No shop access"
          />
        </div>
      </div>
    </section>
  </div>
</template>

<script setup lang="ts">
import { computed, ref } from 'vue';
import type { QTableColumn } from 'quasar';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfDrawerSectionTabs, { type TfDrawerSectionTab } from 'src/components/ui/TfDrawerSectionTabs.vue';
import TfStatusBadge from 'src/components/ui/TfStatusBadge.vue';
import { formatAmountBdt } from 'src/utils/currency';
import type {
  CustomerReportAgingBucket,
  CustomerReportBillRow,
  CustomerReportDepositRow,
  CustomerReportHeader,
  CustomerReportLedgerRow,
  CustomerReportMember,
  CustomerReportOrderRow,
  CustomerReportPaymentRow,
  CustomerReportShopAccess,
  CustomerReportWithdrawalRow,
} from '../../types/customersReportTypes';

export interface CustomerSectionSlice<T> {
  rows: T[];
  isLoading: boolean;
  hasMore: boolean;
  isLoadingMore: boolean;
  fetchNextPage: () => unknown;
}

const props = defineProps<{
  header: CustomerReportHeader;
  bills: CustomerSectionSlice<CustomerReportBillRow>;
  orders: CustomerSectionSlice<CustomerReportOrderRow>;
  deposits: CustomerSectionSlice<CustomerReportDepositRow>;
  withdrawals: CustomerSectionSlice<CustomerReportWithdrawalRow>;
  payments: CustomerSectionSlice<CustomerReportPaymentRow>;
  ledger: CustomerSectionSlice<CustomerReportLedgerRow>;
  isRecalculating?: boolean;
}>();

const emit = defineEmits<{
  recalculate: [];
}>();

const activeTab = ref<'bills' | 'orders' | 'deposits' | 'withdrawals' | 'payments' | 'ledger' | 'access'>('bills');
const search = ref('');
const copied = ref(false);

const sectionTabs = computed<TfDrawerSectionTab[]>(() => [
  {
    name: 'bills',
    label: 'Bills',
    icon: 'ph ph-receipt',
    count: props.bills.rows.length,
    activeColor: 'warning',
  },
  {
    name: 'orders',
    label: 'Orders',
    icon: 'ph ph-package',
    count: props.orders.rows.length,
    activeColor: 'info',
  },
  {
    name: 'deposits',
    label: 'Deposits',
    icon: 'ph ph-bank',
    count: props.deposits.rows.length,
    activeColor: 'accent',
  },
  {
    name: 'withdrawals',
    label: 'Withdrawals',
    icon: 'ph ph-arrow-square-up-right',
    count: props.withdrawals.rows.length,
    activeColor: 'negative',
  },
  {
    name: 'payments',
    label: 'Payments',
    icon: 'ph ph-coins',
    count: props.payments.rows.length,
    activeColor: 'positive',
  },
  {
    name: 'ledger',
    label: 'Store Credit Ledger',
    icon: 'ph ph-credit-card',
    count: props.ledger.rows.length,
    activeColor: 'primary',
  },
  {
    name: 'access',
    label: 'Members & Shops',
    icon: 'ph ph-users-three',
    count: props.header.members?.length ?? 0,
    activeColor: 'secondary',
  },
]);

const health = computed(() => {
  const overdue = props.header.overdue_amount ?? 0;
  const limit = props.header.credit_limit;
  if (overdue > 0 || (limit != null && limit > 0 && props.header.still_due > limit)) {
    return { label: 'Overdue Hold', tone: 'negative' as const };
  }
  if (limit != null && limit > 0 && props.header.still_due >= limit * 0.75) {
    return { label: 'Credit Warning', tone: 'warning' as const };
  }
  return { label: 'Good Standing', tone: 'positive' as const };
});

const collectionRatePct = computed(() => {
  if (!props.header.total_billed) return 0;
  return Math.round((props.header.collected_cash / props.header.total_billed) * 100);
});

const creditUtilizationPct = computed(() => {
  const limit = props.header.credit_limit;
  if (!limit || limit <= 0) return 0;
  return Math.round((props.header.still_due / limit) * 100);
});

const availableCredit = computed(() => {
  const limit = props.header.credit_limit;
  if (limit == null || limit <= 0) return null;
  return limit - props.header.still_due;
});

const agingBuckets = computed<CustomerReportAgingBucket[]>(() =>
  props.header.aging?.length
    ? props.header.aging
    : [
        { key: 'current', label: 'Current (0–15d)', amount: 0, bill_count: 0 },
        { key: 'days_16_30', label: '16–30 days', amount: 0, bill_count: 0 },
        { key: 'days_31_60', label: '31–60 days', amount: 0, bill_count: 0 },
        { key: 'days_60_plus', label: '60+ days overdue', amount: 0, bill_count: 0 },
      ],
);

const paymentMix = computed(() => props.header.payment_mix ?? []);

function agingTone(key: CustomerReportAgingBucket['key']) {
  if (key === 'current') return 'positive';
  if (key === 'days_16_30') return 'info';
  if (key === 'days_31_60') return 'warning';
  return 'negative';
}

function agingPct(amount: number) {
  if (!props.header.still_due || amount <= 0) return 0;
  return Math.max(4, Math.round((amount / props.header.still_due) * 100));
}

function mixTone(idx: number) {
  const tones = ['primary', 'positive', 'info', 'warning'] as const;
  return tones[idx % tones.length];
}

function fmtDate(val: string | null | undefined) {
  if (!val) return '—';
  return String(val).slice(0, 10);
}

const query = computed(() => search.value.trim().toLowerCase());

const filteredBills = computed(() => {
  if (!query.value) return props.bills.rows;
  return props.bills.rows.filter(
    (b) =>
      b.invoice_no.toLowerCase().includes(query.value) ||
      b.payment_status.toLowerCase().includes(query.value),
  );
});

const filteredOrders = computed(() => {
  if (!query.value) return props.orders.rows;
  return props.orders.rows.filter(
    (o) =>
      o.order_no.toLowerCase().includes(query.value) ||
      (o.name ?? '').toLowerCase().includes(query.value) ||
      (o.shop_name ?? '').toLowerCase().includes(query.value),
  );
});

const filteredPayments = computed(() => {
  if (!query.value) return props.payments.rows;
  return props.payments.rows.filter(
    (p) =>
      (p.method ?? '').toLowerCase().includes(query.value) ||
      (p.note ?? '').toLowerCase().includes(query.value),
  );
});

const filteredDeposits = computed(() => {
  if (!query.value) return props.deposits.rows;
  return props.deposits.rows.filter(
    (d) =>
      (d.method ?? '').toLowerCase().includes(query.value) ||
      (d.bank_name ?? '').toLowerCase().includes(query.value) ||
      (d.cheque_number ?? '').toLowerCase().includes(query.value) ||
      (d.deposit_to ?? '').toLowerCase().includes(query.value) ||
      (d.note ?? '').toLowerCase().includes(query.value),
  );
});

const filteredWithdrawals = computed(() => {
  if (!query.value) return props.withdrawals.rows;
  return props.withdrawals.rows.filter(
    (w) =>
      (w.method ?? '').toLowerCase().includes(query.value) ||
      (w.withdrawn_from ?? '').toLowerCase().includes(query.value) ||
      (w.note ?? '').toLowerCase().includes(query.value),
  );
});

const filteredLedger = computed(() => {
  if (!query.value) return props.ledger.rows;
  return props.ledger.rows.filter(
    (l) => l.label.toLowerCase().includes(query.value) || l.type.toLowerCase().includes(query.value),
  );
});

function onCopySummary() {
  const h = props.header;
  const text = `${h.group_name} | Due: ${formatAmountBdt(h.still_due)} | Billed: ${formatAmountBdt(h.total_billed)} | Collected: ${formatAmountBdt(h.collected_cash)}`;
  void navigator.clipboard?.writeText(text);
  copied.value = true;
  setTimeout(() => {
    copied.value = false;
  }, 1500);
}

const billColumns: QTableColumn<CustomerReportBillRow>[] = [
  { name: 'invoice_no', label: 'Invoice', field: 'invoice_no', align: 'left' },
  { name: 'invoice_date', label: 'Issued', field: 'invoice_date', align: 'left' },
  {
    name: 'due_date',
    label: 'Due Date',
    field: 'due_date',
    align: 'left',
    format: (v) => (v ? String(v) : '—'),
  },
  { name: 'payment_status', label: 'Status', field: 'payment_status', align: 'left' },
  {
    name: 'total_amount',
    label: 'Total',
    field: 'total_amount',
    align: 'right',
    classes: 'tf-tabular',
    format: (v) => formatAmountBdt(v as number),
  },
  {
    name: 'paid_amount',
    label: 'Paid',
    field: 'paid_amount',
    align: 'right',
    classes: 'tf-tabular',
    format: (v) => formatAmountBdt(v as number),
  },
  {
    name: 'due_amount',
    label: 'Due',
    field: 'due_amount',
    align: 'right',
    classes: 'tf-tabular',
    format: (v) => formatAmountBdt(v as number),
  },
];

const orderColumns: QTableColumn<CustomerReportOrderRow>[] = [
  { name: 'order_no', label: 'Order', field: 'order_no', align: 'left' },
  { name: 'name', label: 'Reference', field: 'name', align: 'left' },
  { name: 'shop_name', label: 'Shop', field: 'shop_name', align: 'left' },
  { name: 'status', label: 'Status', field: 'status', align: 'left' },
  {
    name: 'cod',
    label: 'Amount',
    field: 'cod_collect_amount',
    align: 'right',
    classes: 'tf-tabular',
    format: (v) => (v == null ? '—' : formatAmountBdt(v as number)),
  },
  {
    name: 'created_at',
    label: 'Date',
    field: 'created_at',
    align: 'left',
    format: (v) => String(v).slice(0, 10),
  },
];

const depositColumns: QTableColumn<CustomerReportDepositRow>[] = [
  {
    name: 'record_date',
    label: 'Record Date',
    field: (r: CustomerReportDepositRow) => r.record_date || r.deposit_date,
    align: 'left',
  },
  {
    name: 'paid_date',
    label: 'Paid / Cheque Date',
    field: (r: CustomerReportDepositRow) => r.paid_date || r.cheque_date || '—',
    align: 'left',
  },
  { name: 'method', label: 'Method', field: 'method', align: 'left' },
  {
    name: 'amount',
    label: 'Amount',
    field: 'amount',
    align: 'right',
    classes: 'tf-tabular',
    format: (v) => formatAmountBdt(v as number),
  },
  {
    name: 'bank_name',
    label: 'Bank',
    field: (r: CustomerReportDepositRow) => r.bank_name || '—',
    align: 'left',
  },
  {
    name: 'cheque_number',
    label: 'Cheque #',
    field: (r: CustomerReportDepositRow) => r.cheque_number || '—',
    align: 'left',
  },
  {
    name: 'deposit_to',
    label: 'Deposited To',
    field: (r: CustomerReportDepositRow) => r.deposit_to || '—',
    align: 'left',
  },
  {
    name: 'note',
    label: 'Note',
    field: (r: CustomerReportDepositRow) => r.note || '—',
    align: 'left',
  },
];

const withdrawalColumns: QTableColumn<CustomerReportWithdrawalRow>[] = [
  { name: 'record_date', label: 'Record Date', field: 'record_date', align: 'left' },
  {
    name: 'paid_date',
    label: 'Paid Date',
    field: (r: CustomerReportWithdrawalRow) => r.paid_date || '—',
    align: 'left',
  },
  { name: 'method', label: 'Method', field: 'method', align: 'left' },
  {
    name: 'amount',
    label: 'Amount',
    field: 'amount',
    align: 'right',
    classes: 'tf-tabular',
    format: (v) => formatAmountBdt(v as number),
  },
  {
    name: 'withdrawn_from',
    label: 'Withdrawn From',
    field: (r: CustomerReportWithdrawalRow) => r.withdrawn_from || '—',
    align: 'left',
  },
  {
    name: 'note',
    label: 'Note',
    field: (r: CustomerReportWithdrawalRow) => r.note || '—',
    align: 'left',
  },
];

const paymentColumns: QTableColumn<CustomerReportPaymentRow>[] = [
  { name: 'payment_date', label: 'Date', field: 'payment_date', align: 'left' },
  { name: 'method', label: 'Method', field: 'method', align: 'left' },
  {
    name: 'amount',
    label: 'Amount',
    field: 'amount',
    align: 'right',
    classes: 'tf-tabular',
    format: (v) => formatAmountBdt(v as number),
  },
  {
    name: 'unallocated_amount',
    label: 'Unallocated',
    field: 'unallocated_amount',
    align: 'right',
    classes: 'tf-tabular',
    format: (v) => formatAmountBdt(v as number),
  },
  {
    name: 'deposit_to',
    label: 'Deposited To',
    field: (r: CustomerReportPaymentRow) => r.deposit_to || r.source || '—',
    align: 'left',
  },
  { name: 'note', label: 'Note', field: 'note', align: 'left' },
];

const ledgerColumns: QTableColumn<CustomerReportLedgerRow>[] = [
  {
    name: 'created_at',
    label: 'Date',
    field: 'created_at',
    align: 'left',
    format: (v) => String(v).slice(0, 10),
  },
  { name: 'type', label: 'Type', field: 'type', align: 'left' },
  { name: 'label', label: 'Description', field: 'label', align: 'left' },
  {
    name: 'amount',
    label: 'Amount',
    field: 'amount',
    align: 'right',
    classes: 'tf-tabular',
    format: (v) => formatAmountBdt(v as number),
  },
  {
    name: 'balance_after',
    label: 'Balance',
    field: 'balance_after',
    align: 'right',
    classes: 'tf-tabular',
    format: (v) => formatAmountBdt(v as number),
  },
];

const memberColumns: QTableColumn<CustomerReportMember>[] = [
  { name: 'name', label: 'Name', field: 'name', align: 'left' },
  { name: 'email', label: 'Email', field: 'email', align: 'left' },
  { name: 'role', label: 'Role', field: 'role', align: 'left' },
];

const shopColumns: QTableColumn<CustomerReportShopAccess>[] = [
  { name: 'shop_name', label: 'Shop Name', field: 'shop_name', align: 'left' },
  { name: 'shop_tenant_name', label: 'Tenant', field: 'shop_tenant_name', align: 'left' },
  { name: 'shop_type', label: 'Type', field: 'shop_type', align: 'left' },
  {
    name: 'credit_limit_amount',
    label: 'Credit Limit',
    field: 'credit_limit_amount',
    align: 'right',
    classes: 'tf-tabular',
    format: (v) => (v == null ? '—' : formatAmountBdt(v as number)),
  },
];
</script>

<style scoped>
.paper-report {
  width: 100%;
  max-width: 1200px;
  margin: 0 auto;
  padding: 4px 8px 32px;
  box-sizing: border-box;
}

.muted-text {
  color: var(--tf-neutral-chrome-text);
}

.min-w-0 {
  min-width: 0;
}

.section-block {
  padding: 20px 0;
}

.hairline-b {
  border-bottom: 1px solid var(--tf-neutral-border);
}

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
  background: var(--tf-success-soft, rgba(33, 186, 69, 0.14));
  color: var(--tf-success);
}

.status-pill--warning {
  background: var(--tf-warning-soft, rgba(245, 158, 11, 0.14));
  color: var(--tf-warning);
}

.status-pill--negative {
  background: var(--tf-error-soft, rgba(220, 38, 38, 0.14));
  color: var(--tf-error);
}

.kpi-grid {
  display: grid;
  grid-template-columns: repeat(4, minmax(0, 1fr));
  gap: 20px 28px;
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
}

.kpi-value {
  font-size: 22px;
  font-weight: 700;
  line-height: 1.2;
  font-variant-numeric: tabular-nums;
}

.kpi-sub {
  font-size: 12px;
  color: var(--tf-neutral-chrome-text);
  margin-top: 6px;
}

.unit-strip {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 10px 18px;
  padding-top: 14px;
  border-top: 1px dashed var(--tf-neutral-border);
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
  background: var(--tf-neutral-border);
  margin: 0 4px;
}

.two-col-grid {
  display: grid;
  grid-template-columns: minmax(0, 1fr) minmax(0, 1fr);
  gap: 28px 40px;
}

.two-col-right {
  padding-left: 40px;
  border-left: 1px solid var(--tf-neutral-border);
}

@media (max-width: 900px) {
  .two-col-grid {
    grid-template-columns: minmax(0, 1fr);
  }

  .two-col-right {
    padding-left: 0;
    padding-top: 20px;
    border-left: none;
    border-top: 1px solid var(--tf-neutral-border);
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

.spread-bar {
  display: flex;
  height: 8px;
  border-radius: 999px;
  overflow: hidden;
  gap: 2px;
  background: var(--tf-neutral-border);
}

.spread-bar__seg {
  height: 100%;
  transition: width 0.2s ease;
}

.stat-row {
  display: flex;
  align-items: center;
  justify-content: space-between;
  padding: 4px 0;
}

.legend-dot {
  width: 8px;
  height: 8px;
  border-radius: 999px;
  flex-shrink: 0;
}

.tone-bg--primary {
  background: var(--q-primary);
}

.tone-bg--positive {
  background: var(--tf-success);
}

.tone-bg--info {
  background: var(--tf-info);
}

.tone-bg--warning {
  background: var(--tf-warning);
}

.tone-bg--negative {
  background: var(--tf-error);
}

.credit-bar-box {
  padding-top: 10px;
  border-top: 1px dashed var(--tf-neutral-border);
}

.ledger-toolbar {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  justify-content: space-between;
  gap: 12px 20px;
}

.ledger-search {
  width: 240px;
}
</style>
