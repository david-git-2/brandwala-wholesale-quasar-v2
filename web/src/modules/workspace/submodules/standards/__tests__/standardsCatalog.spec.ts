import { describe, expect, it, vi } from 'vitest';

vi.mock('src/modules/workspace/submodules/auth/guards/accessGuard', () => ({
  createAccessGuard: vi.fn((opts) => ({ __guardOptions: opts })),
}));

import { SYSTEM_STANDARDS, type StandardSvgKey } from '../standardsCatalog';
import standardsRoutes from '../routes';

const ALL_SVG_KEYS: StandardSvgKey[] = [
  'owasp',
  'fx',
  'currency',
  'calendar',
  'phone',
  'barcode',
  'wcag',
  'units',
  'globe',
  'warehouse',
  'privacy',
  'locale',
  'semver',
];

describe('standardsCatalog & standardsRoutes', () => {
  it('defines unique sequential STD-XX entries with valid metadata', () => {
    expect(SYSTEM_STANDARDS.length).toBeGreaterThanOrEqual(13);

    const ids = new Set<string>();
    const svgKeys = new Set<string>();

    for (const entry of SYSTEM_STANDARDS) {
      expect(entry.id).toMatch(/^STD-\d{2}$/);
      expect(ids.has(entry.id)).toBe(false);
      ids.add(entry.id);

      expect(entry.domain.trim().length).toBeGreaterThan(0);
      expect(entry.name.trim().length).toBeGreaterThan(0);
      expect(entry.summary.trim().length).toBeGreaterThan(0);
      expect(ALL_SVG_KEYS).toContain(entry.svgKey);
      svgKeys.add(entry.svgKey);

      expect(entry.progress).toBeGreaterThanOrEqual(0);
      expect(entry.progress).toBeLessThanOrEqual(100);
      expect(entry.checklist.length).toBeGreaterThan(0);
    }

    expect(svgKeys.size).toBe(ALL_SVG_KEYS.length);
  });

  it('keeps compliance status consistent with progress and checklist items', () => {
    for (const entry of SYSTEM_STANDARDS) {
      if (entry.status === 'completed') {
        expect(entry.progress).toBe(100);
        expect(entry.statusLabel).toBe('Compliant');
        expect(entry.checklist.every((item) => item.done)).toBe(true);
      } else {
        expect(entry.status).toBe('partial');
        expect(entry.progress).toBeGreaterThan(0);
        expect(entry.progress).toBeLessThan(100);
        expect(entry.statusLabel).toBe('In Progress');
        expect(entry.checklist.some((item) => !item.done)).toBe(true);
      }
    }
  });

  it('exports platform and app standards routes with proper access guards', () => {
    expect(standardsRoutes).toHaveLength(2);

    const platformRoute = standardsRoutes.find((r) => r.path === '/platform/standards');
    expect(platformRoute).toBeDefined();
    expect(platformRoute?.children?.[0]?.name).toBe('platform-system-standards');
    expect(platformRoute?.beforeEnter).toEqual({
      __guardOptions: {
        loginRoute: 'superadmin-login-page',
        requiredScope: 'platform',
        allowedRoles: ['superadmin'],
      },
    });

    const appRoute = standardsRoutes.find((r) => r.path === '/app/standards');
    expect(appRoute).toBeDefined();
    expect(appRoute?.children?.[0]?.name).toBe('app-system-standards');
    expect(appRoute?.beforeEnter).toEqual({
      __guardOptions: {
        loginRoute: 'admin-login-page',
        requiredScope: 'app',
        allowedRoles: ['admin', 'staff', 'viewer'],
        requireTenantContext: true,
      },
    });
  });
});
