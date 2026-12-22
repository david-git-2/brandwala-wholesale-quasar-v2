<template>
  <q-dialog :model-value="modelValue" @update:model-value="emit('update:modelValue', $event)">
    <q-card flat bordered style="width: 480px; max-width: 95vw">
      <q-card-section class="row items-center justify-between q-pb-sm">
        <div class="text-subtitle1 text-weight-bold">
          {{ item?.entry_kind === 'cheque' ? 'Mark Cheque Cashed & Deposit' : 'Collect & Deposit' }}
        </div>
        <TfBtn flat round dense icon="ph ph-x" @click="emit('update:modelValue', false)" />
      </q-card-section>

      <q-separator />

      <q-card-section v-if="item" class="q-gutter-sm">
        <div class="text-body2">
          <strong>Party:</strong> {{ item.profile_name || item.external_name }}
          <span v-if="item.cheque_number" class="text-grey-7">
            ({{ item.bank_name }} · {{ item.cheque_number }})
          </span>
        </div>

        <q-input
          v-model.number="collectedAmount"
          type="number"
          min="0.01"
          step="any"
          outlined
          dense
          hide-bottom-space
          label="Collected Amount (BDT) *"
        />

        <q-select
          v-if="item.entry_kind === 'cash_reminder'"
          v-model="collectionMethod"
          outlined
          dense
          hide-bottom-space
          emit-value
          map-options
          label="Collection Method *"
          :options="COLLECTION_METHOD_OPTIONS"
        />
        <div
          v-if="item.entry_kind === 'cash_reminder' && selectedMethodHint"
          class="text-caption text-grey-7"
        >
          {{ selectedMethodHint }}
        </div>

        <q-input
          v-model="collectedDate"
          outlined
          dense
          hide-bottom-space
          readonly
          label="Actual Collection / Encashment Date *"
        >
          <template #append>
            <q-icon name="ph ph-calendar" class="cursor-pointer">
              <q-popup-proxy cover transition-show="scale" transition-hide="scale">
                <q-date v-model="collectedDate" mask="YYYY-MM-DD">
                  <div class="row items-center justify-end">
                    <q-btn v-close-popup label="Done" color="primary" flat no-caps />
                  </div>
                </q-date>
              </q-popup-proxy>
            </q-icon>
          </template>
        </q-input>

        <template v-if="item.entry_kind === 'cash_reminder' && partialRemainder !== null">
          <q-checkbox
            v-model="createRemainder"
            dense
            :label="`Create follow-up reminder for remaining ${partialRemainder.toLocaleString()} BDT`"
          />
          <q-input
            v-if="createRemainder"
            v-model="nextScheduledDate"
            outlined
            dense
            hide-bottom-space
            readonly
            label="Next Follow-Up Date *"
          >
            <template #append>
              <q-icon name="ph ph-calendar" class="cursor-pointer">
                <q-popup-proxy cover transition-show="scale" transition-hide="scale">
                  <q-date v-model="nextScheduledDate" mask="YYYY-MM-DD">
                    <div class="row items-center justify-end">
                      <q-btn v-close-popup label="Done" color="primary" flat no-caps />
                    </div>
                  </q-date>
                </q-popup-proxy>
              </q-icon>
            </template>
          </q-input>
        </template>

        <q-input
          v-model="notes"
          outlined
          dense
          hide-bottom-space
          type="textarea"
          rows="2"
          label="Notes"
        />

        <div v-if="formError" class="text-caption text-negative">
          {{ formError }}
        </div>
      </q-card-section>

      <q-separator />

      <q-card-actions align="right" class="q-pa-md q-gutter-sm">
        <TfBtn variant="secondary" size="md" label="Cancel" :disable="submitting" @click="emit('update:modelValue', false)" />
        <TfBtn
          variant="primary"
          size="md"
          label="Confirm & Deposit"
          :loading="submitting"
          :disable="submitting"
          @click="onSubmit"
        />
      </q-card-actions>
    </q-card>
  </q-dialog>
</template>

<script setup lang="ts">
import { computed, ref, watch } from 'vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import { collectionLogsRepository } from '../repositories/collectionLogsRepository';
import {
  COLLECTION_METHOD_OPTIONS,
  computePartialRemainder,
  todayYmd,
  type CollectionLogItem,
} from '../utils/collectionLogs';
import { showErrorNotification, showSuccessNotification } from 'src/utils/appFeedback';

const props = defineProps<{
  modelValue: boolean;
  booksTenantId: number;
  item: CollectionLogItem | null;
}>();

const emit = defineEmits<{
  (e: 'update:modelValue', val: boolean): void;
  (e: 'realized'): void;
}>();

const collectedAmount = ref<number>(0);
const collectionMethod = ref<string>('cash');
const collectedDate = ref<string>(todayYmd());
const createRemainder = ref(false);
const nextScheduledDate = ref<string>(todayYmd());
const notes = ref('');
const formError = ref<string | null>(null);
const submitting = ref(false);
const idempotencyKey = ref<string | null>(null);

const selectedMethodHint = computed(
  () => COLLECTION_METHOD_OPTIONS.find((m) => m.value === collectionMethod.value)?.hint ?? '',
);

const partialRemainder = computed(() => {
  if (!props.item) return null;
  return computePartialRemainder(props.item.expected_amount, Number(collectedAmount.value) || 0);
});

watch(
  () => [props.modelValue, props.item] as const,
  ([open, item]) => {
    if (open && item) {
      collectedAmount.value = item.expected_amount ?? 0;
      collectionMethod.value = item.collection_method || 'cash';
      collectedDate.value = todayYmd();
      createRemainder.value = false;
      nextScheduledDate.value = todayYmd();
      notes.value = '';
      formError.value = null;
      idempotencyKey.value = crypto.randomUUID();
    }
  },
);

async function onSubmit() {
  if (submitting.value || !props.item) return;
  formError.value = null;

  const amt = Number(collectedAmount.value);
  if (!Number.isFinite(amt) || amt <= 0) {
    formError.value = 'Collected amount must be greater than 0.';
    return;
  }

  submitting.value = true;
  try {
    await collectionLogsRepository.realize({
      tenant_id: props.booksTenantId,
      id: props.item.id,
      collected_amount: amt,
      collection_method:
        props.item.entry_kind === 'cash_reminder'
          ? collectionMethod.value
          : (props.item.instrument_type || 'cheque'),
      collected_at: `${collectedDate.value}T12:00:00+06:00`,
      create_remainder_reminder: partialRemainder.value !== null && createRemainder.value,
      next_scheduled_date: createRemainder.value ? nextScheduledDate.value : null,
      note: notes.value.trim() || null,
      idempotency_key: idempotencyKey.value,
    });
    showSuccessNotification('Collection realized and deposited to cashbook.');
    emit('realized');
    emit('update:modelValue', false);
  } catch (e: unknown) {
    const msg = e instanceof Error ? e.message : 'Failed to realize collection.';
    formError.value = msg;
    showErrorNotification(msg);
  } finally {
    submitting.value = false;
  }
}
</script>
