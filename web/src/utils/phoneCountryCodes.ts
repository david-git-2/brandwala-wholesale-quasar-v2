import { toIso3166Alpha2 } from './iso3166';

export type PhoneCountryCode = {
  /** ISO 3166-1 alpha-2 country code (e.g. 'BD', 'GB', 'US'). */
  iso: string;
  name: string;
  dial: string;
};

/** ITU / ISO calling codes for the create-customer country dropdown. */
export const PHONE_COUNTRY_CODES: PhoneCountryCode[] = [
  { iso: 'AF', name: 'Afghanistan', dial: '+93' },
  { iso: 'AL', name: 'Albania', dial: '+355' },
  { iso: 'DZ', name: 'Algeria', dial: '+213' },
  { iso: 'AD', name: 'Andorra', dial: '+376' },
  { iso: 'AO', name: 'Angola', dial: '+244' },
  { iso: 'AR', name: 'Argentina', dial: '+54' },
  { iso: 'AM', name: 'Armenia', dial: '+374' },
  { iso: 'AU', name: 'Australia', dial: '+61' },
  { iso: 'AT', name: 'Austria', dial: '+43' },
  { iso: 'AZ', name: 'Azerbaijan', dial: '+994' },
  { iso: 'BH', name: 'Bahrain', dial: '+973' },
  { iso: 'BD', name: 'Bangladesh', dial: '+880' },
  { iso: 'BY', name: 'Belarus', dial: '+375' },
  { iso: 'BE', name: 'Belgium', dial: '+32' },
  { iso: 'BZ', name: 'Belize', dial: '+501' },
  { iso: 'BJ', name: 'Benin', dial: '+229' },
  { iso: 'BT', name: 'Bhutan', dial: '+975' },
  { iso: 'BO', name: 'Bolivia', dial: '+591' },
  { iso: 'BA', name: 'Bosnia', dial: '+387' },
  { iso: 'BW', name: 'Botswana', dial: '+267' },
  { iso: 'BR', name: 'Brazil', dial: '+55' },
  { iso: 'BN', name: 'Brunei', dial: '+673' },
  { iso: 'BG', name: 'Bulgaria', dial: '+359' },
  { iso: 'KH', name: 'Cambodia', dial: '+855' },
  { iso: 'CM', name: 'Cameroon', dial: '+237' },
  { iso: 'CA', name: 'Canada', dial: '+1' },
  { iso: 'CL', name: 'Chile', dial: '+56' },
  { iso: 'CN', name: 'China', dial: '+86' },
  { iso: 'CO', name: 'Colombia', dial: '+57' },
  { iso: 'CR', name: 'Costa Rica', dial: '+506' },
  { iso: 'HR', name: 'Croatia', dial: '+385' },
  { iso: 'CU', name: 'Cuba', dial: '+53' },
  { iso: 'CY', name: 'Cyprus', dial: '+357' },
  { iso: 'CZ', name: 'Czechia', dial: '+420' },
  { iso: 'DK', name: 'Denmark', dial: '+45' },
  { iso: 'EG', name: 'Egypt', dial: '+20' },
  { iso: 'EE', name: 'Estonia', dial: '+372' },
  { iso: 'ET', name: 'Ethiopia', dial: '+251' },
  { iso: 'FI', name: 'Finland', dial: '+358' },
  { iso: 'FR', name: 'France', dial: '+33' },
  { iso: 'GE', name: 'Georgia', dial: '+995' },
  { iso: 'DE', name: 'Germany', dial: '+49' },
  { iso: 'GH', name: 'Ghana', dial: '+233' },
  { iso: 'GR', name: 'Greece', dial: '+30' },
  { iso: 'HK', name: 'Hong Kong', dial: '+852' },
  { iso: 'HU', name: 'Hungary', dial: '+36' },
  { iso: 'IS', name: 'Iceland', dial: '+354' },
  { iso: 'IN', name: 'India', dial: '+91' },
  { iso: 'ID', name: 'Indonesia', dial: '+62' },
  { iso: 'IR', name: 'Iran', dial: '+98' },
  { iso: 'IQ', name: 'Iraq', dial: '+964' },
  { iso: 'IE', name: 'Ireland', dial: '+353' },
  { iso: 'IL', name: 'Israel', dial: '+972' },
  { iso: 'IT', name: 'Italy', dial: '+39' },
  { iso: 'JP', name: 'Japan', dial: '+81' },
  { iso: 'JO', name: 'Jordan', dial: '+962' },
  { iso: 'KZ', name: 'Kazakhstan', dial: '+7' },
  { iso: 'KE', name: 'Kenya', dial: '+254' },
  { iso: 'KW', name: 'Kuwait', dial: '+965' },
  { iso: 'KG', name: 'Kyrgyzstan', dial: '+996' },
  { iso: 'LA', name: 'Laos', dial: '+856' },
  { iso: 'LV', name: 'Latvia', dial: '+371' },
  { iso: 'LB', name: 'Lebanon', dial: '+961' },
  { iso: 'LY', name: 'Libya', dial: '+218' },
  { iso: 'LT', name: 'Lithuania', dial: '+370' },
  { iso: 'LU', name: 'Luxembourg', dial: '+352' },
  { iso: 'MO', name: 'Macao', dial: '+853' },
  { iso: 'MY', name: 'Malaysia', dial: '+60' },
  { iso: 'MV', name: 'Maldives', dial: '+960' },
  { iso: 'ML', name: 'Mali', dial: '+223' },
  { iso: 'MT', name: 'Malta', dial: '+356' },
  { iso: 'MX', name: 'Mexico', dial: '+52' },
  { iso: 'MD', name: 'Moldova', dial: '+373' },
  { iso: 'MN', name: 'Mongolia', dial: '+976' },
  { iso: 'ME', name: 'Montenegro', dial: '+382' },
  { iso: 'MA', name: 'Morocco', dial: '+212' },
  { iso: 'MM', name: 'Myanmar', dial: '+95' },
  { iso: 'NP', name: 'Nepal', dial: '+977' },
  { iso: 'NL', name: 'Netherlands', dial: '+31' },
  { iso: 'NZ', name: 'New Zealand', dial: '+64' },
  { iso: 'NG', name: 'Nigeria', dial: '+234' },
  { iso: 'KP', name: 'North Korea', dial: '+850' },
  { iso: 'NO', name: 'Norway', dial: '+47' },
  { iso: 'OM', name: 'Oman', dial: '+968' },
  { iso: 'PK', name: 'Pakistan', dial: '+92' },
  { iso: 'PS', name: 'Palestine', dial: '+970' },
  { iso: 'PA', name: 'Panama', dial: '+507' },
  { iso: 'PY', name: 'Paraguay', dial: '+595' },
  { iso: 'PE', name: 'Peru', dial: '+51' },
  { iso: 'PH', name: 'Philippines', dial: '+63' },
  { iso: 'PL', name: 'Poland', dial: '+48' },
  { iso: 'PT', name: 'Portugal', dial: '+351' },
  { iso: 'QA', name: 'Qatar', dial: '+974' },
  { iso: 'RO', name: 'Romania', dial: '+40' },
  { iso: 'RU', name: 'Russia', dial: '+7' },
  { iso: 'SA', name: 'Saudi Arabia', dial: '+966' },
  { iso: 'SN', name: 'Senegal', dial: '+221' },
  { iso: 'RS', name: 'Serbia', dial: '+381' },
  { iso: 'SG', name: 'Singapore', dial: '+65' },
  { iso: 'SK', name: 'Slovakia', dial: '+421' },
  { iso: 'SI', name: 'Slovenia', dial: '+386' },
  { iso: 'ZA', name: 'South Africa', dial: '+27' },
  { iso: 'KR', name: 'South Korea', dial: '+82' },
  { iso: 'ES', name: 'Spain', dial: '+34' },
  { iso: 'LK', name: 'Sri Lanka', dial: '+94' },
  { iso: 'SE', name: 'Sweden', dial: '+46' },
  { iso: 'CH', name: 'Switzerland', dial: '+41' },
  { iso: 'SY', name: 'Syria', dial: '+963' },
  { iso: 'TW', name: 'Taiwan', dial: '+886' },
  { iso: 'TJ', name: 'Tajikistan', dial: '+992' },
  { iso: 'TZ', name: 'Tanzania', dial: '+255' },
  { iso: 'TH', name: 'Thailand', dial: '+66' },
  { iso: 'TR', name: 'Turkey', dial: '+90' },
  { iso: 'TM', name: 'Turkmenistan', dial: '+993' },
  { iso: 'UG', name: 'Uganda', dial: '+256' },
  { iso: 'UA', name: 'Ukraine', dial: '+380' },
  { iso: 'AE', name: 'United Arab Emirates', dial: '+971' },
  { iso: 'GB', name: 'United Kingdom', dial: '+44' },
  { iso: 'US', name: 'United States', dial: '+1' },
  { iso: 'UY', name: 'Uruguay', dial: '+598' },
  { iso: 'UZ', name: 'Uzbekistan', dial: '+998' },
  { iso: 'VE', name: 'Venezuela', dial: '+58' },
  { iso: 'VN', name: 'Vietnam', dial: '+84' },
  { iso: 'YE', name: 'Yemen', dial: '+967' },
  { iso: 'ZM', name: 'Zambia', dial: '+260' },
  { iso: 'ZW', name: 'Zimbabwe', dial: '+263' },
];

