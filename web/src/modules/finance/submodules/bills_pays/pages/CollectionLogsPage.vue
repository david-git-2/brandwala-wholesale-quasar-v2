<template>
  <q-page class="q-pa-sm page-fixed-layout column no-wrap overflow-hidden q-gutter-y-xs">
    <q-card flat bordered class="q-pa-xs flex-shrink-0 list-toolbar-card">
      <div class="row items-center justify-between q-gutter-sm no-wrap">
        <TfDrawerSectionTabs
          v-model="activeTab"
          :tabs="sectionTabs"
          aria-label="Collection log view"
          class="col-grow"
        />
        <div class="row items-center q-gutter-xs no-wrap">
          <q-input
            v-if="activeTab !== 'daily_log' && searchOpen"
            v-model="search"
            outlined
            rounded
            dense
            autofocus
            debounce="300"
            placeholder="Search party, cheque #, bank…"
            hide-bottom-space
            style="width: 220px"
          >
            <template #append>
              <TfBtn
                variant="icon"
                icon="ph ph-x"
                aria-label="Close search"
                @click="closeSearch"
              />
            </template>
          </q-input>
          <TfBtn
            v-else-if="activeTab !== 'daily_log'"
            variant="icon"
            icon="ph ph-magnifying-glass"
            aria-label="Search"
            @click="searchOpen = true"
          >
            <q-tooltip>Search</q-tooltip>
          </TfBtn>
          <TfBtn
            variant="icon"
            icon="ph ph-book-open"
            aria-label="Guide / Help"
            @click="showGuide = true"
          >
            <q-tooltip>Guide / Help</q-tooltip>
          </TfBtn>
          <TfBtn
            variant="icon"
            color="primary"
            icon="ph ph-plus"
            aria-label="Log Cheque / Reminder"
            @click="showCreate = true"
          >
            <q-tooltip>Log Cheque / Reminder</q-tooltip>
          </TfBtn>
        </div>
      </div>

      <div v-if="activeTab === 'daily_log'" class="row items-center justify-between q-gutter-sm q-pt-xs q-px-xs wrap">
        <div class="row items-center q-gutter-xs">
          <TfBtn
            v-for="p in datePresets"
            :key="p.value"
            size="sm"
            :variant="datePreset === p.value ? 'primary' : 'secondary'"
            :label="p.label"
            @click="datePreset = p.value"
          />
          <template v-if="datePreset === 'custom'">
            <q-input v-model="customFrom" type="date" outlined dense hide-bottom-space />
            <span class="text-caption text-grey-7">to</span>
            <q-input v-model="customTo" type="date" outlined dense hide-bottom-space />
          </template>
        </div>
        <div class="text-subtitle2 text-weight-bold">
          Total Collected: {{ Number(dailyQuery.data.value?.total_collected ?? 0).toLocaleString() }} BDT
        </div>
      </div>
    </q-card>

    <div class="col overflow-hidden">
      <TfSkeletonRows v-if="isLoading && !displayRows.length" :rows="8" :cols="6" />
      <TfEmptyState
        v-else-if="!displayRows.length"
        title="No collection entries"
        message="Log a cheque or cash collection reminder to track pending collections."
      >
        <TfBtn variant="primary" size="md" icon="ph ph-plus" label="Log Cheque / Reminder" @click="showCreate = true" />
      </TfEmptyState>
      <q-table
        v-else
        flat
        bordered
        dense
        class="sticky-header-table full-width"
        :rows="displayRows"
        :columns="columns"
        row-key="id"
        :loading="isFetching"
        :rows-per-page-options="[0]"
        hide-pagination
      >
        <template #body-cell-party="props">
          <q-td :props="props">
            <div class="text-weight-medium">{{ props.row.profile_name || props.row.external_name }}</div>
            <div v-if="props.row.profile_phone || props.row.external_phone" class="text-caption text-grey-7">
              {{ props.row.profile_phone || props.row.external_phone }}
            </div>
          </q-td>
        </template>

        <template #body-cell-details="props">
          <q-td :props="props">
            <template v-if="props.row.entry_kind === 'cheque'">
              <div>{{ props.row.bank_name }} · {{ props.row.cheque_number }}</div>
              <div class="text-caption text-grey-7">{{ props.row.instrument_type }} · Due {{ props.row.cheque_date }}</div>
            </template>
            <template v-else>
              <div>{{ props.row.reminder_action === 'visit' ? 'Visit' : 'Call' }} Reminder</div>
              <div class="text-caption text-grey-7">Scheduled {{ props.row.scheduled_date }}</div>
            </template>
          </q-td>
        </template>

        <template #body-cell-amount="props">
          <q-td :props="props" class="text-right">
            <span v-if="activeTab === 'daily_log'">
              {{ Number(props.row.collected_amount ?? 0).toLocaleString() }} {{ props.row.currency_code }}
            </span>
            <span v-else-if="props.row.expected_amount !== null">
              {{ Number(props.row.expected_amount).toLocaleString() }} {{ props.row.currency_code }}
            </span>
            <span v-else class="text-caption text-grey-6">Open</span>
          </q-td>
        </template>

        <template #body-cell-status="props">
          <q-td :props="props">
            <TfStatusBadge :status="props.row.status" />
          </q-td>
        </template>

        <template #body-cell-actions="props">
          <q-td :props="props" class="text-right q-gutter-xs">
            <template v-if="activeTab === 'daily_log'">
              <TfBtn
                v-if="props.row.deposit_pays_id"
                variant="secondary"
                size="sm"
                label="View Pay"
                :to="{ name: 'app-pay-detail-page', params: { payId: String(props.row.deposit_pays_id) } }"
              />
            </template>
            <template v-else-if="props.row.entry_kind === 'cheque'">
              <TfBtn
                v-if="props.row.status === 'in_hand'"
                variant="secondary"
                size="sm"
                label="Submit"
                @click="onAction(props.row, 'submit_cheque')"
              />
              <TfBtn
                v-if="props.row.status === 'in_hand' || props.row.status === 'submitted'"
                variant="primary"
                size="sm"
                label="Mark Cashed"
                @click="openRealize(props.row)"
              />
              <TfBtn
                v-if="props.row.status === 'in_hand' || props.row.status === 'submitted'"
                variant="secondary"
                size="sm"
                label="Bounced"
                @click="onPromptAction(props.row, 'bounce_cheque', 'Bounce reason (optional)')"
              />
            </template>
            <template v-else>
              <TfBtn
                v-if="props.row.status !== 'collected' && props.row.status !== 'cancelled'"
                variant="primary"
                size="sm"
                label="Collect & Deposit"
                @click="openRealize(props.row)"
              />
              <TfBtn
                v-if="props.row.status !== 'collected' && props.row.status !== 'cancelled'"
                variant="secondary"
                size="sm"
                label="Reschedule"
                @click="onReschedule(props.row)"
              />
              <TfBtn
                v-if="props.row.status !== 'collected' && props.row.status !== 'cancelled'"
                variant="secondary"
                size="sm"
                label="Not Fulfilled"
                @click="onPromptAction(props.row, 'mark_not_fulfilled', 'Attempt note (optional)')"
              />
            </template>
          </q-td>
        </template>
      </q-table>
    </div>

    <CollectionGuideDialog v-model="showGuide" />
    <CollectionLogCreateDialog
      v-model="showCreate"
      :tenant-id="operatingTenantId"
      :books-tenant-id="booksTenantId"
      @created="invalidateAll"
    />
    <CollectionLogRealizeDialog
      v-model="showRealize"
      :books-tenant-id="booksTenantId"
      :item="realizeTarget"
      @realized="invalidateAll"
    />
  </q-page>
