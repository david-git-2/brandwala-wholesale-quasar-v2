export type EntryKind = 'cheque' | 'cash_reminder';
export type ChequeStatus = 'in_hand' | 'submitted' | 'cashed' | 'bounced' | 'cancelled';
export type ReminderStatus = 'scheduled' | 'rescheduled' | 'not_fulfilled' | 'collected' | 'cancelled';
export type CollectionLogStatus = ChequeStatus | ReminderStatus;
export type InstrumentType = 'cheque' | 'pay_order' | 'beftn' | 'deposit_slip';
export type ReminderAction = 'call' | 'visit';
export type CollectionLogTab = 'today_overdue' | 'uncashed_cheques' | 'all' | 'daily_log';
export type DatePreset = 'today' | 'yesterday' | 'last_7_days' | 'custom';
export type AllDatePreset = 'all_time' | 'this_week' | 'this_month' | 'custom';

export interface CollectionLogItem {
  id: number;
  tenant_id: number;
  entry_kind: EntryKind;
  status: CollectionLogStatus;
  profile_id: number | null;
  profile_name?: string | null;
  profile_phone?: string | null;
  external_name: string | null;
  external_phone: string | null;
  currency_code: string;
  expected_amount: number | null;
  collected_amount: number | null;
  instrument_type: InstrumentType | null;
  cheque_number: string | null;
  bank_name: string | null;
  cheque_date: string | null;
  submitted_at?: string | null;
  reminder_action: ReminderAction | null;
  scheduled_date: string | null;
  collection_method: string | null;
  collected_at: string | null;
  deposit_pays_id: number | null;
  payment_pays_id: number | null;
  parent_log_id?: number | null;
  attempt_count?: number;
  notes: string | null;
  created_at?: string;
}

export interface CollectionLogCursor {
  sort_date: string;
  id: number;
}

export interface CollectionLogPageResponse {
  items: CollectionLogItem[];
  has_more: boolean;
  next_cursor: CollectionLogCursor | null;
}

export interface DailyCollectionLogResponse {
  from_date: string;
  to_date: string;
  total_collected: number;
  items: CollectionLogItem[];
}

export interface CollectionLogDashboardSummary {
  as_of_date: string;
  overdue: number;
  yesterday: number;
  today: number;
  tomorrow: number;
}

export interface CreateCollectionLogInput {
  entry_kind: EntryKind;
  profile_id: number | null;
  external_name: string | null;
  external_phone?: string | null;
  expected_amount: number | null;
  instrument_type?: InstrumentType | null;
  cheque_number?: string | null;
  bank_name?: string | null;
  cheque_date?: string | null;
  reminder_action?: ReminderAction | null;
  scheduled_date?: string | null;
  notes?: string | null;
}

export const INSTRUMENT_TYPE_OPTIONS: Array<{
  value: InstrumentType;
  label: string;
  hint: string;
}> = [
  { value: 'cheque', label: 'Cheque', hint: 'Post-dated or clearing bank cheque' },
  { value: 'pay_order', label: 'Pay Order', hint: 'Bank-guaranteed payment order' },
  { value: 'beftn', label: 'BEFTN', hint: '1–2 business day inter-bank transfer' },
  { value: 'deposit_slip', label: 'Deposit Slip', hint: 'Cash/cheque deposited at bank counter awaiting verification' },
];

export const COLLECTION_METHOD_OPTIONS: Array<{
  value: string;
  label: string;
  hint: string;
}> = [
  { value: 'cash', label: 'Cash', hint: 'Physical cash collected in hand' },
  { value: 'bkash', label: 'bKash', hint: 'bKash mobile financial service' },
  { value: 'nagad', label: 'Nagad', hint: 'Nagad mobile financial service' },
  { value: 'rocket', label: 'Rocket', hint: 'DBBL Rocket mobile banking' },
  { value: 'upay', label: 'Upay', hint: 'Upay mobile financial service' },
  { value: 'bank_transfer', label: 'Bank Transfer', hint: 'Direct intra-bank or online transfer' },
  { value: 'rtgs', label: 'RTGS', hint: 'High-value same-day inter-bank settlement' },
  { value: 'npsb', label: 'NPSB', hint: 'Instant inter-bank transfer via NPSB' },
];

