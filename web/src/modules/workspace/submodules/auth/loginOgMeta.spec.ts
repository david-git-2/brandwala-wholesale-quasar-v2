import { describe, expect, it } from 'vitest';

import { matchLoginOg } from './loginOgMeta';

describe('matchLoginOg', () => {
  it('matches platform login', () => {
    expect(matchLoginOg('/platform/login')?.kind).toBe('platform');
  });

  it('matches app login', () => {
    expect(matchLoginOg('/app/login')?.kind).toBe('app');
  });

  it('matches shop login with optional shop type', () => {
    expect(matchLoginOg('/acme/shop/login')).toBeNull();
    expect(matchLoginOg('/shop/acme/login')?.kind).toBe('shop');
    expect(matchLoginOg('/shop/acme/catalog/login')?.kind).toBe('shop');
  });

  it('matches investor and proxy login', () => {
    expect(matchLoginOg('/investor/login')?.kind).toBe('investor');
    expect(matchLoginOg('/acme/proxy/login')?.kind).toBe('proxy');
  });

  it('ignores non-login paths', () => {
    expect(matchLoginOg('/app/dashboard')).toBeNull();
  });
});