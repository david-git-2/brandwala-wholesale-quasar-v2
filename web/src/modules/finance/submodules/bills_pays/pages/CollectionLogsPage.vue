<template>
  <q-page class="q-pa-sm page-fixed-layout column no-wrap overflow-hidden q-gutter-y-xs">
    <q-card flat bordered class="q-pa-xs flex-shrink-0 list-toolbar-card">
      <div class="row items-center justify-between q-gutter-sm no-wrap">
        <TfCraftTabs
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
            @click="openCreate"
          >
            <q-tooltip>Log Cheque / Reminder</q-tooltip>
          </TfBtn>
        </div>
      </div>

      <div v-if="activeTab === 'all'" class="row items-center justify-between q-gutter-sm q-pt-xs q-px-xs wrap">
        <div class="row items-center q-gutter-xs">
          <TfBtn
            v-for="p in allDatePresets"
            :key="p.value"
            size="sm"
            :variant="allDatePreset === p.value ? 'primary' : 'secondary'"
            :label="p.label"
            @click="allDatePreset = p.value"
          />
          <template v-if="allDatePreset === 'custom'">
            <q-input v-model="allCustomFrom" outlined dense hide-bottom-space readonly style="width: 140px">
              <template #append>
                <q-icon name="ph ph-calendar" class="cursor-pointer">
                  <q-popup-proxy cover transition-show="scale" transition-hide="scale">
                    <q-date v-model="allCustomFrom" mask="YYYY-MM-DD">
                      <div class="row items-center justify-end">
                        <q-btn v-close-popup label="Done" color="primary" flat no-caps />
                      </div>
                    </q-date>
                  </q-popup-proxy>
                </q-icon>
              </template>
            </q-input>
            <span class="text-caption text-grey-7">to</span>
            <q-input v-model="allCustomTo" outlined dense hide-bottom-space readonly style="width: 140px">
              <template #append>
                <q-icon name="ph ph-calendar" class="cursor-pointer">
                  <q-popup-proxy cover transition-show="scale" transition-hide="scale">
                    <q-date v-model="allCustomTo" mask="YYYY-MM-DD">
                      <div class="row items-center justify-end">
                        <q-btn v-close-popup label="Done" color="primary" flat no-caps />
                      </div>
                    </q-date>
                  </q-popup-proxy>
                </q-icon>
              </template>
            </q-input>
          </template>
        </div>
        <div v-if="allDateRange.from" class="text-caption text-grey-7">
          {{ allDateRange.from }} to {{ allDateRange.to }}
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
            <q-input v-model="customFrom" outlined dense hide-bottom-space readonly style="width: 140px">
              <template #append>
                <q-icon name="ph ph-calendar" class="cursor-pointer">
                  <q-popup-proxy cover transition-show="scale" transition-hide="scale">
                    <q-date v-model="customFrom" mask="YYYY-MM-DD">
                      <div class="row items-center justify-end">
                        <q-btn v-close-popup label="Done" color="primary" flat no-caps />
                      </div>
                    </q-date>
                  </q-popup-proxy>
                </q-icon>
              </template>
            </q-input>
            <span class="text-caption text-grey-7">to</span>
            <q-input v-model="customTo" outlined dense hide-bottom-space readonly style="width: 140px">
              <template #append>
                <q-icon name="ph ph-calendar" class="cursor-pointer">
                  <q-popup-proxy cover transition-show="scale" transition-hide="scale">
                    <q-date v-model="customTo" mask="YYYY-MM-DD">
                      <div class="row items-center justify-end">
                        <q-btn v-close-popup label="Done" color="primary" flat no-caps />
                      </div>
                    </q-date>
                  </q-popup-proxy>
                </q-icon>
              </template>
            </q-input>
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
        <TfBtn variant="primary" size="md" icon="ph ph-plus" label="Log Cheque / Reminder" @click="openCreate" />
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
            <div v-if="props.row.entry_kind === 'cheque'">
              {{ props.row.bank_name }} · {{ props.row.cheque_number }}
            </div>
            <div v-else>
              {{ props.row.reminder_action === 'visit' ? 'Visit' : 'Call' }} Reminder
            </div>
            <div class="row items-center q-gutter-xs text-caption text-grey-7">
              <span v-if="props.row.entry_kind === 'cheque'">{{ props.row.instrument_type }} ·</span>
              <button
                v-if="activeTab !== 'daily_log' && isRowActive(props.row)"
                type="button"
                class="tf-inline-date-btn"
                @click.stop
              >
                <span>{{ formatRowDateLabel(props.row) }}</span>
                <q-icon name="ph ph-pencil-simple" size="12px" class="q-ml-xs" />
                <q-popup-proxy
                  :ref="(el) => setInlineDatePopupRef(props.row.id, el)"
                  cover
                  transition-show="scale"
                  transition-hide="scale"
                  @before-show="openInlineDate(props.row)"
                >
                  <q-card flat bordered>
                    <div class="q-pa-xs">
                      <q-input
                        v-model="inlineDateDraft"
                        outlined
                        dense
                        hide-bottom-space
                        mask="####-##-##"
                        placeholder="YYYY-MM-DD"
                        @keyup.enter="saveInlineDate(props.row)"
                      />
                    </div>
                    <q-date v-model="inlineDateDraft" mask="YYYY-MM-DD" minimal />
                    <q-separator />
                    <q-card-actions align="right" class="q-px-sm q-py-xs q-gutter-xs">
                      <q-btn v-close-popup flat dense no-caps label="Cancel" />
                      <q-btn
                        unelevated
                        dense
                        no-caps
                        color="primary"
                        label="Save"
                        :loading="inlineDateSaving"
                        :disable="!isValidYmd(inlineDateDraft) || inlineDateSaving"
                        @click="saveInlineDate(props.row)"
                      />
                    </q-card-actions>
                  </q-card>
                </q-popup-proxy>
              </button>
              <span v-else>{{ formatRowDateLabel(props.row) }}</span>
              <TfStatusBadge
                v-if="getDueTimingBadge(props.row)"
                :status="getDueTimingBadge(props.row)!.status"
                :label="getDueTimingBadge(props.row)!.label"
              />
            </div>
          </q-td>
        </template>

        <template #body-cell-amount="props">
          <q-td :props="props" class="text-right" style="font-variant-numeric: tabular-nums">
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
            <TfStatusBadge :status="props.row.status" :label="formatStatusLabel(props.row.status)" />
          </q-td>
        </template>

        <template #body-cell-actions="props">
          <q-td :props="props" class="text-right">
            <div class="row items-center justify-end q-gutter-xs no-wrap">
              <template v-if="activeTab === 'daily_log'">
                <TfBtn
                  v-if="props.row.deposit_pays_id"
                  variant="secondary"
                  size="sm"
                  label="View Pay"
                  :to="{ name: 'app-pay-detail-page', params: { payId: String(props.row.deposit_pays_id) } }"
                />
                <TfBtn
                  variant="icon"
                  icon="ph ph-copy"
                  aria-label="Copy entry"
                  @click="openCopy(props.row)"
                >
                  <q-tooltip>Copy</q-tooltip>
                </TfBtn>
              </template>
              <template v-else>
                <TfBtn
                  v-if="props.row.entry_kind === 'cheque' && (props.row.status === 'in_hand' || props.row.status === 'submitted')"
                  variant="primary"
                  size="sm"
                  label="Mark Cashed"
                  @click="openRealize(props.row)"
                />
                <TfBtn
                  v-else-if="props.row.entry_kind === 'cash_reminder' && props.row.status !== 'collected' && props.row.status !== 'cancelled'"
                  variant="primary"
                  size="sm"
                  label="Collect"
                  @click="openRealize(props.row)"
                />

                <TfBtn
                  variant="icon"
                  icon="ph ph-dots-three-vertical"
                  aria-label="More actions"
                >
                  <q-menu auto-close>
                    <q-list dense style="min-width: 160px">
                      <q-item clickable @click="openCopy(props.row)">
                        <q-item-section avatar style="min-width: 28px">
                          <q-icon name="ph ph-copy" size="16px" />
                        </q-item-section>
                        <q-item-section>Copy</q-item-section>
                      </q-item>

                      <template v-if="isRowActive(props.row)">
                        <q-item clickable @click="openEdit(props.row)">
                          <q-item-section avatar style="min-width: 28px">
                            <q-icon name="ph ph-pencil-simple" size="16px" />
                          </q-item-section>
                          <q-item-section>Edit</q-item-section>
                        </q-item>

                        <template v-if="props.row.entry_kind === 'cheque'">
                          <q-item
                            v-if="props.row.status === 'in_hand'"
                            clickable
                            @click="onAction(props.row, 'submit_cheque')"
                          >
                            <q-item-section avatar style="min-width: 28px">
                              <q-icon name="ph ph-bank" size="16px" />
                            </q-item-section>
                            <q-item-section>Submit to Bank</q-item-section>
                          </q-item>
                          <q-item
                            clickable
                            @click="onPromptAction(props.row, 'bounce_cheque', 'Bounce reason (optional)')"
                          >
                            <q-item-section avatar style="min-width: 28px">
                              <q-icon name="ph ph-warning-circle" size="16px" color="negative" />
                            </q-item-section>
                            <q-item-section class="text-negative">Mark Bounced</q-item-section>
                          </q-item>
                        </template>

                        <template v-else>
                          <q-item clickable @click="onReschedule(props.row)">
                            <q-item-section avatar style="min-width: 28px">
                              <q-icon name="ph ph-calendar" size="16px" />
                            </q-item-section>
                            <q-item-section>Reschedule</q-item-section>
                          </q-item>
                          <q-item
                            clickable
                            @click="onPromptAction(props.row, 'mark_not_fulfilled', 'Attempt note (optional)')"
                          >
                            <q-item-section avatar style="min-width: 28px">
                              <q-icon name="ph ph-x-circle" size="16px" color="negative" />
                            </q-item-section>
                            <q-item-section class="text-negative">Not Fulfilled</q-item-section>
                          </q-item>
                        </template>
                      </template>
                    </q-list>
                  </q-menu>
                </TfBtn>
              </template>
            </div>
          </q-td>
        </template>
      </q-table>

      <div
        v-if="activeTab !== 'daily_log' && listQuery.hasNextPage.value"
        class="row justify-center q-py-sm"
      >
        <TfBtn
          variant="secondary"
          size="md"
          label="Load More"
          :loading="listQuery.isFetchingNextPage.value"
          :disable="listQuery.isFetchingNextPage.value"
          @click="listQuery.fetchNextPage()"
        />
      </div>
    </div>

    <CollectionGuideDialog v-model="showGuide" />
    <CollectionLogCreateDialog
      v-model="showCreate"
      :tenant-id="operatingTenantId"
      :books-tenant-id="booksTenantId"
      :edit-item="editTarget"
      :copy-item="copyTarget"
      :focus-field="editFocusField"
      @created="invalidateAll"
    />
    <CollectionLogRealizeDialog
      v-model="showRealize"
      :books-tenant-id="booksTenantId"
      :item="realizeTarget"
      @realized="invalidateAll"
    />

    <q-dialog v-model="promptDialog.open">
      <q-card flat bordered style="width: 420px; max-width: 95vw">
        <q-card-section class="row items-center justify-between q-pb-sm">
          <div class="text-subtitle1 text-weight-bold">{{ promptDialog.title }}</div>
          <TfBtn variant="icon" icon="ph ph-x" aria-label="Close" @click="promptDialog.open = false" />
        </q-card-section>
        <q-separator />
        <q-card-section>
          <q-input
            v-model="promptDialog.note"
            outlined
            dense
            hide-bottom-space
            autofocus
            type="textarea"
            rows="2"
            label="Note (optional)"
          />
        </q-card-section>
        <q-separator />
        <q-card-actions align="right" class="q-pa-md q-gutter-sm">
          <TfBtn variant="secondary" size="md" label="Cancel" @click="promptDialog.open = false" />
          <TfBtn variant="primary" size="md" label="Confirm" @click="submitPromptAction" />
        </q-card-actions>
      </q-card>
    </q-dialog>
  </q-page>