</template>

<script setup lang="ts">
import { computed, ref } from 'vue';
import { useQuasar, type QTableColumn } from 'quasar';
import { useQuery, useQueryClient } from '@tanstack/vue-query';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfDrawerSectionTabs, { type TfDrawerSectionTab } from 'src/components/ui/TfDrawerSectionTabs.vue';
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';
import TfSkeletonRows from 'src/components/ui/TfSkeletonRows.vue';
import TfStatusBadge from 'src/components/ui/TfStatusBadge.vue';
import CollectionGuideDialog from '../components/CollectionGuideDialog.vue';
import CollectionLogCreateDialog from '../components/CollectionLogCreateDialog.vue';
import CollectionLogRealizeDialog from '../components/CollectionLogRealizeDialog.vue';
import { collectionLogsRepository } from '../repositories/collectionLogsRepository';
import { collectionLogsQueryKeys } from '../services/collectionLogsQueryKeys';
import {
  getCollectionLogInvalidationKeys,
  resolveDatePreset,
  todayYmd,
  type CollectionLogItem,
  type CollectionLogTab,
  type DatePreset,
} from '../utils/collectionLogs';
import { showErrorNotification, showSuccessNotification } from 'src/utils/appFeedback';

const $q = useQuasar();
const authStore = useAuthStore();
const queryClient = useQueryClient();

const operatingTenantId = computed(() => authStore.selectedTenant?.id ?? 0);
const booksTenantId = computed(() => authStore.selectedTenant?.parent_id ?? authStore.selectedTenant?.id ?? 0);

