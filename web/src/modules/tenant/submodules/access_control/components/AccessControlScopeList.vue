<template>
  <div class="access-control-scopes column full-height">
    <div class="q-pa-sm q-pb-xs">
      <div class="text-subtitle2 text-weight-bold">Scopes</div>
      <div class="text-caption text-grey-7">Where roles apply</div>
    </div>

    <q-list class="col">
      <q-item
        v-for="item in scopeItems"
        :key="item.value"
        v-ripple
        clickable
        dense
        :active="model === item.value"
        active-class="access-control-scopes__item--active"
        @click="model = item.value"
      >
        <q-item-section avatar>
          <q-icon :name="item.icon" size="20px" />
        </q-item-section>
        <q-item-section>
          <q-item-label class="text-weight-medium">{{ item.label }}</q-item-label>
          <q-item-label caption>{{ item.caption }}</q-item-label>
        </q-item-section>
      </q-item>
    </q-list>
  </div>
</template>

<script setup lang="ts">
const model = defineModel<'app' | 'shop'>({ required: true });

const scopeItems = [
  {
    value: 'app' as const,
    label: 'App Internal',
    caption: 'Team and back-office access',
    icon: 'ph ph-app-window',
  },
  {
    value: 'shop' as const,
    label: 'Shop / B2B',
    caption: 'Customer and storefront roles',
    icon: 'ph ph-storefront',
  },
];
</script>

<style scoped>
.access-control-scopes {
  min-width: 220px;
  max-width: 260px;
}

.access-control-scopes__item--active {
  color: var(--tf-theme-primary);
  background: var(--tf-disabled-bg);
  font-weight: 600;
}
</style>