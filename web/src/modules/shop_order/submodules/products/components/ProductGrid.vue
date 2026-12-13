<template>
  <div>
    <div v-if="error" class="text-negative">error: {{ error?.message }}</div>

    <q-banner v-else-if="!products.length" class="bg-grey-2 text-grey-8">
      No products found.
    </q-banner>

    <div v-else class="row q-col-gutter-md products-card-grid">
      <div v-for="product in products" :key="product.id" class="products-card-item">
        <q-card flat bordered class="product-card">
          <div class="product-image-wrap">
            <TfStatusBadge
              class="status-badge"
              :status="product.is_available ? 'in_stock' : 'out_of_stock'"
              :label="product.is_available ? 'Available' : 'Not available'"
            />
            <SmartImage
              v-model:src="product.image_url"
              :product-id="product.id"
              :alt="product.name ?? 'Product image'"
              imgClass="product-image"
              fallbackClass="product-image-fallback"
            />
          </div>

          <q-card-section class="product-body column">
            <span class="vendor-chip ellipsis">{{ vendorLabel(product) }}</span>
            <div class="product-name cursor-pointer" @click="emit('selectProduct', product.id)">
              {{ product.name ?? '—' }}
            </div>
            <div class="product-price">
              <span class="product-price__label">List price</span>
              <span class="product-price__value tf-tabular">{{ formatListPrice(product) }}</span>
            </div>
            <div class="product-facts">
              <div v-for="fact in factRows(product)" :key="fact.label" class="product-fact">
                <span class="product-fact__label">{{ fact.label }}</span>
                <span class="product-fact__value ellipsis" :title="fact.value">{{ fact.value }}</span>
              </div>
            </div>
          </q-card-section>
        </q-card>
      </div>
    </div>

    <q-infinite-scroll
      v-if="products.length"
      ref="infiniteScrollRef"
      :offset="200"
      @load="onLoadMore"
    >
      <template #loading>
        <div class="row justify-center q-py-md">
          <q-spinner-dots color="primary" size="32px" />
        </div>
      </template>
    </q-infinite-scroll>
  </div>
</template>

<script setup lang="ts">
import { ref } from 'vue';
import type { QInfiniteScroll } from 'quasar';
import SmartImage from 'src/components/SmartImage.vue';
import TfStatusBadge from 'src/components/ui/TfStatusBadge.vue';
import type { Product } from '../types';

const props = defineProps<{
  products: Product[];
  isLoading: boolean;
  error: Error | null;
  hasMore: boolean;
  isFetchingNextPage: boolean;
  vendorNameByCode?: Record<string, string>;
  currencySymbolById?: Record<number, string>;
}>();

const vendorLabel = (product: Product) => {
  const code = product.vendor_code?.trim();
  if (!code) return '—';
  return props.vendorNameByCode?.[code] ?? props.vendorNameByCode?.[code.toUpperCase()] ?? code;
};

const formatListPrice = (product: Product) => {
  if (product.list_price_amount == null) return '—';
  const symbol = product.list_price_currency_id
    ? (props.currencySymbolById?.[product.list_price_currency_id] ?? '')
    : '';
  return `${symbol}${Number(product.list_price_amount).toFixed(2)}`;
};

const factRows = (product: Product) => [
  { label: 'Product code', value: product.product_code?.trim() || '—' },
  { label: 'Barcode', value: product.barcode?.trim() || '—' },
  { label: 'Brand', value: product.brand?.trim() || '—' },
  { label: 'Category', value: product.category?.trim() || '—' },
];

const emit = defineEmits<{
  (e: 'loadMore', done: (stop?: boolean) => void): void;
  (e: 'selectProduct', productId: number): void;
}>();

const infiniteScrollRef = ref<QInfiniteScroll | null>(null);

const onLoadMore = (_index: number, done: (stop?: boolean) => void) => {
  if (!props.hasMore || props.isFetchingNextPage) {
    done(!props.hasMore);
    return;
  }
  emit('loadMore', done);
};

