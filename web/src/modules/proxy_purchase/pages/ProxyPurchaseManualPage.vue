<template>
  <q-page class="q-pa-md pp-manual-page">
    <div class="pp-manual-container q-mx-auto">
      <header class="row items-center justify-between q-gutter-sm q-pb-md pp-manual-header">
        <div class="row items-center q-gutter-x-sm min-width-0">
          <q-icon name="ph ph-book-open" size="28px" color="primary" />
          <div class="column">
            <h1 class="text-h5 text-weight-bold q-ma-none">Proxy Purchase — Operating Manual</h1>
            <div class="text-caption text-grey-7">
              Complete guide for Order Lines, Batches, UK Receiving &amp; Complaints, Cargo Flights, Bundles &amp; Billing (MVP 1–3)
            </div>
          </div>
        </div>
        <TfBtn
          variant="secondary"
          size="sm"
          icon="ph ph-arrow-left"
          label="Order lines"
          :to="{ name: 'proxy-purchase-home-page' }"
        />
      </header>

      <q-separator class="q-mb-lg" />

      <div class="row q-col-gutter-lg items-start">
        <!-- Sticky Table of Contents -->
        <aside class="col-12 col-md-3 pp-manual-toc">
          <q-card flat bordered class="q-pa-sm">
            <div class="text-overline text-grey-7 q-px-sm q-pb-xs">Contents</div>
            <q-list dense>
              <q-item
                v-for="sec in tocSections"
                :key="sec.id"
                clickable
                v-ripple
                class="rounded-borders"
                :active="activeSection === sec.id"
                active-class="text-primary text-weight-bold"
                @click="scrollToSection(sec.id)"
              >
                <q-item-section avatar style="min-width: 28px">
                  <q-icon :name="sec.icon" size="16px" />
                </q-item-section>
                <q-item-section class="text-body2">{{ sec.label }}</q-item-section>
              </q-item>
            </q-list>
          </q-card>
        </aside>

        <!-- Full Document Content -->
        <main class="col-12 col-md-9 q-gutter-y-xl pp-manual-content">
          <!-- SECTION 0: WHAT CHANGED & FLOW -->
          <section id="sec-overview" class="pp-manual-section">
            <h2 class="text-h6 text-weight-bold q-mt-none q-mb-sm row items-center q-gutter-x-sm">
              <q-icon name="ph ph-compass" color="primary" size="22px" />
              <span>What Changed &amp; End-to-End Flow</span>
            </h2>

            <div class="pp-manual-callout q-mb-md">
              <div class="row items-center q-gutter-x-xs text-weight-bold q-mb-xs">
                <q-icon name="ph ph-info" color="primary" size="18px" />
                <span>Where did the inline Quantity inputs go?</span>
              </div>
              <div class="text-body2">
                In the updated UI, flat editable quantity boxes (such as <code>placed_qty</code>,
                <code>received_qty</code>, <code>uk_refund_qty</code>, <code>uk_lost_qty</code>, and
                <code>local_lost_qty</code>) were intentionally replaced by <strong>derived stage breakdowns</strong>.
                Quantities now flow automatically from real operational actions so every unit is accounted for and
                always sums to <code>Needed</code>.
              </div>
            </div>

            <div class="text-subtitle2 text-weight-bold q-mb-xs">Quick-Reference: Where to Perform Each Action</div>
            <q-markup-table flat bordered dense separator="cell" wrap-cells class="q-mb-md">
              <thead>
                <tr>
                  <th class="text-left">Old Inline Field / Action</th>
                  <th class="text-left">Where It Lives Now</th>
                </tr>
              </thead>
              <tbody>
                <tr>
                  <td><strong>Need / Cart / Ordered Qty / Order # / Tracking</strong></td>
                  <td>
                    Edit <strong>Need</strong>, <strong>Cart</strong>, <strong>Ordered</strong>,
                    <strong>Order #</strong>, and <strong>Tracking</strong> (Tracking ID &amp; URL)
                    directly inline in their dedicated Excel-style table cells (saving on blur / Enter).
                    Click any row's <strong>Product</strong> cell to open the <strong>Edit order line</strong>
                    drawer for product metadata, unplaced cancellation, and split-batch management.
                  </td>
                </tr>
                <tr>
                  <td><strong>Split Orders / Multiple Suppliers</strong></td>
                  <td>
                    Managed via <strong>Split placements (batches)</strong> inside the <strong>Edit order line</strong>
                    drawer.
                  </td>
                </tr>
                <tr>
                  <td><strong>UK Received Qty</strong></td>
                  <td>
                    Switch to the <strong>UK Parcels</strong> tab in the top bar to mark incoming boxes as
                    <code>Good</code>, <code>Damaged</code>, or <code>Wrong Item</code>.
                  </td>
                </tr>
                <tr>
                  <td><strong>UK Refund / UK Lost / Missing</strong></td>
                  <td>
                    Flag in <strong>UK Parcels</strong> (or click <strong>Post-checkout store cancel</strong> in the
                    batch list), then resolve via the <strong>UK Complaints</strong> button in the header.
                  </td>
                </tr>
                <tr>
                  <td><strong>Cargo / In Flight / BD Damaged / BD Lost</strong></td>
                  <td>
                    Click <strong>Cargo AP bill</strong> in the header to manifest <code>UK Ready</code> items, check in
                    flights, record BD arrival, or mark BD warehouse loss.
                  </td>
                </tr>
                <tr>
                  <td><strong>Customer Bundles &amp; AR Billing</strong></td>
                  <td>
                    Click <strong>AR bills</strong> in the header to create a Customer Bundle, pack &amp; weigh arrived
                    items, and generate Store AR + Cargo AR bills.
                  </td>
                </tr>
              </tbody>
            </q-markup-table>

            <div class="text-subtitle2 text-weight-bold q-mb-xs">End-to-End Lifecycle</div>
            <div class="row q-col-gutter-sm">
              <div v-for="step in lifecycleSteps" :key="step.num" class="col-12 col-sm-6 col-lg-4">
                <q-card flat bordered class="full-height q-pa-sm">
                  <div class="row items-center q-gutter-x-xs q-mb-xs">
                    <q-badge color="primary" :label="step.num" />
                    <span class="text-weight-bold text-body2">{{ step.title }}</span>
                  </div>
                  <div class="text-caption text-grey-7">{{ step.desc }}</div>
                </q-card>
              </div>
            </div>
          </section>

          <q-separator />

          <!-- SECTION 1: ORDER LINES & BATCHES -->
          <section id="sec-orders" class="pp-manual-section">
            <h2 class="text-h6 text-weight-bold q-mt-none q-mb-sm row items-center q-gutter-x-sm">
              <q-icon name="ph ph-list-checks" color="primary" size="22px" />
              <span>1. Order Lines, Batches &amp; Stage Breakdown</span>
            </h2>

            <div class="q-mb-md">
              <div class="text-subtitle2 text-weight-bold q-mb-xs">1.1 Reading the Quantity Column</div>
              <p class="text-body2 q-mb-sm">
                Each order line shows <strong>Need</strong> (customer requested), <strong>Cart</strong> (added to cart),
                and <strong>Ord</strong> (total placed across all purchase batches), followed by color-coded
                <strong>Stage Breakdown</strong> badges:
              </p>
              <div class="row q-col-gutter-sm q-mb-xs">
                <div v-for="badge in stageBadges" :key="badge.label" class="col-12 col-sm-6">
                  <div class="row items-start no-wrap q-gutter-x-sm q-pa-xs pp-manual-item-box">
                    <q-badge :color="badge.color" :outline="badge.outline" class="q-mt-xs flex-shrink-0">
                      {{ badge.label }}
                    </q-badge>
                    <div class="text-caption text-grey-7">{{ badge.desc }}</div>
                  </div>
                </div>
              </div>
              <div class="text-caption text-grey-7">
                Tip: Click the <q-icon name="ph ph-info" size="14px" /> icon next to the badges on any row to open the
                full breakdown popover (including BD Warehouse, Packed, Delivered, Cargo Lost, Local Damaged/Lost)
                summing to <code>Needed</code>.
              </div>
            </div>

            <div class="q-mb-md">
              <div class="text-subtitle2 text-weight-bold q-mb-xs">1.2 Editing Order Lines, Quantities &amp; Batches</div>
              <ul class="pp-manual-list text-body2">
                <li>
                  <strong>Open Edit Drawer:</strong> Click the <strong>Product</strong> column on any row to open
                  <em>Edit order line</em>. Here you can update <strong>Product name</strong>, <strong>Image URL</strong>,
                  <strong>Customer order unit price</strong>, <strong>Order number</strong>,
                  <strong>Tracking URL / ID</strong>, <strong>Supplier group</strong>, <strong>Fulfillment</strong>,
                  and <strong>Ordered quantity</strong>.
                </li>
                <li>
                  <strong>Inline Quick Edits:</strong> On the row itself, you can directly change
                  <strong>Currency</strong>, <strong>Order #</strong>, <strong>Tracking URL / Tracking ID</strong>, and
                  <strong>Status</strong>. Entering Tracking IDs automatically syncs parcel rows for UK receiving.
                </li>
                <li>
                  <strong>Add Items / Import Excel:</strong> Filter by a specific request (via the
                  <strong>Requests</strong> tab or <strong>Filter &amp; group</strong>) to unlock the
                  <strong>Add item</strong> and <strong>Import Excel</strong> buttons in the header.
                </li>
              </ul>
            </div>

            <div>
              <div class="text-subtitle2 text-weight-bold q-mb-xs">1.3 Cancellations</div>
              <ul class="pp-manual-list text-body2">
                <li>
                  <strong>Draft Requests:</strong> Customers can only cancel items while their request is in
                  <code>draft</code> status.
                </li>
                <li>
                  <strong>Unplaced Cancellation (Post-Submit):</strong> Once submitted, open <em>Edit order line</em> and
                  use the <strong>Unplaced cancellation</strong> box to cancel remaining <code>Unplaced</code> units.
                </li>
                <li>
                  <strong>Post-Checkout Store Cancel:</strong> If a store cancels items after checkout (before UK parcel
                  arrival), cancel them from the <strong>Split placements (batches)</strong> section inside the Edit
                  drawer.
                </li>
              </ul>
            </div>
          </section>

          <q-separator />

          <!-- SECTION 2: UK RECEIVING & COMPLAINTS -->
          <section id="sec-uk" class="pp-manual-section">
            <h2 class="text-h6 text-weight-bold q-mt-none q-mb-sm row items-center q-gutter-x-sm">
              <q-icon name="ph ph-package" color="primary" size="22px" />
              <span>2. UK Parcel Receiving &amp; Complaints</span>
            </h2>

            <div class="q-mb-md">
              <div class="text-subtitle2 text-weight-bold q-mb-xs">2.1 UK Parcel Receiving (UK Parcels Tab)</div>
              <p class="text-body2 q-mb-xs">
                Switch to the <strong>UK Parcels</strong> tab in the top bar (or use the Supplier Portal) to record
                incoming store boxes against synced tracking numbers:
              </p>
              <ul class="pp-manual-list text-body2">
                <li>
                  <strong>Condition Selection:</strong> Mark each item in a box as <code>Good</code>,
                  <code>Damaged</code>, or <code>Wrong Item</code>. Only <code>Good</code> units enter
                  <code>UK Ready</code> for cargo shipping.
                </li>
                <li>
                  <strong>Auto-Complaints:</strong> Saving <code>Damaged</code> or <code>Wrong Item</code> automatically
                  opens a UK Complaint (requires a comment) and blocks those units from cargo allocation.
                </li>
                <li>
                  <strong>Missing Items &amp; Parcel Lost:</strong> Use <strong>Flag Missing Item</strong> on a batch or
                  <strong>Mark Parcel Lost</strong> on an unreceived parcel if the courier lost the box.
                </li>
                <li>
                  <strong>Replacements:</strong> When a store sends a replacement box, record it as <code>Good</code>
                  without double-counting already received units.
                </li>
              </ul>
            </div>

            <div>
              <div class="text-subtitle2 text-weight-bold q-mb-xs">2.2 Resolving UK Complaints</div>
              <p class="text-body2 q-mb-xs">
                Click <strong>UK Complaints</strong> in the top header (or click a red
                <q-badge color="negative" label="Open Complaint" /> badge on any row) to open the complaint drawer:
              </p>
              <ul class="pp-manual-list text-body2">
                <li>
                  <strong>Filter:</strong> Filter by status (<code>Open</code> / <code>Resolved</code>), issue type,
                  supplier, store, or Order #.
                </li>
                <li>
                  <strong>Resolution Options:</strong> Choose <code>Replaced</code>, <code>Refunded</code> (pre-fills
                  <code>qty × web_purchase_price</code> with an editable override for promo splits), or
                  <code>Written Off</code> with a <strong>Liability Party</strong> (<code>store</code>,
                  <code>uk_supplier</code>, or <code>brandwala</code>).
                </li>
                <li>
                  <strong>Live AP Impact Preview:</strong> Before saving, the drawer previews whether a
                  <code>draft</code> Store AP Bill will update in place or whether a
                  <code>posted</code>/<code>paid</code> Store AP Bill requires an
                  <strong>AP Vendor Credit Note</strong>.
                </li>
              </ul>
            </div>
          </section>

          <q-separator />

          <!-- SECTION 3: CARGO & BD ARRIVAL -->
          <section id="sec-cargo" class="pp-manual-section">
            <h2 class="text-h6 text-weight-bold q-mt-none q-mb-sm row items-center q-gutter-x-sm">
              <q-icon name="ph ph-airplane-takeoff" color="primary" size="22px" />
              <span>3. Cargo Flights, BD Arrival &amp; Warehouse Loss</span>
            </h2>

            <div class="q-mb-md">
              <div class="text-subtitle2 text-weight-bold q-mb-xs">3.1 Flight Manifest &amp; Cancellation</div>
              <p class="text-body2 q-mb-xs">
                Click <strong>Cargo AP bill</strong> in the header to open Shipments management:
              </p>
              <ul class="pp-manual-list text-body2">
                <li>
                  <strong>Manifesting:</strong> Create a flight (<code>draft</code>) and add <code>UK Ready</code> items.
                  Multiple suppliers can share one flight, or items can be split across flights.
                </li>
                <li>
                  <strong>Immutable Manifest:</strong> Once a flight leaves <code>draft</code>,
                  <code>Manifested Qty</code> is locked and cannot be edited.
                </li>
                <li>
                  <strong>Cancel Flight:</strong> You can cancel a <code>draft</code> or pre-check-in
                  <code>cargo_warehouse</code> flight (if <code>cargo_received_qty = 0</code> and no active Cargo AP Bill
                  exists) to return all items to <code>UK Ready</code>.
                </li>
              </ul>
            </div>

            <div>
              <div class="text-subtitle2 text-weight-bold q-mb-xs">3.2 Airport Check-In &amp; BD Arrival</div>
              <ul class="pp-manual-list text-body2">
                <li>
                  <strong>Airport Short-Receive Split:</strong> At <code>cargo_warehouse</code> → <code>in_flight</code>,
                  record <code>cargo_received_qty</code>, <code>returned_to_uk_qty</code> (returns to
                  <code>UK Ready</code>), and <code>cargo_handoff_lost_qty</code> (requires Cargo Claim amount). Sum must
                  equal <code>Manifested Qty</code>.
                </li>
                <li>
                  <strong>BD Arrival Inspection:</strong> On arrival in BD, record <code>local_received_qty</code> (good
                  stock), <code>local_damaged_qty</code>, and <code>flight_lost_qty</code> (with Cargo Claim amount if
                  &gt; 0). Damaged and lost units are automatically excluded from customer AR billing.
                </li>
                <li>
                  <strong>BD Warehouse Loss:</strong> Unpacked <code>BD Warehouse</code> units can be marked lost
                  (<code>local_lost_qty</code>); already packed or AR-billed items are protected from loss marking.
                </li>
                <li>
                  <strong>Cargo AP &amp; Claims:</strong> Create a Cargo AP Bill per flight in selectable currency. Cargo
                  claims deduct from the flight's Cargo AP Bill (capped at 0), and any excess carries forward as a Cargo
                  Company debit balance that auto-offsets future Cargo AP Bills.
                </li>
              </ul>
            </div>
          </section>

          <q-separator />

          <!-- SECTION 4: BUNDLES, AP & AR -->
          <section id="sec-billing" class="pp-manual-section">
            <h2 class="text-h6 text-weight-bold q-mt-none q-mb-sm row items-center q-gutter-x-sm">
              <q-icon name="ph ph-receipt" color="primary" size="22px" />
              <span>4. Store AP, Customer Bundles, Store AR &amp; Cargo AR</span>
            </h2>

            <div class="q-mb-md">
              <div class="text-subtitle2 text-weight-bold q-mb-xs">4.1 Store AP Bills (Source Currency)</div>
              <p class="text-body2 q-mb-xs">
                Click <strong>Store AP bill</strong> in the header to pay UK Suppliers:
              </p>
              <ul class="pp-manual-list text-body2">
                <li>
                  <strong>Grouping:</strong> Store AP Bills are grouped strictly by
                  <code>(Supplier, Store, Order #)</code> using actual <code>web_purchase_price</code> and 1st-bill
                  store fees in the source currency.
                </li>
                <li>
                  <strong>Draft Sync &amp; Credit Notes:</strong> Use <strong>Update Draft from Order</strong> to sync
                  late batches or refunds onto a <code>draft</code> bill. For <code>posted</code>/<code>paid</code> bills,
                  create supplemental bills for new lines or issue <strong>AP Vendor Credit Notes</strong> from resolved
                  complaints.
                </li>
              </ul>
            </div>

            <div>
              <div class="text-subtitle2 text-weight-bold q-mb-xs">
                4.2 Customer Bundles, Store AR &amp; Cargo AR (BDT)
              </div>
              <p class="text-body2 q-mb-xs">
                Click <strong>AR bills</strong> in the header to bill customers in <code>BDT</code>:
              </p>
              <ul class="pp-manual-list text-body2">
                <li>
                  <strong>Bundle First:</strong> Create a <strong>Customer Bundle</strong> first, pack arrived
                  <code>BD Warehouse</code> items (<code>packed_qty</code>), and enter the
                  <code>bundle_weight_kg</code>.
                </li>
                <li>
                  <strong>Generate AR Bills:</strong> From the packed bundle, generate separate
                  <strong>Store AR Bills (BDT)</strong> per <code>(Customer, Supplier, Store, Order #)</code> (converted
                  from <code>web_purchase_price</code> + profit % + 1st-bill store extras) and the
                  <strong>Bundle Cargo AR Bill (BDT)</strong> (<code>weight × rate/kg × exchange_rate</code>).
                </li>
                <li>
                  <strong>Handover &amp; Payments:</strong> Record bundle handover (<code>delivered_qty</code>) and
                  customer payments on the stapled AR bills.
                </li>
              </ul>
            </div>
          </section>
        </main>
      </div>
    </div>
  </q-page>
</template>

<script setup lang="ts">
import { ref } from 'vue';
import TfBtn from 'src/components/ui/TfBtn.vue';

const activeSection = ref('sec-overview');

const tocSections = [
  { id: 'sec-overview', label: 'What Changed & Flow', icon: 'ph ph-compass' },
  { id: 'sec-orders', label: '1. Order Lines & Batches', icon: 'ph ph-list-checks' },
  { id: 'sec-uk', label: '2. UK Receiving & Complaints', icon: 'ph ph-package' },
  { id: 'sec-cargo', label: '3. Cargo & BD Arrival', icon: 'ph ph-airplane-takeoff' },
  { id: 'sec-billing', label: '4. Bundles, AP & AR', icon: 'ph ph-receipt' },
];

const scrollToSection = (id: string) => {
  activeSection.value = id;
  const el = document.getElementById(id);
  if (el) {
    el.scrollIntoView({ behavior: 'smooth', block: 'start' });
  }
};

const lifecycleSteps = [
  {
    num: '1',
    title: 'Customer Request',
    desc: 'Customer submits product URLs & needed qty (draft → requested), or staff imports via Excel.',
  },
  {
    num: '2',
    title: 'Enrich & Place Order',
    desc: 'Staff/Supplier enriches name & price, places store order batches, and adds Order # + Tracking IDs.',
  },
  {
    num: '3',
    title: 'Store AP Bill',
    desc: 'Create source-currency Store AP Bills per (Supplier, Store, Order #) from actual checkout prices.',
  },
  {
    num: '4',
    title: 'UK Parcel Receiving',
    desc: 'Record incoming boxes in UK Parcels as Good, Damaged, or Wrong Item; resolve any UK complaints.',
  },
  {
    num: '5',
    title: 'Cargo Flight & BD Arrival',
    desc: 'Manifest UK Ready items onto a flight, check in at airport, inspect arrival in BD, and bill Cargo AP.',
  },
  {
    num: '6',
    title: 'Bundle, AR & Handover',
    desc: 'Pack & weigh Customer Bundle first, generate Store AR + Cargo AR bills in BDT, and hand over.',
  },
];

const stageBadges = [
  {
    label: 'Open Complaint',
    color: 'negative',
    outline: false,
    desc: 'Blocked in UK due to missing, damaged, wrong item, or lost parcel. Click to open Complaints drawer.',
  },
  {
    label: 'Unplaced',
    color: 'grey-7',
    outline: true,
    desc: 'Requested by customer but not yet placed in any purchase batch.',
  },
  {
    label: 'UK Pending',
    color: 'amber-8',
    outline: false,
    desc: 'Ordered from store, waiting to arrive and be scanned in UK Parcels.',
  },
  {
    label: 'UK Ready',
    color: 'positive',
    outline: false,
    desc: 'Received in Good condition in UK and available to manifest onto a Cargo flight.',
  },
  {
    label: 'In Flight',
    color: 'info',
    outline: false,
    desc: 'Manifested / in transit to BD (check-in or flight status in Shipments).',
  },
  {
    label: 'Cancelled',
    color: 'grey-6',
    outline: true,
    desc: 'Cancelled unplaced qty or post-checkout store cancellation.',
  },
  {
    label: 'Refunded',
    color: 'deep-orange-7',
    outline: true,
    desc: 'Resolved UK complaint refunded by store/supplier (triggers AP draft sync or Credit Note).',
  },
  {
    label: 'UK Lost',
    color: 'brown-6',
    outline: true,
    desc: 'Written-off UK loss from a resolved complaint.',
  },
];
</script>

<style scoped>
.pp-manual-container {
  max-width: 1180px;
}

.pp-manual-toc {
  position: sticky;
  top: 16px;
}

.pp-manual-section {
  scroll-margin-top: 20px;
}

.pp-manual-callout {
  padding: 12px 16px;
  border-radius: 8px;
  border: 1px solid var(--tf-border);
}

.pp-manual-item-box {
  border-radius: 6px;
  border: 1px solid var(--tf-border);
}

.pp-manual-list {
  margin: 0;
  padding-left: 20px;
}

.pp-manual-list li + li {
  margin-top: 6px;
}

@media (max-width: 1023px) {
  .pp-manual-toc {
    position: static;
  }
}
</style>
