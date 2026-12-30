import { beforeEach, describe, expect, it, vi } from 'vitest';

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

import { productRepository } from '../repositories/productRepository';
import { productService } from '../services/productService';

const makeQueryChain = (result: { data?: unknown; error?: unknown }) => {
  const chain: Record<string, any> = {
    insert: vi.fn(() => chain),
    update: vi.fn(() => chain),
    delete: vi.fn(() => chain),
    select: vi.fn(() => chain),
    eq: vi.fn(() => chain),
    single: vi.fn().mockResolvedValue(result),
    maybeSingle: vi.fn().mockResolvedValue(result),
  };
  return chain;
};

describe('productRepository & productService', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('normalizes whitespace strings to null, uppercases codes, and preserves zero numeric values on create', async () => {
    const chain = makeQueryChain({
      data: { id: 42, name: 'Test Soap', product_code: null, list_price_amount: 0 },
      error: null,
    });
    fromMock.mockReturnValue(chain);

    const res = await productService.createProduct({
      tenant_id: 10,
      name: '  Test Soap  ',
      product_code: '   ',
      barcode: ' 12345 ',
      vendor_code: ' vnd ',
      market_code: ' bd ',
      country_of_origin: ' United Kingdom ',
      list_price_amount: 0,
      available_units: 0,
    });

    expect(res.success).toBe(true);
    expect(chain.insert).toHaveBeenCalledWith([
      expect.objectContaining({
        tenant_id: 10,
        name: 'Test Soap',
        product_code: null,
        barcode: '12345',
        vendor_code: 'VND',
        vendor_id: 42,
        market_code: 'BD',
        country_of_origin: 'GB',
        list_price_amount: 0,
        available_units: 0,
      }),
    ]);
  });

  it('normalizes legacy UK market_code and supplier country_of_origin names to ISO 3166-1 alpha-2 on update', async () => {
    const chain = makeQueryChain({
      data: { id: 42, market_code: 'GB', country_of_origin: 'KR' },
      error: null,
    });
    fromMock.mockReturnValue(chain);

    const res = await productService.updateProduct({
      id: 42,
      market_code: 'uk',
      country_of_origin: 'South Korea',
    });

    expect(res.success).toBe(true);
    expect(chain.update).toHaveBeenCalledWith({
      market_code: 'GB',
      country_of_origin: 'KR',
    });
  });

  it('updateProduct only includes provided fields and normalizes empty strings to null', async () => {
    const chain = makeQueryChain({
      data: { id: 42, name: 'Updated Soap', product_code: null },
      error: null,
    });
    fromMock.mockReturnValue(chain);

    const res = await productService.updateProduct({
      id: 42,
      name: '  Updated Soap  ',
      product_code: '   ',
      vendor_code: ' vnd2 ',
    });

    expect(res.success).toBe(true);
    expect(chain.update).toHaveBeenCalledWith({
      name: 'Updated Soap',
      product_code: null,
      vendor_code: 'VND2',
    });
    expect(chain.eq).toHaveBeenCalledWith('id', 42);
  });

  it('productService wraps repository errors into { success: false, error }', async () => {
    const chain = makeQueryChain({
      data: null,
      error: new Error('duplicate key value violates unique constraint'),
    });
    fromMock.mockReturnValue(chain);

    const res = await productService.createProduct({
      tenant_id: 10,
      name: 'Dup Product',
      product_code: 'DUP-1',
    });

    expect(res.success).toBe(false);
    expect(res.error).toContain('duplicate key');
  });

  it('getProductById calls get_product_for_tenant RPC when tenantId is provided', async () => {
    rpcMock.mockResolvedValueOnce({
      data: { id: 7, name: 'Item 7' },
      error: null,
    });

    const row = await productRepository.getProductById(7, 10);
    expect(row.id).toBe(7);
    expect(rpcMock).toHaveBeenCalledWith('get_product_for_tenant', {
      p_id: 7,
      p_tenant_id: 10,
    });
    expect(fromMock).not.toHaveBeenCalled();
  });

  it('getProductById refuses to load a product by id alone', async () => {
    await expect(productRepository.getProductById(7, undefined as unknown as number)).rejects.toThrow(
      'A company is required to load a product.',
    );
    expect(fromMock).not.toHaveBeenCalled();
    expect(rpcMock).not.toHaveBeenCalled();
  });
});
