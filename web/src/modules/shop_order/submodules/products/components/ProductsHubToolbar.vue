<template>
  <q-card flat bordered class="q-pa-xs">
    <div class="row items-center no-wrap q-gutter-x-sm">
      <TfDrawerSectionTabs
        v-model="activeTab"
        :tabs="tabs"
        aria-label="Products"
        class="col min-width-0"
      />
      <div class="row items-center no-wrap q-gutter-x-sm">
        <slot />
      </div>
    </div>
  </q-card>
</template>

<script setup lang="ts">
import { computed } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import TfDrawerSectionTabs, {
  type TfDrawerSectionTab,
} from 'src/components/ui/TfDrawerSectionTabs.vue';

const tabs: TfDrawerSectionTab[] = [
  { name: 'list', label: 'Products', icon: 'ph ph-package' },
  { name: 'brands', label: 'Brands', icon: 'ph ph-tag' },
  { name: 'categories', label: 'Categories', icon: 'ph ph-folders' },
];

const router = useRouter();
const route = useRoute();

const tabFromRoute = (name: unknown) => {
  if (name === 'app-product-brands-page') return 'brands';
  if (name === 'app-product-categories-page') return 'categories';
  return 'list';
};

const activeTab = computed({
  get: () => tabFromRoute(route.name),
  set: (name: string | number) => {
    const next = String(name);
    if (next === tabFromRoute(route.name)) return;
    const slug = route.params.tenantSlug;
    const prefix = typeof slug === 'string' && slug ? `/${slug}` : '';
    void router.push(`${prefix}/app/products/${next}`);
  },
});
</script>
