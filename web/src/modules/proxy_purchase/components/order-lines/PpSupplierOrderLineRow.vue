<template>
  <div class="pp-supplier-order-line-row">
    <div class="pp-supplier-order-line-row__grid">
      <div
        v-if="selectable"
        class="pp-supplier-order-line-row__cell pp-supplier-order-line-row__cell--select"
        @click.stop
      >
        <q-checkbox
          dense
          :model-value="selected"
          :aria-label="`Select line ${line.id}`"
          @update:model-value="emit('toggle-select', line.id, Boolean($event))"
        />
      </div>
      <div class="pp-supplier-order-line-row__cell pp-supplier-order-line-row__cell--product">
        <div class="pp-supplier-order-line-row__product row items-center">
          <div class="pp-supplier-order-line-row__thumb shrink-0">
            <q-img
              v-if="line.image_url?.trim()"
              :src="line.image_url"
              ratio="1"
              class="pp-supplier-order-line-row__thumb-img"
            />
            <div v-else class="pp-supplier-order-line-row__thumb-placeholder">
              <q-icon name="ph ph-image" size="16px" color="grey-6" aria-hidden="true" />
            </div>
          </div>
          <div class="col min-width-0">
            <div class="pp-supplier-order-line-row__title text-weight-medium">
              {{ titleLabel }}
            </div>
            <div class="pp-supplier-order-line-row__meta row items-center wrap">
              <span class="pp-supplier-order-line-row__id">#{{ line.id }}</span>
              <span v-if="line.url.trim()" class="pp-supplier-order-line-row__dot" aria-hidden="true">·</span>
              <TfBtn
                v-if="line.url.trim()"
                variant="link"
                size="sm"
                :label="linkLabel"
                icon="ph ph-arrow-square-out"
                class="pp-supplier-order-line-row__link"
                :aria-label="`Open product link for line ${line.id}`"
                @click="openPpOrderLineUrl(line.url)"
              />
            </div>
          </div>
        </div>
      </div>

      <div class="pp-supplier-order-line-row__cell pp-supplier-order-line-row__cell--description">
        <div v-if="customerDescription" class="pp-supplier-order-line-row__description">
          {{ customerDescription }}
        </div>
        <span v-else class="pp-supplier-order-line-row__empty">—</span>
      </div>

      <div class="pp-supplier-order-line-row__cell pp-supplier-order-line-row__cell--store">
        <span v-if="storeLabel" class="pp-supplier-order-line-row__store-text">{{ storeLabel }}</span>
        <span v-else class="pp-supplier-order-line-row__empty">—</span>
      </div>

      <div
        class="pp-supplier-order-line-row__cell pp-supplier-order-line-row__cell--batches"
        @click.stop
      >
        <div class="pp-supplier-order-line-row__tracking-stack full-width">
          <div class="row items-center justify-between no-wrap q-gutter-x-xs pp-supplier-order-line-row__ordered-summary">
            <span class="text-caption text-grey-7">Ordered</span>
            <span class="font-mono text-caption text-weight-medium">
              {{ placedQtyDisplay === '' ? 0 : placedQtyDisplay }} / {{ line.needed_qty }}
            </span>
          </div>
          <PpOrderLineBatchesCell
            :batches="lineBatches"
            :needed-qty="line.needed_qty"
            :has-supplier="line.pp_supplier_group_id != null"
            :supplier-group-id="line.pp_supplier_group_id"
            :store-host="hostLabel"
            readonly
            show-trackers
          />
        </div>
      </div>

      <div
        class="pp-supplier-order-line-row__cell pp-supplier-order-line-row__cell--center pp-supplier-order-line-row__cell--price tf-num"
      >
        {{ custPriceLabel }}
      </div>

      <div
        class="pp-supplier-order-line-row__cell pp-supplier-order-line-row__cell--center pp-supplier-order-line-row__cell--price tf-num"
      >
        {{ webPriceLabel }}
      </div>

      <div
        class="pp-supplier-order-line-row__cell pp-supplier-order-line-row__cell--center pp-supplier-order-line-row__cell--placement"
        :class="ppPlacementCellClass(quantityStatus.statusKey)"
      >
        <div class="row items-center justify-center q-gutter-xs no-wrap">
          <TfStatusBadge
            :status="quantityStatus.statusKey"
            :label="quantityStatus.label"
          />
          <q-icon
            v-if="quantityStatus.warnings.length"
            name="ph ph-warning"
            color="warning"
            size="14px"
          >
            <q-tooltip>{{ quantityStatus.warnings.join(' | ') }}</q-tooltip>
          </q-icon>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed } from 'vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfStatusBadge from 'src/components/ui/TfStatusBadge.vue';
import PpOrderLineBatchesCell from './PpOrderLineBatchesCell.vue';
import { openPpOrderLineUrl, ppOrderLineHostLabel } from '../../utils/ppOrderLineUrl';
import { derivePpLineQuantityStatus } from '../../utils/ppOrderLineQuantityStatus';
import { ppPlacementCellClass } from '../../utils/ppOrderLineSelectTones';
import { ppOrderLineCheckoutWebPrice } from '../../utils/ppOrderLineWebPrice';
import type { PpOrderLine, PpSupplierOrderLineUpdatePayload } from '../../types/ppPurchaseRequest';

