<template>
  <div class="column no-wrap pp-groups-panel">
    <div class="row items-center q-gutter-sm q-mb-sm flex-shrink-0">
      <TfDrawerSectionTabs
        v-model="peopleTab"
        class="col"
        :tabs="peopleTabs"
        aria-label="Proxy people type"
      />
      <TfBtn
        variant="icon"
        size="md"
        icon="ph ph-copy"
        aria-label="Copy proxy login URL"
        class="col-auto"
        :disable="!tenantSlug"
        @click="copyProxyLoginUrl"
      />
      <TfBtn
        v-if="peopleTab !== 'tenant'"
        variant="primary"
        size="md"
        label="Create group"
        icon="ph ph-plus"
        class="col-auto"
        @click="createDialogOpen = true"
      />
    </div>

    <div v-if="peopleTab === 'tenant'" class="pp-groups-tenant">
      <ProfileOperatingAccountPanel
        v-if="booksTenantId"
        :tenant-id="tenantId"
        :books-tenant-id="booksTenantId"
        entity-type="tenant"
        :entity-id="booksTenantId"
        :party-name="tenantName"
        :tenant-name="tenantName"
        :tenant-slug="tenantSlug || undefined"
        active
      />
    </div>

    <TfEntityListShell
      v-else-if="groupsQuery.isLoading.value && !groups.length"
      root-class="pp-groups-list--fit"
    >
      <TfEntityListRow v-for="n in 3" :key="n" skeleton />
    </TfEntityListShell>

    <TfEmptyState
      v-else-if="!groups.length"
      title="No groups yet"
      :message="peopleTab === 'cargo' ? 'Create a cargo group for shipment AP bills.' : 'Create a customer or supplier group to invite proxy portal members.'"
    >
      <TfBtn variant="primary" size="md" label="Create group" @click="createDialogOpen = true" />
    </TfEmptyState>

    <TfEntityListShell v-else root-class="pp-groups-list--fit">
      <TfEntityListRow
        v-for="group in groups"
        :key="group.id"
        clickable
        show-chevron
        :active="selectedGroup?.id === group.id"
        @click="openGroup(group)"
      >
        <template #title>
          <span class="text-weight-medium">{{ group.name }}</span>
        </template>
        <template #meta>
          <span class="text-caption text-grey-7">
            <template v-if="group.type === 'cargo'">Bill party</template>
            <template v-else>
              {{ group.member_count }} {{ group.member_count === 1 ? 'member' : 'members' }}
              <template v-if="group.type === 'customer'">
                · Profit {{ group.profit_rate ?? 8 }}%
              </template>
            </template>
          </span>
        </template>
        <template v-if="group.type !== 'cargo'" #aside>
          <div class="row items-center no-wrap q-gutter-xs" @click.stop>
            <ProfileCashbookActionBar
              @deposit="onRowDeposit(group)"
              @withdraw="onRowWithdraw(group)"
              @locations="onRowLocations(group)"
            />
          </div>
        </template>
      </TfEntityListRow>
    </TfEntityListShell>

    <ProfileCashLocationsPanel
      v-model="locationsPanelOpen"
      :books-tenant-id="booksTenantId"
      :operating-tenant-id="tenantId"
      :profile-id="locationsProfileId"
      :party-name="locationsPartyName"
    />

    <PpCreateGroupDialog
      v-model="createDialogOpen"
      :default-type="activeGroupType"
      :loading="createGroup.isPending.value"
      @submit="onCreateGroup"
    />

    <PpPeopleGroupDrawer
      v-model="drawerOpen"
      :group="selectedGroup"
      :saving-profit-rate="updateGroupProfitRate.isPending.value"
      @add-member="addMemberDialogOpen = true"
      @update-profit-rate="onUpdateProfitRate"
    />

    <PpAddMemberDialog
      v-model="addMemberDialogOpen"
      :loading="createMember.isPending.value"
      @submit="onAddMember"
    />
  </div>
</template>

<script setup lang="ts">
import { computed, onMounted, ref, watch } from 'vue';
import { copyToClipboard } from 'quasar';
import { useRoute, useRouter } from 'vue-router';
import TfBtn from 'src/components/ui/TfBtn.vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { showErrorNotification, showSuccessNotification } from 'src/utils/appFeedback';
import TfDrawerSectionTabs from 'src/components/ui/TfDrawerSectionTabs.vue';
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';
import TfEntityListRow from 'src/components/ui/TfEntityListRow.vue';
import TfEntityListShell from 'src/components/ui/TfEntityListShell.vue';
import ProfileOperatingAccountPanel from 'src/modules/finance/submodules/bills_pays/components/ProfileOperatingAccountPanel.vue';
import ProfileCashbookActionBar from 'src/modules/people/components/ProfileCashbookActionBar.vue';
import ProfileCashLocationsPanel from 'src/modules/people/components/ProfileCashLocationsPanel.vue';
import { useProfileCashMovementNav } from 'src/modules/people/composables/useProfileCashMovementNav';
import { resolveMoneyProfileId } from 'src/modules/people/utils/profileMoneyProfileId';
import PpAddMemberDialog from './PpAddMemberDialog.vue';
import PpCreateGroupDialog from './PpCreateGroupDialog.vue';
import PpPeopleGroupDrawer from './PpPeopleGroupDrawer.vue';
import { usePpPeopleGroupsQuery } from '../composables/usePpPeopleGroupsQuery';
import { usePpPeopleMutations } from '../composables/usePpPeopleMutations';
import type { PpPeopleGroup, PpPeopleGroupType, PpPeopleMemberRole } from '../types/ppPeople';