export const DEFAULT_PHONE_COUNTRY_ISO = 'BD';
export const DEFAULT_PHONE_COUNTRY_DIAL = '+880';

/** Strict ITU-T E.164 structural pattern: '+' followed by 7–15 digits, first digit 1–9. */
export const E164_PHONE_REGEX = /^\+[1-9]\d{6,14}$/;

/** ITU-T E.164 country calling code pattern: '+' followed by 1–3 digits, first digit 1–9. */
export const E164_COUNTRY_CODE_REGEX = /^\+[1-9]\d{0,2}$/;

/** Digits only, drop leading 0s (country code is stored separately). */
export const nationalPhoneDigits = (raw: string): string =>
  String(raw ?? '')
    .replace(/\D/g, '')
    .replace(/^0+/, '');

/** Lookup a calling-code entry by ISO 3166-1 alpha-2 code (or common alias like 'UK'). */
export const getPhoneCountryByIso = (
  isoOrAlias: string | null | undefined,
): PhoneCountryCode | undefined => {
  const canonical = toIso3166Alpha2(isoOrAlias);
  if (!canonical) return undefined;
  return PHONE_COUNTRY_CODES.find((row) => row.iso === canonical);
};

/** Normalize a country calling code to '+<1-3 digits>' (e.g. '880', '00880', ' +44 '). */
export const normalizePhoneCountryCode = (
  raw: string | null | undefined,
  fallback = DEFAULT_PHONE_COUNTRY_DIAL,
): string => {
  let trimmed = String(raw ?? '').trim();
  if (!trimmed) return fallback;
  if (trimmed.startsWith('+')) {
    trimmed = trimmed.slice(1);
  } else if (trimmed.startsWith('00')) {
    trimmed = trimmed.slice(2);
  }
  const digits = trimmed.replace(/\D/g, '').replace(/^0+/, '');
  if (!/^[1-9]\d{0,2}$/.test(digits)) {
    return fallback;
  }
  return `+${digits}`;
};

