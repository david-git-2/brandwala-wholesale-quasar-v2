<template>
  <q-card flat bordered class="today-plan-card">
    <q-card-section class="q-pa-sm q-pb-xs">
      <div class="row items-center justify-between q-gutter-xs">
        <div class="row items-center q-gutter-xs">
          <div class="text-overline today-plan-muted">Collection logs · Today &amp; overdue</div>
          <span v-if="items.length > 0" class="text-caption text-weight-medium tf-num">
            ({{ items.length }}{{ hasMore ? '+' : '' }})
          </span>
        </div>
        <TfBtn
          variant="secondary"
          size="sm"
          label="Open all"
          icon="ph ph-arrow-square-out"
          :to="to"
        />
      </div>
    </q-card-section>

    <q-card-section v-if="loading" class="q-pa-sm q-pt-none">
      <q-skeleton type="rect" height="56px" class="q-mb-xs" />
      <q-skeleton type="rect" height="56px" />
    </q-card-section>

    <q-card-section v-else-if="!items.length" class="q-pa-sm q-pt-none">
      <TfEmptyState
        title="No collections due today or overdue"
        message="All due cheques and cash collection reminders are up to date."
        icon="ph ph-check-circle"
      />
    </q-card-section>

    <q-list v-else dense bordered separator class="rounded-borders q-mx-sm q-mb-sm">
      <q-item
        v-for="item in items"
        :key="item.id"
        :to="to"
        clickable
        :ripple="false"
        class="q-py-xs"
      >
        <q-item-section avatar class="min-width-none q-pr-xs">
          <q-icon
            :name="item.entry_kind === 'cheque' ? 'ph ph-bank' : 'ph ph-phone-call'"
            size="18px"
            class="today-plan-muted"
          />
        </q-item-section>

        <q-item-section class="q-pl-none">
          <q-item-label class="text-body2 text-weight-medium">
            {{ item.profile_name || item.external_name }}
          </q-item-label>
          <q-item-label caption class="today-plan-muted">
            <template v-if="item.entry_kind === 'cheque'">
              {{ item.bank_name }} · {{ item.cheque_number }} · Due {{ item.cheque_date }}
            </template>
            <template v-else>
              {{ item.reminder_action === 'visit' ? 'Visit' : 'Call' }} reminder · Scheduled {{ item.scheduled_date }}
            </template>
          </q-item-label>
        </q-item-section>

        <q-item-section side>
          <div class="row items-center q-gutter-xs no-wrap">
            <TfStatusBadge
              v-if="dueTimingBadge(item)"
              :status="dueTimingBadge(item)!.status"
              :label="dueTimingBadge(item)!.label"
            />
            <TfStatusBadge
              :status="item.status"
              :label="formatCollectionStatusLabel(item.status)"
            />
            <span class="text-body2 text-weight-medium tf-num q-ml-xs">
              <template v-if="item.expected_amount !== null">
                {{ Number(item.expected_amount).toLocaleString() }} {{ item.currency_code }}
              </template>
              <template v-else>Open</template>
            </span>
          </div>
        </q-item-section>
      </q-item>
    </q-list>
  </q-card>
</template>

<script setup lang="ts">
import type { RouteLocationRaw } from 'vue-router';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfEmptyState from 'src/components/ui/TfEmptyState.vue';
import TfStatusBadge from 'src/components/ui/TfStatusBadge.vue';
import {
  formatCollectionStatusLabel,
  getCollectionDueTimingBadge,
  todayYmd,
  type CollectionLogItem,
} from 'src/modules/finance/submodules/bills_pays/utils/collectionLogs';

defineProps<{
  items: CollectionLogItem[];
  hasMore?: boolean;
  loading?: boolean;
  to: RouteLocationRaw;
}>();

const currentTodayYmd = todayYmd();
const dueTimingBadge = (item: CollectionLogItem) => getCollectionDueTimingBadge(item, currentTodayYmd);
</script>

<style scoped>
.today-plan-card {
  border-radius: var(--tf-radius-md, 12px);
}

.today-plan-muted {
  color: var(--tf-neutral-muted);
}
</style>
