import { computed, ref } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useQuasar } from 'quasar';
import { useQueryClient } from '@tanstack/vue-query';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { todayAppIsoDate } from 'src/utils/dateTime';
import { useDeskBillPartyOptions } from './useDeskBillPartyOptions';
import { billsRepository, type BillPayloadItem } from '../repositories/billsRepository';
import { billsQueryKeys } from '../services/billsQueryKeys';

export const EXTERNAL_PARTY_SENTINEL = -1;

export type ComposeLineRow = {
  key: string;
  line_kind: 'stock' | 'description' | 'charge';
  name_snapshot: string;
  quantity: number;
  sell_price_amount: number;
  line_discount_amount: number;
  global_stock_id?: number | null;
  product_id?: number | null;
  shipment_item_id?: number | null;
  shipment_id?: number | null;
  shipment_name?: string | null;
  max_qty?: number | null;
  line_meta?: Record<string, unknown>;
};

export type PartySelectOption = {
  label: string;
  value: number;
  profile_type: string;
};

export const todayIsoDate = () => todayAppIsoDate();

export const computeComposeLineTotal = (line: ComposeLineRow) =>
  Math.max(
    0,
    (line.quantity || 0) * (line.sell_price_amount || 0) - (line.line_discount_amount || 0),
  );

