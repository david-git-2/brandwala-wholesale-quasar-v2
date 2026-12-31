import { createPinia, setActivePinia } from 'pinia';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const { rpcMock } = vi.hoisted(() => ({
  rpcMock: vi.fn(),
}));

vi.mock('src/boot/supabase', () => ({
  supabase: {
    rpc: rpcMock,
  },
}));

import { tagRepository } from '../repositories/tagRepository';
import { useTagStore } from '../stores/tagStore';

describe('tagRepository', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('calls list_tag_categories and returns empty array when data is null', async () => {
    rpcMock.mockResolvedValueOnce({ data: null, error: null });
    expect(await tagRepository.listTagCategories('procurement')).toEqual([]);
    expect(rpcMock).toHaveBeenCalledWith('list_tag_categories', { p_module_key: 'procurement' });
  });

  it('calls list_tags_for_category and throws on RPC error', async () => {
    rpcMock.mockResolvedValueOnce({
      data: [{ id: 1, slug: 'fragile', name: 'Fragile' }],
      error: null,
    });
    const tags = await tagRepository.listTagsForCategory({ moduleKey: 'stock', code: 'handling' });
    expect(tags).toHaveLength(1);
    expect(rpcMock).toHaveBeenCalledWith('list_tags_for_category', {
      p_category_id: undefined,
      p_module_key: 'stock',
      p_code: 'handling',
    });

    rpcMock.mockResolvedValueOnce({ data: null, error: new Error('rpc failed') });
    await expect(tagRepository.listTagsForCategory({ categoryId: 9 })).rejects.toThrow(
      'rpc failed',
    );
  });

  it('calls get_tag_by_slug and returns null when not found', async () => {
    rpcMock.mockResolvedValueOnce({ data: null, error: null });
    expect(await tagRepository.getTagBySlug({ categoryId: 3, slug: 'missing' })).toBeNull();
    expect(rpcMock).toHaveBeenCalledWith('get_tag_by_slug', {
      p_category_id: 3,
      p_module_key: undefined,
      p_code: undefined,
      p_slug: 'missing',
    });
  });
});

describe('useTagStore', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
  });

  it('caches tags per category, deduplicates in-flight requests, and supports clearCategory + forceRefresh', async () => {
    const store = useTagStore();
    let resolvePending!: (value: any) => void;
    const pendingPromise = new Promise((resolve) => {
      resolvePending = resolve;
    });

    rpcMock.mockReturnValueOnce(pendingPromise);

    const p1 = store.ensureTagsForCategory({ categoryId: 5 });
    const p2 = store.ensureTagsForCategory({ categoryId: 5 });
    expect(store.loadingKeys['id:5']).toBe(true);

    resolvePending({ data: [{ id: 10, slug: 'vip', name: 'VIP' }], error: null });
    const [r1, r2] = await Promise.all([p1, p2]);
    expect(r1).toHaveLength(1);
    expect(r2).toHaveLength(1);
    expect(rpcMock).toHaveBeenCalledTimes(1);
    expect(store.loadingKeys['id:5']).toBe(false);

    // Cached hit does not re-fetch
    const r3 = await store.ensureTagsForCategory({ categoryId: 5 });
    expect(r3).toHaveLength(1);
    expect(rpcMock).toHaveBeenCalledTimes(1);

    // Force refresh re-fetches
    rpcMock.mockResolvedValueOnce({ data: [{ id: 10, slug: 'vip', name: 'VIP' }, { id: 11, slug: 'new', name: 'New' }], error: null });
    const r4 = await store.ensureTagsForCategory({ categoryId: 5 }, true);
    expect(r4).toHaveLength(2);
    expect(rpcMock).toHaveBeenCalledTimes(2);

    // clearCategory invalidates cache
    store.clearCategory({ categoryId: 5 });
    expect(store.loadedKeys['id:5']).toBeUndefined();
    expect(store.tagsByKey['id:5']).toBeUndefined();
  });

  it('caches empty category results without re-fetching until forceRefresh', async () => {
    const store = useTagStore();
    rpcMock.mockResolvedValueOnce({ data: [], error: null });

    expect(await store.ensureTagsForCategory({ moduleKey: 'mod', code: 'empty' })).toEqual([]);
    expect(await store.ensureTagsForCategory({ moduleKey: 'mod', code: 'empty' })).toEqual([]);
    expect(rpcMock).toHaveBeenCalledTimes(1);
  });
});
