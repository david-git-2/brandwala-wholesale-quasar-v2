<template>
  <AppResizableOverlayPanel
    v-model="open"
    side="right"
    :default-width="520"
    :min-width="380"
    :max-width="760"
    storage-key="tf_collection_guide_panel_w"
    aria-label="Collection Log Guide"
  >
    <div class="row items-center justify-between q-px-md q-py-sm" style="border-bottom: 1px solid var(--tf-neutral-border)">
      <div>
        <div class="text-subtitle1 text-weight-bold">Collection Log Guide</div>
        <div class="text-caption text-grey-7">Instruments, reminders & Bangladesh collection methods</div>
      </div>
      <TfBtn variant="icon" icon="ph ph-x" aria-label="Close" @click="open = false" />
    </div>

    <div class="col scroll q-pa-md q-gutter-md">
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

    <div class="row items-center justify-end q-px-md q-py-sm" style="border-top: 1px solid var(--tf-neutral-border)">
      <TfBtn variant="primary" size="md" label="Got it" @click="open = false" />
    </div>
  </AppResizableOverlayPanel>
</template>

<script setup lang="ts">
import AppResizableOverlayPanel from 'src/components/ui/AppResizableOverlayPanel.vue';
import TfBtn from 'src/components/ui/TfBtn.vue';
import {
  COLLECTION_METHOD_OPTIONS,
  INSTRUMENT_TYPE_OPTIONS,
} from '../utils/collectionLogs';

const open = defineModel<boolean>({ required: true });
</script>
