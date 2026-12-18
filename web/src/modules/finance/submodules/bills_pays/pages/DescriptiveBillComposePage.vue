<template>
  <q-page class="q-pa-md descriptive-bill-compose-page">
    <div class="compose-shell q-mx-auto column q-gutter-y-md">
      <!-- Compact Toolbar -->
      <div class="row items-center justify-between q-gutter-sm">
        <div class="row items-center q-gutter-sm">
          <q-btn
            flat
            round
            dense
            icon="ph ph-arrow-left"
            aria-label="Back to bills"
            @click="goBack"
          />
          <div>
            <div class="text-h6 text-weight-bold text-slate-900 lh-tight">
              {{ editingBillId != null ? 'Edit Descriptive Bill' : 'New Descriptive Bill' }}
            </div>
            <div class="text-caption text-grey-7">
              Open bill with description or charge items (no product link)
            </div>
          </div>
        </div>

        <div class="row items-center q-gutter-sm">
          <q-btn
            outline
            no-caps
            color="primary"
            label="Save Draft"
            :loading="savingDraft"
            :disable="!canSubmit || issuing"
            @click="onSubmit(false)"
          />
          <q-btn
            unelevated
            no-caps
            color="primary"
            label="Issue Bill"
            icon="ph ph-check-circle"
            :loading="issuing"
            :disable="!canSubmit || savingDraft"
            @click="onSubmit(true)"
          />
        </div>
      </div>

      <!-- Single Bill Paper Card -->
      <q-card flat bordered class="bill-paper-card">
        <!-- Direction & Dates Strip -->
        <q-card-section class="row items-end justify-between q-col-gutter-md q-pb-md">
          <div class="col-12 col-md-auto">
            <div class="text-overline text-grey-7 q-mb-xs">Direction</div>
            <TfDrawerSectionTabs
              v-model="direction"
              :tabs="directionTabs"
              aria-label="Bill direction"
            />
          </div>

          <div class="col-12 col-md-auto row q-col-gutter-sm">
            <div class="col-6 col-sm-auto" style="min-width: 175px">
              <q-input
                v-model="invoiceDate"
                outlined
                dense
                mask="####-##-##"
                placeholder="YYYY-MM-DD"
                label="Bill date *"
              >
                <template #append>
                  <q-icon name="ph ph-calendar" class="cursor-pointer">
                    <q-popup-proxy
                      ref="invoiceDatePopup"
                      cover
                      transition-show="scale"
                      transition-hide="scale"
                    >
                      <q-date
                        v-model="invoiceDate"
                        mask="YYYY-MM-DD"
                        minimal
                        @update:model-value="invoiceDatePopup?.hide()"
                      >
                        <div class="row items-center justify-end">
                          <q-btn v-close-popup label="Close" color="primary" flat dense no-caps />
                        </div>
                      </q-date>
                    </q-popup-proxy>
                  </q-icon>
                </template>
              </q-input>
            </div>
            <div class="col-6 col-sm-auto" style="min-width: 175px">
              <q-input
                v-model="dueDate"
                outlined
                dense
                clearable
                mask="####-##-##"
                placeholder="YYYY-MM-DD"
                label="Due date"
              >
                <template #append>
                  <q-icon name="ph ph-calendar" class="cursor-pointer">
                    <q-popup-proxy
                      ref="dueDatePopup"
                      cover
                      transition-show="scale"
                      transition-hide="scale"
                    >
                      <q-date
                        v-model="dueDate"
                        mask="YYYY-MM-DD"
                        minimal
                        @update:model-value="dueDatePopup?.hide()"
                      >
                        <div class="row items-center justify-end">
                          <q-btn v-close-popup label="Close" color="primary" flat dense no-caps />
                        </div>
                      </q-date>
                    </q-popup-proxy>
                  </q-icon>
                </template>
              </q-input>
            </div>
          </div>
        </q-card-section>

        <q-separator />

        <!-- Symmetrical From / To Parties -->
        <q-card-section class="q-py-md">
          <div class="row q-col-gutter-lg">
            <!-- FROM -->
            <div class="col-12 col-md-6">
              <div class="party-header row items-center justify-between q-mb-xs">
                <span class="text-overline text-grey-7">From</span>
                <TfDrawerSectionTabs
                  v-if="direction === 'ap'"
                  v-model="counterpartyMode"
                  :tabs="counterpartyModeTabs"
                  aria-label="From party mode"
                />
                <span v-else class="text-caption text-grey-6">Issuer (Tenant)</span>
              </div>

              <div v-if="direction === 'ar'" class="tenant-party-box">
                <div class="text-subtitle2 text-weight-bold text-slate-900">
                  {{ tenantProfile?.name ?? 'Tenant' }}
                </div>
                <div class="text-caption text-grey-6">Your organization</div>
              </div>

              <template v-else>
                <q-select
                  v-if="counterpartyMode === 'profile'"
                  v-model="docFromProfileId"
                  :options="filteredPartyOptions"
                  outlined
                  dense
                  emit-value
                  map-options
                  use-input
                  input-debounce="0"
                  option-label="label"
                  option-value="value"
                  label="Select Vendor / Party *"
                  @filter="filterParties"
                />
                <q-input
                  v-else
                  v-model="externalFromDescription"
                  outlined
                  dense
                  label="External vendor / party *"
                  placeholder="Who is this? (name, phone, details)"
                />
              </template>
            </div>

            <!-- TO -->
            <div class="col-12 col-md-6">
              <div class="party-header row items-center justify-between q-mb-xs">
                <span class="text-overline text-grey-7">To</span>
                <TfDrawerSectionTabs
                  v-if="direction === 'ar'"
                  v-model="counterpartyMode"
                  :tabs="counterpartyModeTabs"
                  aria-label="To party mode"
                />
                <span v-else class="text-caption text-grey-6">Payer (Tenant)</span>
              </div>

              <div v-if="direction === 'ap'" class="tenant-party-box">
                <div class="text-subtitle2 text-weight-bold text-slate-900">
                  {{ tenantProfile?.name ?? 'Tenant' }}
                </div>
                <div class="text-caption text-grey-6">Your organization</div>
              </div>

              <template v-else>
                <q-select
                  v-if="counterpartyMode === 'profile'"
                  v-model="docToProfileId"
                  :options="filteredPartyOptions"
                  outlined
                  dense
                  emit-value
                  map-options
                  use-input
                  input-debounce="0"
                  option-label="label"
                  option-value="value"
                  label="Select Customer / Party *"
                  @filter="filterParties"
                />
                <q-input
                  v-else
                  v-model="externalToDescription"
                  outlined
                  dense
                  label="External buyer / party *"
                  placeholder="Who is this? (name, phone, details)"
                />
              </template>
            </div>
          </div>

          <div class="q-mt-md">
            <q-input
              v-model="note"
              outlined
              dense
              label="Note / Reference"
              placeholder="Optional memo or reference"
            />
          </div>
        </q-card-section>

        <q-separator />

        <!-- Description & Charge Items -->
        <q-card-section class="q-pt-md">
          <div class="row items-center justify-between q-mb-sm q-gutter-sm">
            <div class="text-subtitle2 text-weight-bold text-slate-800">
              Line Items ({{ lines.length }})
            </div>
            <q-btn
              unelevated
              dense
              no-caps
              color="primary"
              icon="ph ph-plus"
              label="Add Description / Charge"
              @click="addLineDialogOpen = true"
            />
          </div>

          <div v-if="!lines.length" class="empty-lines-box text-center q-pa-lg text-grey-6">
            <q-icon name="ph ph-file-text" size="28px" class="q-mb-xs text-grey-5" />
            <div class="text-body2">
              Add description or charge lines (no product link required).
            </div>
          </div>

          <q-markup-table v-else flat bordered dense separator="horizontal">
            <thead>
              <tr>
                <th class="text-left">Description</th>
                <th class="text-left">Kind</th>
                <th class="text-right" style="width: 110px">Qty</th>
                <th class="text-right" style="width: 140px">Unit Price</th>
                <th class="text-right" style="width: 130px">Discount</th>
                <th class="text-right" style="width: 130px">Line Total</th>
                <th class="text-center" style="width: 48px" />
              </tr>
            </thead>
            <tbody>
              <tr v-for="(line, idx) in lines" :key="line.key">
                <td>
                  <div class="text-weight-medium text-slate-900">{{ line.name_snapshot }}</div>
                </td>
                <td>
                  <q-badge dense outline color="grey-7" :label="line.line_kind" />
                </td>
                <td class="text-right">
                  <q-input
                    v-model.number="line.quantity"
                    type="number"
                    dense
                    outlined
                    min="1"
                    input-class="text-right"
                  />
                </td>
                <td class="text-right">
                  <q-input
                    v-model.number="line.sell_price_amount"
                    type="number"
                    dense
                    outlined
                    min="0"
                    input-class="text-right"
                  />
                </td>
                <td class="text-right">
                  <q-input
                    v-model.number="line.line_discount_amount"
                    type="number"
                    dense
                    outlined
                    min="0"
                    input-class="text-right"
                  />
                </td>
                <td class="text-right text-weight-bold">
                  {{ formatAmountBdt(computeComposeLineTotal(line)) }}
                </td>
                <td class="text-center">
                  <q-btn
                    flat
                    round
                    dense
                    size="sm"
                    color="negative"
                    icon="ph ph-trash"
                    aria-label="Remove line"
                    @click="lines.splice(idx, 1)"
                  />
                </td>
              </tr>
            </tbody>
          </q-markup-table>

          <!-- Totals -->
          <div class="row justify-end q-mt-md">
            <div class="column items-end q-gutter-y-xs" style="min-width: 260px">
              <div class="row full-width justify-between text-body2 text-grey-8">
                <span>Subtotal</span>
                <span>{{ formatAmountBdt(subtotalAmount) }}</span>
              </div>
              <div class="row full-width items-center justify-between q-gutter-x-sm">
                <span class="text-body2 text-grey-8">Bill Discount</span>
                <q-input
                  v-model.number="billDiscount"
                  type="number"
                  dense
                  outlined
                  min="0"
                  style="width: 140px"
                  input-class="text-right"
                />
              </div>
              <q-separator class="full-width q-my-xs" />
              <div class="row full-width justify-between text-subtitle1 text-weight-bold text-slate-900">
                <span>Total</span>
                <span>{{ formatAmountBdt(grandTotal) }}</span>
              </div>
            </div>
          </div>
        </q-card-section>
      </q-card>
    </div>

    <BillComposeAddLineDialog v-model="addLineDialogOpen" @add="onAddLine" />
  </q-page>
