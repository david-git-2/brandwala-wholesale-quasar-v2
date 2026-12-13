<template>
  <div class="products-page">
    <div class="q-gutter-y-md">
      <ProductsHubToolbar>
        <q-btn
          v-if="!showSearchInput"
          flat
          round
          dense
          icon="ph ph-magnifying-glass"
          aria-label="Show search"
          @click="showSearchInput = true"
        />
        <q-input
          v-else
          v-model="search"
          outlined
          dense
          clearable
          hide-bottom-space
          class="soft-input toolbar-search"
          placeholder="Search"
          @keyup.enter="onApplyFilters"
          @clear="onApplyFilters"
        >
          <template #prepend>
            <q-icon name="ph ph-magnifying-glass" />
          </template>
          <template #append>
            <q-btn flat round dense icon="ph ph-x" aria-label="Hide search" @click="onCloseSearch" />
          </template>
        </q-input>

        <q-btn
          flat
          round
          dense
          icon="ph ph-funnel"
          aria-label="Filters"
          @click="filterDrawerOpen = true"
        >
          <q-badge v-if="activeFilterCount > 0" color="primary" rounded floating>
            {{ activeFilterCount }}
          </q-badge>
        </q-btn>
        <q-btn
          flat
          round
          dense
          icon="ph ph-folder-simple-plus"
          aria-label="Bulk Import"
          @click="bulkImportDialogOpen = true"
        >
          <q-tooltip>Bulk Import</q-tooltip>
        </q-btn>
        <TfBtn
          variant="primary"
          size="sm"
          icon="ph ph-plus"
          aria-label="Add Product"
          @click="openCreateDialog"
        >
          <q-tooltip>Add Product</q-tooltip>
        </TfBtn>
      </ProductsHubToolbar>

      <!-- Skeleton Loader -->
      <ProductSkeleton v-if="isInitialLoading" />

      <!-- Loaded Product Grid -->
      <ProductGrid
        v-else
        ref="productGridRef"
        :products="productItems"
        :is-loading="isProductsLoading"
        :error="productsError"
        :has-more="hasMore"
        :is-fetching-next-page="isFetchingNextPage"
        :vendor-name-by-code="vendorNameByCode"
        :currency-symbol-by-id="currencySymbolById"
        @load-more="onLoadMore"
        @select-product="openDetails"
      />

      <ProductFilterDrawer
        v-model:open="filterDrawerOpen"
        v-model:search-field="searchField"
        v-model:brand="brand"
        v-model:category="category"
        v-model:vendor-code="vendorCode"
        v-model:market-code="marketCode"
        v-model:availability="availability"
        :search-field-options="searchFieldOptions"
        :brand-options="brandOptions"
        :category-options="categoryOptions"
        :vendor-options="vendorOptions"
        :market-options="marketOptions"
        :availability-options="availabilityOptions"
        @apply="onApplyDrawerFilters"
        @reset="onResetFilters"
        @vendor-change="onFilterVendorChange"
      />

      <!-- Add Product Dialog -->
      <ProductCreateDialog
        v-model="createDialogOpen"
        :currencies="currencies"
        @success="onApplyFilters"
      />

      <!-- Bulk Import Dialog -->
      <BulkImportDialog v-model="bulkImportDialogOpen" @success="onApplyFilters" />
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed, onMounted, ref, watch, type ComponentPublicInstance } from 'vue';
import { useRouter, useRoute } from 'vue-router';
import BulkImportDialog from '../components/BulkImportDialog.vue';
import ProductsHubToolbar from '../components/ProductsHubToolbar.vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import ProductGrid from '../components/ProductGrid.vue';
import ProductSkeleton from '../components/ProductSkeleton.vue';
import ProductFilterDrawer from '../components/ProductFilterDrawer.vue';
import ProductCreateDialog from '../components/ProductCreateDialog.vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { useGlobalMarketsQuery, useGlobalCurrenciesQuery } from 'src/modules/tenant/submodules/global_reference/composables/useGlobalReferenceQuery';
import { useVendorStore } from 'src/modules/people/submodules/vendor/stores/vendorStore';
import {
  useProductsInfiniteListQuery,
  useProductBrandsQuery,
  useProductCategoriesQuery,
} from '../composables/useProductQuery';

const router = useRouter();
const route = useRoute();
const authStore = useAuthStore();
const vendorStore = useVendorStore();
const { data: marketsData } = useGlobalMarketsQuery();
const { data: currenciesData } = useGlobalCurrenciesQuery();

const pageSize = ref(20);
const productGridRef = ref<ComponentPublicInstance<{ resetScroll: () => void }> | null>(null);
const showSearchInput = ref(false);
const filterDrawerOpen = ref(false);
const bulkImportDialogOpen = ref(false);
const createDialogOpen = ref(false);
const search = ref('');
const searchField = ref<'name' | 'barcode' | 'product_code' | 'id'>('name');
const brand = ref<string | null>(null);
const category = ref<string | null>(null);
const vendorCode = ref<string | null>(null);
const marketCode = ref<string | null>(null);
const availability = ref<'all' | 'available' | 'unavailable'>('all');

// --- Query parameters for products list ---
const queryParams = computed(() => ({
  pageSize: pageSize.value,
  search: search.value || null,
  searchField: searchField.value,
  brand: brand.value || null,
  category: category.value || null,
  vendorCode: vendorCode.value || null,
  marketCode: marketCode.value || null,
  isAvailable: availability.value === 'all' ? null : availability.value === 'available',
  tenantId: authStore.tenantId ?? null,
}));

