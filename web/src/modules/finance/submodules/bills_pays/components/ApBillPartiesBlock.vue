<template>
  <div class="row q-col-gutter-md">
    <div class="col-12 col-sm-6">
      <div class="text-overline text-grey-7">From</div>
      <div class="text-subtitle2 text-weight-medium">{{ fromName }}</div>
      <div v-if="fromEmail" class="text-caption text-grey-7">{{ fromEmail }}</div>
      <div v-if="fromAddress" class="text-caption text-grey-7 whitespace-pre-line">
        {{ fromAddress }}
      </div>
    </div>
    <div class="col-12 col-sm-6">
      <div class="text-overline text-grey-7">To</div>
      <div class="text-subtitle2 text-weight-medium">{{ toName }}</div>
      <div v-if="toEmail" class="text-caption text-grey-7">{{ toEmail }}</div>
      <div v-if="toAddress" class="text-caption text-grey-7 whitespace-pre-line">
        {{ toAddress }}
      </div>
      <div v-if="toPhone" class="text-caption text-grey-7">{{ toPhone }}</div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { toRef, type Ref } from 'vue';
import type { GlobalInvoiceDetail } from 'src/modules/finance/submodules/bills_pays/types/invoice';
import { useApBillParties } from '../composables/useApBillParties';

const props = defineProps<{
  bill: GlobalInvoiceDetail;
}>();

const billRef = toRef(props, 'bill') as Ref<GlobalInvoiceDetail | undefined>;

const {
  fromName,
  fromEmail,
  fromAddress,
  toName,
  toEmail,
  toAddress,
  toPhone,
} = useApBillParties(billRef);
</script>