</template>

<script setup lang="ts">
import { computed, onMounted, ref, watch } from 'vue';
import type { QPopupProxy } from 'quasar';
import { formatAmountBdt } from 'src/utils/currency';
import TfDrawerSectionTabs from 'src/components/ui/TfDrawerSectionTabs.vue';
import {
  EXTERNAL_PARTY_SENTINEL,
  computeComposeLineTotal,
  useManualBillCompose,
} from '../composables/useManualBillCompose';
import BillComposeAddLineDialog, {
  type ComposeLineDraft,
} from '../components/BillComposeAddLineDialog.vue';

const {
  tenantProfile,
  editingBillId,
  docFromProfileId,
  docToProfileId,
  externalFromDescription,
  externalToDescription,
  invoiceDate,
  dueDate,
  note,
  billDiscount,
  lines,
  savingDraft,
  issuing,
  allPartyOptions,
  subtotalAmount,
  grandTotal,
  canSubmit,
  goBack,
  submitBill,
  loadDraftBill,
} = useManualBillCompose();

const direction = ref<'ar' | 'ap'>('ar');
const counterpartyMode = ref<'profile' | 'external'>('profile');
const savedCounterpartyId = ref<number | null>(null);
const addLineDialogOpen = ref(false);
const partyFilter = ref('');
const invoiceDatePopup = ref<QPopupProxy | null>(null);
const dueDatePopup = ref<QPopupProxy | null>(null);

