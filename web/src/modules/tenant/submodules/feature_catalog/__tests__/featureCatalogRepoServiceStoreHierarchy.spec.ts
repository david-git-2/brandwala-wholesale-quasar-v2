import { createPinia, setActivePinia } from 'pinia';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const { fromMock, handleApiFailureMock, showSuccessNotificationMock } = vi.hoisted(() => ({
  fromMock: vi.fn(),
  handleApiFailureMock: vi.fn(),
  showSuccessNotificationMock: vi.fn(),
}));

vi.mock('src/boot/supabase', () => ({
  supabase: {
    from: fromMock,
  },
}));

vi.mock('src/utils/appFeedback', () => ({
  handleApiFailure: handleApiFailureMock,
  showSuccessNotification: showSuccessNotificationMock,
}));

import { moduleRepository } from '../repositories/moduleRepository';
import { moduleService } from '../services/moduleService';
import { useModuleStore } from '../stores/moduleStore';
import {
  buildModuleTree,
  buildNavLinksFromModuleHierarchy,
  getAssignableModules,
  getRegistryParentKey,
  getSubmodulesForParent,
  isSubmodule,
} from '../utils/moduleHierarchy';
import type { ModuleDefinition } from 'src/modules/workspace/submodules/navigation/moduleRegistry';

function createChain(result: { data?: unknown; error?: unknown }) {
  const chain: Record<string, any> = {};
  const resolve = () => Promise.resolve(result);
  for (const method of ['select', 'eq', 'order', 'insert', 'update', 'delete']) {
    chain[method] = vi.fn(() => chain);
  }
  chain.then = (onFulfilled: any, onRejected: any) => resolve().then(onFulfilled, onRejected);
  return chain;
}

describe('moduleRepository & moduleService', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('normalizes key, name, description, and parent_module_key on createModule', async () => {
    const chain = createChain({
      data: [{ id: 10, key: 'custom_mod', name: 'Custom', description: 'Desc', is_active: true, parent_module_key: 'people' }],
      error: null,
    });
    fromMock.mockReturnValue(chain);

    const created = await moduleRepository.createModule({
      key: '  CUSTOM_MOD ',
      name: '  Custom ',
      description: '  Desc ',
      is_active: true,
      parent_module_key: '  PEOPLE ',
    });
    expect(created.key).toBe('custom_mod');
    expect(chain.insert).toHaveBeenCalledWith([
      {
        key: 'custom_mod',
        name: 'Custom',
        description: 'Desc',
        is_active: true,
        parent_module_key: 'people',
      },
    ]);
  });

  it('throws when create/update/delete returns empty array', async () => {
    fromMock.mockReturnValue(createChain({ data: [], error: null }));
    await expect(
      moduleRepository.createModule({ key: 'a', name: 'A', description: '', is_active: true }),
    ).rejects.toThrow('Module was not created.');
    await expect(
      moduleRepository.updateModule({ id: 1, key: 'a', name: 'A', description: '', is_active: true }),
    ).rejects.toThrow('Module was not updated.');
    await expect(moduleRepository.deleteModule({ id: 1 })).rejects.toThrow(
      'Module was not deleted.',
    );
  });

  it('moduleService wraps repository errors into ModuleServiceResult', async () => {
    fromMock.mockReturnValue(createChain({ data: null, error: new Error('rls denied') }));
    expect(await moduleService.listModules()).toEqual({ success: false, error: 'rls denied' });
    expect(
      await moduleService.deleteModule({ id: 99 }),
    ).toEqual({ success: false, error: 'rls denied' });
  });
});

