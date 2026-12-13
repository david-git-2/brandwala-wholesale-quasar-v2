<template>
  <div class="column no-wrap col overflow-hidden min-height-0">
    <div class="row items-center no-wrap q-gutter-sm q-mb-sm">
      <q-input
        v-model="search"
        dense
        outlined
        clearable
        hide-bottom-space
        :placeholder="`Search ${entityLabel}…`"
        class="col min-width-0"
      >
        <template #prepend>
          <q-icon name="ph ph-magnifying-glass" size="18px" class="text-grey-5" />
        </template>
      </q-input>
      <slot name="toolbar-end" />
    </div>

    <TfEntityListShell v-if="loading && !rows.length" root-class="col">
      <TfEntityListRow v-for="n in 6" :key="n" skeleton />
    </TfEntityListShell>

    <div
      v-else-if="!rows.length"
      class="tf-entity-list-card col column items-center justify-center text-center q-pa-xl"
    >
      <q-icon name="ph ph-tray" size="36px" class="text-grey-5 q-mb-sm" />
      <div class="text-subtitle2 text-weight-medium text-grey-8">No {{ entityLabel }} found</div>
      <slot name="empty-action" />
    </div>

    <TfEntityListShell v-else root-class="col">
      <TfEntityListRow
        v-for="row in rows"
        :key="row.id"
        :show-chevron="false"
        @click="openRow(row)"
      >
        <template #avatar>{{ getInitials(row.name) }}</template>
        <template #title>
          <span class="tf-entity-list-item__name">{{ row.name }}</span>
        </template>
        <template v-if="row.meta" #meta>{{ row.meta }}</template>
        <template #aside>
          <span v-if="row.balance != null" class="tf-num text-weight-medium q-mr-xs">
            {{ formatAmountBdt(row.balance) }}
          </span>
          <div class="row items-center no-wrap q-gutter-xs" @click.stop>
            <q-btn
              v-if="editable"
              flat
              round
              dense
              icon="ph ph-pencil-simple"
              color="grey-7"
              aria-label="Edit details"
              :ripple="false"
              @click="emit('editParty', row)"
            />
            <q-btn
              v-if="deletable"
              flat
              round
              dense
              icon="ph ph-trash"
              color="grey-7"
              aria-label="Delete"
              :ripple="false"
              @click="emit('deleteParty', row)"
            />
            <ProfileCashbookActionBar
              v-if="showCashActions"
              @deposit="onRowDeposit(row)"
              @withdraw="onRowWithdraw(row)"
              @locations="onRowLocations(row)"
            />
          </div>
        </template>
      </TfEntityListRow>
    </TfEntityListShell>

    <AppResizableOverlayPanel
      v-model="drawerOpen"
      storage-key="people.party-detail-drawer-width"
      :default-width="520"
      :min-width="400"
      :max-width="720"
      aria-label="Party payment account"
    >
      <div class="people-party-drawer column no-wrap full-height">
        <div class="people-party-drawer__header row items-center no-wrap q-pa-md shrink-0">
          <div class="col min-width-0">
            <div class="text-overline text-primary">Payments</div>
            <div v-if="selected" class="text-subtitle1 text-weight-bold text-grey-9 ellipsis">
              {{ selected.name }}
            </div>
          </div>
          <q-btn
            flat
            round
            dense
            icon="ph ph-x"
            color="grey-7"
            aria-label="Close"
            class="shrink-0"
            :ripple="false"
            @click="drawerOpen = false"
          />
        </div>
        <q-separator />
        <div class="people-party-drawer__body col scroll q-pa-md">
          <ProfileOperatingAccountPanel
            v-if="selected"
            :tenant-id="tenantId"
            :books-tenant-id="booksTenantId"
            :entity-type="entityType"
            :entity-id="selected.id"
            :party-name="selected.name"
            :tenant-name="tenantName"
            :tenant-slug="tenantSlug"
            :active="drawerOpen"
          />
        </div>
      </div>
    </AppResizableOverlayPanel>

    <ProfileCashLocationsPanel
      v-if="showCashActions"
      v-model="locationsPanelOpen"
      :books-tenant-id="booksTenantId"
      :operating-tenant-id="tenantId"
      :profile-id="resolvedProfileId"
      :party-name="selected?.name"
    />

  </div>
</template>

<script setup lang="ts">
import { computed, ref, watch } from 'vue';
import { useRoute } from 'vue-router';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { cashbookRepository } from 'src/modules/finance/submodules/bills_pays/repositories/cashbookRepository';
import AppResizableOverlayPanel from 'src/components/ui/AppResizableOverlayPanel.vue';
import ProfileOperatingAccountPanel from 'src/modules/finance/submodules/bills_pays/components/ProfileOperatingAccountPanel.vue';
import TfEntityListRow from 'src/components/ui/TfEntityListRow.vue';
import TfEntityListShell from 'src/components/ui/TfEntityListShell.vue';
import ProfileCashbookActionBar from './ProfileCashbookActionBar.vue';
import ProfileCashLocationsPanel from './ProfileCashLocationsPanel.vue';
import { useProfileCashMovementDialog } from '../composables/useProfileCashMovementDialog';
import { useProfileCashMovementNav } from '../composables/useProfileCashMovementNav';
import { isProfileCashbookEnabled } from '../utils/profileCashbookEnabled';
import { formatAmountBdt } from 'src/utils/currency';
import { getInitials } from 'src/modules/finance/submodules/bills_pays/utils/invoiceListDisplay';
import type { PayTransferEntityType } from 'src/modules/finance/submodules/bills_pays/types/payTransferParty';

