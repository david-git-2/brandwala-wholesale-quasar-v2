import { ref } from 'vue';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { formatStatus } from '../useFormatStatus';
import {
  beginGlobalRequest,
  endGlobalRequest,
  useGlobalNetworkActivity,
} from '../useGlobalNetworkActivity';
import {
  BRAND_FAVICON_DARK_SRC,
  BRAND_FAVICON_LIGHT_SRC,
  BRAND_LOGO_DARK_SRC,
  BRAND_LOGO_LIGHT_SRC,
  BRAND_LOGO_MARK_DARK_SRC,
  BRAND_LOGO_MARK_LIGHT_SRC,
} from 'src/constants/brandAssets';

const mockDarkMode = ref(false);

vi.mock('src/composables/useAppearance', () => ({
  useAppearance: () => ({ darkMode: mockDarkMode }),
}));

const mockNotify = vi.hoisted(() => ({
  success: vi.fn(),
  error: vi.fn(),
  warning: vi.fn(),
  info: vi.fn(),
}));

vi.mock('src/utils/tfNotify', () => ({
  notify: mockNotify,
}));

import { useBrandAssets } from '../useBrandAssets';
import { notify, useNotify } from '../useNotify';

describe('useFormatStatus', () => {
  it('returns empty string for null, undefined, or empty input', () => {
    expect(formatStatus(undefined)).toBe('');
    expect(formatStatus(null)).toBe('');
    expect(formatStatus('')).toBe('');
  });

  it('formats snake_case and UPPER_SNAKE_CASE values into Title Case', () => {
    expect(formatStatus('pending')).toBe('Pending');
    expect(formatStatus('in_progress')).toBe('In Progress');
    expect(formatStatus('ORDER_PLACED')).toBe('Order Placed');
    expect(formatStatus('uk_warehouse')).toBe('Uk Warehouse');
  });

  it('ignores leading, trailing, and repeated underscores', () => {
    expect(formatStatus('__on__hold__')).toBe('On Hold');
    expect(formatStatus('___')).toBe('');
  });
});

describe('useGlobalNetworkActivity', () => {
  beforeEach(() => {
    const { activeRequestCount } = useGlobalNetworkActivity();
    while (activeRequestCount.value > 0) {
      endGlobalRequest();
    }
  });

  it('tracks concurrent requests and exposes reactive isActive state', () => {
    const { activeRequestCount, isActive } = useGlobalNetworkActivity();
    expect(activeRequestCount.value).toBe(0);
    expect(isActive.value).toBe(false);

    beginGlobalRequest();
    expect(activeRequestCount.value).toBe(1);
    expect(isActive.value).toBe(true);

    beginGlobalRequest();
    expect(activeRequestCount.value).toBe(2);
    expect(isActive.value).toBe(true);

    endGlobalRequest();
    expect(activeRequestCount.value).toBe(1);
    expect(isActive.value).toBe(true);

    endGlobalRequest();
    expect(activeRequestCount.value).toBe(0);
    expect(isActive.value).toBe(false);
  });

  it('clamps activeRequestCount at 0 when endGlobalRequest is called extra times', () => {
    const { activeRequestCount, isActive } = useGlobalNetworkActivity();
    endGlobalRequest();
    endGlobalRequest();
    expect(activeRequestCount.value).toBe(0);
    expect(isActive.value).toBe(false);
  });
});

describe('useBrandAssets', () => {
  beforeEach(() => {
    mockDarkMode.value = false;
  });

  it('returns light brand assets when darkMode is false and switches reactively to dark', () => {
    const { darkMode, brandLogoSrc, brandLogoMarkSrc, brandFaviconSrc } = useBrandAssets();

    expect(darkMode.value).toBe(false);
    expect(brandLogoSrc.value).toBe(BRAND_LOGO_LIGHT_SRC);
    expect(brandLogoMarkSrc.value).toBe(BRAND_LOGO_MARK_LIGHT_SRC);
    expect(brandFaviconSrc.value).toBe(BRAND_FAVICON_LIGHT_SRC);

    mockDarkMode.value = true;

    expect(brandLogoSrc.value).toBe(BRAND_LOGO_DARK_SRC);
    expect(brandLogoMarkSrc.value).toBe(BRAND_LOGO_MARK_DARK_SRC);
    expect(brandFaviconSrc.value).toBe(BRAND_FAVICON_DARK_SRC);
  });
});

describe('useNotify', () => {
  it('returns and re-exports the global notify helper', () => {
    expect(useNotify()).toBe(mockNotify);
    expect(notify).toBe(mockNotify);
  });
});