export function todayYmd(): string {
  const now = new Date();
  const y = now.getFullYear();
  const m = String(now.getMonth() + 1).padStart(2, '0');
  const d = String(now.getDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

export function isValidYmd(value: string): boolean {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const [y, m, d] = value.split('-').map(Number);
  if (!y || !m || !d) return false;
  const dt = new Date(y, m - 1, d);
  return dt.getFullYear() === y && dt.getMonth() === m - 1 && dt.getDate() === d;
}

export function validateCreateCollectionLog(input: CreateCollectionLogInput): string | null {
  const hasProfile = input.profile_id !== null && input.profile_id > 0;
  const hasExternal = typeof input.external_name === 'string' && input.external_name.trim().length > 0;
  if (!hasProfile && !hasExternal) {
    return 'Select a customer profile or enter an external contact name.';
  }
  if (input.expected_amount !== null && (!Number.isFinite(input.expected_amount) || input.expected_amount <= 0)) {
    return 'Expected amount must be greater than 0.';
  }
  if (input.entry_kind === 'cheque') {
    if (!input.instrument_type) return 'Instrument type is required.';
    if (!input.cheque_number?.trim()) return 'Cheque / reference number is required.';
    if (!input.bank_name?.trim()) return 'Bank name is required.';
    if (!input.cheque_date || !isValidYmd(input.cheque_date)) return 'Valid cheque date (YYYY-MM-DD) is required.';
    if (input.expected_amount === null) return 'Expected amount is required for pending instruments.';
  }
  if (input.entry_kind === 'cash_reminder') {
    if (!input.reminder_action) return 'Reminder action (call or visit) is required.';
    if (!input.scheduled_date || !isValidYmd(input.scheduled_date)) return 'Valid scheduled date (YYYY-MM-DD) is required.';
  }
  return null;
}

export function isDueOrOverdue(item: CollectionLogItem, today: string): boolean {
  if (item.entry_kind === 'cheque') {
    return (
      (item.status === 'in_hand' || item.status === 'submitted')
      && item.cheque_date !== null
      && item.cheque_date <= today
    );
  }
  return (
    (item.status === 'scheduled' || item.status === 'rescheduled')
    && item.scheduled_date !== null
    && item.scheduled_date <= today
  );
}

export function computePartialRemainder(expectedAmount: number | null, collectedAmount: number): number | null {
  if (expectedAmount === null) return null;
  const diff = Math.round((expectedAmount - collectedAmount) * 10000) / 10000;
  return diff > 0 ? diff : null;
}

export function getCollectionLogInvalidationKeys(tenantId: number): readonly (readonly unknown[])[] {
  return [
    ['collection-logs', tenantId],
    ['daily-collection-log', tenantId],
    ['cashbook', tenantId],
    ['bills', tenantId],
  ];
}

function shiftYmd(baseYmd: string, deltaDays: number): string {
  const [y, m, d] = baseYmd.split('-').map(Number);
  const dt = new Date(Date.UTC(y!, m! - 1, d! + deltaDays));
  return dt.toISOString().slice(0, 10);
}

export function resolveDatePreset(
  preset: DatePreset,
  today: string,
  customFrom?: string,
  customTo?: string,
): { from: string; to: string } {
  if (preset === 'today') return { from: today, to: today };
  if (preset === 'yesterday') {
    const y = shiftYmd(today, -1);
    return { from: y, to: y };
  }
  if (preset === 'last_7_days') {
    return { from: shiftYmd(today, -6), to: today };
  }
  const from = customFrom ?? today;
  const to = customTo ?? today;
  return from <= to ? { from, to } : { from: to, to: from };
}

export function resolveAllDatePreset(
  preset: AllDatePreset,
  today: string,
  customFrom?: string,
  customTo?: string,
): { from: string | null; to: string | null } {
  if (preset === 'all_time') return { from: null, to: null };
  if (preset === 'this_week') {
    const [y, m, d] = today.split('-').map(Number);
    const dt = new Date(Date.UTC(y!, m! - 1, d!));
    const day = dt.getUTCDay(); // 0=Sun..6=Sat
    const mondayOffset = day === 0 ? -6 : 1 - day;
    const from = shiftYmd(today, mondayOffset);
    const to = shiftYmd(from, 6);
    return { from, to };
  }
  if (preset === 'this_month') {
    const [y, m] = today.split('-').map(Number);
    const from = `${y}-${String(m).padStart(2, '0')}-01`;
    const lastDay = new Date(Date.UTC(y!, m!, 0)).getUTCDate();
    const to = `${y}-${String(m).padStart(2, '0')}-${String(lastDay).padStart(2, '0')}`;
    return { from, to };
  }
  const from = customFrom ?? today;
  const to = customTo ?? today;
  return from <= to ? { from, to } : { from: to, to: from };
}

export const COLLECTION_STATUS_LABELS: Record<string, string> = {
  in_hand: 'In Hand',
  submitted: 'Submitted',
  cashed: 'Cashed',
  bounced: 'Bounced',
  scheduled: 'Scheduled',
  rescheduled: 'Rescheduled',
  not_fulfilled: 'Not Fulfilled',
  collected: 'Collected',
  cancelled: 'Cancelled',
};

export function formatCollectionStatusLabel(status: string): string {
  return COLLECTION_STATUS_LABELS[status] ?? status;
}

export function diffYmdDays(fromYmd: string, toYmd: string): number {
  const [fy, fm, fd] = fromYmd.split('-').map(Number);
  const [ty, tm, td] = toYmd.split('-').map(Number);
  const msPerDay = 86_400_000;
  return Math.round((Date.UTC(ty!, tm! - 1, td!) - Date.UTC(fy!, fm! - 1, fd!)) / msPerDay);
}

export function getCollectionDueTimingBadge(
  row: CollectionLogItem,
  today: string = todayYmd(),
): { status: string; label: string } | null {
  if (row.status === 'cashed' || row.status === 'collected' || row.status === 'bounced' || row.status === 'cancelled') {
    return null;
  }
  const targetDate = row.entry_kind === 'cheque' ? row.cheque_date : row.scheduled_date;
  if (!targetDate) return null;
  const days = diffYmdDays(today, targetDate);
  if (days < 0) {
    return { status: 'overdue', label: `${Math.abs(days)}d late` };
  }
  if (days === 0) {
    return { status: 'pending', label: 'Today' };
  }
  return { status: 'scheduled', label: `${days}d left` };
}