export type PeoplePartyRow = {
  id: number;
  name: string;
  code?: string | null;
  meta?: string;
  balance?: number;
  sourceUuid?: string | null;
};

const props = defineProps<{
  entityType: PayTransferEntityType | 'investor' | 'cargo_company';
  entityLabel: string;
  editable?: boolean;
  deletable?: boolean;
}>();

const emit = defineEmits<{
  (e: 'editParty', row: PeoplePartyRow): void;
  (e: 'deleteParty', row: PeoplePartyRow): void;
}>();

const authStore = useAuthStore();
const route = useRoute();
const search = ref('');
const rows = ref<PeoplePartyRow[]>([]);
const loading = ref(false);
const { goToCashMovement } = useProfileCashMovementNav();
const drawerOpen = ref(false);
const selected = ref<{ id: number; name: string } | null>(null);
const movementPartyId = ref(0);

const tenantId = computed(() => authStore.selectedTenant?.id ?? 0);
const booksTenantId = computed(() => authStore.selectedTenant?.id ?? 0);
const tenantName = computed(() => authStore.selectedTenant?.name ?? 'Company');
const tenantSlug = computed(() =>
  typeof route.params.tenantSlug === 'string' ? route.params.tenantSlug : undefined,
);

const showCashActions = computed(() => isProfileCashbookEnabled(props.entityType));

const movementPartyName = computed(() => selected.value?.name ?? 'Party');

const {
  openLocations,
  locationsPanelOpen,
  resolvedProfileId,
} = useProfileCashMovementDialog({
  tenantId,
  booksTenantId,
  entityType: computed(() => props.entityType),
  entityId: computed(() => movementPartyId.value),
  partyName: movementPartyName,
  tenantSlug,
  active: drawerOpen,
});

const partyMeta = (caption: string | null, code: string | null) => {
  const parts = [caption?.trim(), code?.trim()].filter(Boolean) as string[];
  return parts.length ? parts.join(' · ') : undefined;
};

const formatListMeta = (
  entityId: number,
  caption: string | null,
  code: string | null,
): string | undefined => {
  if (props.entityType === 'vendor') {
    const parts = [`ID ${entityId}`];
    const codePart = code?.trim();
    if (codePart) parts.push(codePart);
    const captionPart = caption?.trim();
    if (captionPart) parts.push(captionPart);
    return parts.join(' · ');
  }
  return partyMeta(caption, code);
};

const load = async () => {
  if (!tenantId.value || props.entityType === 'tenant') return;
  loading.value = true;
  try {
    const list = await cashbookRepository.listEntities({
      tenantId: tenantId.value,
      entityType: props.entityType,
      search: search.value || undefined,
      limit: 100,
    });
    rows.value = list.map((r) => ({
      id: r.entity_id,
      name: r.name,
      code: r.code,
      meta: formatListMeta(r.entity_id, r.caption, r.code),
      balance: r.available_balance,
      sourceUuid: r.source_uuid ?? null,
    }));
  } finally {
    loading.value = false;
  }
};

watch([() => props.entityType, search, tenantId], () => void load(), { immediate: true });

const openRow = (row: { id: number; name: string }) => {
  selected.value = row;
  movementPartyId.value = row.id;
  drawerOpen.value = true;
};

const bindMovementParty = (row: { id: number; name: string }) => {
  selected.value = row;
  movementPartyId.value = row.id;
};

const onRowDeposit = (row: { id: number; name: string }) => {
  bindMovementParty(row);
  goToCashMovement({
    kind: 'deposit',
    entityType: props.entityType,
    entityId: row.id,
    partyName: row.name,
  });
};

const onRowWithdraw = (row: { id: number; name: string }) => {
  bindMovementParty(row);
  goToCashMovement({
    kind: 'withdrawal',
    entityType: props.entityType,
    entityId: row.id,
    partyName: row.name,
  });
};

const onRowLocations = (row: { id: number; name: string }) => {
  bindMovementParty(row);
  void openLocations();
};

defineExpose({ load });
</script>

<style scoped lang="scss">
@import 'src/css/tf-entity-list.scss';

.people-party-drawer {
  background: var(--tf-neutral-surface);
  min-height: 0;
}

.people-party-drawer__header {
  border-bottom: 1px solid var(--tf-neutral-border, rgba(0, 0, 0, 0.08));
}

.min-width-0 {
  min-width: 0;
}
</style>