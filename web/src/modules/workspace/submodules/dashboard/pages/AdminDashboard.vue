<template>
  <q-page class="column no-wrap theme-app dashboard-page">
    <div class="col overflow-auto q-pa-sm dashboard-scroll">
      <DashboardLayoutWireframe />
    </div>
  </q-page>
</template>

<script setup lang="ts">
import DashboardLayoutWireframe from '../components/DashboardLayoutWireframe.vue';
</script>

<style scoped>
.dashboard-page {
  height: calc(100vh - 55px);
  overflow: hidden;
  background: var(--tf-neutral-canvas);
}

.dashboard-scroll {
  max-width: 1200px;
  width: 100%;
  margin: 0 auto;
}
</style>
