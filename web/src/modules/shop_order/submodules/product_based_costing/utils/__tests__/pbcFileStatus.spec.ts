import { describe, expect, it } from 'vitest';

import { isPbcRatesEditable } from '../pbcFileStatus';

describe('isPbcRatesEditable', () => {
  it('allows rates while the file is pending or cancelled', () => {
    expect(isPbcRatesEditable('pending')).toBe(true);
    expect(isPbcRatesEditable('cancelled')).toBe(true);
  });

  it('locks rates after the offer is sent', () => {
    expect(isPbcRatesEditable('offered')).toBe(false);
    expect(isPbcRatesEditable('confirmed')).toBe(false);
    expect(isPbcRatesEditable('closed')).toBe(false);
  });
});
