import { describe, expect, it } from 'vitest';

import {
  CONTACT_HREF,
  HELP_PATH,
  landingCopy,
  landingSeo,
  SIGN_IN_PATH,
} from '../content';
import landingRoutes from '../routes';

describe('landing content & routes', () => {
  it('defines expected navigation paths and SEO metadata', () => {
    expect(SIGN_IN_PATH).toBe('/app/login');
    expect(HELP_PATH).toBe('/help');
    expect(typeof CONTACT_HREF).toBe('string');
    expect(CONTACT_HREF.length).toBeGreaterThan(0);

    expect(landingSeo.title).toContain('TradeFlow BD');
    expect(landingSeo.description.length).toBeGreaterThan(20);
  });

  it('provides 5 unique flow steps, 3 audience items, and current-year copyright', () => {
    expect(landingCopy.flow.steps).toHaveLength(5);
    const stepIds = new Set(landingCopy.flow.steps.map((s) => s.id));
    expect(stepIds.size).toBe(5);
    expect([...stepIds]).toEqual(['inbound', 'warehouse', 'sell', 'money', 'report']);

    expect(landingCopy.who.items).toHaveLength(3);
    expect(landingCopy.footer.copyright).toContain(String(new Date().getFullYear()));
  });

  it('exports public root route with landing-home child', () => {
    expect(landingRoutes).toHaveLength(1);
    const root = landingRoutes[0]!;
    expect(root.path).toBe('/');
    expect(root.children).toHaveLength(1);

    const home = root.children![0]!;
    expect(home.path).toBe('');
    expect(home.name).toBe('landing-home');
    expect(home.meta?.public).toBe(true);
    expect(home.meta?.title).toBe(landingSeo.title);
  });
});
