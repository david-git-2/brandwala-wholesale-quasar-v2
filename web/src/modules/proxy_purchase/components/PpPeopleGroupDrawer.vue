<template>
  <q-drawer
    :model-value="modelValue"
    side="right"
    overlay
    bordered
    :width="440"
    @update:model-value="$emit('update:modelValue', $event)"
  >
    <div v-if="group" class="column full-height no-wrap">
      <div class="row items-center justify-between q-pa-md border-bottom">
        <div class="ellipsis">
          <div class="text-subtitle1 text-weight-bold ellipsis">{{ group.name }}</div>
          <div class="text-caption text-grey-7">
            <template v-if="group.type === 'cargo'">Bill party (profile only)</template>
            <template v-else>{{ group.type }} · {{ group.member_count }} members</template>
          </div>
        </div>
        <q-btn flat round dense icon="ph ph-x" :ripple="false" @click="$emit('update:modelValue', false)" />
      </div>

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

      <template v-if="group.type !== 'cargo'">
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
      <div v-else class="col q-px-md q-pb-md text-body2 text-grey-7">
        Used on cargo AP bills for shipments. No proxy portal or members.
      </div>
    </div>
  </q-drawer>
</template>

<script setup lang="ts">
import { computed, ref, watch } from 'vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfSkeletonRows from 'src/components/ui/TfSkeletonRows.vue';
import type { PpPeopleGroup } from '../types/ppPeople';
import { usePpPeopleGroupMembersQuery } from '../composables/usePpPeopleGroupMembersQuery';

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

const profitRateDraft = ref<number>(8);

watch(
  () => props.group,
  (g) => {
    profitRateDraft.value = Number(g?.profit_rate ?? 8);
  },
  { immediate: true },
);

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