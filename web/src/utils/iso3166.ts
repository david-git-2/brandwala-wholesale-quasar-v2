/**
 * ISO 3166-1 alpha-2 country codes and ISO 3166-2:BD subdivision helpers.
 *
 * Canonical reference for country_of_origin, market_code, phone country codes,
 * and Bangladesh division/district subdivision codes.
 */

export const ISO_3166_1_COUNTRIES: Readonly<Record<string, string>> = Object.freeze({
  AD: 'Andorra',
  AE: 'United Arab Emirates',
  AF: 'Afghanistan',
  AG: 'Antigua and Barbuda',
  AI: 'Anguilla',
  AL: 'Albania',
  AM: 'Armenia',
  AO: 'Angola',
  AQ: 'Antarctica',
  AR: 'Argentina',
  AS: 'American Samoa',
  AT: 'Austria',
  AU: 'Australia',
  AW: 'Aruba',
  AX: 'Åland Islands',
  AZ: 'Azerbaijan',
  BA: 'Bosnia and Herzegovina',
  BB: 'Barbados',
  BD: 'Bangladesh',
  BE: 'Belgium',
  BF: 'Burkina Faso',
  BG: 'Bulgaria',
  BH: 'Bahrain',
  BI: 'Burundi',
  BJ: 'Benin',
  BL: 'Saint Barthélemy',
  BM: 'Bermuda',
  BN: 'Brunei Darussalam',
  BO: 'Bolivia',
  BQ: 'Bonaire, Sint Eustatius and Saba',
  BR: 'Brazil',
  BS: 'Bahamas',
  BT: 'Bhutan',
  BV: 'Bouvet Island',
  BW: 'Botswana',
  BY: 'Belarus',
  BZ: 'Belize',
  CA: 'Canada',
  CC: 'Cocos (Keeling) Islands',
  CD: 'Congo, Democratic Republic of the',
  CF: 'Central African Republic',
  CG: 'Congo',
  CH: 'Switzerland',
  CI: "Côte d'Ivoire",
  CK: 'Cook Islands',
  CL: 'Chile',
  CM: 'Cameroon',
  CN: 'China',
  CO: 'Colombia',
  CR: 'Costa Rica',
  CU: 'Cuba',
  CV: 'Cabo Verde',
  CW: 'Curaçao',
  CX: 'Christmas Island',
  CY: 'Cyprus',
  CZ: 'Czechia',
  DE: 'Germany',
  DJ: 'Djibouti',
  DK: 'Denmark',
  DM: 'Dominica',
  DO: 'Dominican Republic',
  DZ: 'Algeria',
  EC: 'Ecuador',
  EE: 'Estonia',
  EG: 'Egypt',
  EH: 'Western Sahara',
  ER: 'Eritrea',
  ES: 'Spain',
  ET: 'Ethiopia',
  FI: 'Finland',
  FJ: 'Fiji',
  FK: 'Falkland Islands (Malvinas)',
  FM: 'Micronesia',
  FO: 'Faroe Islands',
  FR: 'France',
  GA: 'Gabon',
  GB: 'United Kingdom',
  GD: 'Grenada',
  GE: 'Georgia',
  GF: 'French Guiana',
  GG: 'Guernsey',
  GH: 'Ghana',
  GI: 'Gibraltar',
  GL: 'Greenland',
  GM: 'Gambia',
  GN: 'Guinea',
  GP: 'Guadeloupe',
  GQ: 'Equatorial Guinea',
  GR: 'Greece',
  GS: 'South Georgia and the South Sandwich Islands',
  GT: 'Guatemala',
  GU: 'Guam',
  GW: 'Guinea-Bissau',
  GY: 'Guyana',
  HK: 'Hong Kong',
  HM: 'Heard Island and McDonald Islands',
  HN: 'Honduras',
  HR: 'Croatia',
  HT: 'Haiti',
  HU: 'Hungary',
  ID: 'Indonesia',
  IE: 'Ireland',
  IL: 'Israel',
  IM: 'Isle of Man',
  IN: 'India',
  IO: 'British Indian Ocean Territory',
  IQ: 'Iraq',
  IR: 'Iran',
  IS: 'Iceland',
  IT: 'Italy',
  JE: 'Jersey',
  JM: 'Jamaica',
  JO: 'Jordan',
  JP: 'Japan',
  KE: 'Kenya',
  KG: 'Kyrgyzstan',
  KH: 'Cambodia',
  KI: 'Kiribati',
  KM: 'Comoros',
  KN: 'Saint Kitts and Nevis',
  KP: 'North Korea',
  KR: 'South Korea',
  KW: 'Kuwait',
  KY: 'Cayman Islands',
  KZ: 'Kazakhstan',
  LA: "Lao People's Democratic Republic",
  LB: 'Lebanon',
  LC: 'Saint Lucia',
  LI: 'Liechtenstein',
  LK: 'Sri Lanka',
  LR: 'Liberia',
  LS: 'Lesotho',
  LT: 'Lithuania',
  LU: 'Luxembourg',
  LV: 'Latvia',
  LY: 'Libya',
  MA: 'Morocco',
  MC: 'Monaco',
  MD: 'Moldova',
  ME: 'Montenegro',
  MF: 'Saint Martin (French part)',
  MG: 'Madagascar',
  MH: 'Marshall Islands',
  MK: 'North Macedonia',
  ML: 'Mali',
  MM: 'Myanmar',
  MN: 'Mongolia',
  MO: 'Macao',
  MP: 'Northern Mariana Islands',
  MQ: 'Martinique',
  MR: 'Mauritania',
  MS: 'Montserrat',
  MT: 'Malta',
  MU: 'Mauritius',
  MV: 'Maldives',
  MW: 'Malawi',
  MX: 'Mexico',
  MY: 'Malaysia',
  MZ: 'Mozambique',
  NA: 'Namibia',
  NC: 'New Caledonia',
  NE: 'Niger',
  NF: 'Norfolk Island',
  NG: 'Nigeria',
  NI: 'Nicaragua',
  NL: 'Netherlands',
  NO: 'Norway',
  NP: 'Nepal',
  NR: 'Nauru',
  NU: 'Niue',
  NZ: 'New Zealand',
  OM: 'Oman',
  PA: 'Panama',
  PE: 'Peru',
  PF: 'French Polynesia',
  PG: 'Papua New Guinea',
  PH: 'Philippines',
  PK: 'Pakistan',
  PL: 'Poland',
  PM: 'Saint Pierre and Miquelon',
  PN: 'Pitcairn',
  PR: 'Puerto Rico',
  PS: 'Palestine',
  PT: 'Portugal',
  PW: 'Palau',
  PY: 'Paraguay',
  QA: 'Qatar',
  RE: 'Réunion',
  RO: 'Romania',
  RS: 'Serbia',
  RU: 'Russian Federation',
  RW: 'Rwanda',
  SA: 'Saudi Arabia',
  SB: 'Solomon Islands',
  SC: 'Seychelles',
  SD: 'Sudan',
  SE: 'Sweden',
  SG: 'Singapore',
  SH: 'Saint Helena, Ascension and Tristan da Cunha',
  SI: 'Slovenia',
  SJ: 'Svalbard and Jan Mayen',
  SK: 'Slovakia',
  SL: 'Sierra Leone',
  SM: 'San Marino',
  SN: 'Senegal',
  SO: 'Somalia',
  SR: 'Suriname',
  SS: 'South Sudan',
  ST: 'Sao Tome and Principe',
  SV: 'El Salvador',
  SX: 'Sint Maarten (Dutch part)',
  SY: 'Syrian Arab Republic',
  SZ: 'Eswatini',
  TC: 'Turks and Caicos Islands',
  TD: 'Chad',
  TF: 'French Southern Territories',
  TG: 'Togo',
  TH: 'Thailand',
  TJ: 'Tajikistan',
  TK: 'Tokelau',
  TL: 'Timor-Leste',
  TM: 'Turkmenistan',
  TN: 'Tunisia',
  TO: 'Tonga',
  TR: 'Türkiye',
  TT: 'Trinidad and Tobago',
  TV: 'Tuvalu',
  TW: 'Taiwan',
  TZ: 'Tanzania',
  UA: 'Ukraine',
  UG: 'Uganda',
  UM: 'United States Minor Outlying Islands',
  US: 'United States',
  UY: 'Uruguay',
  UZ: 'Uzbekistan',
  VA: 'Holy See',
  VC: 'Saint Vincent and the Grenadines',
  VE: 'Venezuela',
  VG: 'Virgin Islands (British)',
  VI: 'Virgin Islands (U.S.)',
  VN: 'Viet Nam',
  VU: 'Vanuatu',
  WF: 'Wallis and Futuna',
  WS: 'Samoa',
  YE: 'Yemen',
  YT: 'Mayotte',
  ZA: 'South Africa',
  ZM: 'Zambia',
  ZW: 'Zimbabwe',
});

