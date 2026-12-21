// @vitest-environment jsdom
import { describe, expect, it, vi, beforeEach } from 'vitest';
import { mount, flushPromises } from '@vue/test-utils';
import { Quasar } from 'quasar';
import { VueQueryPlugin, QueryClient } from '@tanstack/vue-query';
import { defineComponent, h } from 'vue';

const { rpcMock, fromMock } = vi.hoisted(() => ({
  rpcMock: vi.fn(),
  fromMock: vi.fn(),
}));

vi.mock('src/boot/supabase', () => ({
  supabase: {
    rpc: rpcMock,
    from: fromMock,
  },
}));

import { listProductRecentShipmentWeights } from '../repositories/shipmentWeightHistoryRepository';
import ProductShipmentWeightHistoryDialog from '../components/ProductShipmentWeightHistoryDialog.vue';
import { shopOrderRepository } from '../repositories/shopOrderRepository';

const OverlayPanelStub = defineComponent({
  name: 'AppResizableOverlayPanelStub',
  props: { modelValue: { type: Boolean, default: false } },
  setup(props, { slots }) {
    return () => (props.modelValue ? h('div', { class: 'side-drawer-stub' }, slots.default?.()) : null);
  },
});

describe('shipmentWeightPrefill', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('listProductRecentShipmentWeights calls RPC and returns rows', async () => {
    const sampleRows = [
      {
        shipment_item_id: 1,
        shipment_id: 10,
        shipment_name: 'SHP-001',
        shipment_status: 'received',
        received_date: '2026-12-01',
        created_at: '2026-12-01T00:00:00Z',
        ordered_quantity: 5,
        product_weight: 200,
        package_weight: 60,
        total_weight: 260,
      },
    ];
    rpcMock.mockResolvedValueOnce({ data: sampleRows, error: null });

    const res = await listProductRecentShipmentWeights(15, 42, 8);
    expect(rpcMock).toHaveBeenCalledWith('list_product_recent_shipment_weights', {
      p_tenant_id: 15,
      p_product_id: 42,
      p_limit: 8,
    });
    expect(res).toEqual(sampleRows);
  });

  it('ProductShipmentWeightHistoryDialog lazy-loads on open, computes avg + 10%, and emits @apply', async () => {
    rpcMock.mockResolvedValueOnce({
      data: [
        {
          shipment_item_id: 1,
          shipment_id: 10,
          shipment_name: 'SHP-A',
          shipment_status: 'received',
          received_date: '2026-12-01',
          created_at: '2026-12-01T00:00:00Z',
          ordered_quantity: 4,
          product_weight: 200,
          package_weight: 50,
          total_weight: 250,
        },
        {
          shipment_item_id: 2,
          shipment_id: 11,
          shipment_name: 'SHP-B',
          shipment_status: 'in_transit',
          received_date: null,
          created_at: '2026-12-02T00:00:00Z',
          ordered_quantity: 6,
          product_weight: 200,
          package_weight: 70,
          total_weight: 270,
        },
      ],
      error: null,
    });

    const queryClient = new QueryClient({
      defaultOptions: { queries: { retry: false } },
    });

    const wrapper = mount(ProductShipmentWeightHistoryDialog, {
      props: {
        modelValue: false,
        tenantId: 15,
        productId: 42,
        productName: 'Test Serum',
        currentPackageWeight: 60,
      },
      global: {
        plugins: [Quasar, [VueQueryPlugin, { queryClient }]],
        stubs: { AppResizableOverlayPanel: OverlayPanelStub },
      },
    });

    expect(rpcMock).not.toHaveBeenCalled();

    await wrapper.setProps({ modelValue: true });
    await flushPromises();

    expect(rpcMock).toHaveBeenCalledTimes(1);
    expect(wrapper.text()).toContain('SHP-A');
    expect(wrapper.text()).toContain('SHP-B');
    // Avg = (50 + 70)/2 = 60, +10% = 66
    expect(wrapper.text()).toContain('60g');
    expect(wrapper.text()).toContain('66g');

    const applyAvgBtn = wrapper
      .findAll('button')
      .find((b) => b.text().includes('Apply Avg + 10%'));
    expect(applyAvgBtn).toBeDefined();
    await applyAvgBtn!.trigger('click');

    expect(wrapper.emitted('apply')).toEqual([[66]]);
    expect(wrapper.emitted('update:modelValue')).toEqual([[false]]);
  });

  it('updateCatalogOrderItem persists weights on shop_order_items and never updates products', async () => {
    const eqMock = vi.fn().mockResolvedValue({ error: null });
    const updateMock = vi.fn().mockReturnValue({ eq: eqMock });
    fromMock.mockReturnValue({ update: updateMock });

    await shopOrderRepository.updateCatalogOrderItem(100, 200, 42, {
      product_weight_gm: 250,
      package_weight_gm: 72,
      weight_kg: 0.322,
    });

    expect(fromMock).toHaveBeenCalledWith('shop_order_items');
    expect(fromMock).not.toHaveBeenCalledWith('products');
    expect(updateMock).toHaveBeenCalledWith({
      product_weight_gm: 250,
      package_weight_gm: 72,
      weight_kg: 0.322,
    });
    expect(eqMock).toHaveBeenCalledWith('id', 200);
  });
});