// --- TanStack Query for product listing ---
const {
  products: productItems,
  hasMore,
  isLoading: isProductsLoading,
  isFetchingNextPage,
  error: productsError,
  fetchNextPage,
} = useProductsInfiniteListQuery(queryParams);

const isInitialLoading = computed(
  () => isProductsLoading.value && productItems.value.length === 0,
);

// --- Filter lookups via TanStack Query ---
const filterLookupParams = computed(() => ({
  vendorCode: vendorCode.value,
  tenantId: authStore.tenantId ?? null,
}));

const { data: filterBrandsData } = useProductBrandsQuery(filterLookupParams);
const { data: filterCategoriesData } = useProductCategoriesQuery(filterLookupParams);

const brands = computed(() => filterBrandsData.value ?? []);
const categories = computed(() => filterCategoriesData.value ?? []);

const currencies = computed(() =>
  (currenciesData.value ?? [])
    .filter((c) => c.is_active)
    .map((c) => ({ label: `${c.code} (${c.symbol})`, value: c.id })),
);

const searchFieldOptions = [
  { label: 'Name', value: 'name' as const },
  { label: 'Barcode', value: 'barcode' as const },
  { label: 'Product Code', value: 'product_code' as const },
  { label: 'Product ID', value: 'id' as const },
];

const availabilityOptions = [
  { label: 'All', value: 'all' as const },
  { label: 'Available', value: 'available' as const },
  { label: 'Unavailable', value: 'unavailable' as const },
];

const brandOptions = computed(() => brands.value.map((item) => ({ label: item, value: item })));
const categoryOptions = computed(() =>
  categories.value.map((item) => ({ label: item, value: item })),
);
const vendorOptions = computed(() =>
  vendorStore.items.map((item) => ({ label: `${item.name} (${item.code})`, value: item.code })),
);
const vendorNameByCode = computed(() => {
  const map: Record<string, string> = {};
  for (const item of vendorStore.items) {
    map[item.code] = item.name;
    map[item.code.toUpperCase()] = item.name;
  }
  return map;
});
const currencySymbolById = computed(() => {
  const map: Record<number, string> = {};
  for (const currency of currenciesData.value ?? []) {
    map[currency.id] = currency.symbol;
  }
  return map;
});
const marketOptions = computed(() =>
  (marketsData.value ?? []).map((item) => ({ label: `${item.name} (${item.code})`, value: item.code })),
);

const activeFilterCount = computed(() => {
  let count = 0;
  if (searchField.value !== 'name') count += 1;
  if (brand.value) count += 1;
  if (category.value) count += 1;
  if (vendorCode.value) count += 1;
  if (marketCode.value) count += 1;
  if (availability.value !== 'all') count += 1;
  return count;
});

const resetInfiniteScroll = () => {
  productGridRef.value?.resetScroll();
};

const updateUrlQuery = () => {
  void router.replace({
    query: {
      search: search.value || undefined,
      searchField: searchField.value !== 'name' ? searchField.value : undefined,
      brand: brand.value || undefined,
      category: category.value || undefined,
      vendorCode: vendorCode.value || undefined,
      marketCode: marketCode.value || undefined,
      availability: availability.value !== 'all' ? availability.value : undefined,
    },
  });
};

watch(queryParams, () => {
  updateUrlQuery();
});

const onApplyFilters = () => {
  resetInfiniteScroll();
};

const onFilterVendorChange = () => {
  brand.value = null;
  category.value = null;
};

const onResetFilters = () => {
  search.value = '';
  searchField.value = 'name';
  brand.value = null;
  category.value = null;
  vendorCode.value = null;
  marketCode.value = null;
  availability.value = 'all';
  resetInfiniteScroll();
};

const onApplyDrawerFilters = () => {
  filterDrawerOpen.value = false;
  onApplyFilters();
};

const onCloseSearch = () => {
  search.value = '';
  showSearchInput.value = false;
  onApplyFilters();
};

const onLoadMore = async (done: (stop?: boolean) => void) => {
  if (!hasMore.value) {
    done(true);
    return;
  }
  try {
    await fetchNextPage();
    done(!hasMore.value);
  } catch {
    done(true);
  }
};

const openDetails = async (productId: number) => {
  const tenantPrefix = authStore.tenantSlug ? `/${authStore.tenantSlug}` : '';
  await router.push(`${tenantPrefix}/app/products/${productId}`);
};

const openCreateDialog = () => {
  createDialogOpen.value = true;
};

const initializeFiltersFromQuery = () => {
  const query = route.query;

  if (query.search) {
    search.value = String(query.search);
    showSearchInput.value = true;
  }

  if (query.searchField) {
    const val = String(query.searchField);
    if (val === 'name' || val === 'barcode' || val === 'product_code' || val === 'id') {
      searchField.value = val;
    }
  }

  if (query.brand) {
    brand.value = String(query.brand);
  }

  if (query.category) {
    category.value = String(query.category);
  }

  if (query.vendorCode) {
    vendorCode.value = String(query.vendorCode);
  }

  if (query.marketCode) {
    marketCode.value = String(query.marketCode);
  }

  if (query.availability) {
    const val = String(query.availability);
    if (val === 'all' || val === 'available' || val === 'unavailable') {
      availability.value = val;
    }
  }
};

onMounted(() => {
  initializeFiltersFromQuery();
  void vendorStore.fetchVendors(authStore.tenantId ?? null);
});
</script>

<style scoped>
.products-page {
  background: transparent;
}

.soft-input :deep(.q-field__control) {
  border-radius: 12px;
  background: rgba(255, 255, 255, 0.82);
}

.toolbar-left {
  min-width: 0;
}

.toolbar-search {
  width: min(320px, 75vw);
}

</style>
