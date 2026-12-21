export type DashboardEntityTabKey =
  | 'orders'
  | 'demand_proxy'
  | 'shipments'
  | 'stock'
  | 'bills'
  | 'payments'
  | 'collection_log'
  | 'tasks';

export type WireframeTone = 'success' | 'warning' | 'error' | 'info' | 'neutral';

export interface EntityMockRow {
  id: string;
  code: string;
  title: string;
  subtitle: string;
  meta: string;
  status: string;
  tone: WireframeTone;
}

export interface DashboardEntityTabDef {
  key: DashboardEntityTabKey;
  label: string;
  icon: string;
  rows: readonly EntityMockRow[];
}

export const DASHBOARD_ENTITY_TABS: readonly DashboardEntityTabDef[] = [
  {
    key: 'orders',
    label: 'Orders',
    icon: 'ph ph-receipt',
    rows: [
      {
        id: 'ord-1',
        code: 'ORD-2419',
        title: 'Dhaka Style House — Wholesale restock',
        subtitle: '18 pcs · Steadfast · Stock allocated',
        meta: '৳ 84,500',
        status: 'Needs review',
        tone: 'warning',
      },
      {
        id: 'ord-2',
        code: 'DRP-504',
        title: 'Urban Closet BD — Dropship batch',
        subtitle: '7 parcels delivered · Pathao COD',
        meta: '৳ 19,200',
        status: 'Ready to settle',
        tone: 'success',
      },
      {
        id: 'ord-3',
        code: 'ORD-2418',
        title: 'Sylhet Vogue — Catalog order',
        subtitle: '5 pcs · Packing slip printed',
        meta: '৳ 14,900',
        status: 'Packing',
        tone: 'info',
      },
    ],
  },
  {
    key: 'demand_proxy',
    label: 'Demand & Proxy',
    icon: 'ph ph-funnel',
    rows: [
      {
        id: 'dem-1',
        code: 'DMD-108',
        title: 'Selvedge Denim Jacket (Indigo) — 30 pcs',
        subtitle: 'Aggregated from 4 shop orders · Unsourced',
        meta: '30 pcs',
        status: 'To buy',
        tone: 'warning',
      },
      {
        id: 'prx-1',
        code: 'PRX-312',
        title: 'Sylhet Vogue — Proxy purchase request',
        subtitle: '3 lines triaged · Ready for supplier placement',
        meta: '৳ 46,800',
        status: 'Triage done',
        tone: 'info',
      },
      {
        id: 'prx-2',
        code: 'PRX-315',
        title: 'Mirpur Fashion Hub — New proxy request',
        subtitle: '2 lines submitted · Waiting staff review',
        meta: '৳ 28,000',
        status: 'New',
        tone: 'warning',
      },
    ],
  },
  {
    key: 'shipments',
    label: 'Shipments',
    icon: 'ph ph-truck',
    rows: [
      {
        id: 'shp-1',
        code: 'SHP-118',
        title: 'Guangzhou Air Batch #118',
        subtitle: 'Arrived DAC · 4 of 6 cartons received',
        meta: '240 pcs',
        status: 'Receiving',
        tone: 'info',
      },
      {
        id: 'shp-2',
        code: 'SHP-119',
        title: 'Bangkok Express Batch #119',
        subtitle: 'SkyLine Freight · ETA tomorrow',
        meta: '165 pcs',
        status: 'In transit',
        tone: 'neutral',
      },
    ],
  },
  {
    key: 'stock',
    label: 'Stock',
    icon: 'ph ph-warehouse',
    rows: [
      {
        id: 'stk-1',
        code: 'SKU-BAG-017',
        title: 'Canvas Tote — Natural',
        subtitle: 'Shelf C-01 · 25 pcs open demand',
        meta: '4 pcs left',
        status: 'Low stock',
        tone: 'error',
      },
      {
        id: 'stk-2',
        code: 'SKU-KNT-109',
        title: 'Heavyweight Polo Knit — Olive (M)',
        subtitle: 'Shelf B-02 · QC inspection hold',
        meta: '15 pcs',
        status: 'Held',
        tone: 'warning',
      },
    ],
  },
  {
    key: 'bills',
    label: 'Bills',
    icon: 'ph ph-file-text',
    rows: [
      {
        id: 'bil-1',
        code: 'BL-1004',
        title: 'Chittagong Mart',
        subtitle: 'Issued 14 days ago · Overdue',
        meta: '৳ 1,20,000',
        status: 'Overdue',
        tone: 'error',
      },
      {
        id: 'bil-2',
        code: 'BL-1011',
        title: 'Dhaka Style House',
        subtitle: 'Draft bill from ORD-2419 · Ready to issue',
        meta: '৳ 84,500',
        status: 'Draft',
        tone: 'neutral',
      },
      {
        id: 'bil-3',
        code: 'BL-1009',
        title: 'Mirpur Fashion Hub',
        subtitle: 'Partial paid · Balance due today',
        meta: '৳ 28,000',
        status: 'Unpaid',
        tone: 'warning',
      },
    ],
  },
  {
    key: 'payments',
    label: 'Payments',
    icon: 'ph ph-credit-card',
    rows: [
      {
        id: 'pay-2',
        code: 'COD-019',
        title: 'Pathao COD Remittance Batch #19',
        subtitle: '7 delivered parcels · Awaiting bank credit',
        meta: '৳ 16,000',
        status: 'Pending COD',
        tone: 'warning',
      },
      {
        id: 'pay-3',
        code: 'OUT-042',
        title: 'Urban Closet BD — Dropshipper payout',
        subtitle: 'Margin payout via bKash',
        meta: '৳ 4,150',
        status: 'To pay',
        tone: 'info',
      },
    ],
  },
  {
    key: 'collection_log',
    label: 'Collection Log',
    icon: 'ph ph-notebook',
    rows: [
      {
        id: 'col-1',
        code: 'COL-089',
        title: 'Chittagong Mart — City Bank Cheque #448120',
        subtitle: 'Deposit before 3:00 PM · 2 linked bills',
        meta: '৳ 1,20,000',
        status: 'Due today',
        tone: 'error',
      },
      {
        id: 'col-2',
        code: 'COL-092',
        title: 'Mirpur Fashion Hub — Cash pickup',
        subtitle: 'Scheduled 5:00 PM · Mirpur-10',
        meta: '৳ 28,000',
        status: 'Scheduled',
        tone: 'warning',
      },
    ],
  },
  {
    key: 'tasks',
    label: 'Tasks',
    icon: 'ph ph-check-square-offset',
    rows: [
      {
        id: 'tsk-1',
        code: 'TSK-41',
        title: 'Verify 2 remaining cartons on SHP-118',
        subtitle: 'Assigned to Warehouse · Due today',
        meta: 'Warehouse',
        status: 'Open',
        tone: 'info',
      },
      {
        id: 'tsk-2',
        code: 'TSK-42',
        title: 'Confirm partial split with Dhaka Style House',
        subtitle: 'Assigned to Sales · Due today',
        meta: 'Orders',
        status: 'Open',
        tone: 'warning',
      },
      {
        id: 'tsk-3',
        code: 'TSK-43',
        title: 'Print barcode labels for Shelf B-02 hold items',
        subtitle: 'Assigned to Floor · Due tomorrow',
        meta: 'Stock',
        status: 'Open',
        tone: 'neutral',
      },
    ],
  },
];