</template>

<script setup lang="ts">
import { computed, ref } from 'vue';
import { type QPopupProxy, type QTableColumn } from 'quasar';
import { useInfiniteQuery, useQuery, useQueryClient } from '@tanstack/vue-query';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfCraftTabs, { type TfCraftTab } from 'src/components/ui/TfCraftTabs.vue';
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';
import TfSkeletonRows from 'src/components/ui/TfSkeletonRows.vue';
import TfStatusBadge from 'src/components/ui/TfStatusBadge.vue';
import CollectionGuideDialog from '../components/CollectionGuideDialog.vue';
import CollectionLogCreateDialog from '../components/CollectionLogCreateDialog.vue';
import CollectionLogRealizeDialog from '../components/CollectionLogRealizeDialog.vue';
import { collectionLogsRepository } from '../repositories/collectionLogsRepository';
import { collectionLogsQueryKeys } from '../services/collectionLogsQueryKeys';
import {
  formatCollectionStatusLabel,
  getCollectionDueTimingBadge,
  getCollectionLogInvalidationKeys,
  isValidYmd,
  resolveAllDatePreset,
  resolveDatePreset,
  todayYmd,
  type AllDatePreset,
  type CollectionLogCursor,
  type CollectionLogItem,
  type CollectionLogTab,
  type DatePreset,
} from '../utils/collectionLogs';
import { showErrorNotification, showSuccessNotification } from 'src/utils/appFeedback';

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
const allDatePreset = ref<AllDatePreset>('all_time');
const allCustomFrom = ref(todayYmd());
const allCustomTo = ref(todayYmd());
const showGuide = ref(false);
const showCreate = ref(false);
const showRealize = ref(false);
const realizeTarget = ref<CollectionLogItem | null>(null);
const editTarget = ref<CollectionLogItem | null>(null);
const copyTarget = ref<CollectionLogItem | null>(null);
const editFocusField = ref<'scheduled_date' | null>(null);
const inlineDateDraft = ref('');
const inlineDateSaving = ref(false);
const inlineDatePopups = new Map<number, QPopupProxy>();
const promptDialog = ref<{
  open: boolean;
  item: CollectionLogItem | null;
  action: 'bounce_cheque' | 'mark_not_fulfilled';
  title: string;
  note: string;
}>({
  open: false,
  item: null,
  action: 'bounce_cheque',
  title: '',
  note: '',
});