const authStore = useAuthStore();
const route = useRoute();
const router = useRouter();
const { goToCashMovement } = useProfileCashMovementNav();
const tenantId = computed(() => authStore.selectedTenant?.id ?? 0);
const booksTenantId = computed(() => authStore.selectedTenant?.id ?? 0);
const tenantName = computed(() => authStore.selectedTenant?.name ?? 'Company');
const tenantSlug = computed(() => authStore.tenantSlug ?? '');

const locationsPanelOpen = ref(false);
const locationsProfileId = ref<number | null>(null);
const locationsPartyName = ref<string | undefined>(undefined);

const groupEntityType = (group: PpPeopleGroup): 'pp_customer' | 'pp_supplier' | 'pp_cargo' => {
  if (group.type === 'customer') return 'pp_customer';
  if (group.type === 'supplier') return 'pp_supplier';
  return 'pp_cargo';
};

const onRowDeposit = (group: PpPeopleGroup) => {
  goToCashMovement({
    kind: 'deposit',
    entityType: groupEntityType(group),
    entityId: group.id,
    partyName: group.name,
    returnTo: route.fullPath,
  });
};

const onRowWithdraw = (group: PpPeopleGroup) => {
  goToCashMovement({
    kind: 'withdrawal',
    entityType: groupEntityType(group),
    entityId: group.id,
    partyName: group.name,
    returnTo: route.fullPath,
  });
};

const onRowLocations = async (group: PpPeopleGroup) => {
  locationsPartyName.value = group.name;
  if (group.profile_id != null && group.profile_id > 0) {
    locationsProfileId.value = group.profile_id;
    locationsPanelOpen.value = true;
    syncQuery({ locationsGroupId: String(group.id) });
    return;
  }
  try {
    locationsProfileId.value = await resolveMoneyProfileId(
      booksTenantId.value,
      groupEntityType(group),
      group.id,
    );
    locationsPanelOpen.value = true;
    syncQuery({ locationsGroupId: String(group.id) });
  } catch (error: unknown) {
    locationsProfileId.value = null;
    showErrorNotification(error instanceof Error ? error.message : 'Could not resolve cash profile.');
  }
};

const copyProxyLoginUrl = async () => {
  const slug = tenantSlug.value;
  if (!slug) {
    showErrorNotification('Tenant slug is not available.');
    return;
  }
  const origin = typeof window === 'undefined' ? '' : window.location.origin;
  const url = `${origin}/${slug}/proxy/login`;
  try {
    await copyToClipboard(url);
    showSuccessNotification('Proxy login URL copied.');
  } catch {
    showErrorNotification('Could not copy the login URL.');
  }
};

const PROXY_PEOPLE_TABS = ['tenant', 'customer', 'supplier', 'cargo'] as const;
type ProxyPeopleTab = (typeof PROXY_PEOPLE_TABS)[number];

const isProxyPeopleTab = (value: unknown): value is ProxyPeopleTab =>
  typeof value === 'string' && (PROXY_PEOPLE_TABS as readonly string[]).includes(value);

const parsePositiveIntQuery = (value: unknown): number | null => {
  const raw = typeof value === 'string' ? Number(value) : NaN;
  return Number.isInteger(raw) && raw > 0 ? raw : null;
};

const initialPeopleTab: ProxyPeopleTab = isProxyPeopleTab(route.query.peopleTab)
  ? route.query.peopleTab
  : 'tenant';

const peopleTab = ref<ProxyPeopleTab>(initialPeopleTab);
const peopleTabs = [
  { name: 'tenant', label: 'Tenant', icon: 'ph ph-buildings' },
  { name: 'customer', label: 'Customer', icon: 'ph ph-shopping-bag' },
  { name: 'supplier', label: 'Supplier', icon: 'ph ph-truck' },
  { name: 'cargo', label: 'Cargo', icon: 'ph ph-airplane-tilt' },
];

const activeGroupType = computed<PpPeopleGroupType>(() =>
  peopleTab.value === 'tenant' ? 'customer' : peopleTab.value,
);

