<template>
  <div class="warehouse-list-item">
    <div class="warehouse-list-thumb shrink-0">
      <q-avatar
        square
        class="warehouse-list-thumb__avatar avatar-soft-sq bg-grey-2 border-grey overflow-hidden"
      >
        <SmartImage
          :src="row.image_url"
          :alt="row.item_name"
          class="warehouse-list-thumb__img"
          :enable-edit="false"
        />
      </q-avatar>
    </div>
    <div class="warehouse-list-info">
      <div class="warehouse-title-line">
        <span class="warehouse-name">{{ row.item_name }}</span>
      </div>
      <div class="warehouse-meta-line">
        <span
          class="meta-item font-mono warehouse-sku-badge cursor-pointer"
          @click.stop="emit('copy-code', stockSku)"
        >
          {{ stockSku }}
          <q-tooltip>Copy SKU</q-tooltip>
        </span>
        <span v-if="row.product_code || row.barcode || row.shipment_name" class="meta-dot">·</span>
        <span v-if="row.product_code" class="meta-item font-mono">{{ row.product_code }}</span>
        <span v-if="row.product_code && row.barcode" class="meta-dot">·</span>
        <span v-if="row.barcode" class="meta-item font-mono">{{ row.barcode }}</span>
        <span v-if="(row.product_code || row.barcode) && row.shipment_name" class="meta-dot">·</span>
        <span v-if="row.shipment_name" class="meta-item">{{ row.shipment_name }}</span>
        <span v-if="row.shipment_status" class="meta-dot">·</span>
        <span v-if="row.shipment_status" class="meta-item">{{ shipmentStatusLabel }}</span>
      </div>
      <div class="warehouse-meta-line warehouse-meta-line--secondary">
        <span v-if="row.outcome_reason" class="meta-item meta-inbound">
          Received: {{ outcomeLabel }}
        </span>
        <span v-if="row.outcome_reason" class="meta-dot">·</span>
        <span class="meta-item">Condition: {{ gradeLabel }}</span>
        <span class="meta-dot">·</span>
        <span class="meta-item">Sell: {{ availabilityLabel }}</span>
        <span class="meta-dot">·</span>
        <q-icon name="ph ph-map-pin" size="11px" color="grey-6" class="shrink-0" />
        <span class="meta-item">
          {{ row.location_name || (row.location_id ? `#${row.location_id}` : '—') }}
        </span>
        <template v-if="row.availability === 'held'">
          <span class="meta-dot">·</span>
          <span class="meta-item text-warning text-weight-medium">
            <template v-if="holdRefLabel">Held by: {{ holdRefLabel }}</template>
            <template v-else>Held: No active bill/order</template>
          </span>
        </template>
      </div>
    </div>
    <div class="warehouse-list-aside">
      <div class="warehouse-metric warehouse-metric--cost font-mono">
        <div class="row items-center justify-center no-wrap q-gutter-x-xs">
          <div class="warehouse-unit-cost text-weight-bold">{{ unitCostLabel }}</div>
          <q-btn
            flat
            round
            dense
            icon="ph ph-info"
            size="xs"
            color="grey-7"
            aria-label="Unit cost details"
            @click.stop="emit('cost-detail', row)"
          >
            <q-tooltip>Cost &amp; shipment details</q-tooltip>
          </q-btn>
        </div>
        <div class="text-caption tf-text-muted" style="font-size: 10px">T: {{ lineTotalLabel }}</div>
      </div>
      <div class="warehouse-metric warehouse-metric--qty font-mono text-weight-bold">
        {{ row.quantity }}
      </div>
      <div v-if="!readOnly" class="warehouse-list-actions row items-center no-wrap q-gutter-x-xs">
        <q-btn
          flat
          round
          dense
          icon="ph ph-barcode"
          size="sm"
          color="grey-7"
          aria-label="Print stock label"
          @click.stop="emit('print-label', row)"
        >
          <q-tooltip>Print stock label</q-tooltip>
        </q-btn>
        <q-btn
          flat
          round
          dense
          icon="ph ph-map-pin-line"
          size="sm"
          color="grey-7"
          @click.stop="emit('location', row)"
          aria-label="Stock location"
        >
          <q-tooltip>Stock location</q-tooltip>
        </q-btn>
        <q-btn
          flat
          round
          dense
          icon="ph ph-tag"
          size="sm"
          color="grey-7"
          @click.stop="emit('condition', row)"
          aria-label="Condition &amp; sell status"
        >
          <q-tooltip>Condition & sell status</q-tooltip>
        </q-btn>
        <q-btn
          v-if="row.product_code"
          flat
          round
          dense
          icon="ph ph-copy"
          size="sm"
          color="grey-7"
          @click.stop="emit('copy-code', row.product_code!)"
          aria-label="Copy code"
        >
          <q-tooltip>Copy code</q-tooltip>
        </q-btn>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed } from 'vue';