const resetScroll = () => {
  infiniteScrollRef.value?.reset();
  infiniteScrollRef.value?.resume();
};

defineExpose({ resetScroll });
</script>

<style scoped>
.product-card {
  width: 260px;
  height: 100%;
  overflow: hidden;
  border-radius: var(--tf-radius-md);
  border-color: var(--tf-neutral-border);
  background: var(--tf-neutral-surface);
}

.vendor-chip {
  align-self: flex-start;
  max-width: 100%;
  padding: 1px 8px;
  border-radius: var(--tf-radius-sm);
  background: color-mix(in srgb, var(--tf-theme-primary) 12%, var(--tf-neutral-surface));
  color: var(--tf-theme-primary);
  font-size: var(--tf-text-meta);
  font-weight: 600;
  line-height: 18px;
}

.products-card-grid {
  justify-content: center;
  row-gap: 16px;
  column-gap: 16px;
}

.products-card-item {
  width: 260px;
  max-width: 260px;
  flex: 0 0 260px;
}

.product-image-wrap {
  position: relative;
  height: 168px;
  background: var(--tf-neutral-canvas);
}

.status-badge {
  position: absolute;
  top: 8px;
  left: 8px;
  z-index: 2;
}

.product-image {
  width: 100%;
  height: 100%;
  object-fit: contain;
  display: block;
}

.product-image-fallback {
  width: 100%;
  height: 100%;
  display: flex;
  align-items: center;
  justify-content: center;
  background: var(--tf-neutral-canvas);
}

.product-body {
  gap: 6px;
  padding: 10px 12px 12px;
}

.product-name {
  min-height: 36px;
  color: var(--tf-neutral-ink);
  font-size: var(--tf-text-body);
  font-weight: 600;
  line-height: 1.3;
  display: -webkit-box;
  -webkit-line-clamp: 2;
  -webkit-box-orient: vertical;
  overflow: hidden;
}

.product-price {
  display: flex;
  flex-direction: column;
}

.product-price__label,
.product-fact__label {
  color: var(--tf-neutral-muted);
  font-size: var(--tf-text-meta);
  line-height: 1.2;
}

.product-price__value {
  color: var(--tf-neutral-ink);
  font-size: 18px;
  font-weight: 600;
  line-height: 1.25;
}

.product-facts {
  display: grid;
  grid-template-columns: 1fr 1fr;
  gap: 8px 10px;
}

.product-fact {
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 1px;
}

.product-fact__value {
  color: var(--tf-neutral-ink);
  font-size: 12px;
  font-weight: 500;
  line-height: 1.3;
}

@media (max-width: 599px) {
  .products-card-grid {
    margin-left: 0 !important;
    margin-right: 0 !important;
    margin-top: 0 !important;
    row-gap: 0px !important;
  }

  .products-card-grid > .products-card-item {
    width: 100%;
    max-width: 100%;
    flex: 0 0 100%;
    padding: 0 !important;
  }

  .product-card {
    width: 100%;
    height: auto;
    display: flex;
    flex-direction: row;
    align-items: flex-start;
    border-radius: 0;
    border-left: none;
    border-right: none;
    border-top: none;
    border-bottom: 1px solid var(--tf-neutral-border);
    background: var(--tf-neutral-surface);
    padding: 12px 8px;
    margin-bottom: 0px;
  }

  .product-image-wrap {
    width: 1.2in;
    height: 1.2in;
    flex: 0 0 1.2in;
    border-bottom: none;
    border-right: none;
    border-radius: 4px;
    overflow: hidden;
  }

  .product-image-fallback {
    border-radius: 4px;
  }

  .product-card :deep(.product-body) {
    flex: 1;
    min-width: 0;
    padding: 0 0 0 12px;
  }

  .product-name {
    min-height: unset;
  }
}
</style>
