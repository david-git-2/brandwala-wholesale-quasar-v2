<template>
  <TfSideSheet
    v-model="open"
    title="Collection Log Guide"
    subtitle="Instruments, reminders & Bangladesh collection methods"
    :width="560"
  >
    <div class="q-gutter-md">
      <div>
        <div class="text-subtitle2 text-weight-bold q-mb-xs">1. Pending Clearing Instruments</div>
        <div class="text-caption text-grey-7 q-mb-sm">
          Instruments move through <strong>In Hand</strong> → <strong>Submitted</strong> → <strong>Cashed</strong> (deposits into main cashbook) or <strong>Bounced</strong> (no deposit).
        </div>
        <div class="q-gutter-xs">
          <div v-for="opt in INSTRUMENT_TYPE_OPTIONS" :key="opt.value" class="text-body2">
            <strong>{{ opt.label }}:</strong> {{ opt.hint }}
          </div>
        </div>
      </div>

      <q-separator />

      <div>
        <div class="text-subtitle2 text-weight-bold q-mb-xs">2. Cash Collection Reminders</div>
        <div class="text-body2 q-gutter-xs">
          <div><strong>Call / Visit:</strong> Schedule follow-ups with or without an expected amount.</div>
          <div><strong>Partial Payment:</strong> Enter the actual cash received; optionally auto-create a follow-up reminder for the remaining balance.</div>
          <div><strong>Not Fulfilled:</strong> Logs the attempt note with no deposit and lets you reschedule.</div>
        </div>
      </div>

      <q-separator />

      <div>
        <div class="text-subtitle2 text-weight-bold q-mb-xs">3. Collection Methods</div>
        <div class="q-gutter-xs">
          <div v-for="m in COLLECTION_METHOD_OPTIONS" :key="m.value" class="text-body2">
            <strong>{{ m.label }}:</strong> {{ m.hint }}
          </div>
        </div>
      </div>
    </div>

    <template #footer>
      <TfBtn variant="primary" size="md" label="Got it" @click="open = false" />
    </template>
  </TfSideSheet>
</template>

<script setup lang="ts">
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfSideSheet from 'src/components/ui/TfSideSheet.vue';
import {
  COLLECTION_METHOD_OPTIONS,
  INSTRUMENT_TYPE_OPTIONS,
} from '../utils/collectionLogs';

const open = defineModel<boolean>({ required: true });
</script>
