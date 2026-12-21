export type WireframeTone = 'success' | 'warning' | 'error' | 'info' | 'neutral';

export interface BentoChipItem {
  key: string;
  label: string;
  count: number;
  tone: WireframeTone;
  group: 'primary' | 'secondary';
}

export interface BentoPersonAmountItem {
  id: string;
  person: string;
  statusLabel: 'Full due' | 'Partially paid';
  dueAmount: string;
  tone: WireframeTone;
}

export interface BentoCardMock {
  id: string;
  title: string;
  icon: string;
  attentionTotal?: number | string;
  attentionLabel?: string;
  subNote?: string;
  rightVisual?:
    | 'total'
    | 'state_svg'
    | 'ship_total'
    | 'person_amounts'
    | 'split_bar'
    | 'stock_ring'
    | 'task_bars';
  tall?: boolean;
  span?: 3 | 4 | 5 | 6;
  secondaryPrefix?: string;
  chips: readonly BentoChipItem[];
  personRows?: readonly BentoPersonAmountItem[];
}

export const DASHBOARD_BENTO_CARDS: readonly BentoCardMock[] = [
  {
    id: 'collection_log',
    title: 'Collection Log',
    icon: 'ph ph-notebook',
    rightVisual: 'state_svg',
    tall: true,
    span: 4,
    chips: [
      { key: 'overdue', label: 'Overdue', count: 2, tone: 'error', group: 'primary' },
      { key: 'yesterday', label: 'Yesterday', count: 1, tone: 'warning', group: 'primary' },
      { key: 'today', label: 'Today', count: 4, tone: 'info', group: 'primary' },
      { key: 'tomorrow', label: 'Tomorrow', count: 3, tone: 'neutral', group: 'primary' },
    ],
  },
  {
    id: 'orders',
    title: 'Orders',
    icon: 'ph ph-receipt',
    rightVisual: 'total',
    span: 4,
    attentionTotal: 0,
    attentionLabel: 'Need attention',
    subNote: '+0 with customer',
    secondaryPrefix: 'Awaiting',
    chips: [
      { key: 'submitted', label: 'Submitted', count: 0, tone: 'warning', group: 'primary' },
      { key: 'countered', label: 'Countered', count: 0, tone: 'error', group: 'primary' },
      { key: 'confirmed', label: 'Confirmed', count: 0, tone: 'info', group: 'primary' },
      { key: 'priced', label: 'Offer sent', count: 0, tone: 'neutral', group: 'secondary' },
      { key: 'final_offered', label: 'Final offer', count: 0, tone: 'neutral', group: 'secondary' },
    ],
  },
  {
    id: 'dropship_orders',
    title: 'Dropship Orders',
    icon: 'ph ph-package',
    rightVisual: 'total',
    span: 4,
    attentionTotal: 0,
    attentionLabel: 'In pipeline',
    subNote: '+0 awaiting payout',
    secondaryPrefix: 'Post-delivery',
    chips: [
      { key: 'confirmed', label: 'Confirmed', count: 0, tone: 'info', group: 'primary' },
      { key: 'processing', label: 'Processing', count: 0, tone: 'warning', group: 'primary' },
      { key: 'ready_for_pickup', label: 'Ready', count: 0, tone: 'success', group: 'primary' },
      { key: 'shipped', label: 'Shipped', count: 0, tone: 'info', group: 'primary' },
      { key: 'delivered', label: 'Delivered', count: 0, tone: 'neutral', group: 'secondary' },
      { key: 'returned', label: 'Returned', count: 0, tone: 'error', group: 'secondary' },
    ],
  },
  {
    id: 'shipments',
    title: 'Shipments',
    icon: 'ph ph-boat',
    rightVisual: 'ship_total',
    span: 4,
    attentionTotal: 5,
    attentionLabel: 'Total',
    chips: [
      { key: 'draft', label: 'Draft', count: 2, tone: 'warning', group: 'primary' },
      { key: 'in_transit', label: 'In transit', count: 3, tone: 'info', group: 'primary' },
    ],
  },
  {
    id: 'ar_bills_unpaid',
    title: 'Unpaid AR Bills',
    icon: 'ph ph-file-text',
    rightVisual: 'person_amounts',
    span: 4,
    attentionTotal: 4,
    attentionLabel: 'Unpaid bills',
    subNote: '৳ 2,47,400',
    chips: [],
    personRows: [
      {
        id: 'ar-1',
        person: 'Chittagong Mart',
        statusLabel: 'Full due',
        dueAmount: '৳ 1,20,000',
        tone: 'error',
      },
      {
        id: 'ar-2',
        person: 'Dhaka Style House',
        statusLabel: 'Full due',
        dueAmount: '৳ 84,500',
        tone: 'warning',
      },
      {
        id: 'ar-3',
        person: 'Mirpur Fashion Hub',
        statusLabel: 'Partially paid',
        dueAmount: '৳ 28,000',
        tone: 'info',
      },
      {
        id: 'ar-4',
        person: 'Sylhet Vogue',
        statusLabel: 'Partially paid',
        dueAmount: '৳ 14,900',
        tone: 'info',
      },
    ],
  },
  {
    id: 'ap_bills_unpaid',
    title: 'Unpaid AP Bills',
    icon: 'ph ph-receipt-x',
    rightVisual: 'person_amounts',
    span: 4,
    attentionTotal: 3,
    attentionLabel: 'Unpaid bills',
    subNote: '৳ 1,85,000',
    chips: [],
    personRows: [
      {
        id: 'ap-1',
        person: 'SkyLine Freight',
        statusLabel: 'Full due',
        dueAmount: '৳ 95,000',
        tone: 'error',
      },
      {
        id: 'ap-2',
        person: 'Guangzhou Textile Co.',
        statusLabel: 'Partially paid',
        dueAmount: '৳ 58,000',
        tone: 'info',
      },
      {
        id: 'ap-3',
        person: 'Apex Packaging BD',
        statusLabel: 'Full due',
        dueAmount: '৳ 32,000',
        tone: 'warning',
      },
    ],
  },
  {
    id: 'proxy_purchase',
    title: 'Proxy Purchase',
    icon: 'ph ph-bag',
    rightVisual: 'split_bar',
    span: 3,
    attentionTotal: 11,
    attentionLabel: 'Active',
    chips: [
      { key: 'requests', label: 'Requests', count: 4, tone: 'warning', group: 'primary' },
      { key: 'in_flight', label: 'In flight', count: 7, tone: 'info', group: 'primary' },
    ],
  },
  {
    id: 'unsold_stock',
    title: 'Unsold Stock',
    icon: 'ph ph-warehouse',
    rightVisual: 'stock_ring',
    span: 5,
    attentionTotal: '1,465',
    attentionLabel: 'Total pcs',
    subNote: '৳ 18,40,000 value',
    chips: [
      { key: 'available', label: 'Available', count: 1240, tone: 'success', group: 'primary' },
      { key: 'reserved', label: 'Reserved', count: 180, tone: 'info', group: 'primary' },
      { key: 'qc_hold', label: 'QC hold', count: 45, tone: 'warning', group: 'primary' },
    ],
  },
  {
    id: 'tasks',
    title: 'Tasks',
    icon: 'ph ph-check-square-offset',
    rightVisual: 'task_bars',
    span: 4,
    attentionTotal: 11,
    attentionLabel: 'Open tasks',
    chips: [
      { key: 'overdue', label: 'Overdue', count: 2, tone: 'error', group: 'primary' },
      { key: 'due_today', label: 'Due today', count: 4, tone: 'warning', group: 'primary' },
      { key: 'in_progress', label: 'In progress', count: 5, tone: 'info', group: 'primary' },
    ],
  },
];

