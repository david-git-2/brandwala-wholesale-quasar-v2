<template>
  <q-page class="q-pa-md page-fixed-layout column no-wrap">
    <app-page-header
      title="Login links"
      subtitle="Copy sign-in URLs for staff, each shop, and the investor portal."
      eyebrow="ACCESS"
    />

    <q-banner v-if="errorMessage" class="bg-negative text-white q-mb-md" rounded dense role="alert">
      {{ errorMessage }}
    </q-banner>

    <TfSkeletonRows v-if="loading" :rows="4" :cols="1" class="col" />

    <div v-else class="col scroll">
      <q-card v-if="!rows.length" flat bordered class="q-pa-lg text-center">
        <p class="text-body2 text-grey-7 q-ma-none">
          Select a workspace with a slug to see login URLs.
        </p>
      </q-card>

      <q-list v-else bordered separator class="rounded-borders">
        <q-item v-for="row in rows" :key="row.id" class="q-py-md">
          <q-item-section>
            <q-item-label class="text-weight-medium">{{ row.label }}</q-item-label>
            <q-item-label caption>{{ row.caption }}</q-item-label>
            <q-item-label caption class="q-mt-xs text-grey-8 login-links-page__url">
              {{ row.url }}
            </q-item-label>
          </q-item-section>
          <q-item-section side>
            <TfBtn
              variant="secondary"
              size="sm"
              label="Copy"
              icon="ph ph-copy"
              :aria-label="`Copy ${row.label} login URL`"
              @click="copyUrl(row.url)"
            />
          </q-item-section>
        </q-item>
      </q-list>
    </div>
  </q-page>
</template>

<script setup lang="ts">
import { copyToClipboard } from 'quasar';
import { computed, onMounted, ref } from 'vue';

import AppPageHeader from 'src/components/ui/AppPageHeader.vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfSkeletonRows from 'src/components/ui/TfSkeletonRows.vue';
import type { ShopType } from 'src/modules/shop_order/types';
import { shopOrderRepository } from 'src/modules/shop_order/repositories/shopOrderRepository';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { showErrorNotification, showSuccessNotification } from 'src/utils/appFeedback';
import { buildLoginLinkRows } from '../utils/loginLinkRows';

const authStore = useAuthStore();
const loading = ref(true);
const errorMessage = ref<string | null>(null);
const shopInputs = ref<{ name: string; shop_type: ShopType }[]>([]);

const tenantSlug = computed(() => authStore.selectedTenant?.slug?.trim() ?? '');
const tenantId = computed(() => authStore.selectedTenant?.id ?? null);

const origin = computed(() => (typeof window === 'undefined' ? '' : window.location.origin));

const showInvestor = computed(() =>
  (authStore.activeModuleKeys ?? []).includes('investor_portal'),
);

const rows = computed(() =>
  buildLoginLinkRows({
    origin: origin.value,
    tenantSlug: tenantSlug.value,
    shops: shopInputs.value,
    showInvestor: showInvestor.value,
  }),
);

const loadShops = async () => {
  errorMessage.value = null;
  const tid = tenantId.value;
  if (!tid) {
    shopInputs.value = [];
    loading.value = false;
    return;
  }

  loading.value = true;
  try {
    const shops = await shopOrderRepository.listShops(tid, { active: true, limit: 200 });
    shopInputs.value = shops.map((s) => ({ name: s.name, shop_type: s.shop_type }));
  } catch (err) {
    errorMessage.value = err instanceof Error ? err.message : 'Could not load shops.';
    shopInputs.value = [];
  } finally {
    loading.value = false;
  }
};

const copyUrl = async (url: string) => {
  try {
    await copyToClipboard(url);
    showSuccessNotification('Copied to clipboard');
  } catch {
    showErrorNotification('Failed to copy URL.');
  }
};

onMounted(() => {
  void loadShops();
});
</script>

<style scoped>
.login-links-page__url {
  word-break: break-all;
}
</style>