/** Common non-ISO aliases, legacy names, and supplier-feed variants -> ISO 3166-1 alpha-2. */
const ISO_3166_1_ALIASES: Readonly<Record<string, string>> = Object.freeze({
  UK: 'GB',
  'U.K.': 'GB',
  'GREAT BRITAIN': 'GB',
  BRITAIN: 'GB',
  ENGLAND: 'GB',
  SCOTLAND: 'GB',
  WALES: 'GB',
  'NORTHERN IRELAND': 'GB',
  'UNITED KINGDOM OF GREAT BRITAIN AND NORTHERN IRELAND': 'GB',
  USA: 'US',
  'U.S.A.': 'US',
  'U.S.': 'US',
  'UNITED STATES OF AMERICA': 'US',
  AMERICA: 'US',
  UAE: 'AE',
  'U.A.E.': 'AE',
  KOREA: 'KR',
  'KOREA, REPUBLIC OF': 'KR',
  'REPUBLIC OF KOREA': 'KR',
  'KOREA (SOUTH)': 'KR',
  'KOREA, SOUTH': 'KR',
  'KOREA (NORTH)': 'KP',
  'KOREA, NORTH': 'KP',
  "DEMOCRATIC PEOPLE'S REPUBLIC OF KOREA": 'KP',
  PRC: 'CN',
  'P.R.C.': 'CN',
  "PEOPLE'S REPUBLIC OF CHINA": 'CN',
  'PEOPLES REPUBLIC OF CHINA': 'CN',
  HOLLAND: 'NL',
  'CZECH REPUBLIC': 'CZ',
  TURKEY: 'TR',
  TURKIYE: 'TR',
  RUSSIA: 'RU',
  VIETNAM: 'VN',
  MACAU: 'MO',
  SYRIA: 'SY',
  LAOS: 'LA',
  BRUNEI: 'BN',
  BURMA: 'MM',
  SWAZILAND: 'SZ',
  'CAPE VERDE': 'CV',
  'IVORY COAST': 'CI',
  'COTE DIVOIRE': 'CI',
  "COTE D'IVOIRE": 'CI',
  BOSNIA: 'BA',
  'REPUBLIC OF IRELAND': 'IE',
  'SLOVAK REPUBLIC': 'SK',
  'STATE OF PALESTINE': 'PS',
  'CHINESE TAIPEI': 'TW',
  'TAIWAN, PROVINCE OF CHINA': 'TW',
  'HONG KONG SAR': 'HK',
});