export interface TenantCashAccountMock {
  id: string;
  name: string;
  accountType: 'Cash' | 'Bank' | 'MFS';
  subtitle: string;
  balance: string;
  tone: WireframeTone;
}

export const TENANT_CASH_SUMMARY = {
  totalBalance: '৳ 14,82,500',
  accountCount: 5,
  byType: [
    { key: 'bank', label: 'Bank', amount: '৳ 11,40,000', tone: 'info' as WireframeTone },
    { key: 'cash', label: 'Cash in hand', amount: '৳ 2,15,000', tone: 'success' as WireframeTone },
    { key: 'mfs', label: 'MFS (bKash / Nagad)', amount: '৳ 1,27,500', tone: 'warning' as WireframeTone },
  ],
};

export const TENANT_CASH_ACCOUNTS: readonly TenantCashAccountMock[] = [
  {
    id: 'acc-1',
    name: 'City Bank — Main Current',
    accountType: 'Bank',
    subtitle: 'A/C •••• 4821 · Gulshan Branch',
    balance: '৳ 7,90,000',
    tone: 'info',
  },
  {
    id: 'acc-2',
    name: 'BRAC Bank — Settlement',
    accountType: 'Bank',
    subtitle: 'A/C •••• 1094 · Banani Branch',
    balance: '৳ 3,50,000',
    tone: 'info',
  },
  {
    id: 'acc-3',
    name: 'Dhaka Office Cash Drawer',
    accountType: 'Cash',
    subtitle: 'Main counter · Verified today',
    balance: '৳ 2,15,000',
    tone: 'success',
  },
  {
    id: 'acc-4',
    name: 'bKash Merchant',
    accountType: 'MFS',
    subtitle: '017•• •••• 882 · Auto-settle',
    balance: '৳ 89,500',
    tone: 'warning',
  },
  {
    id: 'acc-5',
    name: 'Nagad Merchant',
    accountType: 'MFS',
    subtitle: '018•• •••• 319 · Active',
    balance: '৳ 38,000',
    tone: 'warning',
  },
];

