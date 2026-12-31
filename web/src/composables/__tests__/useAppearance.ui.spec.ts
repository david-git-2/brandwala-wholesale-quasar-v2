import { beforeEach, describe, expect, it, vi } from 'vitest';

const mocks = vi.hoisted(() => ({
  darkSet: vi.fn(),
  syncFavicon: vi.fn(),
  patchPreferencePath: vi.fn(),
  savePreference: vi.fn().mockResolvedValue(undefined),
}));

vi.mock('quasar', () => ({
  Dark: { set: mocks.darkSet },
}));

vi.mock('src/composables/useDynamicFavicon', () => ({
  syncFaviconWithAppearance: mocks.syncFavicon,
}));

vi.mock('src/modules/tenant/submodules/membership/stores/membershipPreferenceStore', () => ({
  useMembershipPreferenceStore: () => ({
    patchPreferencePath: mocks.patchPreferencePath,
    savePreference: mocks.savePreference,
  }),
}));

import {
  applyDarkMode,
  applyDensity,
  applyNavPinned,
  reconcilePreferences,
  setDarkMode,
  setDensity,
  setNavPinned,
  useAppearance,
} from '../useAppearance';

function createMemoryStorage(): Storage {
  const store = new Map<string, string>();
  return {
    get length() {
      return store.size;
    },
    clear: () => store.clear(),
    getItem: (key: string) => store.get(key) ?? null,
    key: (index: number) => Array.from(store.keys())[index] ?? null,
    removeItem: (key: string) => {
      store.delete(key);
    },
    setItem: (key: string, value: string) => {
      store.set(key, String(value));
    },
  };
}

describe('useAppearance', () => {
  beforeEach(() => {
    Object.defineProperty(window, 'localStorage', {
      configurable: true,
      writable: true,
      value: createMemoryStorage(),
    });
    document.body.className = '';
    applyDarkMode(false);
    applyDensity('comfortable');
    applyNavPinned(true);
    vi.clearAllMocks();
  });

  it('applyDarkMode updates ref, Quasar Dark, localStorage, and syncs favicon', () => {
    const { darkMode } = useAppearance();

    applyDarkMode(true);
    expect(darkMode.value).toBe(true);
    expect(mocks.darkSet).toHaveBeenCalledWith(true);
    expect(window.localStorage.getItem('brandwala.appearance.darkMode')).toBe('true');
    expect(mocks.syncFavicon).toHaveBeenCalledTimes(1);

    applyDarkMode(false);
    expect(darkMode.value).toBe(false);
    expect(window.localStorage.getItem('brandwala.appearance.darkMode')).toBe('false');
  });

  it('applyDensity toggles compact body classes and persists density', () => {
    const { density } = useAppearance();

    applyDensity('compact');
    expect(density.value).toBe('compact');
    expect(document.body.classList.contains('body--compact')).toBe(true);
    expect(document.body.classList.contains('tf-density-compact')).toBe(true);
    expect(window.localStorage.getItem('brandwala.appearance.density')).toBe('compact');

    applyDensity('comfortable');
    expect(density.value).toBe('comfortable');
    expect(document.body.classList.contains('body--compact')).toBe(false);
    expect(document.body.classList.contains('tf-density-compact')).toBe(false);
    expect(window.localStorage.getItem('brandwala.appearance.density')).toBe('comfortable');
  });

  it('applyNavPinned updates ref and persists to localStorage', () => {
    const { navPinned } = useAppearance();

    applyNavPinned(false);
    expect(navPinned.value).toBe(false);
    expect(window.localStorage.getItem('brandwala.appearance.navPinned')).toBe('false');
  });

  it('setDarkMode / setDensity / setNavPinned skip backend save when membershipId is missing', async () => {
    await setDarkMode(true);
    await setDensity('compact', null);
    await setNavPinned(false, 0);

    expect(mocks.patchPreferencePath).not.toHaveBeenCalled();
    expect(mocks.savePreference).not.toHaveBeenCalled();
  });

  it('setDarkMode / setDensity / setNavPinned patch and save when membershipId is provided', async () => {
    await setDarkMode(true, 42);
    expect(mocks.patchPreferencePath).toHaveBeenCalledWith(
      42,
      ['ui', 'appearance', 'darkMode'],
      true,
    );
    expect(mocks.savePreference).toHaveBeenCalledWith(42);

    vi.clearAllMocks();
    await setDensity('compact', 42);
    expect(mocks.patchPreferencePath).toHaveBeenCalledWith(
      42,
      ['ui', 'appearance', 'density'],
      'compact',
    );
    expect(mocks.savePreference).toHaveBeenCalledWith(42);

    vi.clearAllMocks();
    await setNavPinned(false, 42);
    expect(mocks.patchPreferencePath).toHaveBeenCalledWith(
      42,
      ['ui', 'appearance', 'navPinned'],
      false,
    );
    expect(mocks.savePreference).toHaveBeenCalledWith(42);
  });

  it('reconcilePreferences applies backend values without saving when all fields are defined', async () => {
    const { darkMode, density, navPinned } = useAppearance();

    await reconcilePreferences(7, {
      ui: {
        appearance: {
          darkMode: true,
          density: 'compact',
          navPinned: false,
        },
      },
    });

    expect(darkMode.value).toBe(true);
    expect(density.value).toBe('compact');
    expect(navPinned.value).toBe(false);
    expect(mocks.patchPreferencePath).not.toHaveBeenCalled();
    expect(mocks.savePreference).not.toHaveBeenCalled();
  });

  it('reconcilePreferences does not re-apply when backend matches current local state', async () => {
    await reconcilePreferences(7, {
      ui: {
        appearance: {
          darkMode: false,
          density: 'comfortable',
          navPinned: true,
        },
      },
    });

    expect(mocks.darkSet).not.toHaveBeenCalled();
    expect(mocks.savePreference).not.toHaveBeenCalled();
  });

  it('reconcilePreferences backfills missing backend fields from local state and saves once', async () => {
    applyDarkMode(true);
    applyDensity('compact');
    vi.clearAllMocks();

    await reconcilePreferences(9, {
      ui: {
        appearance: {
          navPinned: false,
        },
      },
    });

    const { navPinned } = useAppearance();
    expect(navPinned.value).toBe(false);
    expect(mocks.patchPreferencePath).toHaveBeenCalledWith(
      9,
      ['ui', 'appearance', 'darkMode'],
      true,
    );
    expect(mocks.patchPreferencePath).toHaveBeenCalledWith(
      9,
      ['ui', 'appearance', 'density'],
      'compact',
    );
    expect(mocks.patchPreferencePath).toHaveBeenCalledTimes(2);
    expect(mocks.savePreference).toHaveBeenCalledTimes(1);
    expect(mocks.savePreference).toHaveBeenCalledWith(9);
  });
});
