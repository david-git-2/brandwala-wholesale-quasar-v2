<template>
  <q-drawer
    :model-value="modelValue"
    side="right"
    overlay
    bordered
    :width="520"
    @update:model-value="$emit('update:modelValue', $event)"
  >
    <div class="column full-height">
      <div class="row items-center justify-between q-pa-md bg-grey-2">
        <div>
          <div class="text-subtitle1 text-weight-bold">UK Complaints &amp; Resolutions</div>
          <div class="text-caption text-grey-7">
            Brandwala owns resolutions, liability party, and Store AP credit notes
          </div>
        </div>
        <q-btn flat round dense icon="close" @click="$emit('update:modelValue', false)" aria-label="Close" />
      </div>

      <q-separator />

      <!-- Filters -->
      <div class="row q-col-gutter-sm q-pa-sm bg-grey-1">
        <div class="col-6">
          <q-select
            v-model="statusFilter"
            :options="['open', 'resolved']"
            label="Status"
            dense
            outlined
            clearable
            @update:model-value="loadComplaints"
          />
        </div>
        <div class="col-6">
          <q-select
            v-model="issueTypeFilter"
            :options="['missing', 'damaged', 'wrong_item', 'parcel_lost', 'store_cancelled_post_checkout']"
            label="Issue Type"
            dense
            outlined
            clearable
            @update:model-value="loadComplaints"
          />
        </div>
      </div>

      <q-separator />

      <q-scroll-area class="col">
        <div v-if="loading" class="text-center q-pa-lg">
          <q-spinner color="primary" size="md" />
        </div>

        <div v-else-if="complaints.length === 0" class="text-center text-grey-6 q-pa-lg">
          No complaints found for the current filters.
        </div>

        <q-list v-else separator>
          <q-item v-for="c in complaints" :key="String(c.id)" class="column q-pa-md">
            <div class="row items-center justify-between full-width q-mb-xs">
              <div class="row items-center q-gutter-xs">
                <q-badge :color="c.status === 'open' ? 'negative' : 'positive'">
                  {{ c.status }}
                </q-badge>
                <q-badge color="primary" outline>{{ c.issue_type }}</q-badge>
                <span class="text-weight-medium">Qty: {{ c.qty }}</span>
              </div>
              <span class="text-caption text-grey-7">#{{ c.id }} · Order {{ c.origin_order_number || '—' }}</span>
            </div>

            <div class="text-body2 text-weight-medium q-mb-xs">{{ c.product_name }}</div>
            <div v-if="c.comment" class="text-caption text-grey-8 q-mb-xs">
              Note: {{ c.comment }}
            </div>
            <div v-if="c.return_tracking_number" class="text-caption text-grey-7 q-mb-xs">
              Return Tracking: {{ c.return_tracking_number }} ({{ c.return_status || 'pending' }})
            </div>

            <div v-if="c.status === 'open'" class="row q-gutter-xs q-mt-xs">
              <q-btn
                size="sm"
                color="primary"
                label="Resolve"
                @click="openResolveDialog(c)"
              />
            </div>

            <div v-else class="row items-center justify-between q-mt-xs text-caption text-grey-8">
              <span>
                Resolved: <strong>{{ c.resolution }}</strong>
                <template v-if="c.liability_party"> · Liability: {{ c.liability_party }}</template>
                <template v-if="c.refunded_amount != null"> · Refund: {{ c.refunded_amount }}</template>
              </span>
              <q-btn
                v-if="c.liability_party === 'store' || c.liability_party === 'uk_supplier'"
                size="xs"
                flat
                color="secondary"
                label="Issue AP Credit Note"
                @click="issueCreditNote(c)"
              />
            </div>
          </q-item>
        </q-list>
      </q-scroll-area>
    </div>

    <!-- Resolution Dialog -->
    <q-dialog v-model="resolveDialogOpen">
      <q-card style="min-width: 400px">
        <q-card-section class="text-subtitle1 text-weight-bold">
          Resolve Complaint #{{ activeComplaint?.id }}
        </q-card-section>
        <q-card-section class="q-gutter-sm">
          <q-select
            v-model="resolveForm.resolution"
            :options="['replaced', 'refunded', 'written_off']"
            label="Resolution"
            outlined
            dense
          />
          <q-select
            v-model="resolveForm.liability_party"
            :options="['store', 'uk_supplier', 'brandwala']"
            label="Liability Party"
            outlined
            dense
          />
          <q-input
            v-if="resolveForm.resolution === 'refunded'"
            v-model.number="resolveForm.refunded_amount"
            type="number"
            step="0.0001"
            label="Refunded Amount (Source Currency)"
            outlined
            dense
            hint="Pre-filled with qty × web_purchase_price; override for promo splits"
          />
          <q-input
            v-model="resolveForm.comment"
            label="Resolution Note"
            type="textarea"
            rows="2"
            outlined
            dense
          />

          <q-banner
            v-if="resolveForm.resolution === 'refunded' || (resolveForm.resolution === 'written_off' && resolveForm.liability_party === 'uk_supplier')"
            dense
            class="bg-blue-1 text-blue-9"
          >
            AP Impact Preview: Draft Store AP Bills can be updated in place; Posted/Paid Store AP Bills will require an AP Vendor Credit Note.
          </q-banner>
        </q-card-section>
        <q-card-actions align="right">
          <q-btn flat label="Cancel" v-close-popup />
          <q-btn
            color="primary"
            label="Confirm Resolution"
            :loading="saving"
            @click="submitResolution"
          />
        </q-card-actions>
      </q-card>
    </q-dialog>
  </q-drawer>