const createDialogOpen = ref(false);
const addMemberDialogOpen = ref(false);
const drawerOpen = ref(false);
const selectedGroup = ref<PpPeopleGroup | null>(null);
const selectedGroupId = computed(() => selectedGroup.value?.id ?? null);

const groupsQueryEnabled = computed(() => peopleTab.value !== 'tenant');
const groupsQuery = usePpPeopleGroupsQuery(activeGroupType, groupsQueryEnabled);
const groups = computed(() => groupsQuery.data.value ?? []);

const { createGroup, updateGroupProfitRate, createMember } = usePpPeopleMutations(activeGroupType, selectedGroupId);

const syncQuery = (patch: Record<string, string | undefined>) => {
  const nextQuery: Record<string, string | (string | null)[] | null | undefined> = {
    ...route.query,
    ...patch,
  };
  for (const key of Object.keys(patch)) {
    if (patch[key] === undefined) {
      delete nextQuery[key];
    }
  }
  const currentKeys = Object.keys(route.query);
  const nextKeys = Object.keys(nextQuery);
  if (
    currentKeys.length === nextKeys.length
    && nextKeys.every((k) => route.query[k] === nextQuery[k])
  ) {
    return;
  }
  void router.replace({ query: nextQuery });
};

watch(
  () => route.query.peopleTab,
  (raw) => {
    const next = isProxyPeopleTab(raw) ? raw : 'tenant';
    if (peopleTab.value !== next) {
      peopleTab.value = next;
    }
  },
);

watch(peopleTab, (tab, prev) => {
  if (tab === prev) return;
  drawerOpen.value = false;
  selectedGroup.value = null;
  locationsPanelOpen.value = false;
  syncQuery({
    peopleTab: tab === 'tenant' ? undefined : tab,
    groupId: undefined,
    drawerTab: undefined,
    locationsGroupId: undefined,
  });
});

watch(drawerOpen, (open) => {
  if (!open) {
    syncQuery({ groupId: undefined, drawerTab: undefined });
  }
});

watch(locationsPanelOpen, (open) => {
  if (!open) {
    syncQuery({ locationsGroupId: undefined });
  }
});

const restoreFromQuery = () => {
  if (peopleTab.value === 'tenant') return;
  const list = groups.value;
  if (!list.length) return;

  const qGroupId = parsePositiveIntQuery(route.query.groupId);
  if (qGroupId != null && (!drawerOpen.value || selectedGroup.value?.id !== qGroupId)) {
    const match = list.find((g) => g.id === qGroupId);
    if (match) {
      selectedGroup.value = match;
      drawerOpen.value = true;
    }
  }

  const qLocationsGroupId = parsePositiveIntQuery(route.query.locationsGroupId);
  if (qLocationsGroupId != null && !locationsPanelOpen.value) {
    const match = list.find((g) => g.id === qLocationsGroupId);
    if (match) {
      void onRowLocations(match);
    }
  }
};

watch([groups, () => route.query.groupId, () => route.query.locationsGroupId], () => {
  restoreFromQuery();
});

onMounted(() => {
  restoreFromQuery();
});

const openGroup = (group: PpPeopleGroup) => {
  selectedGroup.value = group;
  drawerOpen.value = true;
  syncQuery({ groupId: String(group.id) });
};

const onCreateGroup = async (payload: { name: string; type: PpPeopleGroupType; profitRate?: number }) => {
  try {
    const created = await createGroup.mutateAsync(payload);
    createDialogOpen.value = false;
    if (created.type === peopleTab.value && created.type !== 'cargo') {
      selectedGroup.value = created;
      drawerOpen.value = true;
      syncQuery({ groupId: String(created.id) });
    }
  } catch {
    // Error notification is handled in usePpPeopleMutations
  }
};

const onUpdateProfitRate = async (payload: { peopleGroupId: number; profitRate: number }) => {
  try {
    const updated = await updateGroupProfitRate.mutateAsync(payload);
    if (selectedGroup.value?.id === updated.id) {
      selectedGroup.value = updated;
    }
  } catch {
    // Error notification is handled in usePpPeopleMutations
  }
};

const onAddMember = async (payload: {
  name: string;
  email: string;
  role: PpPeopleMemberRole;
}) => {
  if (selectedGroup.value?.type === 'cargo') {
    showErrorNotification('Cargo groups cannot have portal members.');
    return;
  }
  try {
    await createMember.mutateAsync(payload);
    addMemberDialogOpen.value = false;
  } catch {
    /* notified */
  }
};
</script>

<style scoped>
.pp-groups-panel {
  width: 100%;
  flex: 0 0 auto;
  align-self: flex-start;
}

.pp-groups-panel :deep(.pp-groups-list--fit.tf-entity-list-card) {
  flex: 0 0 auto;
  min-height: 0;
}

.pp-groups-panel :deep(.pp-groups-list--fit .tf-entity-list-scroll) {
  flex: 0 0 auto;
  min-height: 0;
  overflow: visible;
}
</style>