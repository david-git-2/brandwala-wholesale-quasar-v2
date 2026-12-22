<template>
  <AppResizableOverlayPanel
    v-model="open"
    side="right"
    :default-width="520"
    :min-width="400"
    :max-width="760"
    storage-key="tf_collection_create_panel_w"
    aria-label="Log Cheque / Reminder"
  >
    <div class="row items-center justify-between q-px-md q-py-sm" style="border-bottom: 1px solid var(--tf-neutral-border)">
      <div>
        <div class="text-subtitle1 text-weight-bold">
          {{ isEditMode ? 'Edit Collection Entry' : 'Log Cheque / Reminder' }}
        </div>
        <div class="text-caption text-grey-7">
          {{ isEditMode ? 'Update details for this pending entry' : 'Record a pending instrument or follow-up reminder' }}
        </div>
      </div>
      <TfBtn variant="icon" icon="ph ph-x" aria-label="Close" @click="open = false" />
    </div>

    <div class="col scroll q-pa-md">
      <div class="column q-gutter-y-md">
        <div class="row items-center justify-between q-gutter-sm wrap">
          <TfSegmented
            v-if="!isEditMode"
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
        </div>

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

        <div v-else class="row q-col-gutter-sm">
          <div class="col-6">
            <q-input
              v-model="externalName"
              outlined
              dense
              hide-bottom-space
              label="External Name *"
              placeholder="e.g. Karim Traders"
            />
          </div>
          <div class="col-6">
            <q-input
              v-model="externalPhone"
              outlined
              dense
              hide-bottom-space
              label="External Phone"
              placeholder="01XXXXXXXXX"
            />
          </div>
        </div>

        <template v-if="entryKind === 'cheque'">
          <div>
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
            <div v-if="selectedInstrumentHint" class="text-caption text-grey-7 q-mt-xs">
              {{ selectedInstrumentHint }}
            </div>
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
              <q-select
                v-model="bankName"
                outlined
                dense
                hide-bottom-space
                use-input
                fill-input
                hide-selected
                input-debounce="0"
                new-value-mode="add-unique"
                emit-value
                map-options
                label="Bank Name *"
                :options="filteredBankOptions"
                :loading="loadingPaymentMeta"
                @filter="onFilterBanks"
                @input-value="(val) => (bankName = val)"
              />
            </div>
          </div>

          <div class="row q-col-gutter-sm">
            <div class="col-6">
              <q-input
                v-model="chequeDate"
                outlined
                dense
                hide-bottom-space
                mask="####-##-##"
                placeholder="YYYY-MM-DD"
                label="Cheque / Maturity Date *"
              >
                <template #append>
                  <q-icon name="ph ph-calendar" class="cursor-pointer">
                    <q-popup-proxy cover transition-show="scale" transition-hide="scale">
                      <q-date v-model="chequeDate" mask="YYYY-MM-DD">
                        <div class="row items-center justify-end">
                          <q-btn v-close-popup label="Done" color="primary" flat no-caps />
                        </div>
                      </q-date>
                    </q-popup-proxy>
                  </q-icon>
                </template>
              </q-input>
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
                outlined
                dense
                hide-bottom-space
                mask="####-##-##"
                placeholder="YYYY-MM-DD"
                label="Scheduled Date *"
                :class="{ 'tf-highlight-date': focusField === 'scheduled_date' }"
              >
                <template #append>
                  <q-icon name="ph ph-calendar" class="cursor-pointer">
                    <q-popup-proxy v-model="schedPopupOpen" cover transition-show="scale" transition-hide="scale">
                      <q-date v-model="scheduledDate" mask="YYYY-MM-DD">
                        <div class="row items-center justify-end">
                          <q-btn v-close-popup label="Done" color="primary" flat no-caps />
                        </div>
                      </q-date>
                    </q-popup-proxy>
                  </q-icon>
                </template>
              </q-input>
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
          rows="3"
          label="Notes"
        />

        <div v-if="formError" class="text-caption text-negative">
          {{ formError }}
        </div>
      </div>
    </div>

    <div class="row items-center justify-end q-px-md q-py-sm q-gutter-sm" style="border-top: 1px solid var(--tf-neutral-border)">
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
        :label="isEditMode ? 'Save Changes' : 'Save Entry'"
        :loading="submitting"
        :disable="submitting"
        @click="onSubmit"
      />
    </div>
  </AppResizableOverlayPanel>
</template>

