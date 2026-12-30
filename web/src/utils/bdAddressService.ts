import divisionsData from '../data/bd_address/divisions.json';
import districtsData from '../data/bd_address/districts.json';
import upazilasData from '../data/bd_address/upazilas.json';
import postcodesData from '../data/bd_address/postcodes.json';

export const BD_COUNTRY_ISO_CODE = 'BD';

export interface BDLocationOption {
  id: number;
  name: string;
  bnName: string;
  slug: string;
  /** Official ISO 3166-2:BD code (e.g. 'BD-C' for Dhaka division, 'BD-13' for Dhaka district). */
  isoCode?: string | undefined;
  /** Parent division numeric ID (populated for districts). */
  divisionId?: number | undefined;
  /** Parent division ISO 3166-2:BD code (populated for districts, e.g. 'BD-C'). */
  divisionIsoCode?: string | undefined;
}

export interface BDPostcodeOption {
  id: number;
  districtId: number;
  upazilaId?: number | undefined;
  thanaId?: number | undefined;
  postOffice: string;
  postCode: string;
}

export interface RawDivision {
  id: string;
  iso_code: string;
  name: string;
  bn_name?: string;
}

export interface RawDistrict {
  id: string;
  division_id: string;
  iso_code: string;
  division_iso_code: string;
  name: string;
  bn_name?: string;
}

export interface RawUpazila {
  id: string;
  district_id: string;
  name: string;
  bn_name?: string;
}

export interface RawPostcode {
  id: string;
  district_id: string;
  upazila_id?: string;
  thana_id?: string;
  post_office: string;
  post_code: string;
}

/** Legacy / alternate English spellings mapped to ISO 3166-2:BD codes. */
const DIVISION_NAME_ALIASES: Readonly<Record<string, string>> = Object.freeze({
  barisal: 'BD-A',
  chittagong: 'BD-B',
});

const DISTRICT_NAME_ALIASES: Readonly<Record<string, string>> = Object.freeze({
  bogra: 'BD-03',
  barisal: 'BD-06',
  comilla: 'BD-08',
  chittagong: 'BD-10',
  jessore: 'BD-22',
  jhalakati: 'BD-25',
  jhalokathi: 'BD-25',
  khagrachhari: 'BD-29',
  moulvibazar: 'BD-38',
  chapainawabganj: 'BD-45',
  'chapai nawabganj': 'BD-45',
  sirajganj: 'BD-59',
});

const toSlug = (name: string) => name.toLowerCase().replace(/\s+/g, '_');

const rawDivisions = divisionsData as RawDivision[];
const rawDistricts = districtsData as RawDistrict[];
const rawUpazilas = upazilasData as RawUpazila[];
const rawPostcodes = postcodesData as RawPostcode[];

const divisions: BDLocationOption[] = rawDivisions.map((d) => ({
  id: Number(d.id),
  name: d.name,
  bnName: d.bn_name || '',
  slug: toSlug(d.name),
  isoCode: d.iso_code,
}));

const districts: BDLocationOption[] = rawDistricts.map((d) => ({
  id: Number(d.id),
  name: d.name,
  bnName: d.bn_name || '',
  slug: toSlug(d.name),
  isoCode: d.iso_code,
  divisionId: Number(d.division_id),
  divisionIsoCode: d.division_iso_code,
}));

const upazilas: BDLocationOption[] = rawUpazilas.map((u) => ({
  id: Number(u.id),
  name: u.name,
  bnName: u.bn_name || '',
  slug: toSlug(u.name),
}));

const postcodes: BDPostcodeOption[] = rawPostcodes.map((p) => ({
  id: Number(p.id),
  districtId: Number(p.district_id),
  upazilaId: p.upazila_id ? Number(p.upazila_id) : undefined,
  thanaId: p.thana_id ? Number(p.thana_id) : undefined,
  postOffice: p.post_office,
  postCode: p.post_code,
}));

const divisionByIso = new Map<string, BDLocationOption>(
  divisions.filter((d) => d.isoCode).map((d) => [d.isoCode!.toUpperCase(), d]),
);

const districtByIso = new Map<string, BDLocationOption>(
  districts.filter((d) => d.isoCode).map((d) => [d.isoCode!.toUpperCase(), d]),
);

function matchDivision(input: number | string | null | undefined): RawDivision | undefined {
  if (input === undefined || input === null) return undefined;
  if (typeof input === 'number') {
    return rawDivisions.find((d) => Number(d.id) === input);
  }
  const search = String(input).trim();
  if (!search) return undefined;
  const lower = search.toLowerCase();
  const upper = search.toUpperCase();
  const aliasIso = DIVISION_NAME_ALIASES[lower];

  return rawDivisions.find(
    (d) =>
      d.id === search ||
      d.iso_code.toUpperCase() === upper ||
      (aliasIso !== undefined && d.iso_code.toUpperCase() === aliasIso) ||
      d.name.toLowerCase() === lower ||
      toSlug(d.name) === lower ||
      (d.bn_name !== undefined && d.bn_name.toLowerCase() === lower),
  );
}

