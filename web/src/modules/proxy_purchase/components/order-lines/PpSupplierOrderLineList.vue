<template>
  <div class="pp-supplier-order-line-table column no-wrap col min-h-0">
    <div class="pp-supplier-order-line-table__card column col min-h-0 no-wrap overflow-hidden">
      <div
        ref="tableScrollRef"
        class="pp-supplier-order-line-table__scroll col min-h-0 hide-native-scrollbar"
      >
        <div class="pp-supplier-order-line-table__sheet">
          <div class="pp-supplier-order-line-table__head pp-supplier-order-line-table__grid" aria-hidden="true">
            <span class="text-center"> </span>
            <span class="pp-supplier-order-line-table__head-product">Product</span>
            <span class="pp-supplier-order-line-table__head-text">Description</span>
            <span class="text-center">Store</span>
            <span class="text-center">Orders &amp; Parcels</span>
            <span class="text-center">Cust Price</span>
            <span class="text-center">Web Price</span>
            <span class="text-center">Status</span>
          </div>
          <template v-for="block in lineBlocks" :key="block.key">
            <div class="pp-supplier-order-line-table__group-head">
              {{ block.label }}
            </div>
            <div
              v-for="line in block.lines"
              :key="line.id"
              class="pp-supplier-order-line-table__body-row"
            >
              <PpSupplierOrderLineRow
                :line="line"
                :updating="updatingLineId === line.id"
                selectable
                :selected="selectedLineIds.has(line.id)"
                @patch="emit('patch', $event)"
                @toggle-select="onToggleSelect"
              />
            </div>
          </template>
          <div
            v-if="hasMore || loadingMore"
            ref="loadMoreSentinelRef"
            class="row items-center justify-center q-py-sm"
          >
            <q-spinner-dots v-if="loadingMore" size="24px" color="primary" />
          </div>
        </div>
      </div>
      <ExcelTableScrollFooter
        ref="scrollFooterRef"
        class="pp-supplier-order-line-table__scroll-footer shrink-0"
        :get-scroll-container="getTableScrollContainer"
      />
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed, onBeforeUnmount, ref, watch } from 'vue';
import '../../styles/ppOrderLinePlacementTones.css';
import '../../styles/ppSupplierOrderLineGrid.css';
import ExcelTableScrollFooter from 'src/components/ui/ExcelTableScrollFooter.vue';
import type { PpOrderLine, PpSupplierOrderLineUpdatePayload } from '../../types/ppPurchaseRequest';
import { groupPpOrderLinesByStoreHost } from '../../utils/ppOrderLineGrouping';
import PpSupplierOrderLineRow from './PpSupplierOrderLineRow.vue';

const props = withDefaults(
  defineProps<{
    lines: PpOrderLine[];
    updatingLineId?: number | null;
    selectedLineIds: ReadonlySet<number>;
    hasMore?: boolean;
    loadingMore?: boolean;
  }>(),
  {
    updatingLineId: null,
    hasMore: false,
    loadingMore: false,
  },
);

const emit = defineEmits<{
  patch: [payload: PpSupplierOrderLineUpdatePayload];
  'update:selectedLineIds': [value: Set<number>];
  'load-more': [];
}>();

const onToggleSelect = (lineId: number, selected: boolean) => {
  const next = new Set(props.selectedLineIds);
  if (selected) next.add(lineId);
  else next.delete(lineId);
  emit('update:selectedLineIds', next);
};

const lineBlocks = computed(() => groupPpOrderLinesByStoreHost(props.lines));

const tableScrollRef = ref<HTMLElement | null>(null);
const scrollFooterRef = ref<InstanceType<typeof ExcelTableScrollFooter> | null>(null);

const getTableScrollContainer = () => tableScrollRef.value;

const loadMoreSentinelRef = ref<HTMLElement | null>(null);
let scrollObserver: IntersectionObserver | null = null;

function setupScrollObserver() {
  scrollObserver?.disconnect();
  scrollObserver = null;
  if (!loadMoreSentinelRef.value || typeof IntersectionObserver === 'undefined') return;
  scrollObserver = new IntersectionObserver(
    (entries) => {
      if (entries.some((e) => e.isIntersecting) && props.hasMore && !props.loadingMore) {
        emit('load-more');
      }
    },
    { root: tableScrollRef.value, rootMargin: '200px' },
  );
  scrollObserver.observe(loadMoreSentinelRef.value);
}

watch(
  [loadMoreSentinelRef, () => props.hasMore],
  () => {
    setupScrollObserver();
  },
  { flush: 'post' },
);

onBeforeUnmount(() => {
  scrollObserver?.disconnect();
  scrollObserver = null;
});

watch(
  () => props.lines.map((line) => line.id).join(','),
  () => {
    requestAnimationFrame(() => scrollFooterRef.value?.updateThumb?.());
  },
);
</script>

<style scoped>
.pp-supplier-order-line-table {
  flex: 1 1 0%;
  min-width: 0;
  min-height: 0;
}

.pp-supplier-order-line-table__scroll {
  flex: 1 1 0%;
  width: 100%;
  max-width: 100%;
  min-width: 0;
  min-height: 0;
  overflow-x: auto;
  overflow-y: auto;
  -webkit-overflow-scrolling: touch;
}

.hide-native-scrollbar {
  scrollbar-width: none;
  -ms-overflow-style: none;
}

.hide-native-scrollbar::-webkit-scrollbar {
  display: none;
  width: 0;
  height: 0;
}

.pp-supplier-order-line-table__card {
  flex: 1 1 0%;
  min-width: 0;
  min-height: 0;
  border: 1px solid var(--tf-neutral-border);
  border-radius: 10px;
  background: var(--tf-neutral-surface);
}

.pp-supplier-order-line-table__scroll-footer {
  flex-shrink: 0;
  border-top: 1px solid var(--tf-neutral-border);
  border-radius: 0 0 10px 10px;
}

.pp-supplier-order-line-table__head {
  position: sticky;
  top: 0;
  z-index: 1;
  background: var(--tf-disabled-bg);
  border-bottom: 1px solid var(--tf-neutral-border);
  font-size: 10px;
  font-weight: 700;
  letter-spacing: 0.04em;
  text-transform: uppercase;
  color: var(--tf-neutral-muted);
}

.pp-supplier-order-line-table__head > span {
  padding: 0.5rem;
  border-right: 1px solid var(--tf-neutral-border);
  text-align: center;
}

.pp-supplier-order-line-table__head-product,
.pp-supplier-order-line-table__head-text {
  text-align: left;
}

.pp-supplier-order-line-table__head > span:last-child {
  border-right: none;
}

.pp-supplier-order-line-table__group-head {
  position: sticky;
  top: 2.25rem;
  z-index: 1;
  padding: 0.4rem 0.75rem;
  font-size: 11px;
  font-weight: 700;
  letter-spacing: 0.04em;
  text-transform: uppercase;
  color: var(--tf-neutral-muted);
  background: color-mix(in srgb, var(--tf-disabled-bg) 92%, var(--tf-neutral-surface));
  border-bottom: 1px solid var(--tf-neutral-border);
}

.pp-supplier-order-line-table__body-row {
  border-bottom: 1px solid var(--tf-neutral-border);
  background: transparent;
}

.pp-supplier-order-line-table__body-row:last-child {
  border-bottom: none;
}

.pp-supplier-order-line-table__body-row:hover :deep(.pp-supplier-order-line-row) {
  box-shadow: inset 0 0 0 1px color-mix(in srgb, var(--tf-neutral-ink) 18%, transparent);
}
</style>