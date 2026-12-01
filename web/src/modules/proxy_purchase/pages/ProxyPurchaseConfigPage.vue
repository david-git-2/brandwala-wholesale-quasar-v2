<template>
  <q-page class="q-pa-sm page-fixed-layout column no-wrap overflow-hidden">
    <div class="col row no-wrap overflow-hidden config-layout">
      <nav class="config-nav column flex-shrink-0">
        <q-list padding class="q-pa-none config-nav__list">
          <q-item
            v-for="item in menuItems"
            :key="item.key"
            v-ripple
            clickable
            :active="activeSection === item.key"
            active-class="config-nav__item--active"
            class="config-nav__item rounded-borders"
            @click="activeSection = item.key"
          >
            <q-item-section>
              <q-item-label class="text-body2">{{ item.label }}</q-item-label>
            </q-item-section>
          </q-item>
        </q-list>
      </nav>

      <q-separator vertical class="q-mx-sm" />

      <section v-if="activeSection === 'people'" class="col scroll config-panel">
        <ProxyPeopleGroupsPanel />
      </section>
      <section v-else-if="activeSection === 'shipment'" class="col scroll config-panel">
        <ProxyShipmentManagementPanel />
      </section>
      <section v-else-if="activeSection === 'bills'" class="col scroll config-panel">
        <ProxyPurchaseBillsPanel />
      </section>
      <section v-else-if="activeSection === 'report'" class="col column no-wrap overflow-hidden config-panel">
        <ProxyPurchaseBillingReportPanel />
      </section>
    </div>
  </q-page>
</template>

<script setup lang="ts">
import { onMounted, ref, watch } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import ProxyPeopleGroupsPanel from '../components/ProxyPeopleGroupsPanel.vue';
import ProxyShipmentManagementPanel from '../components/ProxyShipmentManagementPanel.vue';
import ProxyPurchaseBillsPanel from '../components/ProxyPurchaseBillsPanel.vue';
import ProxyPurchaseBillingReportPanel from '../components/ProxyPurchaseBillingReportPanel.vue';

type ConfigSection = 'people' | 'shipment' | 'bills' | 'report';

const CONFIG_SECTIONS: readonly ConfigSection[] = ['people', 'shipment', 'bills', 'report'];

const menuItems = [
  { key: 'people' as const, label: 'People management' },
  { key: 'shipment' as const, label: 'Shipment management' },
  { key: 'bills' as const, label: 'Bills' },
  { key: 'report' as const, label: 'Report' },
];

const route = useRoute();
const router = useRouter();

const isConfigSection = (value: string): value is ConfigSection =>
  (CONFIG_SECTIONS as readonly string[]).includes(value);

const activeSection = ref<ConfigSection>('people');

const sectionQueryValue = (section: ConfigSection): string | undefined =>
  section === 'people' ? undefined : section;

const syncSectionFromQuery = () => {
  const raw = route.query.tab;
  const next = typeof raw === 'string' && isConfigSection(raw) ? raw : 'people';
  if (activeSection.value !== next) {
    activeSection.value = next;
  }
};

watch(() => route.query.tab, () => syncSectionFromQuery());

watch(activeSection, (section) => {
  const desired = sectionQueryValue(section);
  const current = typeof route.query.tab === 'string' ? route.query.tab : undefined;
  if (current === desired || (desired === undefined && !current)) {
    return;
  }
  void router.replace({
    name: route.name ?? 'proxy-purchase-config-page',
    query: {
      ...route.query,
      tab: desired,
    },
  });
});

onMounted(() => {
  syncSectionFromQuery();
});
</script>

<style scoped>
.page-fixed-layout {
  height: calc(100vh - 55px);
  width: 100%;
}

.config-layout {
  min-height: 0;
  width: 100%;
}

.config-nav {
  width: 164px;
}

.config-nav__list :deep(.q-item) {
  min-height: 44px;
  padding: 10px;
}

.config-nav__item--active {
  color: var(--q-primary);
  background: color-mix(in srgb, var(--q-primary) 12%, transparent);
  font-weight: 600;
}

.config-panel {
  min-width: 0;
  height: 100%;
  padding-top: 2px;
}
</style>