function matchDistrict(input: number | string | null | undefined): RawDistrict | undefined {
  if (input === undefined || input === null) return undefined;
  if (typeof input === 'number') {
    return rawDistricts.find((d) => Number(d.id) === input);
  }
  const search = String(input).trim();
  if (!search) return undefined;
  const lower = search.toLowerCase();
  const upper = search.toUpperCase();
  const aliasIso = DISTRICT_NAME_ALIASES[lower];

  return rawDistricts.find(
    (d) =>
      d.id === search ||
      d.iso_code.toUpperCase() === upper ||
      (aliasIso !== undefined && d.iso_code.toUpperCase() === aliasIso) ||
      d.name.toLowerCase() === lower ||
      toSlug(d.name) === lower ||
      (d.bn_name !== undefined && d.bn_name.toLowerCase() === lower),
  );
}

/** Synchronous lookup of a BD division by ISO 3166-2:BD code (e.g. 'BD-C'). */
export function getBDDivisionByIsoCode(isoCode: string | null | undefined): BDLocationOption | null {
  if (!isoCode) return null;
  return divisionByIso.get(isoCode.trim().toUpperCase()) ?? null;
}

/** Synchronous lookup of a BD district by ISO 3166-2:BD code (e.g. 'BD-13'). */
export function getBDDistrictByIsoCode(isoCode: string | null | undefined): BDLocationOption | null {
  if (!isoCode) return null;
  return districtByIso.get(isoCode.trim().toUpperCase()) ?? null;
}

/** Resolves a division ID, name, Bengali name, alias, or ISO code to its canonical ISO 3166-2:BD code. */
export function resolveBDDivisionIsoCode(input: number | string | null | undefined): string | null {
  return matchDivision(input)?.iso_code ?? null;
}

/** Resolves a district ID, name, Bengali name, alias, or ISO code to its canonical ISO 3166-2:BD code. */
export function resolveBDDistrictIsoCode(input: number | string | null | undefined): string | null {
  return matchDistrict(input)?.iso_code ?? null;
}

/**
 * Get all 8 divisions of Bangladesh (with ISO 3166-2:BD codes BD-A..BD-H)
 */
export function getBDDivisions(): Promise<BDLocationOption[]> {
  return Promise.resolve(divisions);
}

/**
 * Get all 64 districts or filter by division ID, name, Bengali name, slug, or ISO 3166-2:BD code
 */
export function getBDDistricts(divisionIdOrSlug?: number | string): Promise<BDLocationOption[]> {
  if (divisionIdOrSlug === undefined || divisionIdOrSlug === null) {
    return Promise.resolve(districts);
  }

  const matched = matchDivision(divisionIdOrSlug);
  if (matched) {
    return Promise.resolve(districts.filter((d) => d.divisionId === Number(matched.id)));
  }

  return Promise.resolve(districts);
}

/**
 * Get upazilas / thanas or filter by district ID, name, Bengali name, slug, or ISO 3166-2:BD code
 */
export function getBDUpazilas(districtIdOrSlug?: number | string): Promise<BDLocationOption[]> {
  if (districtIdOrSlug === undefined || districtIdOrSlug === null) {
    return Promise.resolve(upazilas);
  }

  const matched = matchDistrict(districtIdOrSlug);
  if (matched) {
    const filtered = rawUpazilas.filter((u) => u.district_id === matched.id);
    return Promise.resolve(
      filtered.map((u) => ({
        id: Number(u.id),
        name: u.name,
        bnName: u.bn_name || '',
        slug: toSlug(u.name),
      })),
    );
  }

  return Promise.resolve(upazilas);
}

/**
 * Get postcodes or filter by district ID/name/ISO 3166-2:BD code or upazila / thana name
 */
export function getBDPostcodes(
  districtIdOrSlug?: number | string,
  upazilaOrThanaName?: string,
): Promise<BDPostcodeOption[]> {
  if (!districtIdOrSlug) {
    return Promise.resolve(postcodes);
  }

  const matchedDistrict = matchDistrict(districtIdOrSlug);
  if (!matchedDistrict) return Promise.resolve(postcodes);

  let filteredRaw = rawPostcodes.filter((p) => p.district_id === matchedDistrict.id);

  if (upazilaOrThanaName) {
    const uSearch = upazilaOrThanaName.toLowerCase().trim();
    const matchedUp = rawUpazilas.find(
      (u) =>
        u.district_id === matchedDistrict.id &&
        (u.name.toLowerCase() === uSearch || (u.bn_name && u.bn_name.toLowerCase() === uSearch)),
    );
    if (matchedUp) {
      filteredRaw = filteredRaw.filter(
        (p) => p.upazila_id === matchedUp.id || p.thana_id === matchedUp.id,
      );
    }
  }

  return Promise.resolve(
    filteredRaw.map((p) => ({
      id: Number(p.id),
      districtId: Number(p.district_id),
      upazilaId: p.upazila_id ? Number(p.upazila_id) : undefined,
      thanaId: p.thana_id ? Number(p.thana_id) : undefined,
      postOffice: p.post_office,
      postCode: p.post_code,
    })),
  );
}
