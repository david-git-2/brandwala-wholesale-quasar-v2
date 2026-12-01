<template>
  <q-page class="theme-shop q-pa-md">
    <div class="q-mb-md">
      <TfBtn
        variant="tertiary"
        icon="ph ph-arrow-left"
        label="Back to Dashboard"
        :to="{ name: 'proxy-dashboard-page' }"
      />
    </div>

    <PpCustomerBillingPanel v-if="isCustomerRole" />
    <PpSupplierBillingPanel v-else-if="isSupplierRole" />
    <TfEmptyState
      v-else
      title="Billing Report"
      message="Your account does not have access to this report."
      icon="ph ph-warning"
    />
  </q-page>
</template>

<script setup lang="ts">
import { computed } from 'vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import PpCustomerBillingPanel from '../../components/portal/PpCustomerBillingPanel.vue';
import PpSupplierBillingPanel from '../../components/portal/PpSupplierBillingPanel.vue';

const authStore = useAuthStore();

const isCustomerRole = computed(() => {
  const role = authStore.matchedRole;
  return role === 'proxy_customer_admin' || role === 'proxy_customer_staff';
});

const isSupplierRole = computed(() => {
  const role = authStore.matchedRole;
  return role === 'proxy_supplier_admin' || role === 'proxy_supplier_staff';
});
</script>