const activeTab = ref<CollectionLogTab>('today_overdue');
const search = ref('');
const searchOpen = ref(false);
const datePreset = ref<DatePreset>('today');
const customFrom = ref(todayYmd());
const customTo = ref(todayYmd());
const showGuide = ref(false);
const showCreate = ref(false);
const showRealize = ref(false);
const realizeTarget = ref<CollectionLogItem | null>(null);

const sectionTabs: TfDrawerSectionTab[] = [
  { name: 'today_overdue', label: 'Today & Overdue', icon: 'ph ph-clock-countdown' },
  { name: 'uncashed_cheques', label: 'Uncashed Cheques', icon: 'ph ph-bank' },
  { name: 'daily_log', label: 'Collected / Cashed Log', icon: 'ph ph-check-circle' },
];

const datePresets: Array<{ label: string; value: DatePreset }> = [
  { label: 'Today', value: 'today' },
  { label: 'Yesterday', value: 'yesterday' },
  { label: 'Last 7 Days', value: 'last_7_days' },
  { label: 'Custom Range', value: 'custom' },
];

const dateRange = computed(() => resolveDatePreset(datePreset.value, todayYmd(), customFrom.value, customTo.value));

const listQuery = useQuery({
  queryKey: computed(() => collectionLogsQueryKeys.list(booksTenantId.value, activeTab.value, search.value)),
  queryFn: () =>
    collectionLogsRepository.list(
      booksTenantId.value,
      activeTab.value === 'uncashed_cheques' ? 'uncashed_cheques' : 'today_overdue',
      search.value,
    ),
  enabled: computed(() => booksTenantId.value > 0 && activeTab.value !== 'daily_log'),
});

const dailyQuery = useQuery({
  queryKey: computed(() => collectionLogsQueryKeys.daily(booksTenantId.value, dateRange.value.from, dateRange.value.to)),
  queryFn: () => collectionLogsRepository.dailyLog(booksTenantId.value, dateRange.value.from, dateRange.value.to),
  enabled: computed(() => booksTenantId.value > 0 && activeTab.value === 'daily_log'),
});

const displayRows = computed(() =>
  activeTab.value === 'daily_log' ? (dailyQuery.data.value?.items ?? []) : (listQuery.data.value ?? []),
);
const isLoading = computed(() =>
  activeTab.value === 'daily_log' ? dailyQuery.isLoading.value : listQuery.isLoading.value,
);
const isFetching = computed(() =>
  activeTab.value === 'daily_log' ? dailyQuery.isFetching.value : listQuery.isFetching.value,
);

const columns: QTableColumn[] = [
  { name: 'party', label: 'Party', field: 'profile_name', align: 'left' },
  { name: 'details', label: 'Instrument / Reminder', field: 'entry_kind', align: 'left' },
  { name: 'amount', label: 'Amount', field: 'expected_amount', align: 'right' },
  { name: 'status', label: 'Status', field: 'status', align: 'left' },
  { name: 'actions', label: 'Actions', field: 'id', align: 'right' },
];

function closeSearch() {
  search.value = '';
  searchOpen.value = false;
}

async function invalidateAll() {
  await Promise.all(
    getCollectionLogInvalidationKeys(booksTenantId.value).map((queryKey) =>
      queryClient.invalidateQueries({ queryKey }),
    ),
  );
}

function openRealize(item: CollectionLogItem) {
  realizeTarget.value = item;
  showRealize.value = true;
}

async function onAction(
  item: CollectionLogItem,
  action: 'submit_cheque' | 'bounce_cheque' | 'reschedule' | 'mark_not_fulfilled',
  payload: Record<string, unknown> = {},
) {
  try {
    await collectionLogsRepository.update(item.id, action, payload);
    showSuccessNotification('Collection log updated.');
    await invalidateAll();
  } catch (e: unknown) {
    showErrorNotification(e instanceof Error ? e.message : 'Update failed.');
  }
}

function onPromptAction(
  item: CollectionLogItem,
  action: 'bounce_cheque' | 'mark_not_fulfilled',
  title: string,
) {
  $q.dialog({
    title,
    prompt: { model: '', type: 'text' },
    cancel: true,
  }).onOk((note: string) => {
    void onAction(item, action, { note });
  });
}

function onReschedule(item: CollectionLogItem) {
  $q.dialog({
    title: 'Reschedule Follow-Up Date',
    prompt: { model: item.scheduled_date ?? todayYmd(), type: 'date' },
    cancel: true,
  }).onOk((scheduled_date: string) => {
    if (scheduled_date) void onAction(item, 'reschedule', { scheduled_date });
  });
}
</script>