export function useManualBillCompose() {
  const route = useRoute();
  const router = useRouter();
  const $q = useQuasar();
  const queryClient = useQueryClient();
  const authStore = useAuthStore();

  const tenantId = computed(() => {
    const tenant = authStore.selectedTenant;
    if (!tenant?.id) return null;
    return tenant.parent_id ?? tenant.id;
  });

  const partyQuery = useDeskBillPartyOptions(tenantId);
  const partyOptions = computed(() => partyQuery.data.value ?? []);
  const tenantProfile = computed(
    () => partyOptions.value.find((p) => p.profile_type === 'tenant') ?? null,
  );

  const editingBillId = ref<number | null>(
    route.query.billId ? Number(route.query.billId) || null : null,
  );

  const docFromProfileId = ref<number | null>(null);
  const docToProfileId = ref<number | null>(null);
  const externalFromDescription = ref('');
  const externalToDescription = ref('');

  const invoiceDate = ref(todayIsoDate());
  const dueDate = ref<string | null>(null);
  const note = ref('');
  const billDiscount = ref(0);
  const lines = ref<ComposeLineRow[]>([]);
  const savingDraft = ref(false);
  const issuing = ref(false);

  const externalOption: PartySelectOption = {
    label: 'External (specify who)',
    value: EXTERNAL_PARTY_SENTINEL,
    profile_type: 'external',
  };

  const allPartyOptions = computed<PartySelectOption[]>(() => [
    externalOption,
    ...partyOptions.value
      .filter((p) => p.profile_type !== 'external')
      .map((p) => ({
        label: `${p.name} (${p.profile_type})`,
        value: p.id,
        profile_type: p.profile_type,
      })),
  ]);

  const customerPartyOptions = computed<PartySelectOption[]>(() => [
    externalOption,
    ...partyOptions.value
      .filter((p) => p.profile_type === 'customer')
      .map((p) => ({
        label: `${p.name} (${p.profile_type})`,
        value: p.id,
        profile_type: p.profile_type,
      })),
  ]);

  const subtotalAmount = computed(() =>
    lines.value.reduce((acc, l) => acc + computeComposeLineTotal(l), 0),
  );
  const grandTotal = computed(() => Math.max(0, subtotalAmount.value - (billDiscount.value || 0)));

  const canSubmit = computed(() => {
    if (!tenantId.value) return false;
    if (docFromProfileId.value == null || docToProfileId.value == null) return false;
    if (
      docFromProfileId.value === EXTERNAL_PARTY_SENTINEL &&
      !externalFromDescription.value.trim()
    ) {
      return false;
    }
    if (
      docToProfileId.value === EXTERNAL_PARTY_SENTINEL &&
      !externalToDescription.value.trim()
    ) {
      return false;
    }
    if (!invoiceDate.value) return false;
    if (!lines.value.length) return false;
    return grandTotal.value > 0;
  });

  const goBack = () => {
    const tenantSlug =
      typeof route.params.tenantSlug === 'string' ? route.params.tenantSlug : undefined;
    void router.push({
      name: 'app-bills-page',
      params: tenantSlug ? { tenantSlug } : {},
    });
  };

  const submitBill = async (params: {
    invoiceType: string;
    composeMode: 'warehouse' | 'descriptive';
    autoIssue: boolean;
  }) => {
    if (!tenantId.value || !canSubmit.value) return;
    if (params.autoIssue) issuing.value = true;
    else savingDraft.value = true;

    try {
      const kernelToIsExternal = docFromProfileId.value === EXTERNAL_PARTY_SENTINEL;
      const kernelFromIsExternal = docToProfileId.value === EXTERNAL_PARTY_SENTINEL;

      const kernelToProfileId = kernelToIsExternal ? null : docFromProfileId.value;
      const kernelFromProfileId = kernelFromIsExternal ? null : docToProfileId.value;

      const channelMeta: Record<string, unknown> = {
        compose_mode: params.composeMode,
        ...(kernelFromIsExternal
          ? {
              from_is_external: true,
              external_from_description: externalToDescription.value.trim(),
            }
          : {}),
        ...(kernelToIsExternal
          ? {
              to_is_external: true,
              external_to_description: externalFromDescription.value.trim(),
            }
          : {}),
      };

      const items: BillPayloadItem[] = lines.value.map((l) => ({
        line_kind: l.line_kind,
        name_snapshot: l.name_snapshot,
        quantity: l.quantity,
        sell_price_amount: l.sell_price_amount,
        line_discount_amount: l.line_discount_amount,
        line_total_amount: computeComposeLineTotal(l),
        global_stock_id: l.global_stock_id ?? undefined,
        product_id: l.product_id ?? undefined,
        shipment_item_id: l.shipment_item_id ?? undefined,
        shipment_id: l.shipment_id ?? undefined,
        line_meta: l.line_meta,
      }));

      const invoicePayload = {
        invoice_type: params.invoiceType,
        profile_id: kernelFromProfileId ?? kernelToProfileId ?? 0,
        from_profile_id: kernelFromProfileId,
        to_profile_id: kernelToProfileId,
        invoice_date: invoiceDate.value,
        due_date: dueDate.value || null,
        discount_amount: billDiscount.value || 0,
        note: note.value.trim() || null,
        channel_meta: channelMeta,
      };

      let billId = editingBillId.value;
      if (billId != null) {
        await billsRepository.updateKernelComposeDraft(tenantId.value, billId, {
          invoice: invoicePayload,
          items,
        });
        if (params.autoIssue) {
          await billsRepository.issueKernelComposeBill(tenantId.value, billId);
        }
      } else {
        const res = await billsRepository.upsertKernelComposeDraft(
          tenantId.value,
          { invoice: invoicePayload, items, issue: params.autoIssue },
          params.autoIssue,
        );
        billId = res.invoice_id ?? null;
      }

      await queryClient.invalidateQueries({ queryKey: billsQueryKeys.root, refetchType: 'none' });
      $q.notify({
        type: 'positive',
        message: params.autoIssue ? 'Bill issued.' : 'Draft bill saved.',
      });

      const tenantSlug =
        typeof route.params.tenantSlug === 'string' ? route.params.tenantSlug : undefined;
      if (billId != null) {
        await router.replace({
          name: 'app-bill-detail-page',
          params: { ...(tenantSlug ? { tenantSlug } : {}), billId: String(billId) },
        });
      } else {
        goBack();
      }
    } catch (err) {
      $q.notify({
        type: 'negative',
        message: err instanceof Error ? err.message : 'Failed to save bill.',
      });
    } finally {
      savingDraft.value = false;
      issuing.value = false;
    }
  };

  const loadDraftBill = async () => {
    if (editingBillId.value == null || !tenantId.value) return null;
    try {
      const bundle = await billsRepository.getBillDetailBundle({
        tenantId: tenantId.value,
        billId: editingBillId.value,
      });
      const b = bundle.bill;
      if (b.invoice_status !== 'draft') {
        $q.notify({ type: 'warning', message: 'Only draft bills can be edited.' });
        goBack();
        return null;
      }
      invoiceDate.value = b.invoice_date || todayIsoDate();
      dueDate.value = b.due_date ?? null;
      note.value = b.note ?? '';
      billDiscount.value = Number(b.discount_amount ?? 0);

      const cm = (b.channel_meta ?? {}) as Record<string, unknown>;
      if (cm.to_is_external) {
        docFromProfileId.value = EXTERNAL_PARTY_SENTINEL;
        externalFromDescription.value =
          typeof cm.external_to_description === 'string' ? cm.external_to_description : '';
      } else {
        docFromProfileId.value = b.to_profile?.id ?? null;
      }
      if (cm.from_is_external) {
        docToProfileId.value = EXTERNAL_PARTY_SENTINEL;
        externalToDescription.value =
          typeof cm.external_from_description === 'string' ? cm.external_from_description : '';
      } else {
        docToProfileId.value = b.from_profile?.id ?? null;
      }

      lines.value = bundle.billLines.map((item) => ({
        key: `item-${item.id}`,
        line_kind:
          item.global_stock_id != null
            ? 'stock'
            : item.meta?.charge_type != null
              ? 'charge'
              : 'description',
        name_snapshot: item.name_snapshot ?? 'Line',
        quantity: Number(item.quantity ?? 1),
        sell_price_amount: Number(item.sell_price_amount ?? 0),
        line_discount_amount: Number(item.line_discount_amount ?? 0),
        global_stock_id: item.global_stock_id ?? null,
        product_id: item.product_id ?? null,
        shipment_item_id: item.shipment_item_id ?? null,
        shipment_id: item.shipment_id ?? null,
        line_meta: item.meta ?? undefined,
      }));
      return bundle;
    } catch (err) {
      $q.notify({
        type: 'negative',
        message: err instanceof Error ? err.message : 'Could not load draft bill.',
      });
      return null;
    }
  };

  return {
    tenantId,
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
    customerPartyOptions,
    subtotalAmount,
    grandTotal,
    canSubmit,
    goBack,
    submitBill,
    loadDraftBill,
  };
}
