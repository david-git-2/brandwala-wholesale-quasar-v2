import { describe, expect, it } from 'vitest';
import {
  getIso3166CountryName,
  isIso3166Alpha2,
  isIso3166_2BDCode,
  ISO_3166_2_BD_DISTRICT_PATTERN,
  ISO_3166_2_BD_DIVISION_PATTERN,
  normalizeCountryOfOrigin,
  normalizeMarketCode,
  toIso3166Alpha2,
} from '../iso3166';
import {
  DEFAULT_PHONE_COUNTRY_DIAL,
  DEFAULT_PHONE_COUNTRY_ISO,
  getPhoneCountryByIso,
  PHONE_COUNTRY_CODES,
  phoneCountrySelectOptions,
} from '../phoneCountryCodes';
import {
  BD_COUNTRY_ISO_CODE,
  getBDDistrictByIsoCode,
  getBDDistricts,
  getBDDivisionByIsoCode,
  getBDDivisions,
  getBDPostcodes,
  getBDUpazilas,
  resolveBDDistrictIsoCode,
  resolveBDDivisionIsoCode,
} from '../bdAddressService';

describe('ISO 3166-1 alpha-2 utilities', () => {
  it('validates official ISO 3166-1 alpha-2 codes and rejects non-standard aliases', () => {
    expect(isIso3166Alpha2('GB')).toBe(true);
    expect(isIso3166Alpha2('bd')).toBe(true);
    expect(isIso3166Alpha2(' KR ')).toBe(true);
    expect(isIso3166Alpha2('UK')).toBe(false);
    expect(isIso3166Alpha2('USA')).toBe(false);
    expect(isIso3166Alpha2('')).toBe(false);
    expect(isIso3166Alpha2(null)).toBe(false);
  });

  it('resolves codes, common aliases, and country names to ISO 3166-1 alpha-2', () => {
    expect(toIso3166Alpha2('uk')).toBe('GB');
    expect(toIso3166Alpha2('United Kingdom')).toBe('GB');
    expect(toIso3166Alpha2('Great Britain')).toBe('GB');
    expect(toIso3166Alpha2('Bangladesh')).toBe('BD');
    expect(toIso3166Alpha2('South Korea')).toBe('KR');
    expect(toIso3166Alpha2('USA')).toBe('US');
    expect(toIso3166Alpha2('PRC')).toBe('CN');
    expect(toIso3166Alpha2('Czech Republic')).toBe('CZ');
    expect(toIso3166Alpha2('Turkey')).toBe('TR');
    expect(toIso3166Alpha2('Unknown Land')).toBeNull();
  });

  it('returns official country names and normalizes country_of_origin & market_code', () => {
    expect(getIso3166CountryName('GB')).toBe('United Kingdom');
    expect(getIso3166CountryName('UK')).toBe('United Kingdom');
    expect(getIso3166CountryName('BD')).toBe('Bangladesh');

    expect(normalizeCountryOfOrigin('  United Kingdom  ')).toBe('GB');
    expect(normalizeCountryOfOrigin('uk')).toBe('GB');
    expect(normalizeCountryOfOrigin('kr')).toBe('KR');
    expect(normalizeCountryOfOrigin('EU')).toBe('EU');
    expect(normalizeCountryOfOrigin('   ')).toBeNull();

    expect(normalizeMarketCode('uk')).toBe('GB');
    expect(normalizeMarketCode(' bd ')).toBe('BD');
    expect(normalizeMarketCode('United Kingdom')).toBe('GB');
    expect(normalizeMarketCode('')).toBeNull();
  });
});

describe('phoneCountryCodes ISO 3166-1 compliance', () => {
  it('uses unique valid ISO 3166-1 alpha-2 codes for every entry', () => {
    const seen = new Set<string>();
    for (const entry of PHONE_COUNTRY_CODES) {
      expect(isIso3166Alpha2(entry.iso), `Invalid ISO code: ${entry.iso}`).toBe(true);
      expect(seen.has(entry.iso), `Duplicate ISO code: ${entry.iso}`).toBe(false);
      seen.add(entry.iso);
    }
    expect(DEFAULT_PHONE_COUNTRY_ISO).toBe('BD');
    expect(DEFAULT_PHONE_COUNTRY_DIAL).toBe('+880');
  });

  it('exposes ISO codes on select options and resolves UK alias to GB', () => {
    expect(phoneCountrySelectOptions.every((o) => isIso3166Alpha2(o.iso))).toBe(true);
    expect(getPhoneCountryByIso('UK')).toEqual({ iso: 'GB', name: 'United Kingdom', dial: '+44' });
    expect(getPhoneCountryByIso('bd')).toEqual({ iso: 'BD', name: 'Bangladesh', dial: '+880' });
    expect(getPhoneCountryByIso('ZZ')).toBeUndefined();
  });
});

