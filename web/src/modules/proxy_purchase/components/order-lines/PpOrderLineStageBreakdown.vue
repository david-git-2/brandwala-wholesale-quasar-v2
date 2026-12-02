<template>
  <div class="pp-stage-breakdown row items-center q-gutter-xs no-wrap">
    <q-badge
      v-if="openComplaintQty > 0"
      color="negative"
      class="cursor-pointer"
      @click.stop="$emit('open-complaints')"
    >
      {{ openComplaintQty }} Open Complaint
      <q-tooltip>Click to view/resolve UK complaints</q-tooltip>
    </q-badge>

    <q-badge
      v-if="unplacedOpenQty > 0"
      color="grey-7"
      outline
    >
      {{ unplacedOpenQty }} Unplaced
    </q-badge>

    <q-badge
      v-if="ukPendingQty > 0"
      color="amber-8"
    >
      {{ ukPendingQty }} UK Pending
    </q-badge>

    <q-badge
      v-if="ukReadyQty > 0"
      color="positive"
    >
      {{ ukReadyQty }} UK Ready
    </q-badge>

    <q-badge
      v-if="inFlightQty > 0"
      color="info"
    >
      {{ inFlightQty }} In Flight
    </q-badge>

    <q-badge
      v-if="cancelledQty > 0"
      color="grey-6"
      outline
    >
      {{ cancelledQty }} Cancelled
    </q-badge>

    <q-badge
      v-if="ukRefundQty > 0"
      color="deep-orange-7"
      outline
    >
      {{ ukRefundQty }} Refunded
    </q-badge>

    <q-badge
      v-if="ukLostQty > 0"
      color="brown-6"
      outline
    >
      {{ ukLostQty }} UK Lost
    </q-badge>

    <q-btn
      flat
      dense
      round
      size="xs"
      icon="ph ph-info"
      color="grey-7"
      @click.stop="loadBreakdown"
    >
      <q-popup-proxy @before-show="loadBreakdown">
        <q-card style="min-width: 260px">
          <q-card-section class="q-pb-xs">
            <div class="text-subtitle2">Stage Breakdown (Needed: {{ breakdown?.needed_qty ?? neededQty }})</div>
          </q-card-section>
          <q-separator />
          <q-card-section v-if="loading" class="text-center q-pa-md">
            <q-spinner size="sm" color="primary" />
          </q-card-section>
          <q-list v-else-if="breakdown" dense class="q-py-xs">
            <q-item v-for="row in rows" :key="row.label" dense>
              <q-item-section>{{ row.label }}</q-item-section>
              <q-item-section side class="text-weight-medium">{{ row.value }}</q-item-section>
            </q-item>
          </q-list>
        </q-card>
      </q-popup-proxy>
    </q-btn>
  </div>
</template>

<script setup lang="ts">
import { computed, ref } from 'vue';
import { ppPurchaseRequestRepository } from '../../repositories/ppPurchaseRequestRepository';

const props = defineProps<{
  tenantId: number;
  orderLineId: number;
  neededQty: number;
  unplacedOpenQty?: number;
  ukPendingQty?: number;
  ukReadyQty?: number;
  inFlightQty?: number;
  openComplaintQty?: number;
  cancelledQty?: number;
  ukRefundQty?: number;
  ukLostQty?: number;
}>();

defineEmits<{
  (e: 'open-complaints'): void;
}>();

const loading = ref(false);
const breakdown = ref<Record<string, number> | null>(null);

const unplacedOpenQty = computed(() => props.unplacedOpenQty ?? 0);
const ukPendingQty = computed(() => props.ukPendingQty ?? 0);
const ukReadyQty = computed(() => props.ukReadyQty ?? 0);
const inFlightQty = computed(() => props.inFlightQty ?? 0);
const openComplaintQty = computed(() => props.openComplaintQty ?? 0);
const cancelledQty = computed(() => props.cancelledQty ?? 0);
const ukRefundQty = computed(() => props.ukRefundQty ?? 0);
const ukLostQty = computed(() => props.ukLostQty ?? 0);

const rows = computed(() => {
  const b = breakdown.value;
  if (!b) return [];
  return [
    { label: 'Unplaced Open', value: b.unplaced_open ?? 0 },
    { label: 'UK Pending', value: b.uk_pending ?? 0 },
    { label: 'Open Complaint', value: b.open_complaint ?? 0 },
    { label: 'UK Ready', value: b.uk_ready ?? 0 },
    { label: 'In Flight', value: b.in_flight ?? 0 },
    { label: 'BD Warehouse', value: b.bd_warehouse ?? 0 },
    { label: 'Packed', value: b.packed ?? 0 },
    { label: 'Delivered', value: b.delivered ?? 0 },
    { label: 'Cancelled', value: b.cancelled ?? 0 },
    { label: 'UK Refunded', value: b.uk_refund ?? 0 },
    { label: 'UK Lost', value: b.uk_lost ?? 0 },
    { label: 'Cargo Lost', value: b.cargo_lost ?? 0 },
    { label: 'Local Damaged', value: b.local_damaged ?? 0 },
    { label: 'Local Lost', value: b.local_lost ?? 0 },
  ].filter((r) => r.value > 0);
});

async function loadBreakdown() {
  if (loading.value) return;
  loading.value = true;
  try {
    breakdown.value = await ppPurchaseRequestRepository.getOrderLineStageBreakdown(
      props.tenantId,
      props.orderLineId,
    );
  } finally {
    loading.value = false;
  }
}
</script>