</template>

<script setup lang="ts">
import { ref, watch } from 'vue';
import { useQuasar } from 'quasar';
import { ppPurchaseRequestRepository } from '../repositories/ppPurchaseRequestRepository';

const props = defineProps<{
  modelValue: boolean;
  tenantId: number;
  orderLineId?: number | null;
}>();

const emit = defineEmits<{
  (e: 'update:modelValue', val: boolean): void;
  (e: 'resolved'): void;
}>();

const $q = useQuasar();
const loading = ref(false);
const saving = ref(false);
const complaints = ref<Array<Record<string, unknown>>>([]);
const statusFilter = ref<'open' | 'resolved' | null>('open');
const issueTypeFilter = ref<string | null>(null);

const resolveDialogOpen = ref(false);
const activeComplaint = ref<Record<string, unknown> | null>(null);
const resolveForm = ref<{
  resolution: 'replaced' | 'refunded' | 'written_off';
  liability_party: 'store' | 'uk_supplier' | 'brandwala';
  refunded_amount: number | null;
  comment: string;
}>({
  resolution: 'refunded',
  liability_party: 'store',
  refunded_amount: null,
  comment: '',
});

async function loadComplaints() {
  if (!props.tenantId) return;
  loading.value = true;
  try {
    complaints.value = await ppPurchaseRequestRepository.listUkComplaints(props.tenantId, {
      status: statusFilter.value,
      issueType: issueTypeFilter.value,
      orderLineId: props.orderLineId ?? null,
    });
  } finally {
    loading.value = false;
  }
}

watch(
  () => [props.modelValue, props.orderLineId],
  ([open]) => {
    if (open) void loadComplaints();
  },
  { immediate: true },
);

function openResolveDialog(c: Record<string, unknown>) {
  activeComplaint.value = c;
  const qty = Number(c.qty ?? 0);
  const price = Number(c.web_purchase_price ?? 0);
  resolveForm.value = {
    resolution: 'refunded',
    liability_party: (c.liability_party as 'store' | 'uk_supplier' | 'brandwala') ?? 'store',
    refunded_amount: Number((qty * price).toFixed(4)),
    comment: '',
  };
  resolveDialogOpen.value = true;
}

async function submitResolution() {
  if (!activeComplaint.value) return;
  saving.value = true;
  try {
    await ppPurchaseRequestRepository.resolveUkComplaint(
      props.tenantId,
      Number(activeComplaint.value.id),
      resolveForm.value.resolution,
      resolveForm.value.liability_party,
      resolveForm.value.resolution === 'refunded' ? resolveForm.value.refunded_amount : null,
      resolveForm.value.comment || null,
    );
    $q.notify({ type: 'positive', message: 'Complaint resolved' });
    resolveDialogOpen.value = false;
    await loadComplaints();
    emit('resolved');
  } catch (err) {
    $q.notify({ type: 'negative', message: (err as Error).message });
  } finally {
    saving.value = false;
  }
}

async function issueCreditNote(c: Record<string, unknown>) {
  try {
    await ppPurchaseRequestRepository.createApVendorCreditNote(
      props.tenantId,
      Number(c.id),
      c.refunded_amount != null ? Number(c.refunded_amount) : null,
    );
    $q.notify({ type: 'positive', message: 'AP Vendor Credit Note recorded' });
    await loadComplaints();
  } catch (err) {
    $q.notify({ type: 'negative', message: (err as Error).message });
  }
}
</script>