export interface CourierMoneyCardMock {
  id: string;
  courier: string;
  subtitle: string;
  amount: string;
  parcels: number;
  statusLabel: string;
  tone: WireframeTone;
}

export const DROPSHIP_COURIER_SUMMARY = {
  totalCod: '৳ 1,64,500',
  totalParcels: 38,
  breakdown: [
    { key: 'ready', label: 'Ready to remit', amount: '৳ 1,12,000', tone: 'success' as WireframeTone },
    { key: 'transit', label: 'With rider / transit', amount: '৳ 52,500', tone: 'info' as WireframeTone },
    { key: 'margin', label: 'Dropshipper margin due', amount: '৳ 24,800', tone: 'warning' as WireframeTone },
  ],
};

export const DROPSHIP_COURIER_CARDS: readonly CourierMoneyCardMock[] = [
  {
    id: 'cur-1',
    courier: 'Pathao Courier',
    subtitle: '19 delivered · Batch #19',
    amount: '৳ 78,400',
    parcels: 19,
    statusLabel: 'Ready to remit',
    tone: 'success',
  },
  {
    id: 'cur-2',
    courier: 'Steadfast',
    subtitle: '12 delivered · Pending bank',
    amount: '৳ 54,600',
    parcels: 12,
    statusLabel: 'Pending COD',
    tone: 'warning',
  },
  {
    id: 'cur-3',
    courier: 'RedX',
    subtitle: '7 parcels out for delivery',
    amount: '৳ 31,500',
    parcels: 7,
    statusLabel: 'In transit',
    tone: 'info',
  },
];

export const DROPSHIPPER_COURIER_PAYABLES: readonly BentoPersonAmountItem[] = [
  {
    id: 'dp-1',
    person: 'Urban Closet BD',
    statusLabel: 'Partially paid',
    dueAmount: '৳ 12,400',
    tone: 'info',
  },
  {
    id: 'dp-2',
    person: 'Trendy Mart BD',
    statusLabel: 'Full due',
    dueAmount: '৳ 8,250',
    tone: 'warning',
  },
  {
    id: 'dp-3',
    person: 'Dhaka Drops',
    statusLabel: 'Full due',
    dueAmount: '৳ 4,150',
    tone: 'error',
  },
];
