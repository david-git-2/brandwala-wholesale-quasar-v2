import { computed } from 'vue';
import { useGlobalShipmentStore } from '../stores/globalShipmentStore';
import type { GlobalShipment } from '../repositories/globalShipmentRepository';
import { calculateShipmentCostSummary, costingShipmentForPreview } from 'src/shared/shipment-engine';
import {
  isShipmentStockPosted,
  isShipmentCostsLocked,
  sumProductEntryAmount,
} from '../utils/costEntriesCosting';
import { useGlobalCurrenciesQuery } from 'src/modules/tenant/submodules/global_reference/composables/useGlobalReferenceQuery';
import type { GlobalCurrency } from 'src/modules/tenant/submodules/global_reference/types';
export function useInboundShipmentCalculations() {
  const shipmentStore = useGlobalShipmentStore();

  const needsCurrencies = computed(() => {
    if (shipmentStore.currentShipmentItems.length > 0) return true;
    if (shipmentStore.currentCostEntries.length > 0) return true;
    const shipment = shipmentStore.currentShipment;
    if (!shipment) return false;
    return Boolean(
      shipment.shipment_purchase_currency_id || shipment.shipment_cost_currency_id,
    );
  });

  const { data: currenciesData, isLoading: loadingCurrencies } = useGlobalCurrenciesQuery({
    enabled: needsCurrencies,
  });

  const currenciesList = computed<GlobalCurrency[]>(() => currenciesData.value ?? []);

  const currentPurchaseCurrency = computed(() => {
    const currencyId = shipmentStore.currentShipment?.shipment_purchase_currency_id;
    if (!currencyId) return null;
    return currenciesList.value.find((c) => c.id === currencyId) || null;
  });

  const currentPurchaseCurrencySymbol = computed(() => {
    return currentPurchaseCurrency.value?.symbol || '£';
  });

  const currentCostCurrency = computed(() => {
    const currencyId = shipmentStore.currentShipment?.shipment_cost_currency_id;
    if (!currencyId) return null;
    return currenciesList.value.find((c) => c.id === currencyId) || null;
  });

  const currentCostCurrencySymbol = computed(() => {
    return currentCostCurrency.value?.symbol || '৳';
  });

  const currentShipmentBoxesReceivedTotal = computed(() =>
    shipmentStore.currentShipmentBoxes.reduce(
      (sum, box) => sum + (Number(box.received_weight) || 0),
      0,
    ),
  );

  const currentShipmentBoxesShippingTotal = computed(() =>
    shipmentStore.currentShipmentBoxes.reduce(
      (sum, box) => sum + (Number(box.shipping_weight) || 0),
      0,
    ),
  );

  const currentShipmentBoxesCount = computed(() => shipmentStore.currentShipmentBoxes.length);

  const currentShipmentBoxesNetDiffKg = computed(() =>
    Math.round(
      (currentShipmentBoxesShippingTotal.value - currentShipmentBoxesReceivedTotal.value) * 100,
    ) / 100,
  );

  /** @deprecated Use currentShipmentBoxesShippingTotal */
  const currentShipmentBoxesTotal = currentShipmentBoxesShippingTotal;

  const shipmentCargoWeightKg = computed(
    () =>
      shipmentStore.currentShipment?.total_weight_kg ??
      shipmentStore.currentShipment?.received_weight ??
      null,
  );

  const hasCargoInvoiceWeight = computed(() => {
    const rw = shipmentCargoWeightKg.value;
    return rw != null && rw > 0;
  });

  const totals = computed(() => {
    const shipment = shipmentStore.currentShipment;
    const items = shipmentStore.currentShipmentItems;
    if (!shipment) {
      return {
        quantity: 0,
        packagingWeightKg: 0,
        cargoWeightKg: 0,
        goodsPurchase: 0,
        cargoPurchase: 0,
        totalPurchase: 0,
        goodsCost: 0,
        cargoCost: 0,
        totalCost: 0,
        transactionRate: null,
        lineLandedCostTotal: 0,
      };
    }
    const forCosting = costingShipmentForPreview(
      shipment,
      shipmentStore.currentCostEntries,
      shipmentStore.settingsFinanceCachedApFx,
      items,
    );
    return calculateShipmentCostSummary(forCosting, items);
  });

  const cargoCostWeightLabel = computed(() => {
    if (hasCargoInvoiceWeight.value) {
      return `Based on ${totals.value.cargoWeightKg.toFixed(2)} kg cargo invoice weight`;
    }
    return `Based on ${totals.value.packagingWeightKg.toFixed(2)} kg estimated packaging weight`;
  });

  const transactionRateWeightLabel = computed(() => {
    if (totals.value.transactionRate === null) {
      return 'Add line items with prices to calculate';
    }
    if (hasCargoInvoiceWeight.value) {
      return `Based on ${totals.value.cargoWeightKg.toFixed(2)} kg cargo invoice weight · used for per-unit cost conversion`;
    }
    return 'Based on estimated packaging weight · used for per-unit cost conversion';
  });

  const shipmentForLiveCosting = computed(() => {
    const shipment = shipmentStore.currentShipment;
    if (!shipment) return null;
    const fromEntries = costingShipmentForPreview(
      shipment,
      shipmentStore.currentCostEntries,
      shipmentStore.settingsFinanceCachedApFx,
      shipmentStore.currentShipmentItems,
    );
    return {
      ...shipment,
      ...fromEntries,
    } as unknown as GlobalShipment;
  });

  const isStockPosted = computed(() => {
    const shipment = shipmentStore.currentShipment;
    if (!shipment) return false;
    return isShipmentStockPosted(shipment);
  });

  const isCostsLocked = computed(() => {
    const shipment = shipmentStore.currentShipment;
    if (!shipment) return false;
    return isShipmentCostsLocked(shipment);
  });

  /** @deprecated Use isStockPosted */
  const isCostFinalized = computed(() => isStockPosted.value);

  const canEditLineStructure = computed(() => {
    const shipment = shipmentStore.currentShipment;
    if (!shipment) return false;
    if (shipment.status === 'cancelled' || isCostsLocked.value) return false;
    return shipment.status !== 'received';
  });

  const isEditable = computed(() => canEditLineStructure.value);

  const canEditCosts = computed(() => {
    const shipment = shipmentStore.currentShipment;
    if (!shipment) return false;
    if (shipment.status === 'cancelled' || isCostsLocked.value) return false;
    return true;
  });

  /** Cost matrix in shipment settings — editable until that bucket’s AP is issued (not blocked by costs_locked). */
  const canEditShipmentCostMatrix = computed(() => {
    const shipment = shipmentStore.currentShipment;
    if (!shipment) return false;
    if (shipment.status === 'cancelled' || shipment.is_archived) return false;
    if (shipment.is_closed === true) return false;
    return true;
  });

  const canEditLineCostFields = computed(() => canEditCosts.value);

  /** Paper line only: purchase price, ordered qty, weights — editable until cancelled or costs locked. */
  const canEditShipmentOrderLineFields = computed(() => {
    const shipment = shipmentStore.currentShipment;
    if (!shipment) return false;
    if (shipment.status === 'cancelled' || isCostsLocked.value) return false;
    return (
      shipment.status === 'draft'
      || shipment.status === 'in_transit'
      || shipment.status === 'received'
    );
  });

  /** Receive land splits (outcomes): in_transit only; not blocked by costs_locked. */
  const canEditLandSplits = computed(() => {
    const shipment = shipmentStore.currentShipment;
    if (!shipment || shipment.status === 'cancelled') return false;
    return shipment.status === 'in_transit';
  });

  /** US-8: local costs until shipment close; not blocked by costs_locked. */
  const canEditLocalCosts = computed(() => {
    const shipment = shipmentStore.currentShipment;
    if (!shipment) return false;
    if (shipment.status === 'cancelled' || shipment.is_closed === true) return false;
    return true;
  });

  const hasLineItems = computed(() => (shipmentStore.currentShipmentItems?.length ?? 0) > 0);

  const weightNeedsAttention = computed(() => {
    if (!hasCargoInvoiceWeight.value) return false;
    return Math.abs(totals.value.packagingWeightKg - totals.value.cargoWeightKg) > 0.01;
  });

  const purchaseNeedsAttention = computed(() => {
    const invoice = sumProductEntryAmount(shipmentStore.currentCostEntries);
    if (invoice <= 0) return false;
    return Math.abs(invoice - totals.value.goodsPurchase) > 0.05;
  });

  const hasProductInvoiceTotal = computed(
    () => sumProductEntryAmount(shipmentStore.currentCostEntries) > 0,
  );

  const balanceNeedsAttention = computed(
    () => weightNeedsAttention.value || purchaseNeedsAttention.value,
  );

  return {
    totals,
    cargoCostWeightLabel,
    transactionRateWeightLabel,
    shipmentForLiveCosting,
    currentShipmentBoxesReceivedTotal,
    currentShipmentBoxesShippingTotal,
    currentShipmentBoxesCount,
    currentShipmentBoxesNetDiffKg,
    currentShipmentBoxesTotal,
    hasCargoInvoiceWeight,
    isStockPosted,
    isCostsLocked,
    isEditable,
    isCostFinalized,
    canEditCosts,
    canEditShipmentCostMatrix,
    canEditLineStructure,
    canEditLineCostFields,
    canEditShipmentOrderLineFields,
    canEditLandSplits,
    canEditLocalCosts,
    hasLineItems,
    weightNeedsAttention,
    purchaseNeedsAttention,
    hasProductInvoiceTotal,
    balanceNeedsAttention,
    currentPurchaseCurrencySymbol,
    currentCostCurrencySymbol,
    loadingCurrencies,
  };
}
