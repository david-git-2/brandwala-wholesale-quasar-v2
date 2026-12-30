<template>
  <TfSkeletonRows v-if="loading" :rows="4" :cols="1" />
  <template v-else-if="bundleDetail">
    <div class="row items-center justify-between q-gutter-sm q-pb-sm wrap">
      <div class="row items-center q-gutter-xs">
        <span class="text-h6 font-mono">{{ bundleDetail.bundle.bundle_no }}</span>
        <span v-if="bundleDetail.bundle.title" class="text-subtitle1">
          — {{ bundleDetail.bundle.title }}
        </span>
        <TfStatusBadge
          :status="bundleDetail.bundle.status"
          :label="bundleDetail.bundle.status"
        />
      </div>
      <div class="row items-center q-gutter-xs">
        <TfBtn
          variant="secondary"
          size="sm"
          icon="ph ph-file-pdf"
          label="Download PDF"
          :loading="downloadingBundlePdf"
          :disable="sortedBundleBills.length === 0"
          @click="$emit('download-pdf')"
        />
        <TfBtn
          v-if="bundleDetail.bundle.status === 'open'"
          variant="primary"
          size="sm"
          icon="ph ph-airplane-takeoff"
          label="Create AR Cargo Bill"
          @click="$emit('create-cargo')"
        />
        <TfBtn
          v-if="bundleDetail.bundle.status === 'open'"
          variant="tertiary"
          size="sm"
          icon="ph ph-lock-simple"
          label="Close bundle"
          :loading="updatingStatus"
          @click="$emit('update-status', 'closed')"
        />
        <TfBtn
          v-else-if="bundleDetail.bundle.status === 'closed'"
          variant="tertiary"
          size="sm"
          icon="ph ph-lock-simple-open"
          label="Reopen"
          :loading="updatingStatus"
          @click="$emit('update-status', 'open')"
        />
      </div>
    </div>
    <q-separator />

    <div class="row q-gutter-lg text-body2 q-py-sm">
      <span>
        Bills: <strong class="font-mono">{{ bundleDetail.summary.bill_count }}</strong>
      </span>
      <span>
        Total:
        <strong class="font-mono">
          {{ bundleDetail.bundle.currency_code }} {{ bundleDetail.summary.total_amount.toFixed(2) }}
        </strong>
      </span>
      <span>
        Paid:
        <strong class="font-mono">
          {{ bundleDetail.bundle.currency_code }} {{ bundleDetail.summary.paid_amount.toFixed(2) }}
        </strong>
      </span>
      <span>
        Due:
        <strong class="font-mono">
          {{ bundleDetail.bundle.currency_code }} {{ bundleDetail.summary.due_amount.toFixed(2) }}
        </strong>
      </span>
    </div>

    <PpBundlePackingCard
      v-if="tenantId != null"
      :tenant-id="tenantId"
      :bundle-id="bundleDetail.bundle.id"
      :bundle-status="bundleDetail.bundle.status"
      @changed="$emit('packing-changed')"
    />

    <q-card flat bordered class="tf-ar-bills__card-wrap">
      <div class="row items-center justify-between q-px-md q-py-xs tf-ar-bills__section-header">
        <div class="row items-center q-gutter-xs">
          <q-icon name="ph ph-receipt" size="16px" />
          <span class="text-subtitle2">Bundled Bills ({{ bundleDetail.bills.length }})</span>
        </div>
        <TfBtn
          v-if="bundleDraftBillIds.length > 0"
          variant="primary"
          size="sm"
          icon="ph ph-check-circle"
          :label="bundleDraftBillIds.length > 1 ? `Issue all (${bundleDraftBillIds.length})` : 'Issue draft'"
          :loading="issuingBills"
          data-test="bundle-issue-all-btn"
          @click="
            $emit(
              'issue-bills',
              bundleDraftBillIds,
              bundleDraftBillIds.length === 1
                ? `draft bill #${bundleDraftBillIds[0]}`
                : `${bundleDraftBillIds.length} draft bills in this bundle`,
            )
          "
        />
      </div>
      <q-separator />
      <div v-if="bundleDetail.bills.length > 0" class="tf-ar-bills__table-scroll">
        <q-markup-table flat dense>
          <thead>
            <tr>
              <th class="text-left">Invoice #</th>
              <th class="text-left">Type</th>
              <th class="text-left">Store / Order</th>
              <th class="text-left">Status</th>
              <th class="text-right">Total</th>
              <th class="text-right">Due</th>
              <th class="text-right" />
            </tr>
          </thead>
          <tbody>
            <tr v-for="item in sortedBundleBills" :key="item.bill_id">
              <td class="font-mono">
                <a
                  href="javascript:void(0)"
                  class="text-primary text-weight-medium"
                  @click="$emit('open-bill-new-tab', item.bill_id)"
                >
                  {{ item.invoice_no || `#${item.bill_id}` }}
                </a>
              </td>
              <td>
                <span
                  v-if="item.kind === 'proxy_purchase_ar_cargo'"
                  class="tf-ar-bills__kpi-pill tf-ar-bills__kpi-pill--due tf-ar-bills__kpi-pill--sm"
                >
                  AR Cargo
                </span>
                <span v-else class="text-caption tf-ar-bills__muted">AR Product</span>
              </td>
              <td>
                <q-badge
                  v-if="item.kind === 'proxy_purchase_ar' && item.meta?.pp_store_host"
                  outline
                  color="primary"
                  class="font-mono"
                  :label="`${String(item.meta.pp_store_host)} · ${
                    item.meta.pp_origin_order_number === 'NO_ORDER'
                      ? 'No Order #'
                      : `#${String(item.meta.pp_origin_order_number ?? '')}`
                  }`"
                />
                <span v-else class="text-caption tf-ar-bills__muted">—</span>
              </td>
              <td>
                <TfStatusBadge :status="item.status" :label="item.status" />
              </td>
              <td class="text-right font-mono">
                {{ item.currency_code }} {{ item.total_amount.toFixed(2) }}
              </td>
              <td class="text-right font-mono">
                {{ item.currency_code }} {{ item.due_amount.toFixed(2) }}
              </td>
              <td class="text-right">
                <div class="row items-center justify-end no-wrap q-gutter-xs">
                  <TfBtn
                    variant="icon"
                    size="sm"
                    icon="ph ph-arrow-square-out"
                    aria-label="Details"
                    @click="$emit('open-bill', item.bill_id)"
                  >
                    <q-tooltip>View bill details</q-tooltip>
                  </TfBtn>
                  <TfBtn
                    v-if="item.status === 'draft'"
                    variant="icon"
                    color="positive"
                    size="sm"
                    icon="ph ph-check-circle"
                    aria-label="Issue"
                    :loading="issuingBills"
                    data-test="bundle-issue-bill-btn"
                    @click="$emit('issue-bills', [item.bill_id], item.invoice_no || `#${item.bill_id}`)"
                  >
                    <q-tooltip>Issue bill</q-tooltip>
                  </TfBtn>
                  <TfBtn
                    v-if="item.status === 'draft'"
                    variant="icon"
                    color="primary"
                    size="sm"
                    icon="ph ph-pencil-simple"
                    aria-label="Edit"
                    @click="$emit('edit-bill', item.bill_id)"
                  >
                    <q-tooltip>Edit draft bill</q-tooltip>
                  </TfBtn>
                  <TfBtn
                    v-if="item.status === 'draft'"
                    variant="icon"
                    color="negative"
                    size="sm"
                    icon="ph ph-trash"
                    aria-label="Delete"
                    :loading="deletingDraft"
                    @click="$emit('delete-draft', item.bill_id)"
                  >
                    <q-tooltip>Delete draft bill</q-tooltip>
                  </TfBtn>
                  <TfBtn
                    v-if="bundleDetail.bundle.status === 'open'"
                    variant="icon"
                    size="sm"
                    icon="ph ph-link-break"
                    aria-label="Remove"
                    :loading="removingBill"
                    @click="$emit('remove-bill', item.bill_id)"
                  >
                    <q-tooltip>Remove from bundle</q-tooltip>
                  </TfBtn>
                </div>
              </td>
            </tr>
          </tbody>
        </q-markup-table>
      </div>
      <TfEmptyState
        v-else
        icon="ph ph-paperclip"
        title="Bundle is empty"
        message="Assign AR product bills from Store Orders or click Create AR Cargo Bill above."
        class="q-pa-lg"
      />
    </q-card>
  </template>
