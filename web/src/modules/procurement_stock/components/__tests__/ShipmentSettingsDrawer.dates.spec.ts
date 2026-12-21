// @vitest-environment jsdom
import { createPinia, setActivePinia } from 'pinia';
import { enableAutoUnmount, flushPromises, mount } from '@vue/test-utils';
import { Quasar } from 'quasar';
import { VueQueryPlugin } from '@tanstack/vue-query';
import { reactive, ref } from 'vue';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

const {
  routerPushMock,
  authState,
  moduleAccessMock,
  showSuccessMock,
  showErrorMock,
  updateShipmentDatesMock,
  loadSettingsFinanceBundleMock,
  shipmentStoreState,
} = vi.hoisted(() => ({
  routerPushMock: vi.fn(),
  authState: {
    tenantId: 10 as number | null,
    tenantSlug: 'acme' as string | null,
  },
  moduleAccessMock: vi.fn((_mod: string, _perm: string) => true),
  showSuccessMock: vi.fn(),
  showErrorMock: vi.fn(),
  updateShipmentDatesMock: vi.fn(),
  loadSettingsFinanceBundleMock: vi.fn(),
  shipmentStoreState: {
    currentShipment: null as Record<string, unknown> | null,
    currentShipmentItems: [] as unknown[],
    currentShipmentBoxes: [] as unknown[],
    currentCostEntries: [] as unknown[],
    currentShipmentCostEntries: [] as unknown[],
    currentShipmentItemOutcomes: [] as unknown[],
    currentShipmentOutcomeVendorCredits: [] as unknown[],
    currentShipmentSections: [] as unknown[],
    settingsFinanceCachedShipmentId: null as number | null,
    settingsFinanceCachedApBills: [] as unknown[],
    settingsFinanceCachedApFx: null as unknown,
    shipmentApBillsSyncGeneration: 0,
    loading: false,
  },
}));

vi.mock('src/boot/supabase', () => ({
  supabase: { rpc: vi.fn(), from: vi.fn() },
}));

vi.mock('vue-router', () => ({
  useRouter: () => ({
    push: routerPushMock,
    replace: vi.fn(),
    currentRoute: ref({ params: { tenantSlug: 'acme' }, query: {} }),
  }),
}));

vi.mock('src/modules/workspace/submodules/auth/stores/authStore', () => ({
  useAuthStore: () => authState,
}));

vi.mock('src/modules/workspace/submodules/navigation/modulePermissions', () => ({
  useModulePermissions: () => ({
    hasModuleAccess: moduleAccessMock,
  }),
}));

vi.mock('src/utils/appFeedback', () => ({
  showSuccessNotification: showSuccessMock,
  showErrorNotification: showErrorMock,
}));

vi.mock('src/modules/tenant/submodules/global_reference/composables/useGlobalReferenceQuery', () => ({
  useGlobalCurrenciesQuery: () => ({ data: ref([]) }),
}));

vi.mock('src/modules/finance/submodules/bills_pays/composables/useMoneyKernelCurrenciesQuery', () => ({
  useMoneyKernelCurrenciesQuery: () => ({ data: ref([]) }),
}));

vi.mock('../../stores/globalShipmentStore', () => ({
  useGlobalShipmentStore: () => {
    const state = reactive(shipmentStoreState);
    return Object.assign(state, {
      $state: state,
      updateShipment: vi.fn(),
      updateShipmentDates: updateShipmentDatesMock,
      loadSettingsFinanceBundle: loadSettingsFinanceBundleMock,
      fetchShipmentDetails: vi.fn(),
      archiveShipment: vi.fn(),
      deleteShipment: vi.fn(),
      createShipmentApBillV2: vi.fn(),
      updateShipmentApBillV2: vi.fn(),
      issueShipmentApBillV2: vi.fn(),
      deleteShipmentApBillV2: vi.fn(),
    });
  },
}));

import ShipmentSettingsDrawer from '../ShipmentSettingsDrawer.vue';

enableAutoUnmount(afterEach);

function mountDrawer() {
  const calculations = {
    totals: computedOrRef({ totalCost: 0, totalWeightKg: 0, totalQty: 0, totalBuyForeign: 0 }),
    materialCostBdt: ref(0),
    freightCostBdt: ref(0),
    otherCostBdt: ref(0),
    allSections: ref([]),
  };

  return mount(ShipmentSettingsDrawer, {
    props: {
      modelValue: true,
      shipmentId: 42,
      initialTab: 'dates',
      calculations,
      cargoOptions: [],
      vendorOptions: [],
    },
    global: {
      plugins: [createPinia(), Quasar, VueQueryPlugin],
      stubs: {
        AppResizableOverlayPanel: {
          template: '<div><slot /></div>',
          props: ['modelValue'],
        },
        ShipmentApBillsPanel: { template: '<div />' },
        ShipmentLinePreviewRateDialog: { template: '<div />' },
      },
    },
  });
}

