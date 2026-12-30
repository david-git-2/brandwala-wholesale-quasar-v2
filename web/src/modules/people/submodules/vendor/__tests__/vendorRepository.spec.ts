import { beforeEach, describe, expect, it, vi } from 'vitest';

const { fromMock, rpcMock } = vi.hoisted(() => ({
  fromMock: vi.fn(),
  rpcMock: vi.fn(),
}));

vi.mock('src/boot/supabase', () => ({
  supabase: { from: fromMock, rpc: rpcMock },
}));

import { vendorRepository } from '../repositories/vendorRepository';

const deleteChain = (error: { code: string; message: string } | null) => {
  const chain: Record<string, unknown> = {};
  chain.delete = vi.fn(() => chain);
  chain.eq = vi.fn(() => chain);
  chain.is = vi.fn(() => chain);
  chain.then = (resolve: (value: { error: typeof error }) => void) => resolve({ error });
  return chain;
};

const vendorRow = (id: number, code: string, tenantId: number) => ({
  id,
  name: code,
  code,
  market_code: 'GB',
  tenant_id: tenantId,
  is_default: false,
  email: null,
  phone: null,
  address: null,
  website: null,
});

describe('vendorRepository.listVendors cache', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('reloads a tenant after a vendor is created instead of serving the old list', async () => {
    rpcMock
      .mockResolvedValueOnce({ data: [vendorRow(1, 'OLD', 3)], error: null })
      .mockResolvedValueOnce({
        data: { vendor: vendorRow(2, 'NEW', 3) },
        error: null,
      })
      .mockResolvedValueOnce({
        data: [vendorRow(1, 'OLD', 3), vendorRow(2, 'NEW', 3)],
        error: null,
      });

    await expect(vendorRepository.listVendors(3)).resolves.toEqual([vendorRow(1, 'OLD', 3)]);
    await vendorRepository.createVendor({
      name: 'New',
      code: 'NEW',
      market_code: 'GB',
      tenant_id: 3,
    });
    await expect(vendorRepository.listVendors(3)).resolves.toEqual([
      vendorRow(1, 'OLD', 3),
      vendorRow(2, 'NEW', 3),
    ]);
    expect(rpcMock).toHaveBeenCalledTimes(3);
  });

  it('keeps another tenant list when this tenant is refreshed', async () => {
    rpcMock
      .mockResolvedValueOnce({ data: [vendorRow(1, 'A', 1)], error: null })
      .mockResolvedValueOnce({ data: [vendorRow(2, 'B', 2)], error: null });

    await vendorRepository.listVendors(1);
    await vendorRepository.listVendors(2);
    rpcMock.mockClear();

    await expect(vendorRepository.listVendors(1)).resolves.toEqual([vendorRow(1, 'A', 1)]);
    expect(rpcMock).not.toHaveBeenCalled();
  });
});

describe('vendorRepository.deleteVendor', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('turns a shipment foreign-key error into a plain message', async () => {
    fromMock.mockReturnValue(
      deleteChain({
        code: '23503',
        message: 'update or delete on table vendors violates foreign key constraint global_shipments_vendor_id_fkey',
      }),
    );

    await expect(vendorRepository.deleteVendor({ id: 4, tenant_id: 1 })).rejects.toThrow(
      'This vendor still has shipments. Reassign those shipments before deleting the vendor.',
    );
  });
});

describe('vendorRepository.isVendorCodeAvailable', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('uses the vendor list so a hidden row still blocks the code', async () => {
    rpcMock.mockResolvedValue({
      data: [{ id: 9, code: 'acme' }],
      error: null,
    });

    await expect(vendorRepository.isVendorCodeAvailable(' acme ', 1)).resolves.toBe(false);
    expect(rpcMock).toHaveBeenCalledWith('list_vendors_for_tenant', { p_tenant_id: 1 });
  });

  it('creates a vendor wallet on the company books', async () => {
    rpcMock.mockResolvedValue({
      data: {
        vendor: { id: 7, name: 'Acme', code: 'ACME', tenant_id: 3 },
        wallet: { entity_type: 'vendor' },
      },
      error: null,
    });

    await expect(
      vendorRepository.createVendor({
        name: ' Acme ',
        code: 'acme',
        market_code: 'gb',
        tenant_id: 3,
      }),
    ).resolves.toMatchObject({ id: 7, code: 'ACME' });

    expect(rpcMock).toHaveBeenCalledWith(
      'create_vendor_with_wallet',
      expect.objectContaining({
        p_tenant_id: 3,
        p_code: 'ACME',
        p_market_code: 'GB',
        p_currency_code: 'BDT',
      }),
    );
  });

  it('normalizes legacy UK market_code to ISO 3166-1 alpha-2 GB on vendor creation', async () => {
    rpcMock.mockResolvedValue({
      data: {
        vendor: { id: 8, name: 'London Supply', code: 'LON', market_code: 'GB', tenant_id: 3 },
        wallet: { entity_type: 'vendor' },
      },
      error: null,
    });

    await vendorRepository.createVendor({
      name: 'London Supply',
      code: 'lon',
      market_code: 'uk',
      tenant_id: 3,
    });

    expect(rpcMock).toHaveBeenCalledWith(
      'create_vendor_with_wallet',
      expect.objectContaining({
        p_market_code: 'GB',
      }),
    );
  });

  it('normalizes vendor phone to ITU-T E.164 using market_code country calling code', async () => {
    rpcMock.mockResolvedValue({
      data: {
        vendor: {
          id: 9,
          name: 'London Supply',
          code: 'LON2',
          market_code: 'GB',
          phone: '+447904246157',
          tenant_id: 3,
        },
        wallet: { entity_type: 'vendor' },
      },
      error: null,
    });

    await vendorRepository.createVendor({
      name: 'London Supply',
      code: 'lon2',
      market_code: 'uk',
      phone: '07904 246157',
      tenant_id: 3,
    });

    expect(rpcMock).toHaveBeenCalledWith(
      'create_vendor_with_wallet',
      expect.objectContaining({
        p_market_code: 'GB',
        p_phone: '+447904246157',
      }),
    );
  });

  it('explains a reserved vendor code', async () => {
    rpcMock.mockResolvedValue({
      data: null,
      error: { message: 'code DEFAULT is reserved for the system default vendor' },
    });

    await expect(
      vendorRepository.createVendor({
        name: 'Default',
        code: 'DEFAULT',
        market_code: 'GB',
        tenant_id: 3,
      }),
    ).rejects.toThrow('The code DEFAULT is reserved for the system default vendor.');
  });
});