</template>

<script setup lang="ts">
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';
import TfSkeletonRows from 'src/components/ui/TfSkeletonRows.vue';
import TfStatusBadge from 'src/components/ui/TfStatusBadge.vue';
import type { KernelBillBundleDetail } from 'src/modules/finance/submodules/bills_pays/repositories/billBundleRepository';
import PpBundlePackingCard from '../PpBundlePackingCard.vue';

defineProps<{
  loading: boolean;
  tenantId: number | null;
  bundleDetail: KernelBillBundleDetail | null;
  sortedBundleBills: KernelBillBundleDetail['bills'];
  bundleDraftBillIds: number[];
  downloadingBundlePdf: boolean;
  updatingStatus: boolean;
  issuingBills: boolean;
  deletingDraft: boolean;
  removingBill: boolean;
}>();

defineEmits<{
  (e: 'download-pdf'): void;
  (e: 'create-cargo'): void;
  (e: 'update-status', status: 'open' | 'closed'): void;
  (e: 'packing-changed'): void;
  (e: 'issue-bills', billIds: number[], label: string): void;
  (e: 'open-bill-new-tab', billId: number): void;
  (e: 'open-bill', billId: number): void;
  (e: 'edit-bill', billId: number): void;
  (e: 'delete-draft', billId: number): void;
  (e: 'remove-bill', billId: number): void;
}>();
</script>
