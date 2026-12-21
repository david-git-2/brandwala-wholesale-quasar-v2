<template>
  <TfSideSheet
    v-model="open"
    title="Log Cheque / Reminder"
    subtitle="Record a pending instrument or follow-up reminder"
    :width="560"
  >
    <div class="q-gutter-sm">
      <TfSegmented
        v-model="entryKind"
        :options="[
          { label: 'Cash Reminder', value: 'cash_reminder' },
          { label: 'Cheque / Instrument', value: 'cheque' },
        ]"
      />

      <TfSegmented
        v-model="partyMode"
        :options="[
          { label: 'Customer Profile', value: 'customer' },
          { label: 'External Party', value: 'external' },
        ]"
      />

      <q-select
        v-if="partyMode === 'customer'"
        v-model="profileId"
        outlined
        dense
        hide-bottom-space
        use-input
        input-debounce="200"
        emit-value
        map-options
        label="Customer *"
        :options="filteredCustomerOptions"
        :loading="customersLoading"
        @filter="onFilterCustomers"
      />

      <template v-else>
        <q-input
          v-model="externalName"
          outlined
          dense
          hide-bottom-space
          label="External Name *"
          placeholder="e.g. Karim Traders"
        />
        <q-input
          v-model="externalPhone"
          outlined
          dense
          hide-bottom-space
          label="External Phone"
          placeholder="01XXXXXXXXX"
        />
      </template>

      <template v-if="entryKind === 'cheque'">
        <q-select
          v-model="instrumentType"
          outlined
          dense
          hide-bottom-space
          emit-value
          map-options
          label="Instrument Type *"
          :options="INSTRUMENT_TYPE_OPTIONS"
        />
        <div v-if="selectedInstrumentHint" class="text-caption text-grey-7">
          {{ selectedInstrumentHint }}
        </div>
        <div class="row q-col-gutter-sm">
          <div class="col-6">
            <q-input
              v-model="chequeNumber"
              outlined
              dense
              hide-bottom-space
              label="Cheque / Ref # *"
            />
          </div>
          <div class="col-6">
            <q-input
              v-model="bankName"
              outlined
              dense
              hide-bottom-space
              label="Bank Name *"
            />
          </div>
        </div>
        <div class="row q-col-gutter-sm">
          <div class="col-6">
            <q-input
              v-model="chequeDate"
              type="date"
              outlined
              dense
              hide-bottom-space
              label="Cheque / Maturity Date *"
            />
          </div>
          <div class="col-6">
            <q-input
              v-model.number="expectedAmount"
              type="number"
              min="0.01"
              step="any"
              outlined
              dense
              hide-bottom-space
              label="Amount (BDT) *"
            />
          </div>
        </div>
      </template>

      <template v-else>
        <div class="row q-col-gutter-sm">
          <div class="col-6">
            <q-select
              v-model="reminderAction"
              outlined
              dense
              hide-bottom-space
              emit-value
              map-options
              label="Action *"
              :options="[
                { label: 'Call', value: 'call' },
                { label: 'Visit', value: 'visit' },
              ]"
            />
          </div>
          <div class="col-6">
            <q-input
              v-model="scheduledDate"
              type="date"
              outlined
              dense
              hide-bottom-space
              label="Scheduled Date *"
            />
          </div>
        </div>
        <q-input
          v-model.number="expectedAmount"
          type="number"
          min="0.01"
          step="any"
          outlined
          dense
          hide-bottom-space
          label="Expected Amount (optional)"
        />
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
    </div>

    <template #footer>
      <TfBtn
        variant="secondary"
        size="md"
        label="Cancel"
        :disable="submitting"
        @click="open = false"
      />
      <TfBtn
        variant="primary"
        size="md"
        label="Save Entry"
        :loading="submitting"
        :disable="submitting"
        @click="onSubmit"
      />
    </template>
  </TfSideSheet>
</template>

<script setup lang="ts">
import { computed, ref, watch } from 'vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfSegmented from 'src/components/ui/TfSegmented.vue';
import TfSideSheet from 'src/components/ui/TfSideSheet.vue';
import { useCashbookEntitiesQuery } from '../composables/useCashbookEntitiesQuery';
import { collectionLogsRepository } from '../repositories/collectionLogsRepository';
import {
  INSTRUMENT_TYPE_OPTIONS,
  todayYmd,
  validateCreateCollectionLog,
  type EntryKind,
  type InstrumentType,
  type ReminderAction,
} from '../utils/collectionLogs';
import { showErrorNotification, showSuccessNotification } from 'src/utils/appFeedback';

