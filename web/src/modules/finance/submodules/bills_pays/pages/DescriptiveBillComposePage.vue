<template>
  <q-page class="q-pa-md descriptive-bill-compose-page">
    <div class="compose-shell q-mx-auto column q-gutter-y-md">
      <!-- Header -->
      <q-card flat bordered class="q-pa-sm">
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
              <div class="text-subtitle1 text-weight-bold text-slate-900">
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
      </q-card>

      <!-- Direction -->
      <q-card flat bordered class="q-pa-md">
        <div class="text-caption text-weight-medium text-grey-7 q-mb-xs">Bill Direction</div>
        <q-btn-toggle
          v-model="direction"
          unelevated
          dense
          no-caps
          spread
          toggle-color="primary"
          :disable="editingBillId != null"
          :options="[
            { label: 'AR (Receivable / Sales)', value: 'ar' },
            { label: 'AP (Payable / Expense)', value: 'ap' },
          ]"
        />
      </q-card>

      <!-- Parties -->
      <q-card flat bordered class="q-pa-md">
        <div class="text-subtitle2 text-weight-bold text-slate-800 q-mb-sm">Parties</div>
        <div class="row q-col-gutter-md">
          <div class="col-12 col-md-6 column q-gutter-y-sm">
            <q-select
              v-model="docFromProfileId"
              :options="filteredFromOptions"
              outlined
              dense
              emit-value
              map-options
              use-input
              input-debounce="0"
              option-label="label"
              option-value="value"
              label="From (Issuer / Seller / Vendor) *"
              @filter="filterFrom"
            />
            <q-input
              v-if="docFromProfileId === EXTERNAL_PARTY_SENTINEL"
              v-model="externalFromDescription"
              outlined
              dense
              label="Who is this? (External From description) *"
              placeholder="e.g. Walk-in vendor, name & phone"
            />
          </div>

          <div class="col-12 col-md-6 column q-gutter-y-sm">
            <q-select
              v-model="docToProfileId"
              :options="filteredToOptions"
              outlined
              dense
              emit-value
              map-options
              use-input
              input-debounce="0"
              option-label="label"
              option-value="value"
              label="To (Customer / Payer) *"
              @filter="filterTo"
            />
            <q-input
              v-if="docToProfileId === EXTERNAL_PARTY_SENTINEL"
              v-model="externalToDescription"
              outlined
              dense
              label="Who is this? (External To description) *"
              placeholder="e.g. Walk-in customer, name & phone"
            />
          </div>
        </div>

        <div class="row q-col-gutter-md q-mt-xs">
          <div class="col-12 col-sm-4">
            <q-input v-model="invoiceDate" type="date" outlined dense label="Bill date *" />
          </div>
          <div class="col-12 col-sm-4">
            <q-input v-model="dueDate" type="date" outlined dense clearable label="Due date" />
          </div>
          <div class="col-12 col-sm-4">
            <q-input v-model="note" outlined dense label="Note" placeholder="Optional memo" />
          </div>
        </div>
      </q-card>

      <!-- Description & Charge Items -->
      <q-card flat bordered class="q-pa-md">
        <div class="row items-center justify-between q-mb-sm q-gutter-sm">
          <div class="text-subtitle2 text-weight-bold text-slate-800">
            Description Items ({{ lines.length }})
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

        <div v-if="!lines.length" class="text-center q-pa-lg text-grey-6 bg-grey-1 rounded-borders">
          <q-icon name="ph ph-file-text" size="32px" class="q-mb-xs text-grey-5" />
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
              <th class="text-right" style="width: 130px">Unit Price</th>
              <th class="text-right" style="width: 120px">Discount</th>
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
                style="width: 130px"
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
      </q-card>
    </div>

    <BillComposeAddLineDialog v-model="addLineDialogOpen" @add="onAddLine" />
  </q-page>
</template>

<script setup lang="ts">
import { computed, onMounted, ref, watch } from 'vue';
import { formatAmountBdt } from 'src/utils/currency';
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
const addLineDialogOpen = ref(false);
const fromFilter = ref('');
const toFilter = ref('');

const filteredFromOptions = computed(() => {
  const q = fromFilter.value.trim().toLowerCase();
  if (!q) return allPartyOptions.value;
  return allPartyOptions.value.filter((o) => o.label.toLowerCase().includes(q));
});

const filteredToOptions = computed(() => {
  const q = toFilter.value.trim().toLowerCase();
  if (!q) return allPartyOptions.value;
  return allPartyOptions.value.filter((o) => o.label.toLowerCase().includes(q));
});

const filterFrom = (val: string, update: (fn: () => void) => void) => {
  update(() => {
    fromFilter.value = val;
  });
};

const filterTo = (val: string, update: (fn: () => void) => void) => {
  update(() => {
    toFilter.value = val;
  });
};

watch(
  [tenantProfile, direction],
  ([tp, dir]) => {
    if (!tp || editingBillId.value != null) return;
    if (dir === 'ar' && docFromProfileId.value == null) {
      docFromProfileId.value = tp.id;
    } else if (dir === 'ap' && docToProfileId.value == null) {
      docToProfileId.value = tp.id;
    }
  },
  { immediate: true },
);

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
  }
});
</script>

<style scoped lang="scss">
.compose-shell {
  max-width: 980px;
}
</style>