/** Returns true if the value is a strictly formatted ITU-T E.164 phone number (+8801XXXXXXXXX). */
export const isValidE164Phone = (value: string | null | undefined): boolean => {
  if (!value) return false;
  return E164_PHONE_REGEX.test(value.trim());
};

/**
 * Normalize a phone number (local, spaced, 00-prefixed, or +prefixed) to strict ITU-T E.164.
 * Mirrors SQL `public.normalize_e164_phone(p_phone, p_default_country_code)`.
 * Returns `null` for empty or invalid/unparseable numbers.
 */
export const toE164Phone = (
  rawPhone: string | null | undefined,
  defaultCountryDial = DEFAULT_PHONE_COUNTRY_DIAL,
): string | null => {
  let raw = String(rawPhone ?? '').trim();
  if (!raw) return null;

  // Strip optional trunk-prefix notation like "(0)" in "+44 (0) 7904 246157"
  raw = raw.replace(/\(\s*0\s*\)/g, '');

  let candidate: string;
  const allDigits = raw.replace(/\D/g, '');
  if (!allDigits) return null;

  if (raw.startsWith('+')) {
    let digits = raw.slice(1).replace(/\D/g, '');
    if (/^8800[1-9]\d{9}$/.test(digits)) {
      digits = `880${digits.slice(4)}`;
    }
    candidate = `+${digits}`;
  } else if (raw.startsWith('00') && allDigits.length >= 9) {
    let digits = raw.slice(2).replace(/\D/g, '');
    if (/^8800[1-9]\d{9}$/.test(digits)) {
      digits = `880${digits.slice(4)}`;
    }
    candidate = `+${digits}`;
  } else {
    const cc = normalizePhoneCountryCode(defaultCountryDial);
    const ccDigits = cc.slice(1);
    let national: string;
    if (
      allDigits.startsWith(ccDigits)
      && allDigits.length >= ccDigits.length + 6
      && (ccDigits !== '880' || /^8800?[1-9]\d{8,9}$/.test(allDigits))
    ) {
      national = allDigits.slice(ccDigits.length).replace(/^0+/, '');
    } else {
      national = allDigits.replace(/^0+/, '');
    }
    candidate = `${cc}${national}`;
  }

  return E164_PHONE_REGEX.test(candidate) ? candidate : null;
};