const sectionTabs: TfCraftTab[] = [
  { name: 'today_overdue', label: 'Today & Overdue', icon: 'ph ph-clock-countdown', color: 'warning' },
  { name: 'uncashed_cheques', label: 'Uncashed Cheques', icon: 'ph ph-bank', color: 'info' },
  { name: 'all', label: 'All', icon: 'ph ph-list-bullets', color: 'primary' },
  { name: 'daily_log', label: 'Collected / Cashed Log', icon: 'ph ph-check-circle', color: 'positive' },
];

const allDatePresets: Array<{ label: string; value: AllDatePreset }> = [
  { label: 'All Time', value: 'all_time' },
  { label: 'This Week', value: 'this_week' },
  { label: 'This Month', value: 'this_month' },
  { label: 'Custom Range', value: 'custom' },
];

const allDateRange = computed(() =>
  resolveAllDatePreset(allDatePreset.value, todayYmd(), allCustomFrom.value, allCustomTo.value),
);

const datePresets: Array<{ label: string; value: DatePreset }> = [
  { label: 'Today', value: 'today' },
  { label: 'Yesterday', value: 'yesterday' },
  { label: 'Last 7 Days', value: 'last_7_days' },
  { label: 'Custom Range', value: 'custom' },
];

const dateRange = computed(() => resolveDatePreset(datePreset.value, todayYmd(), customFrom.value, customTo.value));

