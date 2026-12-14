// @vitest-environment jsdom
import { flushPromises, mount } from '@vue/test-utils';
import { Quasar } from 'quasar';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const { getShipmentPublicStatusMock, routeState } = vi.hoisted(() => ({
  getShipmentPublicStatusMock: vi.fn(),
  routeState: {
    params: { token: 'tok-valid-123' } as Record<string, string>,
  },
}));

vi.mock('vue-router', () => ({
  useRoute: () => routeState,
}));

vi.mock('../../repositories/publicShipmentTrackingRepository', () => ({
  publicShipmentTrackingRepository: {
    getShipmentPublicStatus: getShipmentPublicStatusMock,
  },
}));

import PublicShipmentTrackingPage from '../PublicShipmentTrackingPage.vue';

const qPageStub = { template: '<div class="q-page"><slot /></div>' };

describe('PublicShipmentTrackingPage.vue', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    routeState.params = { token: 'tok-valid-123' };
  });

  it('renders shipment milestones safely without leaking PII or cost fields', async () => {
    getShipmentPublicStatusMock.mockResolvedValueOnce({
      id: 42,
      name: 'Autumn Container #42',
      status: 'in_transit',
      updated_at: '2026-12-01T10:30:00Z',
      progress_flow: { id: 1, name: 'Sea Freight', slug: 'sea', is_default: true },
      progress_tag: { id: 2, name: 'Customs Clearance', color: '#2563eb', sort_order: 2 },
      progress_tags: [
        { id: 1, name: 'Departed Origin', color: '#10b981', sort_order: 1 },
        { id: 2, name: 'Customs Clearance', color: '#2563eb', sort_order: 2 },
        { id: 3, name: 'Arrived Warehouse', color: '#6b7280', sort_order: 3 },
      ],
      // Extra sensitive fields that must never be rendered even if returned by API
      vendor_name: 'Secret Supplier Ltd',
      vendor_email: 'secret@supplier.example',
      customer_phone: '+8801700000000',
      total_purchase_cost: 98765.43,
      landed_cost_per_unit: 123.45,
      ap_bill_amount: 55000,
    });

    const wrapper = mount(PublicShipmentTrackingPage, {
      global: {
        plugins: [Quasar],
        stubs: { QPage: qPageStub },
      },
    });
    await flushPromises();

    expect(getShipmentPublicStatusMock).toHaveBeenCalledWith('tok-valid-123');
    const text = wrapper.text();
    expect(text).toContain('Autumn Container #42');
    expect(text).toContain('Sea Freight');
    expect(text).toContain('In Transit');
    expect(text).toContain('Departed Origin');
    expect(text).toContain('Customs Clearance');
    expect(text).toContain('Current stage');
    expect(text).toContain('Arrived Warehouse');
    expect(text).toContain('read-only public tracking page');

    // Step state classes: step 1 done, step 2 active, step 3 pending
    const steps = wrapper.findAll('.timeline-step');
    expect(steps).toHaveLength(3);
    expect(steps[0]!.classes()).toContain('step-done');
    expect(steps[1]!.classes()).toContain('step-active');
    expect(steps[2]!.classes()).toContain('step-pending');

    // Verify no PII or cost leakage
    expect(text).not.toContain('Secret Supplier Ltd');
    expect(text).not.toContain('secret@supplier.example');
    expect(text).not.toContain('+8801700000000');
    expect(text).not.toContain('98765');
    expect(text).not.toContain('123.45');
    expect(text).not.toContain('55000');
  });

  it('shows link not found when token is missing without calling RPC', async () => {
    routeState.params = {};
    const wrapper = mount(PublicShipmentTrackingPage, {
      global: {
        plugins: [Quasar],
        stubs: { QPage: qPageStub },
      },
    });
    await flushPromises();

    expect(getShipmentPublicStatusMock).not.toHaveBeenCalled();
    expect(wrapper.text()).toContain('Link not found');
  });

  it('shows link not found when a revoked token returns no shipment', async () => {
    getShipmentPublicStatusMock.mockResolvedValueOnce(null);
    const wrapper = mount(PublicShipmentTrackingPage, {
      global: {
        plugins: [Quasar],
        stubs: { QPage: qPageStub },
      },
    });
    await flushPromises();

    expect(getShipmentPublicStatusMock).toHaveBeenCalledWith('tok-valid-123');
    const text = wrapper.text();
    expect(text).toContain('Link not found');
    expect(text).not.toContain('Secret Supplier');
    expect(text).not.toContain('landed');
    expect(text).not.toContain('@');
  });

  it('shows link not found when RPC throws or returns null without leaking error details', async () => {
    getShipmentPublicStatusMock.mockRejectedValueOnce(new Error('permission denied for table shipments'));
    const wrapper = mount(PublicShipmentTrackingPage, {
      global: {
        plugins: [Quasar],
        stubs: { QPage: qPageStub },
      },
    });
    await flushPromises();

    expect(wrapper.text()).toContain('Link not found');
    expect(wrapper.text()).not.toContain('permission denied');
  });

  it('renders empty stages fallback when progress_tags is empty', async () => {
    getShipmentPublicStatusMock.mockResolvedValueOnce({
      id: 7,
      name: 'Air Parcel #7',
      status: 'draft',
      updated_at: '2026-12-01T10:30:00Z',
      progress_flow: null,
      progress_tag: null,
      progress_tags: [],
    });

    const wrapper = mount(PublicShipmentTrackingPage, {
      global: {
        plugins: [Quasar],
        stubs: { QPage: qPageStub },
      },
    });
    await flushPromises();

    expect(wrapper.text()).toContain('Draft');
    expect(wrapper.text()).toContain('Progress stages not configured yet.');
  });

  // BUG-HUNT: progress_tags are rendered in raw API order without sorting by sort_order,
  // so unsorted tags visually disagree with isStepDone() which compares sort_order < activeOrder.
  it('renders milestones ordered by sort_order even if API returns them unsorted', async () => {
    getShipmentPublicStatusMock.mockResolvedValueOnce({
      id: 9,
      name: 'Unsorted Shipment',
      status: 'in_transit',
      updated_at: '2026-12-01T10:30:00Z',
      progress_flow: null,
      progress_tag: { id: 2, name: 'Middle Stage', color: '#2563eb', sort_order: 2 },
      progress_tags: [
        { id: 3, name: 'Final Stage', color: '#10b981', sort_order: 3 },
        { id: 1, name: 'First Stage', color: '#10b981', sort_order: 1 },
        { id: 2, name: 'Middle Stage', color: '#2563eb', sort_order: 2 },
      ],
    });

    const wrapper = mount(PublicShipmentTrackingPage, {
      global: {
        plugins: [Quasar],
        stubs: { QPage: qPageStub },
      },
    });
    await flushPromises();

    const labels = wrapper.findAll('.timeline-label > div:first-child').map((el) => el.text());
    expect(labels).toEqual(['First Stage', 'Middle Stage', 'Final Stage']);
  });
});
