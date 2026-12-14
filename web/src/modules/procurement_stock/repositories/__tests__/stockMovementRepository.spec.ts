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

import { stockMovementRepository } from '../stockMovementRepository';

describe('stockMovementRepository.getMovementDetail', () => {
  beforeEach(() => {
    rpcMock.mockReset();
    fromMock.mockReset();
  });

  it('loads a movement only through the tenant-scoped RPC', async () => {
    rpcMock.mockResolvedValueOnce({
      data: {
        movement: { id: 4, tenant_id: 9, movement_no: 'MV-4' },
        lines: [{ id: 1, movement_id: 4, stock_id: 3, quantity: 2 }],
      },
      error: null,
    });

    const detail = await stockMovementRepository.getMovementDetail(9, 4);

    expect(rpcMock).toHaveBeenCalledWith('get_stock_movement_for_tenant', {
      p_tenant_id: 9,
      p_movement_id: 4,
    });
    expect(fromMock).not.toHaveBeenCalled();
    expect(detail.movement.id).toBe(4);
    expect(detail.lines).toHaveLength(1);
  });

  it('does not return lines when the RPC rejects another company', async () => {
    rpcMock.mockResolvedValueOnce({
      data: null,
      error: { message: 'movement not found' },
    });

    await expect(stockMovementRepository.getMovementDetail(9, 99)).rejects.toEqual({
      message: 'movement not found',
    });
    expect(fromMock).not.toHaveBeenCalled();
  });
});
