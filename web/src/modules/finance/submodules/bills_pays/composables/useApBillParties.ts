import { computed, type Ref } from 'vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import type { GlobalInvoiceDetail } from 'src/modules/finance/submodules/bills_pays/types/invoice';

/** AP bills (money spine): from_profile = payer (tenant), to_profile = payee (vendor/supplier). */
export function useApBillParties(bill: Ref<GlobalInvoiceDetail | undefined>) {
  const authStore = useAuthStore();

  /** Document From = payee (vendor/supplier). Kernel `to_profile_id`. */
  const fromName = computed(
    () =>
      bill.value?.to_profile?.name?.trim()
      || bill.value?.profiles?.name
      || bill.value?.recipient_name
      || '—',
  );
  const fromEmail = computed(
    () => bill.value?.to_profile?.email ?? bill.value?.profiles?.email ?? null,
  );
  const fromAddress = computed(
    () =>
      bill.value?.to_profile?.address
      ?? bill.value?.profiles?.address
      ?? bill.value?.recipient_address
      ?? null,
  );

  /** Document To = payer (tenant). Kernel `from_profile_id`. */
  const toName = computed(
    () =>
      bill.value?.from_profile?.name?.trim()
      || authStore.selectedTenant?.name
      || '—',
  );
  const toEmail = computed(() => bill.value?.from_profile?.email ?? null);
  const toAddress = computed(() => bill.value?.from_profile?.address ?? null);
  const toPhone = computed(() => bill.value?.from_profile?.phone ?? null);

  return {
    fromName,
    fromEmail,
    fromAddress,
    toName,
    toEmail,
    toAddress,
    toPhone,
  };
}