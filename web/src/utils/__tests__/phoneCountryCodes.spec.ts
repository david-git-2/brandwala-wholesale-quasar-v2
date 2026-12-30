import { describe, expect, it } from 'vitest';
import {
  DEFAULT_PHONE_COUNTRY_DIAL,
  isValidE164Phone,
  nationalPhoneDigits,
  normalizePhoneCountryCode,
  parseE164Phone,
  toE164Phone,
} from '../phoneCountryCodes';

describe('ITU-T E.164 phone helpers', () => {
  describe('normalizePhoneCountryCode', () => {
    it('normalizes dial codes with +, 00, whitespace, or bare digits', () => {
      expect(normalizePhoneCountryCode('+880')).toBe('+880');
      expect(normalizePhoneCountryCode('880')).toBe('+880');
      expect(normalizePhoneCountryCode('00880')).toBe('+880');
      expect(normalizePhoneCountryCode(' +44 ')).toBe('+44');
      expect(normalizePhoneCountryCode('1')).toBe('+1');
    });

    it('falls back to default country dial for empty or invalid values', () => {
      expect(normalizePhoneCountryCode('')).toBe(DEFAULT_PHONE_COUNTRY_DIAL);
      expect(normalizePhoneCountryCode(null)).toBe(DEFAULT_PHONE_COUNTRY_DIAL);
      expect(normalizePhoneCountryCode('+0')).toBe(DEFAULT_PHONE_COUNTRY_DIAL);
      expect(normalizePhoneCountryCode('abc')).toBe(DEFAULT_PHONE_COUNTRY_DIAL);
      expect(normalizePhoneCountryCode('+1234', '+44')).toBe('+44');
    });
  });

  describe('isValidE164Phone', () => {
    it('accepts strictly formatted E.164 numbers (7 to 15 digits)', () => {
      expect(isValidE164Phone('+8801712345678')).toBe(true);
      expect(isValidE164Phone('+447904246157')).toBe(true);
      expect(isValidE164Phone('+14155552671')).toBe(true);
      expect(isValidE164Phone('+6831234')).toBe(true); // 7 digits min
      expect(isValidE164Phone('+123456789012345')).toBe(true); // 15 digits max
    });

    it('rejects non-E.164 formats, leading zero, spaces, too-short, and too-long numbers', () => {
      expect(isValidE164Phone('01712345678')).toBe(false);
      expect(isValidE164Phone('+880 1712345678')).toBe(false);
      expect(isValidE164Phone('+01712345678')).toBe(false);
      expect(isValidE164Phone('+123456')).toBe(false); // 6 digits
      expect(isValidE164Phone('+1234567890123456')).toBe(false); // 16 digits
      expect(isValidE164Phone('')).toBe(false);
      expect(isValidE164Phone(null)).toBe(false);
    });
  });

  describe('toE164Phone', () => {
    it('normalizes all equivalent Bangladesh phone inputs to +8801XXXXXXXXX', () => {
      expect(toE164Phone('01712345678')).toBe('+8801712345678');
      expect(toE164Phone('1712345678')).toBe('+8801712345678');
      expect(toE164Phone('01712-345-678')).toBe('+8801712345678');
      expect(toE164Phone('8801712345678')).toBe('+8801712345678');
      expect(toE164Phone('88001712345678')).toBe('+8801712345678');
      expect(toE164Phone('+880 1712 345678')).toBe('+8801712345678');
      expect(toE164Phone('+880 01712345678')).toBe('+8801712345678');
      expect(toE164Phone('008801712345678')).toBe('+8801712345678');
    });

    it('normalizes UK and US phone inputs with trunk prefixes and formatting', () => {
      expect(toE164Phone('+44 (0) 7904 246157')).toBe('+447904246157');
      expect(toE164Phone('07904 246157', '+44')).toBe('+447904246157');
      expect(toE164Phone('(415) 555-2671', '+1')).toBe('+14155552671');
      expect(toE164Phone('00447904246157')).toBe('+447904246157');
    });

    it('returns null for empty, whitespace, or invalid numbers', () => {
      expect(toE164Phone('')).toBeNull();
      expect(toE164Phone('   ')).toBeNull();
      expect(toE164Phone(null)).toBeNull();
      expect(toE164Phone('123')).toBeNull();
      expect(toE164Phone('+88012345678901234')).toBeNull();
    });
  });

  describe('parseE164Phone', () => {
    it('parses spaced dial + national format', () => {
      expect(parseE164Phone('+880 1712345678')).toEqual({
        phone_country_code: '+880',
        phone: '1712345678',
        e164: '+8801712345678',
      });
    });

    it('parses compact E.164 format using longest-prefix dial matching', () => {
      expect(parseE164Phone('+8801712345678')).toEqual({
        phone_country_code: '+880',
        phone: '1712345678',
        e164: '+8801712345678',
      });
      expect(parseE164Phone('+447904246157')).toEqual({
        phone_country_code: '+44',
        phone: '7904246157',
        e164: '+447904246157',
      });
      expect(parseE164Phone('+14155552671')).toEqual({
        phone_country_code: '+1',
        phone: '4155552671',
        e164: '+14155552671',
      });
    });

    it('parses national numbers using the default country dial', () => {
      expect(parseE164Phone('01712345678')).toEqual({
        phone_country_code: '+880',
        phone: '1712345678',
        e164: '+8801712345678',
      });
      expect(nationalPhoneDigits('01712-345-678')).toBe('1712345678');
    });
  });
});
