<template>
  <q-page class="q-pa-sm page-fixed-layout column no-wrap overflow-hidden">
    <section class="col scroll config-panel">
      <ProxyPeopleGroupsPanel />
    </section>
  </q-page>
</template>

<script setup lang="ts">
import ProxyPeopleGroupsPanel from '../components/ProxyPeopleGroupsPanel.vue';
</script>

<style scoped>
.page-fixed-layout {
  height: calc(100vh - 55px);
  width: 100%;
}

.config-panel {
  min-width: 0;
  height: 100%;
  padding-top: 2px;
}
</style>