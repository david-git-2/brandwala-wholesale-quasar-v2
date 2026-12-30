import { ref } from 'vue';
import { useMutation, useQueryClient } from '@tanstack/vue-query';
import { billsQueryKeys } from '../services/billsQueryKeys';
import { cashbookQueryKeys } from '../services/cashbookQueryKeys';
import { paysQueryKeys } from '../services/paysQueryKeys';
import { useShipmentApFinanceInvalidation } from 'src/modules/procurement_stock/composables/useShipmentApFinance';
import { createPayIdempotencyKey } from '../repositories/paysRepository';
import { moneyKernelRepository } from '../repositories/moneyKernelRepository';
import type { MoneyPayInstrumentFields } from '../types/moneyPayDialog';
import type { BundleDebitPayload } from './useBillPayBundleLines';
import { buildKernelPayMovementMeta } from '../utils/kernelPayMovementMeta';
import { showErrorNotification, showSuccessNotification } from 'src/utils/appFeedback';

export type RecordBillPaymentInput = {
  tenantId: number;
  billId: number;
  isAp: boolean;
  /** Bill debtor (`from_profile_id`) — kernel payer. */
  payerProfileId: number;
  shipmentId?: number | null;
  paidOn: string;
  paymentAmount: number;
  billDueAmount: number;
  settlementCurrencyCode: string;
  /** Cash bundle debited (AP: tenant pot; AR: customer pot after in-memory credit). */
  fromPotId: number;
  /** From bill detail bundle leg — avoids extra balance RPCs. */
  fromPotCurrencyCode?: string;
  fromPotAvailableBalance?: number | null;
  toPotId?: number | null;
  /** AR: customer has cashbook — debit selected bundle, no synthetic deposit */
  skipCustomerAutoDeposit?: boolean;
  methodCode: string;
  reference: string | null;
  note: string | null;
  instrumentFields?: MoneyPayInstrumentFields;
  /** Multi-bundle pay: debits per `cash_bundle_id` (sum must equal payment amount). */
  bundleDebits?: BundleDebitPayload[];
  /** One-step Add money & pay (AP or AR dual-cashbook): deposits first, then pays in one txn. */
  addMoneyDeposit?: {
    depositAmount: number;
    fromPotId?: number | null;
    locationCode?: string | null;
    booksRate?: number | null;
    paidOn: string;
    methodCode: string;
    reference: string | null;
    note: string | null;
    instrumentFields?: MoneyPayInstrumentFields;
  };
};

async function resolveFromPotForPay(
  payload: RecordBillPaymentInput,
  allocAmount: number,
  idempotencyKey: string,
): Promise<number> {
  const settle = payload.settlementCurrencyCode.trim().toUpperCase() || 'BDT';
  let fromPotId = payload.fromPotId;

  const potCur =
    (payload.fromPotCurrencyCode ?? settle).trim().toUpperCase() || settle;

  if (potCur !== settle) {
    const provisioned = await moneyKernelRepository.provisionCashbookCurrency(
      payload.tenantId,
      payload.payerProfileId,
      settle,
    );
    const targetPotId = provisioned.pot_id;
    if (targetPotId == null) {
      throw new Error('Could not open a cash bundle in the bill currency.');
    }
    await moneyKernelRepository.transferSameProfile({
      tenantId: payload.tenantId,
      fromPotId,
      toPotId: targetPotId,
      amount: allocAmount,
      idempotencyKey: `${idempotencyKey}-fx`,
    });
    fromPotId = targetPotId;
  }

  return fromPotId;
}

