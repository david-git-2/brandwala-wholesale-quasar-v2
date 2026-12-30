<template>
  <q-page class="q-pa-md tf-page-fill">
    <header class="row items-center justify-between wrap q-gutter-sm q-mb-md">
      <div class="row items-center q-gutter-sm">
        <TfBtn
          variant="tertiary"
          size="sm"
          icon="ph ph-arrow-left"
          label="Back"
          @click="goBack"
        />
        <div>
          <div class="row items-center q-gutter-xs">
            <h1 class="text-h6 q-ma-none font-mono">Order #{{ orderNumber }}</h1>
            <q-badge
              v-if="overview?.ap_bill_invoice_no"
              :color="overview.has_issued_ap_bill ? 'warning' : 'grey-7'"
              :label="`AP Bill ${overview.ap_bill_invoice_no}`"
            />
          </div>
          <p class="text-caption text-grey-7 q-ma-none">
            Read-only summary of items and packages under this store order.
          </p>
        </div>
      </div>

      <TfBtn
        v-if="overview?.order_url"
        variant="primary"
        size="sm"
        icon="ph ph-arrow-square-out"
        label="Open Supplier Order"
        @click="openPpOrderLineUrl(overview.order_url)"
      />
    </header>

    <TfSkeletonRows v-if="overviewQuery.isLoading.value" :rows="6" :cols="4" />

    <TfEmptyState
      v-else-if="overviewQuery.isError.value"
      icon="ph ph-warning-circle"
      title="Could not load order details"
      :message="overviewErrorMessage"
    />

    <TfEmptyState
      v-else-if="!overview || (overview.items.length === 0 && overview.parcels.length === 0)"
      icon="ph ph-receipt"
      title="Order not found"
      :message="`No items or packages found for Order #${orderNumber}.`"
    />

    <div v-else class="column q-gutter-y-md">
      <q-card flat bordered>
        <q-card-section class="row items-center justify-between q-py-sm">
          <div class="text-subtitle2">Items ({{ overview.items.length }})</div>
          <div class="text-caption text-grey-7">
            Total ordered: {{ totalPlacedQty }} · UK Good: {{ totalUkGood }}
          </div>
        </q-card-section>
        <q-separator />
        <q-markup-table flat dense>
          <thead>
            <tr>
              <th class="text-left">Product</th>
              <th class="text-right">Needed</th>
              <th class="text-right">Ordered</th>
              <th class="text-right">Web Price</th>
              <th class="text-right">UK Good</th>
              <th class="text-center">AP Bill</th>
            </tr>
          </thead>
          <tbody>
            <tr v-for="item in overview.items" :key="item.batch_id">
              <td class="text-left">{{ item.product_name }}</td>
              <td class="text-right font-mono">{{ item.needed_qty }}</td>
              <td class="text-right font-mono text-weight-medium">{{ item.placed_qty }}</td>
              <td class="text-right font-mono">
                <span v-if="item.web_purchase_price != null">
                  {{ item.currency_code || '' }} {{ item.web_purchase_price }}
                </span>
                <span v-else class="text-grey-6">—</span>
              </td>
              <td class="text-right font-mono">{{ item.uk_good_received }}</td>
              <td class="text-center">
                <q-badge
                  :color="item.has_issued_ap_bill ? 'warning' : 'grey-5'"
                  :text-color="item.has_issued_ap_bill ? 'white' : 'grey-9'"
                  :label="item.has_issued_ap_bill ? 'Issued (Locked)' : 'Open'"
                />
              </td>
            </tr>
          </tbody>
        </q-markup-table>
      </q-card>

      <q-card flat bordered>
        <q-card-section class="row items-center justify-between q-py-sm">
          <div class="text-subtitle2">Packages ({{ overview.parcels.length }})</div>
        </q-card-section>
        <q-separator />
        <div v-if="overview.parcels.length === 0" class="q-pa-md text-caption text-grey-6">
          No packages recorded for this order yet.
        </div>
        <q-markup-table v-else flat dense>
          <thead>
            <tr>
              <th class="text-left">Package / Tracking ID</th>
              <th class="text-left">Product</th>
              <th class="text-center">Status</th>
              <th class="text-left">Dispatch Time</th>
              <th class="text-left">ETA</th>
              <th class="text-left">Arrived At</th>
              <th class="text-right">Track</th>
            </tr>
          </thead>
          <tbody>
            <tr v-for="parcel in overview.parcels" :key="parcel.id">
              <td class="text-left font-mono text-weight-medium">{{ parcel.tracking_number }}</td>
              <td class="text-left">{{ parcel.product_name }}</td>
              <td class="text-center">
                <q-badge
                  :color="parcel.status === 'received' ? 'positive' : 'amber-8'"
                  :label="parcel.status === 'received' ? `Arrived (${parcel.received_qty})` : 'Pending'"
                />
              </td>
              <td class="text-left text-caption">{{ formatDateTime(parcel.dispatched_at) }}</td>
              <td class="text-left text-caption">{{ formatDateTime(parcel.estimated_arrival_at) }}</td>
              <td class="text-left text-caption">{{ formatDateTime(parcel.received_at) }}</td>
              <td class="text-right">
                <TfBtn
                  v-if="parcel.tracking_url"
                  variant="icon"
                  size="sm"
                  icon="ph ph-arrow-square-out"
                  aria-label="Open tracking URL"
                  @click="openPpOrderLineUrl(parcel.tracking_url)"
                />
                <span v-else class="text-grey-6">—</span>
              </td>
            </tr>
          </tbody>
        </q-markup-table>
      </q-card>
    </div>
  </q-page>
</template>

<script setup lang="ts">
import { useQuery } from '@tanstack/vue-query';
import { formatAppDateTime } from 'src/utils/dateTime';
import { computed } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';
import TfSkeletonRows from 'src/components/ui/TfSkeletonRows.vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { ppPurchaseRequestRepository } from '../repositories/ppPurchaseRequestRepository';
import { openPpOrderLineUrl } from '../utils/ppOrderLineUrl';

const route = useRoute();
const router = useRouter();
const authStore = useAuthStore();

const orderNumber = computed(() =>
  typeof route.params.orderNumber === 'string' ? route.params.orderNumber : '',
);

const overviewQuery = useQuery({
  queryKey: computed(() => ['pp-order-overview', authStore.tenantId, orderNumber.value]),
  queryFn: async () => {
    const tid = authStore.tenantId;
    if (tid == null || !orderNumber.value) {
      throw new Error('Order number is required.');
    }
    return ppPurchaseRequestRepository.getOrderOverview(tid, orderNumber.value, null);
  },
  enabled: computed(() => authStore.tenantId != null && orderNumber.value.length > 0),
});

const overview = computed(() => overviewQuery.data.value ?? null);

const overviewErrorMessage = computed(() => {
  const err = overviewQuery.error.value;
  return err instanceof Error ? err.message : 'Unable to load order overview.';
});

const totalPlacedQty = computed(() =>
  (overview.value?.items ?? []).reduce((sum, item) => sum + Number(item.placed_qty || 0), 0),
);

const totalUkGood = computed(() =>
  (overview.value?.items ?? []).reduce((sum, item) => sum + Number(item.uk_good_received || 0), 0),
);

const formatDateTime = (iso: string | null | undefined): string => {
  if (!iso) return '—';
  return formatAppDateTime(iso, '—');
};

const goBack = () => {
  if (window.history.length > 1) {
    router.back();
    return;
  }
  void router.push({ name: 'proxy-purchase-home-page', query: { tab: 'lines' } });
};
</script>