describe('useModuleStore', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
  });

  it('fetches, creates, updates, deletes modules and exposes hierarchy getters', async () => {
    const store = useModuleStore();

    fromMock.mockReturnValueOnce(
      createChain({
        data: [
          { id: 1, key: 'people', name: 'People', description: '', is_active: true, parent_module_key: null },
          { id: 2, key: 'customer', name: 'Customer', description: '', is_active: true, parent_module_key: 'people' },
        ],
        error: null,
      }),
    );

    await store.fetchModules();
    expect(store.assignableModules.map((m) => m.key)).toEqual(['people']);
    expect(store.submodulesOf('people').map((m) => m.key)).toEqual(['customer']);
    expect(store.moduleTree.parents).toHaveLength(1);

    fromMock.mockReturnValueOnce(
      createChain({
        data: [{ id: 3, key: 'vendor', name: 'Vendor', description: '', is_active: true, parent_module_key: 'people' }],
        error: null,
      }),
    );
    await store.createModule({
      key: 'vendor',
      name: 'Vendor',
      description: '',
      is_active: true,
      parent_module_key: 'people',
    });
    expect(store.submodulesOf('people').map((m) => m.key)).toEqual(['customer', 'vendor']);

    fromMock.mockReturnValueOnce(
      createChain({
        data: [{ id: 3, key: 'vendor', name: 'Vendors Updated', description: '', is_active: true, parent_module_key: 'people' }],
        error: null,
      }),
    );
    await store.updateModule({
      id: 3,
      key: 'vendor',
      name: 'Vendors Updated',
      description: '',
      is_active: true,
      parent_module_key: 'people',
    });
    expect(store.items.find((m) => m.id === 3)?.name).toBe('Vendors Updated');

    fromMock.mockReturnValueOnce(
      createChain({
        data: [{ id: 3, key: 'vendor', name: 'Vendors Updated', description: '', is_active: true, parent_module_key: 'people' }],
        error: null,
      }),
    );
    await store.deleteModule({ id: 3 });
    expect(store.items.map((m) => m.id)).toEqual([1, 2]);
    expect(showSuccessNotificationMock).toHaveBeenCalledWith('Module deleted successfully.');
  });

  it('sets error and calls handleApiFailure when fetch fails', async () => {
    const store = useModuleStore();
    fromMock.mockReturnValue(createChain({ data: null, error: new Error('timeout') }));

    const res = await store.fetchModules();
    expect(res.success).toBe(false);
    expect(store.error).toBe('timeout');
    expect(handleApiFailureMock).toHaveBeenCalled();
  });
});

describe('moduleHierarchy utils', () => {
  const sampleModules = [
    { key: 'people', name: 'People', parent_module_key: null },
    { key: 'customer', name: 'Customers', parent_module_key: 'people' },
    { key: 'vendor', name: 'Vendors', parent_module_key: 'people' },
    { key: 'cashbook', name: 'Cashbook', parent_module_key: null },
  ];

  it('identifies submodules and builds parent/children tree', () => {
    expect(isSubmodule({ parent_module_key: null })).toBe(false);
    expect(isSubmodule({ parent_module_key: 'people' })).toBe(true);

    const tree = buildModuleTree(sampleModules);
    expect(tree.parents.map((p) => p.key)).toEqual(['people', 'cashbook']);
    expect(tree.childrenByParent.get('people')?.map((c) => c.key)).toEqual(['customer', 'vendor']);
    expect(getAssignableModules(sampleModules).map((m) => m.key)).toEqual(['people', 'cashbook']);
    expect(getSubmodulesForParent(sampleModules, 'people').map((m) => m.key)).toEqual([
      'customer',
      'vendor',
    ]);
  });

  it('groups and sorts accessible nav links by parent hierarchy and weights', () => {
    const registry = [
      { key: 'people', name: 'People', description: 'People hub', navIcon: 'people' },
      { key: 'vendor', name: 'Vendors', description: 'Vendors', parentModuleKey: 'people' },
      { key: 'customer', name: 'Customers', description: 'Customers', parentModuleKey: 'people' },
      { key: 'cashbook', name: 'Cashbook', description: 'Cashbook' },
    ] as unknown as ModuleDefinition[];

    expect(getRegistryParentKey('vendor', registry)).toBe('people');
    expect(getRegistryParentKey('cashbook', registry)).toBeUndefined();

    const { hierarchyLinks, remainingRoutes } = buildNavLinksFromModuleHierarchy(
      [
        { moduleKey: 'vendor' as any, title: 'Vendors', caption: 'V', icon: 'v', to: '/vendors' },
        { moduleKey: 'customer' as any, title: 'Customers', caption: 'C', icon: 'c', to: '/customers' },
        { moduleKey: 'cashbook' as any, title: 'Cashbook', caption: 'B', icon: 'b', to: '/cashbook' },
      ],
      registry,
    );

    expect(hierarchyLinks).toHaveLength(1);
    expect(hierarchyLinks[0]?.title).toBe('People');
    // customer has weight 10, vendor has weight 30 -> customer must come first
    expect(hierarchyLinks[0]?.children?.map((c) => c.title)).toEqual(['Customers', 'Vendors']);
    expect(remainingRoutes.map((r) => r.moduleKey)).toEqual(['cashbook']);
  });
});