describe('bdAddressService ISO 3166-2:BD compliance', () => {
  it('covers all 8 divisions with unique official ISO 3166-2:BD codes (BD-A..BD-H)', async () => {
    expect(BD_COUNTRY_ISO_CODE).toBe('BD');
    const divisions = await getBDDivisions();
    expect(divisions).toHaveLength(8);

    const codes = new Set(divisions.map((d) => d.isoCode));
    expect(codes.size).toBe(8);
    for (const expected of ['BD-A', 'BD-B', 'BD-C', 'BD-D', 'BD-E', 'BD-F', 'BD-G', 'BD-H']) {
      expect(codes.has(expected), `Missing division code ${expected}`).toBe(true);
      expect(ISO_3166_2_BD_DIVISION_PATTERN.test(expected)).toBe(true);
      expect(isIso3166_2BDCode(expected)).toBe(true);
    }
  });

  it('covers all 64 districts with unique official ISO 3166-2:BD codes (BD-01..BD-64) linked to parent divisions', async () => {
    const divisions = await getBDDivisions();
    const divById = new Map(divisions.map((d) => [d.id, d.isoCode]));

    const districts = await getBDDistricts();
    expect(districts).toHaveLength(64);

    const codes = new Set<string>();
    for (const dist of districts) {
      expect(dist.isoCode).toBeDefined();
      expect(ISO_3166_2_BD_DISTRICT_PATTERN.test(dist.isoCode!)).toBe(true);
      expect(isIso3166_2BDCode(dist.isoCode)).toBe(true);
      expect(dist.divisionIsoCode).toBe(divById.get(dist.divisionId!));
      codes.add(dist.isoCode!);
    }

    expect(codes.size).toBe(64);
    for (let i = 1; i <= 64; i += 1) {
      const expected = `BD-${String(i).padStart(2, '0')}`;
      expect(codes.has(expected), `Missing district code ${expected}`).toBe(true);
    }
  });

  it('supports lookup, filtering, and alias resolution via ISO 3166-2:BD codes', async () => {
    expect(getBDDivisionByIsoCode('BD-C')?.name).toBe('Dhaka');
    expect(getBDDistrictByIsoCode('bd-13')?.name).toBe('Dhaka');
    expect(getBDDistrictByIsoCode('BD-10')?.name).toBe('Chattogram');

    expect(resolveBDDivisionIsoCode('Chittagong')).toBe('BD-B');
    expect(resolveBDDivisionIsoCode('Barisal')).toBe('BD-A');
    expect(resolveBDDistrictIsoCode('Dhaka')).toBe('BD-13');
    expect(resolveBDDistrictIsoCode('Sirajganj')).toBe('BD-59');
    expect(resolveBDDistrictIsoCode('Moulvibazar')).toBe('BD-38');
    expect(resolveBDDistrictIsoCode('Chapainawabganj')).toBe('BD-45');
    expect(resolveBDDistrictIsoCode('Comilla')).toBe('BD-08');
    expect(resolveBDDistrictIsoCode('Jessore')).toBe('BD-22');

    const dhakaDivDistricts = await getBDDistricts('BD-C');
    expect(dhakaDivDistricts.length).toBe(13);
    expect(dhakaDivDistricts.every((d) => d.divisionIsoCode === 'BD-C')).toBe(true);

    const dhakaUpazilasByIso = await getBDUpazilas('BD-13');
    const dhakaUpazilasByName = await getBDUpazilas('Dhaka');
    expect(dhakaUpazilasByIso.length).toBeGreaterThan(0);
    expect(dhakaUpazilasByIso.length).toBe(dhakaUpazilasByName.length);

    const dhakaPostcodesByIso = await getBDPostcodes('BD-13');
    const dhakaPostcodesByName = await getBDPostcodes('Dhaka');
    expect(dhakaPostcodesByIso.length).toBeGreaterThan(0);
    expect(dhakaPostcodesByIso.length).toBe(dhakaPostcodesByName.length);
  });
});
