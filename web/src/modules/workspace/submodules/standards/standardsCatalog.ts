export type StandardComplianceStatus = 'completed' | 'partial';

export type StandardSvgKey =
  | 'owasp'
  | 'fx'
  | 'currency'
  | 'calendar'
  | 'phone'
  | 'barcode'
  | 'wcag'
  | 'units'
  | 'globe'
  | 'warehouse'
  | 'privacy'
  | 'locale'
  | 'semver';

export interface StandardCheckItem {
  label: string;
  done: boolean;
}

export interface SystemStandardEntry {
  id: string;
  domain: string;
  name: string;
  summary: string;
  svgKey: StandardSvgKey;
  status: StandardComplianceStatus;
  statusLabel: string;
  progress: number;
  checklist: StandardCheckItem[];
  lastUpdated?: string;
}

export const SYSTEM_STANDARDS: readonly SystemStandardEntry[] = [
  {
    id: 'STD-01',
    domain: 'Security',
    name: 'OWASP ASVS Level 2',
    summary: 'Strict company data isolation, protected APIs, and tamper-proof audit logs.',
    svgKey: 'owasp',
    status: 'completed',
    statusLabel: 'Compliant',
    progress: 100,
    lastUpdated: '2026-12-30',
    checklist: [
      { label: 'Company-level access isolation verified across database tables', done: true },
      { label: 'All server endpoints protected against unauthorized access', done: true },
      { label: 'Tamper-proof audit trail for permissions, admin actions & voids', done: true },
      { label: 'Automated security compliance tests passing', done: true },
    ],
  },
  {
    id: 'STD-02',
    domain: 'Finance',
    name: 'IAS 21 (IFRS) — Foreign Currency',
    summary: 'Multi-currency booking & settlement rates (BDT / GBP / EUR / USD), realized FX gain/loss, and unrealized revaluation.',
    svgKey: 'fx',
    status: 'completed',
    statusLabel: 'Compliant',
    progress: 100,
    lastUpdated: '2026-12-30',
    checklist: [
      { label: 'Immutable booking & transaction exchange rates stamped at bill issue', done: true },
      { label: 'Realized FX gain/loss tracked on cash & credit-note settlements', done: true },
      { label: 'Unrealized FX revaluation on open AR/AP bills & cash bundles', done: true },
      { label: 'Automated IAS 21 pgTAP compliance tests passing (14/14)', done: true },
    ],
  },
  {
    id: 'STD-03',
    domain: 'Data',
    name: 'ISO 4217 — Currency Codes',
    summary: 'Standard 3-letter currency codes, minor-unit rounding (0/2/3 decimals), and unified symbol registry.',
    svgKey: 'currency',
    status: 'completed',
    statusLabel: 'Compliant',
    progress: 100,
    lastUpdated: '2026-12-30',
    checklist: [
      { label: 'ISO 4217 code & minor_units constraints enforced on global_currencies', done: true },
      { label: 'Per-currency minor-unit rounding (0/2/3 decimals) in SQL & frontend', done: true },
      { label: 'Single currency symbol & formatting registry hydrated from DB', done: true },
      { label: 'Automated ISO 4217 pgTAP & Vitest compliance tests passing', done: true },
    ],
  },
  {
    id: 'STD-04',
    domain: 'Data',
    name: 'ISO 8601 — Dates & Timezones',
    summary: 'Canonical YYYY-MM-DD / RFC 3339 formatting with Asia/Dhaka (+06:00) reporting boundaries.',
    svgKey: 'calendar',
    status: 'completed',
    statusLabel: 'Compliant',
    progress: 100,
    lastUpdated: '2026-12-30',
    checklist: [
      { label: 'Timezone-safe timestamptz / date storage across all records', done: true },
      { label: 'Shared ISO 8601 dateTime.ts helpers (YYYY-MM-DD & YYYY-MM-DD HH:mm in Asia/Dhaka)', done: true },
      { label: 'Asia/Dhaka (+06:00) calendar-date boundaries in SQL reporting RPCs & UI presets', done: true },
      { label: 'ISO 8601 / RFC 3339 CSV/Excel exports & timezone-aware Python UTC timestamps', done: true },
    ],
  },
  {
    id: 'STD-05',
    domain: 'Data',
    name: 'ITU-T E.164 — Phone Numbers',
    summary: 'Strict E.164 (+8801XXXXXXXXX) normalization on write and tenant-scoped deduplication across all party phones.',
    svgKey: 'phone',
    status: 'completed',
    statusLabel: 'Compliant',
    progress: 100,
    lastUpdated: '2026-12-30',
    checklist: [
      { label: 'Country dial-code selector and shared E.164 TypeScript helpers (phoneCountryCodes.ts)', done: true },
      { label: 'DB-level E.164 normalization triggers & CHECK constraints across profiles, vendors, cargo, investors, and invoice brands', done: true },
      { label: 'Canonical phone_e164 deduplication indexes & conflict checks across all equivalent input formats', done: true },
    ],
  },
  {
    id: 'STD-06',
    domain: 'Warehouse',
    name: 'GS1 / GTIN & Code 128 Barcodes',
    summary: 'Barcode label printing and scanner lookup across products and stock.',
    svgKey: 'barcode',
    status: 'partial',
    statusLabel: 'In Progress',
    progress: 35,
    checklist: [
      { label: 'Barcode printing and scanner lookup in warehouse', done: true },
      { label: 'Separate retail GTIN from internal lot/bin codes', done: false },
    ],
  },
  {
    id: 'STD-07',
    domain: 'Accessibility',
    name: 'WCAG 2.1 / 2.2 Level AA',
    summary:
      'Contrast gates, keyboard navigation, overlay focus trapping, accessible icon labels, and live error announcements.',
    svgKey: 'wcag',
    status: 'completed',
    statusLabel: 'Compliant',
    progress: 100,
    lastUpdated: '2026-12-30',
    checklist: [
      { label: 'Automated light & dark mode contrast checks passing (check:contrast)', done: true },
      { label: 'Keyboard navigation, skip-to-content, focus trapping & restoration', done: true },
      { label: '100% aria-label coverage on icon-only controls & error alert announcements (check:a11y)', done: true },
    ],
  },
  {
    id: 'STD-08',
    domain: 'Data',
    name: 'ISO 80000-1 — Units of Measure',
    summary: 'Protected metric units reference table for product and parcel weights.',
    svgKey: 'units',
    status: 'partial',
    statusLabel: 'In Progress',
    progress: 25,
    checklist: [
      { label: 'System units reference table in place', done: true },
      { label: 'Consistent weight unit storage across shipments & catalog', done: false },
    ],
  },
  {
    id: 'STD-09',
    domain: 'Data',
    name: 'ISO 3166 — Country & Region Codes',
    summary: 'Standard ISO 3166-1 alpha-2 country codes (BD, GB) and ISO 3166-2:BD division/district codes.',
    svgKey: 'globe',
    status: 'completed',
    statusLabel: 'Compliant',
    progress: 100,
    lastUpdated: '2026-12-30',
    checklist: [
      { label: 'Canonical ISO 3166-1 alpha-2 country normalizers across web & Python syncs', done: true },
      { label: 'Bangladesh divisions (BD-A–BD-H) & districts (BD-01–BD-64) aligned with ISO 3166-2', done: true },
      { label: 'Automated ISO 3166 Vitest & Python compliance tests passing', done: true },
    ],
  },
  {
    id: 'STD-10',
    domain: 'Finance',
    name: 'IAS 2 (IFRS) — Inventory Valuation',
    summary: 'Shipment landed-cost locking and proxy-purchase costing.',
    svgKey: 'warehouse',
    status: 'partial',
    statusLabel: 'In Progress',
    progress: 50,
    checklist: [
      { label: 'Shipment landed cost lock & stamping active', done: true },
      { label: 'Reconcile damaged & lost stock write-offs with books', done: false },
    ],
  },
  {
    id: 'STD-11',
    domain: 'Privacy',
    name: 'GDPR — Data Protection Hygiene',
    summary: 'Token masking in server responses and minimized personal data exposure.',
    svgKey: 'privacy',
    status: 'partial',
    statusLabel: 'In Progress',
    progress: 35,
    checklist: [
      { label: 'Sensitive push tokens masked in server responses', done: true },
      { label: 'Audit log payloads & add customer anonymization flow', done: false },
    ],
  },
  {
    id: 'STD-12',
    domain: 'Localization',
    name: 'BCP 47 — Language & Locale Tags',
    summary: 'Bilingual English (en-US) and Bengali (bn) interface switcher.',
    svgKey: 'locale',
    status: 'partial',
    statusLabel: 'In Progress',
    progress: 60,
    checklist: [
      { label: 'English & Bengali language switcher persisted per user', done: true },
      { label: 'Formalize bn-BD locale & formatting conventions', done: false },
    ],
  },
  {
    id: 'STD-13',
    domain: 'Engineering',
    name: 'SemVer — Release Versioning',
    summary: 'Semantic versioning tracked for both API and App deployments.',
    svgKey: 'semver',
    status: 'partial',
    statusLabel: 'In Progress',
    progress: 70,
    checklist: [
      { label: 'Semantic versions tracked for API and App releases', done: true },
      { label: 'Automated release notes from commits', done: false },
    ],
  },
];