const COUNTRY_NAME_TO_ISO: ReadonlyMap<string, string> = (() => {
  const map = new Map<string, string>();
  for (const [code, name] of Object.entries(ISO_3166_1_COUNTRIES)) {
    map.set(name.toUpperCase(), code);
  }
  for (const [alias, code] of Object.entries(ISO_3166_1_ALIASES)) {
    map.set(alias.toUpperCase(), code);
  }
  return map;
})();

/** Official ISO 3166-2:BD pattern: divisions BD-A..BD-H or districts BD-01..BD-64. */
export const ISO_3166_2_BD_DIVISION_PATTERN = /^BD-[A-H]$/;
export const ISO_3166_2_BD_DISTRICT_PATTERN = /^BD-(?:0[1-9]|[1-5][0-9]|6[0-4])$/;
export const ISO_3166_2_BD_PATTERN = /^BD-(?:[A-H]|0[1-9]|[1-5][0-9]|6[0-4])$/;

/** Returns true if the input is an officially assigned ISO 3166-1 alpha-2 code. */
export function isIso3166Alpha2(value: string | null | undefined): boolean {
  if (typeof value !== 'string') return false;
  const code = value.trim().toUpperCase();
  return code.length === 2 && Object.prototype.hasOwnProperty.call(ISO_3166_1_COUNTRIES, code);
}

/** Returns true if the input is a valid ISO 3166-2:BD division or district code. */
export function isIso3166_2BDCode(value: string | null | undefined): boolean {
  if (typeof value !== 'string') return false;
  return ISO_3166_2_BD_PATTERN.test(value.trim().toUpperCase());
}

/**
 * Resolves an ISO 3166-1 alpha-2 code, common alias (e.g. 'UK' -> 'GB', 'USA' -> 'US'),
 * or English country name (e.g. 'United Kingdom' -> 'GB', 'Bangladesh' -> 'BD')
 * to its canonical uppercase ISO 3166-1 alpha-2 code, or null if unrecognized.
 */
export function toIso3166Alpha2(value: string | null | undefined): string | null {
  if (typeof value !== 'string') return null;
  const cleaned = value.trim().replace(/\s+/g, ' ');
  if (!cleaned) return null;

  const upper = cleaned.toUpperCase();
  if (upper.length === 2 && Object.prototype.hasOwnProperty.call(ISO_3166_1_COUNTRIES, upper)) {
    return upper;
  }

  return COUNTRY_NAME_TO_ISO.get(upper) ?? null;
}

/** Returns the official English short name for an ISO 3166-1 alpha-2 code (or alias). */
export function getIso3166CountryName(value: string | null | undefined): string | null {
  const code = toIso3166Alpha2(value);
  return code ? (ISO_3166_1_COUNTRIES[code] ?? null) : null;
}

/**
 * Normalizes a supplier/product country_of_origin field to ISO 3166-1 alpha-2 when
 * recognized; falls back to trimmed text for non-country values (e.g. 'EU', 'Various'),
 * or null when blank.
 */
export function normalizeCountryOfOrigin(value: string | null | undefined): string | null {
  if (typeof value !== 'string') return null;
  const trimmed = value.trim();
  if (!trimmed) return null;
  return toIso3166Alpha2(trimmed) ?? trimmed;
}

/**
 * Normalizes a market_code (e.g. 'uk' -> 'GB', ' bd ' -> 'BD', 'United Kingdom' -> 'GB')
 * to uppercase ISO 3166-1 alpha-2 when recognized, or trimmed uppercase otherwise.
 */
export function normalizeMarketCode(value: string | null | undefined): string | null {
  if (typeof value !== 'string') return null;
  const trimmed = value.trim();
  if (!trimmed) return null;
  return toIso3166Alpha2(trimmed) ?? trimmed.toUpperCase();
}
