<template>
  <q-drawer
    :model-value="modelValue"
    side="right"
    overlay
    persistent
    bordered
    :width="560"
    @update:model-value="$emit('update:modelValue', $event)"
  >
    <div v-if="group" class="column full-height no-wrap">
      <div class="row items-center justify-between q-pa-md border-bottom">
        <div class="ellipsis">
          <div class="text-subtitle1 text-weight-bold ellipsis">{{ group.name }}</div>
          <div class="text-caption text-grey-7">
            <template v-if="group.type === 'cargo'">Bill party (payment history)</template>
            <template v-else>{{ group.type }} · {{ group.member_count }} members</template>
          </div>
        </div>
        <q-btn flat round dense icon="ph ph-x" :ripple="false" @click="$emit('update:modelValue', false)" aria-label="Close" />
      </div>

      <div v-if="group.type !== 'cargo'" class="q-px-md q-pt-sm q-pb-xs border-bottom">
        <TfDrawerSectionTabs
          v-model="drawerTab"
          :tabs="drawerTabs"
          aria-label="People group section"
        />
      </div>

      <div
        v-if="group.type === 'cargo' || drawerTab === 'payments'"
        class="col scroll q-pa-md"
      >
        <ProfileOperatingAccountPanel
          v-if="booksTenantId"
          :tenant-id="tenantId"
          :books-tenant-id="booksTenantId"
          :entity-type="drawerEntityType"
          :entity-id="group.id"
          :party-name="group.name"
          :tenant-name="tenantName"
          :tenant-slug="tenantSlug || undefined"
          :active="modelValue && (group.type === 'cargo' || drawerTab === 'payments')"
        />
      </div>

      <template v-else>
        <div v-if="group.type === 'customer'" class="q-px-md q-py-sm border-bottom row items-center q-gutter-sm">
          <q-input
            v-model.number="profitRateDraft"
            type="number"
            min="0"
            step="0.5"
            outlined
            dense
            hide-bottom-space
            label="Profit rate (%)"
            suffix="%"
            class="col"
            :disable="savingProfitRate"
          />
          <TfBtn
            variant="secondary"
            size="sm"
            label="Save"
            :loading="savingProfitRate"
            :disable="!canSaveProfitRate"
            @click="saveProfitRate"
          />
        </div>

        <div class="row items-center justify-between q-px-md q-py-sm">
          <span class="text-body2 text-weight-medium">Members</span>
          <TfBtn variant="primary" size="sm" label="Add" icon="ph ph-plus" @click="$emit('add-member')" />
        </div>

        <div class="col scroll q-px-md q-pb-md">
          <TfSkeletonRows v-if="membersQuery.isLoading.value && !members.length" :rows="5" :cols="2" />
          <div v-else-if="!members.length" class="text-body2 text-grey-7 q-py-lg">
            No members yet. Add someone by email.
          </div>
          <q-list v-else dense separator class="rounded-borders">
            <q-item v-for="member in members" :key="member.id" class="q-px-none">
              <q-item-section>
                <q-item-label>{{ member.name }}</q-item-label>
                <q-item-label caption>{{ member.email }}</q-item-label>
              </q-item-section>
              <q-item-section side>
                <q-badge color="grey-4" text-color="grey-9" :label="member.role" />
              </q-item-section>
            </q-item>
          </q-list>
        </div>
      </template>
    </div>
  </q-drawer>
</template>

<script setup lang="ts">
import { computed, ref, watch } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfDrawerSectionTabs from 'src/components/ui/TfDrawerSectionTabs.vue';
import TfSkeletonRows from 'src/components/ui/TfSkeletonRows.vue';
import ProfileOperatingAccountPanel from 'src/modules/finance/submodules/bills_pays/components/ProfileOperatingAccountPanel.vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import type { PpPeopleGroup } from '../types/ppPeople';
import { usePpPeopleGroupMembersQuery } from '../composables/usePpPeopleGroupMembersQuery';

const authStore = useAuthStore();
const route = useRoute();
const router = useRouter();
const tenantId = computed(() => authStore.selectedTenant?.id ?? 0);
const booksTenantId = computed(() => authStore.selectedTenant?.id ?? 0);
const tenantName = computed(() => authStore.selectedTenant?.name ?? 'Company');
const tenantSlug = computed(() => authStore.tenantSlug ?? '');

type DrawerTab = 'payments' | 'members';
const isDrawerTab = (value: unknown): value is DrawerTab =>
  value === 'payments' || value === 'members';

const drawerTab = ref<DrawerTab>(isDrawerTab(route.query.drawerTab) ? route.query.drawerTab : 'payments');
const drawerTabs = [
  { name: 'payments', label: 'Payments', icon: 'ph ph-wallet' },
  { name: 'members', label: 'Members', icon: 'ph ph-users' },
];

const props = defineProps<{
  modelValue: boolean;
  group: PpPeopleGroup | null;
  savingProfitRate?: boolean;
}>();

const emit = defineEmits<{
  'update:modelValue': [value: boolean];
  'add-member': [];
  'update-profit-rate': [payload: { peopleGroupId: number; profitRate: number }];
}>();

const drawerEntityType = computed<'pp_customer' | 'pp_supplier' | 'pp_cargo'>(() => {
  const t = props.group?.type;
  if (t === 'supplier') return 'pp_supplier';
  if (t === 'cargo') return 'pp_cargo';
  return 'pp_customer';
});

const profitRateDraft = ref<number>(8);

watch(
  () => props.group,
  (g, prev) => {
    profitRateDraft.value = Number(g?.profit_rate ?? 8);
    if (prev && g && prev.id !== g.id) {
      drawerTab.value = 'payments';
    } else if (isDrawerTab(route.query.drawerTab)) {
      drawerTab.value = route.query.drawerTab;
    }
  },
  { immediate: true },
);

watch(
  () => route.query.drawerTab,
  (raw) => {
    const next = isDrawerTab(raw) ? raw : 'payments';
    if (drawerTab.value !== next) {
      drawerTab.value = next;
    }
  },
);

watch(drawerTab, (tab) => {
  if (!props.modelValue) return;
  const desired = tab === 'payments' ? undefined : tab;
  const current = typeof route.query.drawerTab === 'string' ? route.query.drawerTab : undefined;
  if (current === desired || (desired === undefined && !current)) return;
  const nextQuery = { ...route.query };
  if (desired === undefined) {
    delete nextQuery.drawerTab;
  } else {
    nextQuery.drawerTab = desired;
  }
  void router.replace({ query: nextQuery });
});

const canSaveProfitRate = computed(() => {
  const g = props.group;
  if (!g || g.type !== 'customer') return false;
  const val = Number(profitRateDraft.value);
  return Number.isFinite(val) && val >= 0 && val !== Number(g.profit_rate ?? 8);
});

const saveProfitRate = () => {
  if (!props.group || !canSaveProfitRate.value) return;
  emit('update-profit-rate', {
    peopleGroupId: props.group.id,
    profitRate: Number(profitRateDraft.value),
  });
};

const groupId = computed(() => props.group?.id ?? null);
const membersQuery = usePpPeopleGroupMembersQuery(groupId);
const members = computed(() => membersQuery.data.value ?? []);
</script>

<style scoped>
.border-bottom {
  border-bottom: 1px solid var(--tf-neutral-200, rgba(0, 0, 0, 0.08));
}
</style>