import SmartImage from 'src/components/SmartImage.vue';
import type { GlobalStock } from '../repositories/globalStockRepository';
import { formatGlobalStockSku } from '../utils/globalStockSku';

const props = defineProps<{
  row: GlobalStock;
  readOnly?: boolean;
  gradeLabel: string;
  availabilityLabel: string;
  shipmentStatusLabel: string;
  outcomeLabel: string;
  unitCostLabel: string;
  lineTotalLabel: string;
}>();

const stockSku = computed(
  () =>
    props.row.stock_sku?.trim() ||
    formatGlobalStockSku({
      id: props.row.id,
      shipment_id: props.row.shipment_id,
      product_id: props.row.product_id ?? null,
      shipment_item_id: props.row.shipment_item_id,
      grade_slug: props.row.grade_slug ?? null,
      grade_name: props.row.grade_name ?? props.gradeLabel,
      grade_tag_id: props.row.grade_tag_id ?? null,
    }),
);

const holdRefLabel = computed(() => {
  const refs = props.row.hold_refs ?? [];
  if (!refs.length) return '';
  return refs.map((r) => `${r.label} (${r.qty})`).join(', ');
});

const emit = defineEmits<{
  location: [row: GlobalStock];
  condition: [row: GlobalStock];
  'copy-code': [code: string];
  'cost-detail': [row: GlobalStock];
  'print-label': [row: GlobalStock];
}>();
</script>

<style scoped>
.warehouse-list-item {
  display: flex;
  align-items: center;
  gap: 0.65rem;
  padding: 0.55rem 1rem;
  border-bottom: 1px solid var(--tf-neutral-border, #f1f5f9);
  transition: background 0.15s ease;
  min-height: calc(1in + 8px);
}

.warehouse-list-item:hover {
  background: var(--tf-hover-bg);
}

.border-grey {
  border: 1px solid var(--tf-neutral-border, #e2e8f0);
  border-radius: 8px;
}

.avatar-soft-sq {
  border-radius: 6px;
}

.warehouse-list-thumb__avatar {
  width: 1in;
  height: 1in;
  font-size: 1in;
}

.warehouse-list-thumb :deep(.warehouse-list-thumb__img),
.warehouse-list-thumb :deep(.smart-image-wrapper) {
  display: block;
  width: 100%;
  height: 100%;
}

.warehouse-list-thumb :deep(.smart-image__img),
.warehouse-list-thumb :deep(img) {
  width: 100%;
  height: 100%;
  object-fit: contain;
}

.warehouse-list-thumb :deep(.smart-image__fallback) {
  display: flex;
  align-items: center;
  justify-content: center;
  padding: 2px;
}

.warehouse-list-info {
  display: flex;
  flex-direction: column;
  gap: 2px;
  min-width: 0;
  flex: 1 1 auto;
}

.warehouse-name {
  font-size: 13px;
  font-weight: 600;
  color: var(--tf-neutral-ink, #1e293b);
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}

.warehouse-meta-line {
  display: flex;
  align-items: center;
  flex-wrap: wrap;
  gap: 4px 6px;
  font-size: 11.5px;
  color: var(--tf-neutral-muted, #64748b);
}

.warehouse-meta-line--secondary {
  font-size: 11px;
}

.warehouse-sku-badge {
  color: var(--q-primary, #1976d2);
  font-weight: 600;
}

.meta-inbound {
  color: var(--tf-info, #2563eb);
  font-weight: 500;
}

.meta-dot {
  color: #94a3b8;
}

.warehouse-list-aside {
  display: flex;
  align-items: center;
  gap: 0.5rem;
  flex-shrink: 0;
}

.warehouse-metric {
  text-align: center;
  padding: 2px 4px;
  min-width: 72px;
}

.warehouse-metric--cost {
  color: var(--tf-neutral-ink, #1e293b);
}

.warehouse-metric--qty {
  font-size: 18px;
  font-weight: 700;
  min-width: 1in;
  color: var(--tf-neutral-ink, #1e293b);
}

.warehouse-unit-cost {
  font-size: 18px;
  line-height: 1.1;
}
</style>