const open = defineModel<boolean>({ required: true });

const props = defineProps<{
  tenantId: number;
  booksTenantId: number;
}>();

const emit = defineEmits<{
  (e: 'created'): void;
}>();

const entryKind = ref<EntryKind>('cash_reminder');
const partyMode = ref<'customer' | 'external'>('customer');
const profileId = ref<number | null>(null);
const externalName = ref('');
const externalPhone = ref('');
const instrumentType = ref<InstrumentType>('cheque');
const chequeNumber = ref('');
const bankName = ref('');
const chequeDate = ref(todayYmd());
const reminderAction = ref<ReminderAction>('call');
const scheduledDate = ref(todayYmd());
const expectedAmount = ref<number | null>(null);
const notes = ref('');
const formError = ref<string | null>(null);
const submitting = ref(false);
const idempotencyKey = ref<string | null>(null);
const customerFilter = ref('');

const { entitiesQuery } = useCashbookEntitiesQuery(
  computed(() => ({
    tenantId: props.tenantId,
    booksTenantId: props.booksTenantId,
    entityType: 'customer' as const,
    limit: 200,
  })),
);

const customersLoading = computed(() => entitiesQuery.isLoading.value);

const allCustomerOptions = computed(() =>
  (entitiesQuery.data.value ?? []).map((r) => ({
    label: r.caption ? `${r.name} (${r.caption})` : r.name,
    value: r.entity_id,
  })),
);

const filteredCustomerOptions = computed(() => {
  const q = customerFilter.value.trim().toLowerCase();
  if (!q) return allCustomerOptions.value;
  return allCustomerOptions.value.filter((o) => o.label.toLowerCase().includes(q));
});

function onFilterCustomers(val: string, update: (fn: () => void) => void) {
  update(() => {
    customerFilter.value = val;
  });
}

const selectedInstrumentHint = computed(
  () => INSTRUMENT_TYPE_OPTIONS.find((o) => o.value === instrumentType.value)?.hint ?? '',
);

watch(
  open,
  (isOpen) => {
    if (isOpen) {
      formError.value = null;
      idempotencyKey.value = crypto.randomUUID();
    }
  },
);

async function onSubmit() {
  if (submitting.value) return;
  formError.value = null;

  const parsedAmount =
    expectedAmount.value === null || expectedAmount.value === ('' as unknown as number)
      ? null
      : Number(expectedAmount.value);

  const err = validateCreateCollectionLog({
    entry_kind: entryKind.value,
    profile_id: partyMode.value === 'customer' ? profileId.value : null,
    external_name: partyMode.value === 'external' ? externalName.value : null,
    external_phone: partyMode.value === 'external' ? externalPhone.value : null,
    expected_amount: parsedAmount,
    instrument_type: instrumentType.value,
    cheque_number: chequeNumber.value,
    bank_name: bankName.value,
    cheque_date: chequeDate.value,
    reminder_action: reminderAction.value,
    scheduled_date: scheduledDate.value,
    notes: notes.value,
  });

  if (err) {
    formError.value = err;
    return;
  }

  submitting.value = true;
  try {
    await collectionLogsRepository.create({
      tenant_id: props.booksTenantId,
      entry_kind: entryKind.value,
      profile_id: partyMode.value === 'customer' ? profileId.value : null,
      external_name: partyMode.value === 'external' ? externalName.value.trim() : null,
      external_phone: partyMode.value === 'external' ? externalPhone.value.trim() || null : null,
      expected_amount: parsedAmount,
      instrument_type: entryKind.value === 'cheque' ? instrumentType.value : null,
      cheque_number: entryKind.value === 'cheque' ? chequeNumber.value.trim() : null,
      bank_name: entryKind.value === 'cheque' ? bankName.value.trim() : null,
      cheque_date: entryKind.value === 'cheque' ? chequeDate.value : null,
      reminder_action: entryKind.value === 'cash_reminder' ? reminderAction.value : null,
      scheduled_date: entryKind.value === 'cash_reminder' ? scheduledDate.value : null,
      notes: notes.value.trim() || null,
      idempotency_key: idempotencyKey.value,
    });
    showSuccessNotification('Collection log entry created.');
    emit('created');
    open.value = false;
  } catch (e: unknown) {
    const msg = e instanceof Error ? e.message : 'Failed to create collection log.';
    formError.value = msg;
    showErrorNotification(msg);
  } finally {
    submitting.value = false;
  }
}
</script>
