import { beforeEach, describe, expect, it, vi } from 'vitest';

const { mockRpc } = vi.hoisted(() => ({
  mockRpc: vi.fn(),
}));

vi.mock('src/boot/supabase', () => ({
  supabase: {
    rpc: mockRpc,
  },
}));

import { customerDashboardRepository } from '../customerDashboardRepository';

describe('customerDashboardRepository', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('calls get_customer_dashboard_summary RPC with tenant and shopType and maps full payload', async () => {
    mockRpc.mockResolvedValue({
      data: {
        tenant_id: 42,
        customer_group_id: 7,
        shops: [{ id: 1, name: 'Main Catalog', slug: 'main-catalog' }],
        categories: [{ id: 10, name: 'Shirts', slug: 'shirts', icon: 'ph-t-shirt' }],
        catalog_glance: {
          total_products: '125',
          total_brands: '8',
        },
        order_glance: {
          buckets: { needs_you: 2, in_progress: 3, done: 5, total: 10 },
          segments: {
            needs_you: 2,
            in_progress: 3,
            delivered: 2,
            paid: 3,
            payment_needed: 1,
            total: 10,
          },
        },
        recent_orders: [
          {
            id: 100,
            shop_id: 1,
            shop_name: 'Main Catalog',
            shop_slug: 'main-catalog',
            order_no: 'ORD-100',
            status: 'priced',
            currency_symbol: '৳',
            created_at: '2026-01-01T00:00:00Z',
          },
        ],
        active_carts: [
          {
            cart_id: '55',
            shop_id: '1',
            shop_name: 'Main Catalog',
            item_count: '4',
            cart_total: '1250.5',
          },
          {
            cart_id: '56',
            shop_id: '2',
            shop_name: 'Stock Shop',
            item_count: '0',
            cart_total: null,
          },
        ],
      },
      error: null,
    });

    const result = await customerDashboardRepository.getCustomerDashboardSummary(42, 'catalog');

    expect(mockRpc).toHaveBeenCalledWith('get_customer_dashboard_summary', {
      p_tenant_id: 42,
      p_shop_type: 'catalog',
    });
    expect(result.tenant_id).toBe(42);
    expect(result.customer_group_id).toBe(7);
    expect(result.shops).toHaveLength(1);
    expect(result.categories).toHaveLength(1);
    expect(result.catalog_glance).toEqual({
      total_products: 125,
      total_brands: 8,
    });
    expect(result.order_glance.buckets).toEqual({
      needs_you: 2,
      in_progress: 3,
      done: 5,
      total: 10,
    });
    expect(result.order_glance.segments.payment_needed).toBe(1);
    expect(result.recent_orders).toHaveLength(1);
    expect(result.active_carts).toEqual([
      {
        cart_id: 55,
        shop_id: 1,
        shop_name: 'Main Catalog',
        item_count: 4,
        cart_total: 1250.5,
      },
      {
        cart_id: 56,
        shop_id: 2,
        shop_name: 'Stock Shop',
        item_count: 0,
        cart_total: null,
      },
    ]);
  });

  it('returns safe default summary when RPC returns null or empty object', async () => {
    mockRpc.mockResolvedValue({ data: null, error: null });

    const result = await customerDashboardRepository.getCustomerDashboardSummary(99, 'stock');

    expect(result).toEqual({
      tenant_id: 99,
      customer_group_id: null,
      shops: [],
      categories: [],
      catalog_glance: {
        total_products: 0,
        total_brands: 0,
      },
      order_glance: {
        buckets: { needs_you: 0, in_progress: 0, done: 0, total: 0 },
        segments: {
          needs_you: 0,
          in_progress: 0,
          delivered: 0,
          paid: 0,
          payment_needed: 0,
          total: 0,
        },
      },
      recent_orders: [],
      active_carts: [],
    });
  });

  it('merges partial order_glance buckets and segments with zero defaults', async () => {
    mockRpc.mockResolvedValue({
      data: {
        tenant_id: null,
        order_glance: {
          buckets: { needs_you: 3 },
          segments: { delivered: 4 },
        },
        active_carts: [
          {
            cart_id: 1,
            shop_id: 2,
            item_count: 1,
            cart_total: '0',
          },
        ],
      },
      error: null,
    });

    const result = await customerDashboardRepository.getCustomerDashboardSummary(12, 'dropship');

    expect(result.tenant_id).toBe(12);
    expect(result.order_glance.buckets).toEqual({
      needs_you: 3,
      in_progress: 0,
      done: 0,
      total: 0,
    });
    expect(result.order_glance.segments).toEqual({
      needs_you: 0,
      in_progress: 0,
      delivered: 4,
      paid: 0,
      payment_needed: 0,
      total: 0,
    });
    expect(result.active_carts[0]?.cart_total).toBe(0);
  });

  it('throws the RPC error when Supabase returns an error', async () => {
    const rpcError = { message: 'permission denied', code: '42501' };
    mockRpc.mockResolvedValue({ data: null, error: rpcError });

    await expect(
      customerDashboardRepository.getCustomerDashboardSummary(42, 'catalog'),
    ).rejects.toEqual(rpcError);
  });
});