const props = withDefaults(
  defineProps<{
    line: PpOrderLine;
    updating?: boolean;
    selectable?: boolean;
    selected?: boolean;
  }>(),
  { updating: false, selectable: false, selected: false },
);

const emit = defineEmits<{
  patch: [payload: PpSupplierOrderLineUpdatePayload];
  'toggle-select': [lineId: number, selected: boolean];
}>();

const lineBatches = computed(() => props.line.purchase_batches ?? []);
const quantityStatus = computed(() => derivePpLineQuantityStatus(props.line));

const hostLabel = computed(() => ppOrderLineHostLabel(props.line.url));
const storeLabel = computed(() => hostLabel.value);

const titleLabel = computed(() => {
  const name = props.line.product_name?.trim();
  if (name) return name;
  return hostLabel.value || '—';
});

const linkLabel = computed(() => {
  const host = hostLabel.value;
  if (!host) return 'View link';
  if (!props.line.product_name?.trim()) return 'View link';
  return host;
});

const formatPrice = (price: number | null | undefined): string => {
  if (price == null || Number.isNaN(Number(price))) return '—';
  return Number(price).toLocaleString(undefined, {
    minimumFractionDigits: 0,
    maximumFractionDigits: 2,
  });
};

const custPriceLabel = computed(() => formatPrice(props.line.unit_price));

const webPriceLabel = computed(() => {
  const web = ppOrderLineCheckoutWebPrice(props.line);
  return web == null ? '—' : formatPrice(web);
});

const customerDescription = computed(() => props.line.description?.trim() || '');

const placedQtyDisplay = computed(() => {
  if (lineBatches.value.length > 0) {
    return lineBatches.value.reduce((sum, b) => sum + b.placed_qty, 0);
  }
  return props.line.placed_qty == null ? '' : props.line.placed_qty;
});

</script>

<style scoped>
.pp-supplier-order-line-row {
  min-width: 0;
}

.pp-supplier-order-line-row__grid {
  min-width: 0;
}

.pp-supplier-order-line-row__cell {
  min-width: 0;
  padding: 0.4rem 0.5rem;
  border-right: 1px solid var(--tf-neutral-border);
  font-size: 12px;
  color: var(--tf-neutral-ink);
  align-self: stretch;
  display: flex;
  align-items: center;
}

.pp-supplier-order-line-row__cell--center {
  justify-content: center;
  text-align: center;
}

.pp-supplier-order-line-row__cell:last-child {
  border-right: none;
}

.pp-supplier-order-line-row__cell--product {
  align-items: center;
}

.pp-supplier-order-line-row__product {
  gap: 0.5rem;
  width: 100%;
}

.pp-supplier-order-line-row__thumb {
  width: 1in;
  flex-shrink: 0;
}

.pp-supplier-order-line-row__thumb-img,
.pp-supplier-order-line-row__thumb-placeholder {
  width: 1in;
  height: 1in;
  border-radius: 4px;
  overflow: hidden;
  border: 1px solid var(--tf-neutral-border);
}

.pp-supplier-order-line-row__thumb-placeholder {
  display: flex;
  align-items: center;
  justify-content: center;
  background: var(--tf-disabled-bg);
}

.pp-supplier-order-line-row__title {
  line-height: 1.25;
  word-break: break-word;
}

.pp-supplier-order-line-row__meta {
  gap: 0.25rem;
  margin-top: 0.15rem;
  color: var(--tf-neutral-muted);
  font-size: 11px;
}

.pp-supplier-order-line-row__description,
.pp-supplier-order-line-row__store-text {
  word-break: break-word;
}

.pp-supplier-order-line-row__empty {
  color: var(--tf-neutral-muted);
}

.pp-supplier-order-line-row__cell--batches {
  flex-direction: column;
  align-items: stretch;
  justify-content: center;
  padding: 0.3rem 0.35rem;
  min-width: 0;
}

.pp-supplier-order-line-row__tracking-stack {
  display: flex;
  flex-direction: column;
  gap: 3px;
  width: 100%;
  min-width: 0;
}

.pp-supplier-order-line-row__ordered-summary {
  padding: 2px 4px;
  border-radius: 4px;
  background: var(--tf-disabled-bg);
}

.pp-supplier-order-line-row__cell--batches :deep(.pp-order-line-batches-cell) {
  min-width: 0;
  max-width: 100%;
}

.pp-supplier-order-line-row__cell--batches :deep(.pp-order-line-batches-cell__branch) {
  grid-template-columns: minmax(0, 1fr) minmax(0, 1fr);
}

.pp-supplier-order-line-row__uk-qty-input {
  flex: 1 1 0;
  min-width: 3.5rem;
}

.pp-supplier-order-line-row__cell--placement {
  padding: 0.35rem;
  overflow: hidden;
}
</style>