/** Distinct dial codes sorted longest-first for unambiguous E.164 prefix splitting. */
const DIAL_CODES_DESC: string[] = Array.from(
  new Set(PHONE_COUNTRY_CODES.map((row) => row.dial)),
).sort((a, b) => b.length - a.length);

export type ParsedE164Phone = {
  phone_country_code: string;
  phone: string;
  e164: string | null;
};

/**
 * Split a stored or displayed phone ('+880 1712345678', '+8801712345678', or '01712345678')
 * into its country calling code, national subscriber digits, and canonical E.164 string.
 */
export const parseE164Phone = (
  raw: string | null | undefined,
  defaultCountryDial = DEFAULT_PHONE_COUNTRY_DIAL,
): ParsedE164Phone => {
  const fallbackDial = normalizePhoneCountryCode(defaultCountryDial);
  const value = String(raw ?? '').trim();
  if (!value) {
    return { phone_country_code: fallbackDial, phone: '', e164: null };
  }

  // Spaced format e.g. '+880 1712345678'
  const spacedMatch = value.match(/^(\+\d{1,3})\s+(.*)$/);
  if (spacedMatch?.[1] && spacedMatch[2] !== undefined) {
    const cc = normalizePhoneCountryCode(spacedMatch[1], fallbackDial);
    const e164 = toE164Phone(spacedMatch[2], cc);
    const national = e164 && e164.startsWith(cc)
      ? e164.slice(cc.length)
      : nationalPhoneDigits(spacedMatch[2]);
    return { phone_country_code: cc, phone: national, e164 };
  }

  // Compact E.164 or 00-prefixed format e.g. '+8801712345678' or '+447904246157'
  const e164 = toE164Phone(value, fallbackDial);
  if (e164) {
    const matchedDial = DIAL_CODES_DESC.find((dial) => e164.startsWith(dial));
    if (matchedDial) {
      return {
        phone_country_code: matchedDial,
        phone: e164.slice(matchedDial.length),
        e164,
      };
    }
  }

  return {
    phone_country_code: fallbackDial,
    phone: nationalPhoneDigits(value),
    e164,
  };
};

export type PhoneCountrySelectOption = {
  label: string;
  value: string;
  dial: string;
  name: string;
  /** ISO 3166-1 alpha-2 country code. */
  iso: string;
};

/** Closed select shows dial only; search/filter uses country name and ISO code too. */
export const phoneCountrySelectOptions: PhoneCountrySelectOption[] = PHONE_COUNTRY_CODES.map(
  (row) => ({
    label: row.dial,
    value: row.dial,
    dial: row.dial,
    name: row.name,
    iso: row.iso,
  }),
);