function computedOrRef<T>(val: T) {
  return ref(val);
}

describe('ShipmentSettingsDrawer — Dates tab', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
    authState.tenantId = 10;
    moduleAccessMock.mockReturnValue(true);
    shipmentStoreState.currentShipment = {
      id: 42,
      tenant_id: 10,
      name: 'SHP-042',
      type: 'international',
      status: 'received',
      vendor_id: 1,
      cargo_company_id: 2,
      flight_boarded_date: '2026-11-25',
      received_date: '2026-11-29',
      closed_at: '2026-12-05T00:00:00Z',
      costs_locked_at: '2026-12-02T10:30:00Z',
      archived_at: null,
      created_at: '2026-11-20T08:00:00Z',
      updated_at: '2026-12-05T09:15:00Z',
    };
    shipmentStoreState.settingsFinanceCachedShipmentId = 42;
    shipmentStoreState.settingsFinanceCachedApBills = [
      {
        id: 33,
        invoice_no: 'BILL-033',
        invoice_date: '2026-11-26',
        ap_kind: 'material',
        invoice_status: 'issued',
        payment_status: 'unpaid',
        total_amount: 1000,
        due_amount: 1000,
        source_type: null,
        source_id: null,
        source_key: null,
      },
      {
        id: 34,
        invoice_no: 'BILL-VOID',
        invoice_date: '2026-11-26',
        ap_kind: 'freight',
        invoice_status: 'voided',
        payment_status: 'unpaid',
        total_amount: 500,
        due_amount: 0,
        source_type: null,
        source_id: null,
        source_key: null,
      },
    ];
    loadSettingsFinanceBundleMock.mockResolvedValue({
      apBills: shipmentStoreState.settingsFinanceCachedApBills,
      apFx: null,
    });
    updateShipmentDatesMock.mockResolvedValue(undefined);
  });

  it('displays shipment milestone dates, non-voided bill dates, duration chips, and lifecycle dates', async () => {
    const wrapper = mountDrawer();
    await flushPromises();

    expect(wrapper.text()).toContain('Shipment Dates');
    expect(wrapper.text()).toContain('Transit 4d');
    expect(wrapper.text()).toContain('On floor 6d');
    expect(wrapper.text()).toContain('BILL-033');
    expect(wrapper.text()).not.toContain('BILL-VOID');
    expect(wrapper.text()).toContain('System & Lifecycle Dates');
    expect(wrapper.text()).toContain('Costs Locked');

    const flightInput = wrapper.find('input[data-test="date-flight-boarded"]');
    const receivedInput = wrapper.find('input[data-test="date-received"]');
    const closedInput = wrapper.find('input[data-test="date-closed"]');
    const billInput = wrapper.find('input[data-test="date-bill-33"]');
    expect((flightInput.element as HTMLInputElement).value).toBe('2026-11-25');
    expect((receivedInput.element as HTMLInputElement).value).toBe('2026-11-29');
    expect((closedInput.element as HTMLInputElement).value).toBe('2026-12-05');
    expect((billInput.element as HTMLInputElement).value).toBe('2026-11-26');
  });

  it('validates received_date >= flight_boarded_date and saves valid dates', async () => {
    const wrapper = mountDrawer();
    await flushPromises();

    const flightInput = wrapper.find('input[data-test="date-flight-boarded"]');
    const receivedInput = wrapper.find('input[data-test="date-received"]');
    const billInput = wrapper.find('input[data-test="date-bill-33"]');
    await flightInput.setValue('2026-12-10');
    await receivedInput.setValue('2026-12-08');

    const saveBtn = wrapper.findAll('button').find((b) => b.text().includes('Save Dates'));
    expect(saveBtn).toBeTruthy();
    await saveBtn!.trigger('click');
    await flushPromises();

    expect(wrapper.text()).toContain('Received date cannot be earlier than flight boarded date.');
    expect(updateShipmentDatesMock).not.toHaveBeenCalled();

    await flightInput.setValue('2026-12-05');
    await receivedInput.setValue('2026-12-08');
    await billInput.setValue('2026-12-09');
    await saveBtn!.trigger('click');
    await flushPromises();

    expect(updateShipmentDatesMock).toHaveBeenCalledWith(10, 42, {
      flight_boarded_date: '2026-12-05',
      received_date: '2026-12-08',
      closed_at: '2026-12-05T00:00:00Z',
      bill_dates: [{ bill_id: 33, invoice_date: '2026-12-09' }],
    });
    expect(showSuccessMock).toHaveBeenCalledWith('Shipment dates updated.');
  });
});