const listQuery = useInfiniteQuery({
  queryKey: computed(() =>
    collectionLogsQueryKeys.list(
      booksTenantId.value,
      activeTab.value,
      search.value,
      activeTab.value === 'all' ? allDateRange.value.from : null,
      activeTab.value === 'all' ? allDateRange.value.to : null,
    ),
  ),
  initialPageParam: null as CollectionLogCursor | null,
  queryFn: ({ pageParam }) => {
    const tab = activeTab.value === 'uncashed_cheques' || activeTab.value === 'all' ? activeTab.value : 'today_overdue';
    return collectionLogsRepository.list(
      booksTenantId.value,
      tab,
      search.value,
      tab === 'all' ? allDateRange.value.from : null,
      tab === 'all' ? allDateRange.value.to : null,
      50,
      pageParam,
    );
  },
  getNextPageParam: (lastPage) => (lastPage.has_more ? lastPage.next_cursor : undefined),
  enabled: computed(() => booksTenantId.value > 0 && activeTab.value !== 'daily_log'),
});

const dailyQuery = useQuery({
  queryKey: computed(() => collectionLogsQueryKeys.daily(booksTenantId.value, dateRange.value.from, dateRange.value.to)),
  queryFn: () => collectionLogsRepository.dailyLog(booksTenantId.value, dateRange.value.from, dateRange.value.to),
  enabled: computed(() => booksTenantId.value > 0 && activeTab.value === 'daily_log'),
});