<script setup lang="ts">
import { computed, ref, watch } from 'vue';
import AppResizableOverlayPanel from 'src/components/ui/AppResizableOverlayPanel.vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfSegmented from 'src/components/ui/TfSegmented.vue';
import { useDeskBillPartyOptions } from '../composables/useDeskBillPartyOptions';
import { useWholesalePaymentMethodMeta } from '../composables/useWholesalePaymentMethodMeta';
import { collectionLogsRepository } from '../repositories/collectionLogsRepository';
import {
  INSTRUMENT_TYPE_OPTIONS,
  todayYmd,
  validateCreateCollectionLog,
  type CollectionLogItem,
  type EntryKind,
  type InstrumentType,
  type ReminderAction,
} from '../utils/collectionLogs';
import { showErrorNotification, showSuccessNotification } from 'src/utils/appFeedback';

const open = defineModel<boolean>({ required: true });

const props = defineProps<{
  tenantId: number;
  booksTenantId: number;
  editItem?: CollectionLogItem | null;
  copyItem?: CollectionLogItem | null;
  focusField?: 'scheduled_date' | null;
}>();

const isEditMode = computed(() => Boolean(props.editItem));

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
const bankFilter = ref('');
const schedPopupOpen = ref(false);

const { bdBankOptions, loadingPaymentMeta } = useWholesalePaymentMethodMeta('cash', open);

const allBankOptions = computed(() =>
  bdBankOptions.value.map((b) => ({ label: b.label, value: b.label })),
);

const filteredBankOptions = computed(() => {
  const q = bankFilter.value.trim().toLowerCase();
  if (!q) return allBankOptions.value;
  return allBankOptions.value.filter((o) => o.label.toLowerCase().includes(q));
});

function onFilterBanks(val: string, update: (fn: () => void) => void) {
  update(() => {
    bankFilter.value = val;
  });
}

const partyOptionsQuery = useDeskBillPartyOptions(
  computed(() => (props.booksTenantId > 0 ? props.booksTenantId : null)),
);

const customersLoading = computed(() => partyOptionsQuery.isLoading.value);

const allCustomerOptions = computed(() =>
  (partyOptionsQuery.data.value ?? [])
    .filter((r) => r.profile_type === 'customer' && r.name !== 'External Collections')
    .map((r) => ({
      label: r.name,
      value: r.id,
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

function resetForm() {
  entryKind.value = 'cash_reminder';
  partyMode.value = 'customer';
  profileId.value = null;
  externalName.value = '';
  externalPhone.value = '';
  instrumentType.value = 'cheque';
  chequeNumber.value = '';
  bankName.value = '';
  chequeDate.value = todayYmd();
  reminderAction.value = 'call';
  scheduledDate.value = todayYmd();
  expectedAmount.value = null;
  notes.value = '';
  customerFilter.value = '';
  bankFilter.value = '';
  formError.value = null;
}

watch(
  [open, () => props.editItem, () => props.copyItem] as const,
  ([isOpen, item, copy]) => {
    if (!isOpen) return;
    formError.value = null;
    idempotencyKey.value = crypto.randomUUID();
    const source = item ?? copy;
    if (source) {
      entryKind.value = source.entry_kind;
      partyMode.value = source.profile_id ? 'customer' : 'external';
      profileId.value = source.profile_id;
      externalName.value = source.external_name ?? '';
      externalPhone.value = source.external_phone ?? '';
      instrumentType.value = source.instrument_type ?? 'cheque';
      chequeNumber.value = source.cheque_number ?? '';
      bankName.value = source.bank_name ?? '';
      chequeDate.value = source.cheque_date ?? todayYmd();
      reminderAction.value = source.reminder_action ?? 'call';
      scheduledDate.value = source.scheduled_date ?? todayYmd();
      expectedAmount.value = item ? item.expected_amount : (source.expected_amount ?? source.collected_amount);
      notes.value = source.notes ?? '';
      schedPopupOpen.value = Boolean(item) && props.focusField === 'scheduled_date';
    } else {
      schedPopupOpen.value = false;
      resetForm();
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
    const payload = {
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
    };

    if (props.editItem) {
      await collectionLogsRepository.update(props.editItem.id, 'edit', payload);
      if (props.focusField === 'scheduled_date') {
        await collectionLogsRepository.update(props.editItem.id, 'reschedule', {
          scheduled_date: scheduledDate.value,
          note: notes.value.trim() || null,
        });
        showSuccessNotification('Reminder rescheduled.');
      } else {
        showSuccessNotification('Collection log entry updated.');
      }
    } else {
      await collectionLogsRepository.create({
        ...payload,
        tenant_id: props.booksTenantId,
        entry_kind: entryKind.value,
        idempotency_key: idempotencyKey.value,
      });
      showSuccessNotification('Collection log entry created.');
      resetForm();
    }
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

<style scoped>
.tf-highlight-date :deep(.q-field__control) {
  box-shadow: 0 0 0 2px var(--q-primary);
  border-radius: var(--tf-radius-sm, 8px);
}
</style>