const directionTabs = computed(() => [
  {
    name: 'ar',
    label: 'AR (Receivable / Sales)',
    activeColor: 'positive',
    disable: editingBillId.value != null,
  },
  {
    name: 'ap',
    label: 'AP (Payable / Expense)',
    activeColor: 'negative',
    disable: editingBillId.value != null,
  },
]);

const counterpartyModeTabs = computed(() => [
  {
    name: 'profile',
    label: 'Customer',
    activeColor: 'primary',
  },
  {
    name: 'external',
    label: 'External',
    activeColor: '#d97706',
  },
]);

const purePartyOptions = computed(() =>
  allPartyOptions.value.filter((o) => o.value !== EXTERNAL_PARTY_SENTINEL),
);

const filteredPartyOptions = computed(() => {
  const q = partyFilter.value.trim().toLowerCase();
  if (!q) return purePartyOptions.value;
  return purePartyOptions.value.filter((o) => o.label.toLowerCase().includes(q));
});

const filterParties = (val: string, update: (fn: () => void) => void) => {
  update(() => {
    partyFilter.value = val;
  });
};

const syncPartiesForDirection = () => {
  const tp = tenantProfile.value;
  if (!tp) return;
  if (direction.value === 'ar') {
    docFromProfileId.value = tp.id;
    docToProfileId.value =
      counterpartyMode.value === 'external' ? EXTERNAL_PARTY_SENTINEL : savedCounterpartyId.value;
  } else {
    docToProfileId.value = tp.id;
    docFromProfileId.value =
      counterpartyMode.value === 'external' ? EXTERNAL_PARTY_SENTINEL : savedCounterpartyId.value;
  }
};

