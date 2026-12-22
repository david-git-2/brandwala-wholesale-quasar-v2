import { describe, expect, it } from 'vitest';
import { resolveProductImageUrl } from '../productImageUrl';

describe('resolveProductImageUrl', () => {
  it('rewrites Brand Factory OrderLink image URLs to the same-origin proxy', () => {
    expect(
      resolveProductImageUrl('https://orderlink.brandfactory.co.uk/img/p/5032722319011.l.webp?v=20261122164508'),
    ).toBe('/api/bf-img/5032722319011.l.webp?v=20261122164508');
  });

  it('keeps non-Brand-Factory URLs unchanged', () => {
    expect(resolveProductImageUrl('https://example.com/img/a.png')).toBe('https://example.com/img/a.png');
  });

  it('returns empty string for nullish or blank inputs', () => {
    expect(resolveProductImageUrl(null)).toBe('');
    expect(resolveProductImageUrl(undefined)).toBe('');
    expect(resolveProductImageUrl('   ')).toBe('');
  });
});