export function useRecordBillPaymentMutation(billId: () => number | null) {
  const queryClient = useQueryClient();
  const { invalidateAfterApPay } = useShipmentApFinanceInvalidation();
  const attemptKey = ref<string | null>(null);

  return useMutation({
    onMutate: () => {
      if (!attemptKey.value) {
        attemptKey.value = createPayIdempotencyKey();
      }
    },
    mutationFn: async (payload: RecordBillPaymentInput) => {
      const idempotencyKey = attemptKey.value ?? createPayIdempotencyKey();
      const addMoney = payload.addMoneyDeposit;
      const isAutoCollectAr = !payload.isAp && !payload.skipCustomerAutoDeposit && !addMoney;
      if (isAutoCollectAr) {
        if (!payload.toPotId && !payload.fromPotId) {
          throw new Error('Choose where cash is received.');
        }
      } else if (!payload.fromPotId && !addMoney) {
        throw new Error(payload.isAp ? 'Choose which cash point pays this out.' : 'Choose where cash is received.');
      }

      const due = Math.max(0, Number(payload.billDueAmount) || 0);
      const allocAmount = Math.min(payload.paymentAmount, due);
      if (allocAmount <= 0) {
        throw new Error('Payment amount must be greater than zero.');
      }

      const bundleDebits = payload.bundleDebits?.filter(
        (d) => d.cash_bundle_id > 0 && Number(d.amount) > 0,
      );
      const useMultiBundle = bundleDebits != null && bundleDebits.length > 0;
      if (useMultiBundle) {
        const debitSum = bundleDebits.reduce((s, d) => s + Number(d.amount), 0);
        if (Math.abs(debitSum - allocAmount) > 0.009) {
          throw new Error('Bundle amounts must equal the payment total.');
        }
      }

      const settle = payload.settlementCurrencyCode.trim().toUpperCase() || 'BDT';
      const allocations = [{ bill_id: payload.billId, amount: allocAmount }];
      const movementFields = {
        methodCode: payload.methodCode,
        reference: payload.reference,
        note: payload.note,
        paymentDate: payload.paidOn,
        instrumentFields: payload.instrumentFields,
      };
      const payMeta = buildKernelPayMovementMeta(movementFields, {
        source: 'bill_pay',
        shipment_id: payload.shipmentId ?? null,
      });

      if (addMoney) {
        const depAmt = Math.round(Number(addMoney.depositAmount) * 100) / 100;
        if (!Number.isFinite(depAmt) || depAmt <= 0) {
          throw new Error('Deposit amount must be greater than zero.');
        }
        await moneyKernelRepository.collectAndPayBills({
          tenantId: payload.tenantId,
          payerProfileId: payload.payerProfileId,
          fromPotId: addMoney.fromPotId ?? undefined,
          locationCode: addMoney.fromPotId ? undefined : (addMoney.locationCode ?? undefined),
          booksRate: addMoney.fromPotId ? undefined : (addMoney.booksRate ?? undefined),
          depositAmount: depAmt,
          amount: allocAmount,
          allocations,
          currencyCode: settle,
          bundleDebits: useMultiBundle ? bundleDebits : null,
          toPotId: payload.toPotId ?? undefined,
          meta: payMeta,
          collectMeta: buildKernelPayMovementMeta(
            {
              methodCode: addMoney.methodCode,
              reference: addMoney.reference,
              note: addMoney.note,
              paymentDate: addMoney.paidOn,
              instrumentFields: addMoney.instrumentFields,
            },
            { source: 'bill_pay_add_money' },
          ),
          idempotencyKey,
        });
        return { shipmentId: payload.shipmentId ?? null };
      }

      if (!payload.isAp && !payload.skipCustomerAutoDeposit) {
        await moneyKernelRepository.collectAndPayBills({
          tenantId: payload.tenantId,
          payerProfileId: payload.payerProfileId,
          fromPotId: payload.fromPotId > 0 ? payload.fromPotId : undefined,
          amount: allocAmount,
          allocations,
          currencyCode: settle,
          bundleDebits: useMultiBundle ? bundleDebits : null,
          toPotId: payload.toPotId ?? undefined,
          meta: payMeta,
          collectMeta: buildKernelPayMovementMeta(movementFields, {
            source: 'bill_pay_collect',
          }),
          idempotencyKey,
        });
        return { shipmentId: payload.shipmentId ?? null };
      }

      const fromPotId = await resolveFromPotForPay(
        payload,
        allocAmount,
        idempotencyKey,
      );

      if (!useMultiBundle) {
        const available =
          payload.fromPotAvailableBalance != null
            ? Number(payload.fromPotAvailableBalance)
            : null;
        if (available != null && available < allocAmount) {
          throw new Error(
            `Not enough balance in this cash bundle (${available} ${settle}, need ${allocAmount}). Add money first.`,
          );
        }
      }

      await moneyKernelRepository.payBills({
        tenantId: payload.tenantId,
        payerProfileId: payload.payerProfileId,
        fromPotId,
        amount: allocAmount,
        allocations,
        bundleDebits: useMultiBundle ? bundleDebits : null,
        toPotId: payload.toPotId ?? undefined,
        meta: payMeta,
        idempotencyKey,
      });

      return { shipmentId: payload.shipmentId ?? null };
    },
    onSettled: () => {
      attemptKey.value = null;
    },
    onSuccess: (result, payload) => {
      const id = billId();
      showSuccessNotification('Payment recorded.');

      if (id) {
        void queryClient.invalidateQueries({ queryKey: billsQueryKeys.detailBundle(id) });
      }
      if (payload.isAp && result?.shipmentId) {
        invalidateAfterApPay(result.shipmentId);
      }

      void queryClient.invalidateQueries({ queryKey: billsQueryKeys.root, refetchType: 'none' });
      void queryClient.invalidateQueries({ queryKey: paysQueryKeys.root, refetchType: 'none' });
      void queryClient.invalidateQueries({ queryKey: cashbookQueryKeys.root });
    },
    onError: (error: unknown) => {
      showErrorNotification(error instanceof Error ? error.message : 'Could not record payment.');
    },
  });
}