watch(
  [tenantProfile, direction],
  () => {
    if (editingBillId.value != null) return;
    syncPartiesForDirection();
  },
  { immediate: true },
);

watch(counterpartyMode, (mode) => {
  if (mode === 'external') {
    const current = direction.value === 'ar' ? docToProfileId.value : docFromProfileId.value;
    if (current != null && current !== EXTERNAL_PARTY_SENTINEL) {
      savedCounterpartyId.value = current;
    }
  }
  if (direction.value === 'ar') {
    docToProfileId.value =
      mode === 'external' ? EXTERNAL_PARTY_SENTINEL : savedCounterpartyId.value;
  } else {
    docFromProfileId.value =
      mode === 'external' ? EXTERNAL_PARTY_SENTINEL : savedCounterpartyId.value;
  }
});

const onAddLine = (draft: ComposeLineDraft) => {
  lines.value.push({
    key: `desc-${Date.now()}-${Math.random()}`,
    line_kind: draft.line_kind === 'charge' ? 'charge' : 'description',
    name_snapshot: draft.name,
    quantity: draft.quantity,
    sell_price_amount: draft.sell_price_amount,
    line_discount_amount: draft.line_discount_amount,
    line_meta: draft.line_kind === 'charge' ? { charge_type: draft.charge_type } : undefined,
  });
};

const onSubmit = (autoIssue: boolean) =>
  submitBill({
    invoiceType: direction.value === 'ap' ? 'manual_ap' : 'manual_ar',
    composeMode: 'descriptive',
    autoIssue,
  });

onMounted(async () => {
  const bundle = await loadDraftBill();
  if (bundle) {
    direction.value = bundle.bill.invoice_type === 'ap' ? 'ap' : 'ar';
    const counterpartyVal =
      direction.value === 'ar' ? docToProfileId.value : docFromProfileId.value;
    if (counterpartyVal === EXTERNAL_PARTY_SENTINEL) {
      counterpartyMode.value = 'external';
    } else {
      counterpartyMode.value = 'profile';
      savedCounterpartyId.value = counterpartyVal;
    }
  }
});
</script>

<style scoped lang="scss">
.compose-shell {
  max-width: 980px;
}

.party-header {
  min-height: 36px;
}

.tenant-party-box {
  padding: 8px 12px;
  border-radius: 6px;
  border: 1px solid rgba(148, 163, 184, 0.3);
  background: rgba(148, 163, 184, 0.06);
}

.empty-lines-box {
  border-radius: 8px;
  border: 1px dashed rgba(148, 163, 184, 0.35);
}
</style>
