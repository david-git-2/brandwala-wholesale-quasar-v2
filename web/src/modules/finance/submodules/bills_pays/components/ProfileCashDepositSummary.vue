<template>
  <q-card
    flat
    bordered
    class="profile-cash-deposit-summary profile-cash-deposit-summary--footer"
  >
    <q-card-section class="profile-cash-deposit-summary__footer row items-center justify-between q-col-gutter-md wrap">
      <div class="row items-center q-gutter-md wrap profile-cash-deposit-summary__stats">
        <div class="profile-cash-deposit-summary__stat">
          <span class="profile-cash-deposit-summary__stat-label">Payments</span>
          <span class="profile-cash-deposit-summary__stat-value">{{ lineCount }}</span>
        </div>
        <div class="profile-cash-deposit-summary__stat profile-cash-deposit-summary__stat--total">
          <span class="profile-cash-deposit-summary__stat-label">Total</span>
          <span class="profile-cash-deposit-summary__stat-value text-h6 text-weight-bold">
            {{ formatAmountBdt(totalAmount) }} {{ currencyCode }}
          </span>
        </div>
      </div>
      <div class="row items-center q-gutter-sm profile-cash-deposit-summary__actions">
        <span v-if="disabledReason" class="text-caption text-grey-7">
          {{ disabledReason }}
        </span>
        <TfBtn
          variant="primary"
          size="md"
          icon="ph ph-check"
          label="Confirm deposit"
          :loading="loading"
          :disable="Boolean(disabledReason)"
          data-test="profile-cash-deposit-submit"
          @click="emit('confirm')"
        />
      </div>
    </q-card-section>
  </q-card>
</template>

<script setup lang="ts">
import TfBtn from 'src/components/ui/TfBtn.vue';
import { formatAmountBdt } from 'src/utils/currency';

defineProps<{
  currencyCode: string;
  lineCount: number;
  totalAmount: number;
  loading?: boolean;
  disabledReason?: string | null;
}>();

const emit = defineEmits<{
  confirm: [];
}>();
</script>

<style scoped>
.profile-cash-deposit-summary {
  background: var(--tf-neutral-surface, #fff);
  border-color: var(--tf-neutral-border, #e7e1d8);
}

.profile-cash-deposit-summary--footer {
  position: sticky;
  bottom: 0;
  z-index: 2;
  box-shadow: 0 -4px 12px rgba(15, 23, 42, 0.06);
}

.profile-cash-deposit-summary__stats {
  flex: 1 1 auto;
  min-width: 0;
}

.profile-cash-deposit-summary__stat {
  display: flex;
  flex-direction: column;
  gap: 2px;
  min-width: 72px;
}

.profile-cash-deposit-summary__stat-label {
  font-size: 10px;
  font-weight: 600;
  letter-spacing: 0.04em;
  text-transform: uppercase;
  color: var(--tf-neutral-muted, #64748b);
}

.profile-cash-deposit-summary__stat-value {
  font-size: 14px;
  color: var(--tf-neutral-ink, #0f172a);
}

.profile-cash-deposit-summary__stat--total .profile-cash-deposit-summary__stat-value {
  font-size: 15px;
}

.profile-cash-deposit-summary__actions {
  min-width: 160px;
}

body.body--dark .profile-cash-deposit-summary--footer {
  box-shadow: 0 -4px 12px rgba(0, 0, 0, 0.25);
}
</style>