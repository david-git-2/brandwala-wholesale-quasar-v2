<template>
  <q-page class="q-pa-md pp-manual-page">
    <div class="pp-manual-container q-mx-auto">
      <header class="row items-center justify-between q-gutter-sm q-pb-md pp-manual-header">
        <div class="row items-center q-gutter-x-sm min-width-0">
          <q-icon name="ph ph-book-open" size="28px" color="primary" />
          <div class="column">
            <h1 class="text-h5 text-weight-bold q-ma-none">Proxy Purchase — User Manual</h1>
            <div class="text-caption text-grey-7">
              A simple, plain-English guide to how Proxy Purchase works, who it is for, and who does what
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
          <!-- SECTION 0: WELCOME, WHO IT'S FOR & CORE ROLES -->
          <section id="sec-overview" class="pp-manual-section">
            <h2 class="text-h6 text-weight-bold q-mt-none q-mb-sm row items-center q-gutter-x-sm">
              <q-icon name="ph ph-compass" color="primary" size="22px" />
              <span>Welcome: What Is Proxy Purchase, Who It's For &amp; Core Roles</span>
            </h2>

            <!-- What the system is -->
            <div class="pp-manual-callout q-mb-md">
              <div class="row items-center q-gutter-x-xs text-weight-bold q-mb-xs">
                <q-icon name="ph ph-shopping-bag" color="primary" size="18px" />
                <span>What is Proxy Purchase?</span>
              </div>
              <p class="text-body2 q-mb-xs">
                Imagine you live in Bangladesh and want to buy a jacket from Zara UK or a hoodie from H&amp;M US.
                Normally, you cannot order it yourself because you need an international card, a home address abroad,
                and a way to bring the parcel to Bangladesh.
              </p>
              <p class="text-body2 q-ma-none">
                <strong>Proxy Purchase</strong> solves this. A customer sends us the product link, our abroad partner
                buys it from the foreign website, sends it to Bangladesh by air cargo, and our Dhaka team packs and
                delivers it to the customer for <strong>Taka (BDT)</strong>. This system tracks every item from start to
                finish so nothing gets lost and every Taka is clear.
              </p>
            </div>

            <!-- Who it's for -->
            <div class="q-mb-md">
              <div class="text-subtitle2 text-weight-bold q-mb-xs">Who is this system for?</div>
              <ul class="pp-manual-list text-body2">
                <li>
                  <strong>Customers in Bangladesh</strong> who want to buy real products from foreign online stores and
                  pay in Taka.
                </li>
                <li>
                  <strong>Abroad Buyers (UK / US / EU Partners)</strong> who order from those websites, receive the
                  delivery boxes, and hand them over to air cargo.
                </li>
                <li>
                  <strong>The Brandwala Team (BD Office)</strong> who manages requests, prepares shopping carts, solves
                  any store or delivery problems, tracks flights, packs customer packages, and handles all bills.
                </li>
              </ul>
            </div>

            <!-- Core Roles -->
            <div class="q-mb-md">
              <div class="text-subtitle2 text-weight-bold q-mb-xs">The 4 Core Roles (Who Does What)</div>
              <div class="row q-col-gutter-sm">
                <div v-for="role in coreRoles" :key="role.title" class="col-12 col-sm-6">
                  <q-card flat bordered class="full-height q-pa-sm">
                    <div class="row items-center q-gutter-x-xs q-mb-xs">
                      <q-icon :name="role.icon" color="primary" size="18px" />
                      <span class="text-weight-bold text-body2">{{ role.title }}</span>
                    </div>
                    <div class="text-caption text-grey-7 q-mb-xs">{{ role.subtitle }}</div>
                    <ul class="pp-manual-list text-caption">
                      <li v-for="point in role.points" :key="point">{{ point }}</li>
                    </ul>
                  </q-card>
                </div>
              </div>
            </div>

            <!-- Big Picture 6 Steps -->
            <div class="text-subtitle2 text-weight-bold q-mb-xs">How One Order Travels (6 Simple Steps)</div>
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
  { id: 'sec-overview', label: 'Welcome & Core Roles', icon: 'ph ph-compass' },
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

const coreRoles = [
  {
    title: '1. Customer (Buyer in BD)',
    icon: 'ph ph-user',
    subtitle: 'Someone in Bangladesh who wants to buy products from abroad.',
    points: [
      'Sends product links, how many pieces they want, and an estimated price.',
      'Can cancel items only while the request is still a Draft (before submitting).',
      'Receives their packed box in Bangladesh and pays in Taka (BDT) for the items and cargo weight.',
    ],
  },
  {
    title: '2. Abroad Buyer (UK / US / EU Partner)',
    icon: 'ph ph-shopping-cart',
    subtitle: 'Buys items from foreign websites and receives boxes abroad. Only 3 simple jobs:',
    points: [
      'Places the order on the website from the cart Brandwala prepared, and enters the real price, order number, and tracking.',
      'Checks incoming boxes from the store and marks items as Good, Damaged, Wrong Item, or Missing.',
      'Hands over Good items to the air cargo company. Gets paid back for store costs plus a share of the profit.',
    ],
  },
  {
    title: '3. Brandwala Team (BD Office)',
    icon: 'ph ph-buildings',
    subtitle: 'Runs the whole process and can also step in to help Customers or Abroad Buyers.',
    points: [
      'Checks product links, prepares shopping carts, and handles cancellations or store problems (missing, broken, or wrong items).',
      'Tracks cargo flights, checks boxes when they land in Dhaka, and packs & weighs each customer package.',
      'Creates all customer and partner bills, records Taka payments, and settles partner profit shares.',
    ],
  },
  {
    title: '4. Air Cargo Company (Flight Carrier)',
    icon: 'ph ph-airplane-tilt',
    subtitle: 'Flies the boxes from abroad to Bangladesh. Does not log into this app.',
    points: [
      'Has zero system tasks — they never use the app or enter any data.',
      'Receives packed boxes from the Abroad Buyer and delivers them to Brandwala in Bangladesh.',
      'Brandwala records all flight handovers, airport checks, arrival counts, and cargo flight bills for them.',
    ],
  },
];

const lifecycleSteps = [
  {
    num: '1',
    title: 'Customer Requests',
    desc: 'The customer sends product links and how many pieces they want (or Brandwala imports a list from Excel).',
  },
  {
    num: '2',
    title: 'Cart & Online Order',
    desc: 'Brandwala prepares the store cart. The Abroad Buyer checks out, adds the real price, order number, and tracking.',
  },
  {
    num: '3',
    title: 'Box Arrives Abroad',
    desc: 'When the store delivers the box, the Abroad Buyer marks each item as Good, Damaged, or Wrong Item.',
  },
  {
    num: '4',
    title: 'Flies to Bangladesh',
    desc: 'Good items are loaded onto a cargo flight, checked in at the airport, and counted again when they land in BD.',
  },
  {
    num: '5',
    title: 'Packed & Weighed in BD',
    desc: 'Brandwala gathers all arrived items for one customer, packs them into one package, and weighs it.',
  },
  {
    num: '6',
    title: 'Billed & Delivered',
    desc: 'The customer gets their Taka bills (items + cargo weight), pays, and receives their package.',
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