const displayRows = computed(() =>
  activeTab.value === 'daily_log'
    ? (dailyQuery.data.value?.items ?? [])
    : (listQuery.data.value?.pages.flatMap((p) => p.items) ?? []),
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

const currentTodayYmd = todayYmd();

const formatStatusLabel = formatCollectionStatusLabel;
const getDueTimingBadge = (row: CollectionLogItem) => getCollectionDueTimingBadge(row, currentTodayYmd);

function isRowActive(row: CollectionLogItem): boolean {
  if (row.entry_kind === 'cheque') {
    return row.status === 'in_hand' || row.status === 'submitted';
  }
  return row.status !== 'collected' && row.status !== 'cancelled';
}

function closeSearch() {
  search.value = '';
  searchOpen.value = false;
}

async function invalidateAll() {
  await Promise.all(
    getCollectionLogInvalidationKeys(booksTenantId.value).map((queryKey) =>
      // bandwidth-ok: user-triggered collection log mutation refreshes active list
      queryClient.invalidateQueries({ queryKey }),
    ),
  );
}

function openCreate() {
  editTarget.value = null;
  copyTarget.value = null;
  editFocusField.value = null;
  showCreate.value = true;
}

function openEdit(item: CollectionLogItem) {
  editTarget.value = item;
  copyTarget.value = null;
  editFocusField.value = null;
  showCreate.value = true;
}

function openCopy(item: CollectionLogItem) {
  editTarget.value = null;
  copyTarget.value = item;
  editFocusField.value = null;
  showCreate.value = true;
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
  promptDialog.value = {
    open: true,
    item,
    action,
    title,
    note: '',
  };
}

function submitPromptAction() {
  const { item, action, note } = promptDialog.value;
  promptDialog.value.open = false;
  if (item) {
    void onAction(item, action, { note });
  }
}

function onReschedule(item: CollectionLogItem) {
  editTarget.value = item;
  copyTarget.value = null;
  editFocusField.value = 'scheduled_date';
  showCreate.value = true;
}

function formatRowDateLabel(row: CollectionLogItem): string {
  return row.entry_kind === 'cheque'
    ? `Due ${row.cheque_date ?? ''}`
    : `Scheduled ${row.scheduled_date ?? ''}`;
}

function setInlineDatePopupRef(id: number, el: unknown) {
  if (el) {
    inlineDatePopups.set(id, el as QPopupProxy);
  } else {
    inlineDatePopups.delete(id);
  }
}

function openInlineDate(row: CollectionLogItem) {
  inlineDateDraft.value = (row.entry_kind === 'cheque' ? row.cheque_date : row.scheduled_date) ?? todayYmd();
}

async function saveInlineDate(row: CollectionLogItem) {
  const newDate = inlineDateDraft.value;
  if (!isValidYmd(newDate) || inlineDateSaving.value) return;

  const currentDate = row.entry_kind === 'cheque' ? row.cheque_date : row.scheduled_date;
  if (newDate === currentDate) {
    inlineDatePopups.get(row.id)?.hide();
    return;
  }

  inlineDateSaving.value = true;
  try {
    const payload = row.entry_kind === 'cheque'
      ? { cheque_date: newDate }
      : { scheduled_date: newDate };
    await collectionLogsRepository.update(row.id, 'edit', payload);
    showSuccessNotification('Date updated.');
    inlineDatePopups.get(row.id)?.hide();
    await invalidateAll();
  } catch (e: unknown) {
    showErrorNotification(e instanceof Error ? e.message : 'Failed to update date.');
  } finally {
    inlineDateSaving.value = false;
  }
}
</script>

<style scoped>
.tf-inline-date-btn {
  display: inline-flex;
  align-items: center;
  padding: 0 4px;
  margin: 0 -4px;
  border: 0;
  border-radius: 4px;
  background: transparent;
  color: inherit;
  font: inherit;
  cursor: pointer;
  text-decoration: underline;
  text-decoration-style: dashed;
  text-underline-offset: 2px;
}

.tf-inline-date-btn:hover {
  color: var(--q-primary);
  background: color-mix(in srgb, var(--q-primary) 8%, transparent);
}
</style>
