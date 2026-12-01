<template>
  <q-page class="q-pa-md pp-manual-page">
    <div class="pp-manual-container q-mx-auto">
      <header class="row items-center justify-between q-gutter-sm q-pb-sm pp-manual-header">
        <div class="row items-center q-gutter-x-sm min-width-0">
          <q-icon name="ph ph-book-open" size="28px" color="primary" />
          <h1 class="text-h5 text-weight-bold q-ma-none">Proxy Purchase — User Manual</h1>
        </div>
        <TfBtn
          variant="secondary"
          size="md"
          icon="ph ph-arrow-left"
          label="Order lines"
          :to="{ name: 'proxy-purchase-home-page' }"
        />
      </header>

      <q-separator class="q-mb-md pp-manual-sep" />

      <div class="pp-manual-body">
        <!-- LEFT COLUMN: CHAPTER & SUB-TOPIC LIST -->
        <aside class="pp-manual-toc">
          <nav class="pp-manual-nav-box" aria-label="Manual sections">
            <div class="pp-manual-nav-title">Chapters</div>
            <div class="column q-gutter-y-xs">
              <div v-for="sec in tocSections" :key="sec.id">
                <button
                  type="button"
                  class="pp-nav-item"
                  :class="{ 'is-active': activeSection === sec.id }"
                  @click="selectSection(sec.id)"
                >
                  <q-icon :name="sec.icon" size="18px" class="flex-shrink-0" />
                  <span class="pp-nav-label">{{ sec.label }}</span>
                </button>

                <div v-if="sec.subtopics?.length" class="pp-nav-sublist">
                  <button
                    v-for="sub in sec.subtopics"
                    :key="sub.id"
                    type="button"
                    class="pp-nav-subitem"
                    :class="{ 'is-active': activeSubtopic === sub.id && activeSection === sec.id }"
                    @click="selectSubtopic(sec.id, sub.id)"
                  >
                    {{ sub.label }}
                  </button>
                </div>
              </div>
            </div>
          </nav>
        </aside>

        <!-- RIGHT COLUMN: SELECTED CHAPTER DETAILS -->
        <main ref="detailPaneRef" class="pp-manual-content">
          <!-- CHAPTER 0: WELCOME, WHO IT'S FOR & CORE ROLES -->
          <section v-if="activeSection === 'sec-overview'" id="sec-overview" class="pp-manual-section">
            <h2 class="pp-chapter-title">
              <q-icon name="ph ph-compass" color="primary" size="26px" />
              <span>Welcome: What Is Proxy Purchase, Who It's For &amp; Core Roles</span>
            </h2>

            <!-- What the system is -->
            <div id="sub-what" class="pp-box pp-box-blue q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-shopping-bag" color="primary" size="20px" />
                <span>What is Proxy Purchase?</span>
              </div>
              <p class="pp-manual-text q-mb-sm">
                Imagine you live in Bangladesh and want to buy a jacket from Zara UK or a hoodie from H&amp;M US.
                Normally, you cannot order it yourself because you need an international card, a home address abroad,
                and a way to bring the parcel to Bangladesh.
              </p>
              <p class="pp-manual-text q-ma-none">
                <strong>Proxy Purchase</strong> solves this. A <strong>Customer</strong> sends the product link, our
                <strong>Supplier</strong> abroad buys it from the foreign website, sends it to Bangladesh by
                <strong>Cargo</strong>, and the <strong>App Tenant</strong> (our Dhaka office team) packs and delivers
                it to the Customer for <strong>Taka (BDT)</strong>. This system tracks every item from start to finish
                so nothing gets lost and every Taka is clear.
              </p>
            </div>

            <!-- Who it's for -->
            <div id="sub-who" class="pp-box pp-box-grey q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-users-three" color="primary" size="20px" />
                <span>Who is this system for?</span>
              </div>
              <ul class="pp-manual-list pp-manual-text">
                <li>
                  <strong>Customers</strong> in Bangladesh who want to buy real products from foreign online stores and
                  pay in Taka.
                </li>
                <li>
                  <strong>Suppliers</strong> (UK / US / EU partners) who order from those websites, receive the delivery
                  boxes, and hand them over to Cargo.
                </li>
                <li>
                  <strong>App Tenant</strong> (the Brandwala BD team) who manages requests, prepares shopping carts,
                  solves any store or delivery problems, tracks flights, packs customer packages, and handles all bills.
                </li>
              </ul>
            </div>

            <!-- Core Roles -->
            <div id="sub-roles" class="q-mb-lg pp-subtopic">
              <div class="pp-section-heading">The 4 Core Roles (Who Does What)</div>
              <div class="row q-col-gutter-md">
                <div v-for="role in coreRoles" :key="role.title" class="col-12 col-sm-6">
                  <div class="pp-box full-height" :class="role.boxClass">
                    <div class="pp-box-heading">
                      <q-icon :name="role.icon" :color="role.iconColor" size="20px" />
                      <span>{{ role.title }}</span>
                    </div>
                    <div class="pp-role-subtitle q-mb-sm">{{ role.subtitle }}</div>
                    <ul class="pp-manual-list pp-manual-subtext">
                      <li v-for="point in role.points" :key="point">{{ point }}</li>
                    </ul>
                  </div>
                </div>
              </div>
            </div>

            <!-- Big Picture 6 Steps -->
            <div id="sub-steps" class="pp-subtopic">
              <div class="pp-section-heading">How One Order Travels (6 Simple Steps)</div>
              <div class="row q-col-gutter-md">
                <div v-for="step in lifecycleSteps" :key="step.num" class="col-12 col-sm-6">
                  <div class="pp-box pp-box-grey full-height">
                    <div class="row items-center q-gutter-x-sm q-mb-xs">
                      <span class="pp-step-num">{{ step.num }}</span>
                      <span class="pp-box-heading-inline">{{ step.title }}</span>
                    </div>
                    <div class="pp-manual-subtext">{{ step.desc }}</div>
                  </div>
                </div>
              </div>
            </div>
          </section>

          <!-- CHAPTER 1: STEP 1 — CREATING A REQUEST -->
          <section v-if="activeSection === 'sec-request'" id="sec-request" class="pp-manual-section">
            <h2 class="pp-chapter-title">
              <q-icon name="ph ph-paper-plane-tilt" color="primary" size="26px" />
              <span>1. Step 1: Creating a Request</span>
            </h2>

            <p class="pp-manual-text q-mb-lg">
              Every order starts with a <strong>Request</strong>. A Request is simply a shopping list of items a
              <strong>Customer</strong> wants to buy from abroad. Either the <strong>Customer</strong> can create it
              themselves, or the <strong>App Tenant</strong> can create it for them.
            </p>

            <!-- 1.1 Customer Creates a Request -->
            <div id="sub-req-customer" class="pp-box pp-box-green q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-user" color="positive" size="20px" />
                <span>1.1 Customer: Create &amp; Submit a Request</span>
              </div>
              <ol class="pp-manual-list pp-manual-text">
                <li>
                  Open the <strong>Requests</strong> tab and click <strong>Add request</strong>. This opens a new
                  <strong>Draft</strong> request (only you can see it while it is a Draft).
                </li>
                <li>
                  Click <strong>Add item</strong> to add your first product, then fill in:
                  <ul class="pp-manual-list pp-manual-subtext q-mt-xs">
                    <li>
                      <strong>Product URL</strong> <em>(Required)</em> — Copy and paste the exact website link of the
                      product (for example, from Zara UK or H&amp;M US).
                    </li>
                    <li>
                      <strong>Quantity</strong> <em>(Required)</em> — Type how many pieces you want (1, 2, 3, etc.).
                    </li>
                    <li>
                      <strong>Description</strong> <em>(Optional, very helpful)</em> — Write the <strong>size</strong>,
                      <strong>color</strong>, <strong>barcode / SKU</strong>, or any special note so the team buys
                      the exact item you want.
                    </li>
                  </ul>
                </li>
                <li>
                  Click <strong>Add</strong>. Repeat <strong>Add item</strong> for every other product you want in this
                  request.
                </li>
                <li>
                  <em>(Optional)</em> Click <strong>Instructions</strong> at the top if you want to leave a note for a
                  specific store (for example: "please use promo code SAVE10" or "ask for a gift box").
                </li>
                <li>
                  Check your list carefully. While the request is still in <strong>Draft</strong>, you can edit items,
                  remove an item, or delete the whole Draft.
                </li>
                <li>
                  When everything looks right, click the <strong>Request</strong> button and confirm
                  <strong>Submit request?</strong>. Your request status changes from <strong>Draft</strong> to
                  <strong>Requested</strong>.
                </li>
              </ol>
            </div>

            <!-- 1.2 App Tenant Creates on Behalf of Customer -->
            <div id="sub-req-tenant" class="pp-box pp-box-blue q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-buildings" color="primary" size="20px" />
                <span>1.2 App Tenant: Create a Request on Behalf of a Customer</span>
              </div>
              <p class="pp-manual-text q-mb-sm">
                Sometimes a Customer sends product links on WhatsApp, Messenger, or by phone instead of typing them in
                the app. In that case, the <strong>App Tenant</strong> can create the request for them:
              </p>
              <ol class="pp-manual-list pp-manual-text">
                <li>Go to the <strong>Requests</strong> tab in Proxy Purchase and click <strong>New request</strong>.</li>
                <li>
                  Select the <strong>Customer</strong> (Customer group) from the dropdown list and click
                  <strong>Create request</strong>.
                </li>
                <li>
                  Click <strong>Add item</strong> on that request (or filter by that request in
                  <strong>Order lines</strong> and click <strong>Add item</strong> in the top bar) to enter the
                  <strong>Product URL</strong>, <strong>Quantity</strong>, and <strong>Description</strong> (size,
                  color, barcode, or notes).
                </li>
              </ol>
            </div>

            <!-- 1.3 Bulk Import Using Excel -->
            <div id="sub-req-excel" class="pp-box pp-box-grey q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-file-xls" color="primary" size="20px" />
                <span>1.3 Bulk Import Using Excel (.xlsx)</span>
              </div>
              <p class="pp-manual-text q-mb-sm">
                If a Customer wants to order 10, 20, or 100 items at once, typing them one by one takes too long. The
                <strong>App Tenant</strong> can upload them all in one go using an Excel file:
              </p>
              <ol class="pp-manual-list pp-manual-text">
                <li>
                  First, filter by the Customer's request (from the <strong>Requests</strong> tab or using
                  <strong>Filter &amp; group</strong>). Once a single request is selected, the
                  <strong>Import Excel</strong> button appears in the top bar.
                </li>
                <li>Click <strong>Import Excel</strong>.</li>
                <li>
                  Not sure how the columns should look? Click <strong>Demo Excel</strong> to download a sample
                  <code>.xlsx</code> file with the exact headers.
                </li>
                <li>
                  Fill in your Excel file:
                  <ul class="pp-manual-list pp-manual-subtext q-mt-xs">
                    <li>
                      <strong>Required columns:</strong> <strong>Product URL</strong> and <strong>Quantity</strong>.
                    </li>
                    <li>
                      <strong>Optional columns:</strong> <strong>Description</strong> (write size, color, barcode/SKU
                      here), <strong>Product Name</strong>, <strong>Unit Price</strong>, <strong>Image URL</strong>,
                      and <strong>Order Number</strong>.
                    </li>
                  </ul>
                </li>
                <li>
                  Select your <code>.xlsx</code> file. The screen immediately checks every row and shows how many rows
                  are <strong>valid</strong> and if any row has a mistake—fix any mistakes or import the valid rows right
                  away.
                </li>
              </ol>
            </div>

            <!-- 1.4 What Happens After Submitting? -->
            <div id="sub-req-next" class="pp-box pp-box-amber pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-arrow-right" color="warning" size="20px" />
                <span>1.4 What Happens After Submitting?</span>
              </div>
              <ul class="pp-manual-list pp-manual-text">
                <li>
                  <strong>Customer edits lock:</strong> Once a Customer clicks <strong>Request</strong> to submit, they
                  can no longer edit or cancel items on their own. If they change their mind, they must ask the
                  <strong>App Tenant</strong>.
                </li>
                <li>
                  <strong>App Tenant processes it:</strong> All submitted items appear in the
                  <strong>Order lines</strong> table for the <strong>App Tenant</strong>. From here, the App Tenant
                  checks the links, adds missing product names/images/prices, prepares the shopping carts, and passes
                  them to the <strong>Supplier</strong> to place the order.
                </li>
              </ul>
            </div>
          </section>

          <!-- CHAPTER 2: STEP 2 — ITEM DETAILS, ASSIGN SUPPLIER & CART -->
          <section v-if="activeSection === 'sec-enrich-cart'" id="sec-enrich-cart" class="pp-manual-section">
            <h2 class="pp-chapter-title">
              <q-icon name="ph ph-shopping-cart-simple" color="primary" size="26px" />
              <span>2. Step 2: Item Details, Supplier &amp; Cart</span>
            </h2>

            <p class="pp-manual-text q-mb-lg">
              After a Customer submits a Request, the <strong>App Tenant</strong> prepares each item so the
              <strong>Supplier</strong> has everything ready to buy. This means checking the link, filling in the
              product details, assigning a Supplier, and marking it as added to the store cart.
            </p>

            <!-- 2.1 Check Links & Notes -->
            <div id="sub-ec-review" class="pp-box pp-box-grey q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-magnifying-glass" color="primary" size="20px" />
                <span>2.1 Check the Product Link &amp; Customer Notes</span>
              </div>
              <ol class="pp-manual-list pp-manual-text">
                <li>Open <strong>Order lines</strong> in Proxy Purchase.</li>
                <li>Click the product link on the row to open the store website in a new tab.</li>
                <li>
                  Click <strong>Additional info</strong> on the row to read the Customer's <strong>Description</strong>
                  (size, color, barcode / SKU) and any store <strong>Instructions</strong> (like promo codes).
                </li>
              </ol>
            </div>

            <!-- 2.2 Update Name, Image, Price & Currency -->
            <div id="sub-ec-details" class="pp-box pp-box-blue q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-pencil-simple" color="primary" size="20px" />
                <span>2.2 Update Product Name, Image, Price &amp; Currency</span>
              </div>
              <ol class="pp-manual-list pp-manual-text">
                <li>
                  Click the <strong>Product</strong> cell on any row to open the <strong>Edit order line</strong>
                  drawer.
                </li>
                <li>
                  Fill in the item details from the store website:
                  <ul class="pp-manual-list pp-manual-subtext q-mt-xs">
                    <li>
                      <strong>Product name</strong> — Type a clear name (for example, <em>Zara Wool Jacket</em>) so
                      everyone can recognize it easily.
                    </li>
                    <li>
                      <strong>Image URL</strong> — Paste the product's photo link so the picture shows up in the table.
                    </li>
                    <li>
                      <strong>Customer order unit price</strong> — Type the website price for 1 piece.
                    </li>
                  </ul>
                </li>
                <li>Click <strong>Save</strong>.</li>
                <li>
                  To set or change the store currency (like <strong>GBP</strong>, <strong>USD</strong>, or
                  <strong>EUR</strong>), pick it directly from the <strong>Currency</strong> dropdown on the row.
                </li>
              </ol>
            </div>

            <!-- 2.3 Assign a Supplier -->
            <div id="sub-ec-supplier" class="pp-box pp-box-amber q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-user-check" color="warning" size="20px" />
                <span>2.3 Assign a Supplier (So They Can See What to Order)</span>
              </div>
              <ol class="pp-manual-list pp-manual-text">
                <li>
                  Pick the <strong>Supplier</strong> directly from the <strong>Supplier</strong> dropdown on the row (or
                  inside <strong>Edit order line → Supplier group</strong>).
                </li>
                <li>
                  <strong>Why this matters:</strong> Each <strong>Supplier</strong> only sees items assigned to them.
                  Until you assign a Supplier, the item will not appear in their portal, so they won't know they need
                  to buy it!
                </li>
              </ol>
            </div>

            <!-- 2.4 Mark as Added to Cart -->
            <div id="sub-ec-cart" class="pp-box pp-box-green pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-shopping-cart" color="positive" size="20px" />
                <span>2.4 Record That It Is Added to Cart</span>
              </div>
              <p class="pp-manual-text q-mb-sm">
                Once the <strong>App Tenant</strong> adds the item to the store's shopping cart on the website, record
                it in the app:
              </p>
              <ol class="pp-manual-list pp-manual-text">
                <li>
                  <strong>Quick way:</strong> Type the quantity into the <strong>Cart</strong> box right on the table
                  row, then press <strong>Enter</strong> or click outside to save.
                </li>
                <li>
                  <strong>Drawer way:</strong> Open <strong>Edit order line</strong>, type the
                  <strong>Cart quantity</strong>, and click <strong>Save</strong>.
                </li>
              </ol>
              <p class="pp-manual-subtext q-mt-sm q-mb-none">
                <strong>What this tells the Supplier:</strong> Filling in <strong>Cart</strong> lets the
                <strong>Supplier</strong> know <em>"This item is already in the cart and ready for you to pay and
                check out!"</em>
              </p>
            </div>
          </section>

          <!-- CHAPTER 3: STEP 3 — PLACING THE ORDER -->
          <section v-if="activeSection === 'sec-place-order'" id="sec-place-order" class="pp-manual-section">
            <h2 class="pp-chapter-title">
              <q-icon name="ph ph-check-circle" color="primary" size="26px" />
              <span>3. Step 3: Placing the Order (Marking Ordered)</span>
            </h2>

            <p class="pp-manual-text q-mb-lg">
              Once an item is assigned to a <strong>Supplier</strong> and added to the cart, it is time to buy it from
              the store website and mark it as <strong>Ordered</strong>. Either the <strong>Supplier</strong> or the
              <strong>App Tenant</strong> staff can record this.
            </p>

            <!-- 3.1 Supplier Marks Ordered -->
            <div id="sub-po-supplier" class="pp-box pp-box-amber q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-shopping-bag-open" color="warning" size="20px" />
                <span>3.1 Supplier Places the Order &amp; Marks Ordered</span>
              </div>
              <ol class="pp-manual-list pp-manual-text">
                <li>The <strong>Supplier</strong> opens their portal and sees only the items assigned to them.</li>
                <li>They check out the ready cart on the store website and pay for the order.</li>
                <li>
                  Back in the app, the <strong>Supplier</strong> updates the row with:
                  <ul class="pp-manual-list pp-manual-subtext q-mt-xs">
                    <li><strong>Ordered</strong> quantity — how many pieces were actually bought.</li>
                    <li>
                      <strong>Order # (Store Order ID)</strong> — the store's order number (for example,
                      <code>#ZR-9001</code>). <strong>Always enter this carefully</strong> because Step 4 creates
                      Store AP Bills based on this Order #.
                    </li>
                    <li>
                      <strong>Tracking URL / Tracking ID</strong> — optional at checkout; add it as soon as the store
                      ships the box.
                    </li>
                  </ul>
                </li>
              </ol>
            </div>

            <!-- 3.2 App Tenant Marks Ordered on Behalf -->
            <div id="sub-po-tenant" class="pp-box pp-box-blue q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-buildings" color="primary" size="20px" />
                <span>3.2 App Tenant Marks Ordered on Behalf of Supplier</span>
              </div>
              <p class="pp-manual-text q-mb-sm">
                If a Supplier is busy or sends the order screenshot on WhatsApp instead of updating the portal
                themselves, the <strong>App Tenant</strong> staff can record it for them:
              </p>
              <ol class="pp-manual-list pp-manual-text">
                <li>
                  In <strong>Order lines</strong>, enter the <strong>Ordered</strong> quantity,
                  <strong>Order # (Store Order ID)</strong>, and <strong>Tracking</strong> directly in the row cells (or
                  open <strong>Edit order line</strong>).
                </li>
                <li>
                  Make sure the item status is <strong>Processing</strong>, and check that the <strong>Supplier</strong>
                  and actual price match what was bought before saving.
                </li>
              </ol>
            </div>

            <!-- 3.3 Partial Orders & Split Batches -->
            <div id="sub-po-split" class="pp-box pp-box-grey pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-git-branch" color="primary" size="20px" />
                <span>3.3 What If Only Part of the Request Was Ordered?</span>
              </div>
              <p class="pp-manual-text q-mb-sm">
                Sometimes a Customer asks for <strong>4 pieces</strong>, but the store only has <strong>2</strong> in
                stock (or you buy 2 from one order and 2 from another).
              </p>
              <ul class="pp-manual-list pp-manual-text">
                <li>
                  Just enter <strong>2</strong> in <strong>Ordered</strong>.
                </li>
                <li>
                  The system automatically shows <strong>2</strong> as waiting to arrive from the store, and keeps the
                  other <strong>2</strong> as <strong>Unplaced</strong> so you know 2 are still left to buy or cancel.
                </li>
              </ul>
            </div>
          </section>

          <!-- CHAPTER 4: STEP 4 — CREATING STORE AP BILLS -->
          <section v-if="activeSection === 'sec-store-ap-guide'" id="sec-store-ap-guide" class="pp-manual-section">
            <h2 class="pp-chapter-title">
              <q-icon name="ph ph-receipt" color="primary" size="26px" />
              <span>4. Step 4: Creating Store AP Bills</span>
            </h2>

            <p class="pp-manual-text q-mb-lg">
              Once the <strong>Supplier</strong> places an order on a foreign website, the <strong>App Tenant</strong>
              creates a <strong>Store AP Bill</strong> so the system knows how much money we owe the Supplier for that
              order.
            </p>

            <!-- 4.1 What Is a Store AP Bill? -->
            <div id="sub-ap-what" class="pp-box pp-box-blue q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-currency-gbp" color="primary" size="20px" />
                <span>4.1 What Is a Store AP Bill?</span>
              </div>
              <ul class="pp-manual-list pp-manual-text">
                <li>
                  The <strong>Supplier</strong> pays the website (like Zara or H&amp;M) using their own card abroad.
                </li>
                <li>
                  A <strong>Store AP Bill</strong> is the payout bill from the <strong>App Tenant</strong> to the
                  <strong>Supplier</strong> to pay them back for what they actually spent.
                </li>
                <li>
                  It is always kept in the <strong>store's currency</strong> (such as <strong>GBP</strong>,
                  <strong>USD</strong>, or <strong>EUR</strong>)—not Taka.
                </li>
              </ul>
            </div>

            <!-- 4.2 Which Items Can Be Added? (Status & Requirements) -->
            <div id="sub-ap-status" class="pp-box pp-box-green q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-check-square" color="positive" size="20px" />
                <span>4.2 Which Items Can Be Added? (Status &amp; Rules)</span>
              </div>
              <p class="pp-manual-text q-mb-sm">
                An item will only show up as ready for a Store AP Bill when all of these are true:
              </p>
              <ul class="pp-manual-list pp-manual-text">
                <li>
                  <strong>Status is Processing &amp; Ordered &gt; 0:</strong> The item must already be marked
                  <strong>Ordered</strong> (items still in Draft, Requested, Unplaced, or Cancelled cannot be billed).
                </li>
                <li>
                  <strong>Supplier is assigned:</strong> The system needs to know which Supplier to pay back.
                </li>
                <li>
                  <strong>Store Order # is filled in:</strong> Items without an <strong>Order #</strong> sit under
                  <em>No Order # / Unassigned items</em> until you enter their Store Order ID in Step 3.
                </li>
                <li>
                  <strong>Unbilled pieces left:</strong> It still has ordered pieces that are not already on another
                  Store AP Bill.
                </li>
              </ul>
            </div>

            <!-- 4.3 Order ID Grouping & How to Add Shipping / Other Charges -->
            <div id="sub-ap-how" class="pp-box pp-box-grey q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-stack" color="primary" size="20px" />
                <span>4.3 Order ID Grouping &amp; Adding Shipping / Other Charges</span>
              </div>
              <ol class="pp-manual-list pp-manual-text">
                <li>Click <strong>Store AP bill</strong> in the top header of Proxy Purchase.</li>
                <li>
                  <strong>How bills are grouped by Store Order ID:</strong> On the left side, the app automatically
                  groups all eligible items by <strong>Supplier + Store + Order #</strong>.
                  <ul class="pp-manual-list pp-manual-subtext q-mt-xs">
                    <li>
                      For example, <em>Bob UK · zara.com · #ZR-9001</em> is one Store AP Bill, and
                      <em>Bob UK · zara.com · #ZR-9002</em> is a separate Store AP Bill.
                    </li>
                    <li>
                      If two different Customers' items were bought together in the same <code>#ZR-9001</code>, they
                      appear together inside that one Store AP Bill.
                    </li>
                  </ul>
                </li>
                <li>Click the <strong>Order #</strong> group on the left to create or open its Store AP Bill.</li>
                <li>
                  <strong>How to add shipping, tax, and other charges:</strong> Inside the bill screen (when creating a
                  new bill or editing a <strong>Draft</strong> bill), fill in the three fee boxes in the store's
                  currency:
                  <ul class="pp-manual-list pp-manual-subtext q-mt-xs">
                    <li><strong>Shipping fee</strong> — delivery fee the website charged for that order.</li>
                    <li><strong>Tax fee</strong> — any store VAT / sales tax not already included in the item price.</li>
                    <li><strong>Other fee</strong> — any extra store charge (such as gift wrap or handling).</li>
                  </ul>
                </li>
                <li>Save as a <strong>Draft</strong> (if you still need to tweak fees) or <strong>Post</strong> it.</li>
              </ol>
            </div>

            <!-- 4.4 Updating Drafts & Handling Refunds -->
            <div id="sub-ap-update" class="pp-box pp-box-amber pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-arrows-clockwise" color="warning" size="20px" />
                <span>4.4 Updating Drafts &amp; Handling Refunds</span>
              </div>
              <ul class="pp-manual-list pp-manual-text">
                <li>
                  <strong>If the bill is still a Draft:</strong> You can edit <strong>Shipping fee</strong>,
                  <strong>Tax fee</strong>, and <strong>Other fee</strong> anytime, or click
                  <strong>Update Draft from Order</strong> if more items were added to that same <strong>Order #</strong>
                  or a refund happened.
                </li>
                <li>
                  <strong>If the bill is already Posted or Paid:</strong> Fees and items are locked. If a store later
                  refunds money for a damaged or missing item, the <strong>App Tenant</strong> creates an
                  <strong>AP Vendor Credit Note</strong> from the resolved problem so the payout balance stays accurate.
                </li>
              </ul>
            </div>
          </section>

          <!-- CHAPTER 9: ORDER LINES & BATCHES -->
          <section v-if="activeSection === 'sec-orders'" id="sec-orders" class="pp-manual-section">
            <h2 class="pp-chapter-title">
              <q-icon name="ph ph-list-checks" color="primary" size="26px" />
              <span>9. Order Lines, Batches &amp; Stage Breakdown</span>
            </h2>

            <div id="sub-qty" class="pp-box pp-box-grey q-mb-lg pp-subtopic">
              <div class="pp-box-heading">1.1 Reading the Quantity Column</div>
              <p class="pp-manual-text q-mb-md">
                Each order line shows <strong>Need</strong> (customer requested), <strong>Cart</strong> (added to cart),
                and <strong>Ord</strong> (total placed across all purchase batches), followed by color-coded
                <strong>Stage Breakdown</strong> badges:
              </p>
              <div class="row q-col-gutter-sm q-mb-md">
                <div v-for="badge in stageBadges" :key="badge.label" class="col-12 col-sm-6">
                  <div class="row items-start no-wrap q-gutter-x-sm pp-badge-box">
                    <q-badge :color="badge.color" :outline="badge.outline" class="q-mt-xs flex-shrink-0">
                      {{ badge.label }}
                    </q-badge>
                    <div class="pp-manual-subtext">{{ badge.desc }}</div>
                  </div>
                </div>
              </div>
              <div class="pp-box pp-box-blue">
                <div class="pp-manual-subtext">
                  <strong>Tip:</strong> Click the <q-icon name="ph ph-info" size="16px" /> icon next to the badges on
                  any row to open the full breakdown popover (including BD Warehouse, Packed, Delivered, Cargo Lost,
                  Local Damaged/Lost) summing to <code>Needed</code>.
                </div>
              </div>
            </div>

            <div id="sub-edit" class="pp-box pp-box-grey q-mb-lg pp-subtopic">
              <div class="pp-box-heading">1.2 Editing Order Lines, Quantities &amp; Batches</div>
              <ul class="pp-manual-list pp-manual-text">
                <li>
                  <strong>Open Edit Drawer:</strong> Click the <strong>Product</strong> column on any row to open
                  <em>Edit order line</em>. Here you can update <strong>Product name</strong>,
                  <strong>Image URL</strong>, <strong>Customer order unit price</strong>,
                  <strong>Order number</strong>, <strong>Tracking URL / ID</strong>, <strong>Supplier group</strong>,
                  <strong>Fulfillment</strong>, and <strong>Ordered quantity</strong>.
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

            <div id="sub-cancel" class="pp-box pp-box-amber pp-subtopic">
              <div class="pp-box-heading">1.3 Cancellations</div>
              <ul class="pp-manual-list pp-manual-text">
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

          <!-- CHAPTER 5: STEP 5 — RECEIVING BOXES & STORE PROBLEMS -->
          <section v-if="activeSection === 'sec-uk'" id="sec-uk" class="pp-manual-section">
            <h2 class="pp-chapter-title">
              <q-icon name="ph ph-package" color="primary" size="26px" />
              <span>5. Step 5: Receiving Boxes &amp; Store Problems</span>
            </h2>

            <p class="pp-manual-text q-mb-lg">
              When the store delivers boxes to the <strong>Supplier</strong> abroad, the Supplier (or
              <strong>App Tenant</strong> on their behalf) checks what arrived, flags any missing, damaged, or delayed
              items, and records any store communication.
            </p>

            <!-- 5.1 Checking Incoming Boxes -->
            <div id="sub-uk-parcels" class="pp-box pp-box-green q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-check-square" color="positive" size="20px" />
                <span>5.1 Checking Incoming Boxes (UK Parcels)</span>
              </div>
              <ol class="pp-manual-list pp-manual-text">
                <li>
                  Open the <strong>UK Parcels</strong> tab in the top bar (or use the <strong>Supplier Portal</strong>).
                </li>
                <li>Find the box using its tracking number.</li>
                <li>
                  Check the items inside and mark each one as <strong>Good</strong>, <strong>Damaged</strong>, or
                  <strong>Wrong Item</strong>.
                </li>
                <li>
                  Only <strong>Good</strong> items become <strong>UK Ready</strong> to fly to Bangladesh! If one order
                  arrives in 2 or 3 separate boxes, just record each box as it arrives.
                </li>
              </ol>
            </div>

            <!-- 5.2 Damaged, Wrong, Missing or Lost -->
            <div id="sub-uk-issues" class="pp-box pp-box-amber q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-warning-circle" color="warning" size="20px" />
                <span>5.2 Damaged, Wrong, Missing, or Delayed / Lost Boxes</span>
              </div>
              <ul class="pp-manual-list pp-manual-text">
                <li>
                  <strong>Damaged or Wrong Item:</strong> When you save an item as <strong>Damaged</strong> or
                  <strong>Wrong Item</strong> (with a quick comment), the system automatically opens a problem report
                  (<strong>UK Complaint</strong>) and stops that item from being put on a cargo flight.
                </li>
                <li>
                  <strong>Missing Items from a Box:</strong> If the box arrived but some pieces were missing, click
                  <strong>Flag Missing Item</strong> on that order.
                </li>
                <li>
                  <strong>Delayed or Lost Box:</strong> If the courier lost the whole box and it never arrived, click
                  <strong>Mark Parcel Lost</strong> on that unreceived parcel.
                </li>
              </ul>
            </div>

            <!-- 5.3 Supplier <-> Store Communication -->
            <div id="sub-uk-comm" class="pp-box pp-box-grey q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-chat-circle-dots" color="primary" size="20px" />
                <span>5.3 Supplier ↔ Store Communication</span>
              </div>
              <ul class="pp-manual-list pp-manual-text">
                <li>
                  The <strong>Supplier</strong> talks directly to the store (chasing delayed boxes, returning broken or
                  wrong items, or asking for a replacement or refund).
                </li>
                <li>
                  In the app, the <strong>Supplier</strong> types the <strong>Return tracking #</strong> and
                  <strong>comments</strong> on the problem so the <strong>App Tenant</strong> can see the latest update
                  from the store.
                </li>
                <li>
                  <strong>Important rule:</strong> Suppliers only report and update problems—they never close/resolve a
                  complaint themselves. Only the <strong>App Tenant</strong> resolves it.
                </li>
              </ul>
            </div>

            <!-- 5.4 App Tenant Resolves Problems -->
            <div id="sub-uk-resolve" class="pp-box pp-box-blue pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-wrench" color="primary" size="20px" />
                <span>5.4 App Tenant Resolves the Problem (UK Complaints)</span>
              </div>
              <ol class="pp-manual-list pp-manual-text">
                <li>
                  Click <strong>UK Complaints</strong> in the top header (or click a red
                  <q-badge color="negative" label="Open Complaint" /> badge on any row).
                </li>
                <li>
                  Pick how the problem ended:
                  <ul class="pp-manual-list pp-manual-subtext q-mt-xs">
                    <li>
                      <strong>Replaced</strong> — The store sent a new item (when the replacement box arrives, mark it as
                      <strong>Good</strong> in UK Parcels).
                    </li>
                    <li>
                      <strong>Refunded</strong> — The store gave the money back (the app shows whether it updates a
                      Draft Store AP Bill or needs an <strong>AP Vendor Credit Note</strong>).
                    </li>
                    <li>
                      <strong>Written Off</strong> — No replacement or refund; choose who takes the loss (Store,
                      Supplier, or App Tenant).
                    </li>
                  </ul>
                </li>
              </ol>
            </div>
          </section>

          <!-- CHAPTER 6: STEP 6 — CARGO FLIGHTS, SHIPMENTS & CARGO BILLS -->
          <section v-if="activeSection === 'sec-cargo'" id="sec-cargo" class="pp-manual-section">
            <h2 class="pp-chapter-title">
              <q-icon name="ph ph-airplane-takeoff" color="primary" size="26px" />
              <span>6. Step 6: Cargo Flights, Shipments &amp; Cargo Bills</span>
            </h2>

            <p class="pp-manual-text q-mb-lg">
              Once items are received in <strong>Good</strong> condition abroad, it is time to put them on an air
              cargo flight to Bangladesh. In the app, a flight is called a <strong>Shipment</strong>, and the
              <strong>App Tenant</strong> creates the shipment, tracks the flight, and records the
              <strong>Cargo AP Bill</strong>.
            </p>

            <!-- 6.1 Which Items Can Fly? -->
            <div id="sub-flight-ready" class="pp-box pp-box-green q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-check-circle" color="positive" size="20px" />
                <span>6.1 Which Items Are Ready to Fly?</span>
              </div>
              <ul class="pp-manual-list pp-manual-text">
                <li>
                  Only items marked <strong>Good</strong> in <strong>UK Parcels</strong> (Step 5) have
                  <strong>UK Ready</strong> pieces available to add to a flight.
                </li>
                <li>
                  Items that are still <strong>UK Pending</strong> (not arrived yet), <strong>Damaged</strong>,
                  <strong>Wrong Item</strong>, <strong>Missing</strong>, or have an <strong>Open Complaint</strong>
                  cannot be added to a shipment.
                </li>
              </ul>
            </div>

            <!-- 6.2 Create Shipment & Add Items -->
            <div id="sub-flight-create" class="pp-box pp-box-blue q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-airplane-in-flight" color="primary" size="20px" />
                <span>6.2 Create a Shipment &amp; Add Items</span>
              </div>
              <ol class="pp-manual-list pp-manual-text">
                <li>Click <strong>Cargo AP bill</strong> in the top header of Proxy Purchase to open Shipments.</li>
                <li>Click <strong>Create shipment</strong> to start a new flight (it starts as a <strong>Draft</strong>).</li>
                <li>
                  Click <strong>Add item</strong> to pick <strong>UK Ready</strong> items and choose how many pieces are
                  going on this flight. <em>(Multiple Suppliers can share one flight, or one order can be split across
                  different flights.)</em>
                </li>
                <li>
                  <strong>Important rule:</strong> Once the flight moves out of <strong>Draft</strong>, the item list is
                  locked so nobody accidentally changes what is inside the boxes. If you need to cancel a flight before
                  Cargo checks it in, click <strong>Cancel Flight</strong> to send all items back to
                  <strong>UK Ready</strong>.
                </li>
              </ol>
            </div>

            <!-- 6.3 Airport Check-In & BD Arrival -->
            <div id="sub-flight-track" class="pp-box pp-box-grey q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-package" color="primary" size="20px" />
                <span>6.3 Airport Check-In &amp; Arriving in Bangladesh</span>
              </div>
              <p class="pp-manual-text q-mb-sm">
                Remember: <strong>Cargo</strong> never logs into this app—the <strong>App Tenant</strong> enters all
                flight updates:
              </p>
              <ul class="pp-manual-list pp-manual-text">
                <li>
                  <strong>At Airport Check-In (Cargo Warehouse):</strong> Enter how many pieces <strong>Cargo</strong>
                  received. If anything was short at handoff, split the difference into <strong>Return UK</strong>
                  (goes back to UK Ready) or <strong>Handoff Lost</strong> (with a Cargo Claim amount).
                </li>
                <li>
                  <strong>In Flight → Arrived in BD:</strong> When the plane lands in Bangladesh, count what arrived:
                  good pieces go into <strong>BD Warehouse</strong> (ready for packing!), while any
                  <strong>BD Damaged</strong> or <strong>Flight Lost</strong> items are recorded with a Cargo Claim
                  amount and automatically excluded from Customer bills.
                </li>
              </ul>
            </div>

            <!-- 6.4 Weight, Cargo AP Bill & Claims -->
            <div id="sub-flight-bill" class="pp-box pp-box-amber pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-scales" color="warning" size="20px" />
                <span>6.4 Total Weight, Cargo AP Bill &amp; Cargo Claims</span>
              </div>
              <ol class="pp-manual-list pp-manual-text">
                <li>
                  Enter the flight's <strong>Total weight</strong> and click <strong>Save weight</strong>.
                </li>
                <li>
                  Click <strong>Add cargo AP bill</strong> to create the <strong>Cargo AP Bill</strong> (the bill we owe
                  the <strong>Cargo</strong> company for flying this shipment) in the currency they charge.
                </li>
                <li>
                  <strong>Cargo Claims:</strong> If Cargo lost or damaged anything during handoff or flight, the claim
                  amount automatically deducts from the Cargo AP Bill (and any extra credit carries forward to reduce
                  future Cargo AP Bills).
                </li>
              </ol>
            </div>
          </section>

          <!-- CHAPTER 7: STEP 7 — LOCAL WAREHOUSE & CUSTOMER BUNDLES -->
          <section v-if="activeSection === 'sec-bd-bundle'" id="sec-bd-bundle" class="pp-manual-section">
            <h2 class="pp-chapter-title">
              <q-icon name="ph ph-package" color="primary" size="26px" />
              <span>7. Step 7: Local Warehouse &amp; Customer Bundles</span>
            </h2>

            <p class="pp-manual-text q-mb-lg">
              Once the cargo flight lands in Bangladesh and the <strong>App Tenant</strong> checks in the good items,
              they sit in the <strong>BD Warehouse</strong>. Now the Dhaka team gathers all arrived items for each
              Customer, packs them into one box (a <strong>Customer Bundle</strong>), and weighs it.
            </p>

            <!-- 7.1 Packing Arrived Items -->
            <div id="sub-bd-pack" class="pp-box pp-box-green q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-cube" color="positive" size="20px" />
                <span>7.1 Create a Customer Bundle &amp; Pack Arrived Items</span>
              </div>
              <ol class="pp-manual-list pp-manual-text">
                <li>Click <strong>AR bills</strong> in the top header of Proxy Purchase and select the <strong>Customer</strong>.</li>
                <li>Create a new <strong>Customer Bundle</strong> (for example, <code>BND-001</code>).</li>
                <li>
                  Select the Customer's arrived <strong>BD Warehouse</strong> items and pack them into the bundle.
                </li>
                <li>
                  <strong>Note on lost items in BD:</strong> If an unpacked item is lost inside the BD warehouse, it can
                  be marked as local warehouse loss. Once an item is packed into a bundle or billed, it is protected from
                  being marked lost.
                </li>
              </ol>
            </div>

            <!-- 7.2 Weighing the Bundle -->
            <div id="sub-bd-weigh" class="pp-box pp-box-blue pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-scales" color="primary" size="20px" />
                <span>7.2 Weigh the Packed Bundle</span>
              </div>
              <ol class="pp-manual-list pp-manual-text">
                <li>Put the Customer's packed package on the scale in Dhaka.</li>
                <li>
                  Enter the <strong>Bundle weight (kg)</strong> on the bundle and save it.
                </li>
                <li>
                  <strong>Why this matters:</strong> The final <strong>AR Cargo Bill</strong> (Step 8) uses this exact
                  measured weight to calculate the Customer's Taka cargo charge!
                </li>
              </ol>
            </div>
          </section>

          <!-- CHAPTER 8: STEP 8 — CUSTOMER AR BILLS, PAYMENT & DELIVERY -->
          <section v-if="activeSection === 'sec-billing'" id="sec-billing" class="pp-manual-section">
            <h2 class="pp-chapter-title">
              <q-icon name="ph ph-receipt" color="primary" size="26px" />
              <span>8. Step 8: Customer AR Bills, Payment &amp; Delivery</span>
            </h2>

            <p class="pp-manual-text q-mb-lg">
              Now it is time to bill the <strong>Customer</strong> in <strong>Taka (BDT)</strong>, collect payment, and
              hand over their package. Every Customer Bundle staples two kinds of bills together: <strong>Store AR
              Bills</strong> (for the items) and the <strong>AR Cargo Bill</strong> (for the weight).
            </p>

            <!-- 8.1 Store AR Bills -->
            <div id="sub-ar-store" class="pp-box pp-box-grey q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-file-text" color="primary" size="20px" />
                <span>8.1 Store AR Bills (Item Cost in Taka)</span>
              </div>
              <ul class="pp-manual-list pp-manual-text">
                <li>
                  <strong>Grouped by Store Order #:</strong> Store AR Bills are created per
                  <strong>Customer + Store + Order #</strong> (so items from Zara and H&amp;M, or two different Store
                  Order IDs, get their own clear bills).
                </li>
                <li>
                  <strong>Draft &amp; Print Copy:</strong> You can create a <strong>Draft</strong> AR bill and click
                  <strong>Print</strong> anytime to share or download a copy showing what was ordered and its Taka
                  price.
                </li>
                <li>
                  <strong>Finalizing after Arrival:</strong> Only items that actually arrived and were packed into the
                  bundle are finalized and issued for payment (lost or damaged items are automatically excluded).
                </li>
                <li>
                  <strong>How the Taka price is calculated:</strong> Real store checkout price + profit % + store extras
                  (shipping/tax, added once per Order #) × the chosen exchange rate.
                </li>
              </ul>
            </div>

            <!-- 8.2 Shipping, Tax & Split Shipments -->
            <div id="sub-ar-extras" class="pp-box pp-box-amber q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-split-horizontal" color="warning" size="20px" />
                <span>8.2 Same Order # in Different Shipments (Charges Only Once!)</span>
              </div>
              <p class="pp-manual-text q-mb-sm">
                Sometimes items from the <strong>same Store Order #</strong> (for example, <code>#ZR-9001</code>) arrive
                in Bangladesh on <strong>two different cargo flights</strong> (Flight 1 and Flight 2). Here is how the
                system makes sure the Customer is never charged twice:
              </p>
              <ul class="pp-manual-list pp-manual-text">
                <li>
                  <strong>1st Shipment (First Store AR Bill):</strong> When the first item arrives and you create the
                  <strong>1st Store AR Bill</strong> for <code>#ZR-9001</code>, the store's <strong>shipping, tax, and
                  other charges</strong> are automatically pre-filled and added once.
                </li>
                <li>
                  <strong>2nd Shipment (Second Store AR Bill):</strong> When the remaining item from
                  <code>#ZR-9001</code> arrives later on Flight 2 and you create the <strong>2nd Store AR Bill</strong>,
                  the system sees a Store AR Bill already exists for that Order #—so store shipping, tax, and other
                  charges automatically stay <strong>0</strong>!
                </li>
                <li>
                  <strong>Separate Bundle Weights:</strong> Each shipment/bundle is weighed separately in Dhaka, so each
                  bundle gets its own <strong>AR Cargo Bill</strong> for its own weight.
                </li>
              </ul>
            </div>

            <!-- 8.3 Bundle Cargo AR Bill -->
            <div id="sub-ar-cargo" class="pp-box pp-box-blue q-mb-lg pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-airplane-landing" color="primary" size="20px" />
                <span>8.3 AR Cargo Bill (Weight Charge in Taka)</span>
              </div>
              <ol class="pp-manual-list pp-manual-text">
                <li>After weighing the bundle in Step 7, click <strong>Create AR Cargo Bill</strong> on the bundle.</li>
                <li>
                  The system calculates the cargo charge in <strong>Taka (BDT)</strong>:
                  <code>Bundle Weight (kg) × Rate per kg × Exchange Rate</code>.
                </li>
                <li>
                  The <strong>AR Cargo Bill</strong> is automatically stapled together with the Customer's
                  <strong>Store AR Bills</strong> inside the bundle so the Customer sees one clear total.
                </li>
              </ol>
            </div>

            <!-- 8.4 Payment & Final Handover -->
            <div id="sub-ar-handover" class="pp-box pp-box-green pp-subtopic">
              <div class="pp-box-heading">
                <q-icon name="ph ph-hand-coins" color="positive" size="20px" />
                <span>8.4 Payment &amp; Final Handover to Customer</span>
              </div>
              <ol class="pp-manual-list pp-manual-text">
                <li>
                  Record the Customer's <strong>Taka (BDT)</strong> payments on the AR bills inside the bundle (full or
                  partial payments).
                </li>
                <li>
                  Hand over the packed box to the Customer and record the <strong>Handover / Delivered</strong>
                  quantity on the bundle.
                </li>
                <li>
                  Once all items in a store order are billed/delivered (or resolved), the order is complete!
                </li>
              </ol>
            </div>
          </section>

          <!-- CHAPTER FOOTER NAVIGATION (PREVIOUS / NEXT) -->
          <div class="pp-chapter-footer row items-center justify-between q-gutter-sm q-mt-xl q-pt-md q-pb-md">
            <div>
              <TfBtn
                v-if="prevSection"
                variant="secondary"
                size="md"
                icon="ph ph-arrow-left"
                :label="`Previous: ${prevSection.label}`"
                @click="selectSection(prevSection.id)"
              />
            </div>
            <div>
              <TfBtn
                v-if="nextSection"
                variant="primary"
                size="md"
                icon-right="ph ph-arrow-right"
                :label="`Next: ${nextSection.label}`"
                @click="selectSection(nextSection.id)"
              />
            </div>
          </div>
        </main>
      </div>
    </div>
  </q-page>
</template>

<script setup lang="ts">
import { computed, nextTick, onMounted, ref } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import TfBtn from 'src/components/ui/TfBtn.vue';

interface ManualSubtopic {
  id: string;
  label: string;
}

interface ManualSection {
  id: string;
  label: string;
  icon: string;
  subtopics: ManualSubtopic[];
}

const activeSection = ref('sec-overview');
const activeSubtopic = ref('sub-what');
const detailPaneRef = ref<HTMLElement | null>(null);

const tocSections: ManualSection[] = [
  {
    id: 'sec-overview',
    label: 'Welcome & Core Roles',
    icon: 'ph ph-compass',
    subtopics: [
      { id: 'sub-what', label: 'What is Proxy Purchase?' },
      { id: 'sub-who', label: 'Who is this system for?' },
      { id: 'sub-roles', label: 'The 4 Core Roles' },
      { id: 'sub-steps', label: 'How One Order Travels' },
    ],
  },
  {
    id: 'sec-request',
    label: '1. Step 1: Creating a Request',
    icon: 'ph ph-paper-plane-tilt',
    subtopics: [
      { id: 'sub-req-customer', label: '1.1 Customer Creates a Request' },
      { id: 'sub-req-tenant', label: '1.2 App Tenant Creates for Customer' },
      { id: 'sub-req-excel', label: '1.3 Bulk Import with Excel' },
      { id: 'sub-req-next', label: '1.4 What Happens Next?' },
    ],
  },
  {
    id: 'sec-enrich-cart',
    label: '2. Step 2: Item Details, Supplier & Cart',
    icon: 'ph ph-shopping-cart-simple',
    subtopics: [
      { id: 'sub-ec-review', label: '2.1 Check Links & Notes' },
      { id: 'sub-ec-details', label: '2.2 Update Name, Image & Price' },
      { id: 'sub-ec-supplier', label: '2.3 Assign a Supplier' },
      { id: 'sub-ec-cart', label: '2.4 Mark as Added to Cart' },
    ],
  },
  {
    id: 'sec-place-order',
    label: '3. Step 3: Placing the Order',
    icon: 'ph ph-check-circle',
    subtopics: [
      { id: 'sub-po-supplier', label: '3.1 Supplier Marks Ordered' },
      { id: 'sub-po-tenant', label: '3.2 App Tenant Marks Ordered' },
      { id: 'sub-po-split', label: '3.3 Partial Orders & Split Batches' },
    ],
  },
  {
    id: 'sec-store-ap-guide',
    label: '4. Step 4: Creating Store AP Bills',
    icon: 'ph ph-receipt',
    subtopics: [
      { id: 'sub-ap-what', label: '4.1 What Is a Store AP Bill?' },
      { id: 'sub-ap-status', label: '4.2 Which Items Can Be Added?' },
      { id: 'sub-ap-how', label: '4.3 Order ID & Store Charges' },
      { id: 'sub-ap-update', label: '4.4 Updating Drafts & Refunds' },
    ],
  },
  {
    id: 'sec-uk',
    label: '5. Step 5: Receiving & Problems',
    icon: 'ph ph-package',
    subtopics: [
      { id: 'sub-uk-parcels', label: '5.1 Checking Incoming Boxes' },
      { id: 'sub-uk-issues', label: '5.2 Damaged, Wrong or Missing' },
      { id: 'sub-uk-comm', label: '5.3 Supplier ↔ Store Communication' },
      { id: 'sub-uk-resolve', label: '5.4 App Tenant Resolves Problems' },
    ],
  },
  {
    id: 'sec-cargo',
    label: '6. Step 6: Cargo Flights & Bills',
    icon: 'ph ph-airplane-takeoff',
    subtopics: [
      { id: 'sub-flight-ready', label: '6.1 Which Items Can Fly?' },
      { id: 'sub-flight-create', label: '6.2 Create Shipment & Add Items' },
      { id: 'sub-flight-track', label: '6.3 Airport & BD Arrival' },
      { id: 'sub-flight-bill', label: '6.4 Weight, Cargo AP Bill & Claims' },
    ],
  },
  {
    id: 'sec-bd-bundle',
    label: '7. Step 7: Local Warehouse & Bundles',
    icon: 'ph ph-package',
    subtopics: [
      { id: 'sub-bd-pack', label: '7.1 Pack Customer Bundle' },
      { id: 'sub-bd-weigh', label: '7.2 Weigh the Bundle' },
    ],
  },
  {
    id: 'sec-billing',
    label: '8. Step 8: AR Bills & Delivery',
    icon: 'ph ph-receipt',
    subtopics: [
      { id: 'sub-ar-store', label: '8.1 Store AR Bills (Taka)' },
      { id: 'sub-ar-extras', label: '8.2 Split Shipments & Fees' },
      { id: 'sub-ar-cargo', label: '8.3 AR Cargo Bill (Weight)' },
      { id: 'sub-ar-handover', label: '8.4 Payment & Handover' },
    ],
  },
  {
    id: 'sec-orders',
    label: '9. Order Lines Quick Reference',
    icon: 'ph ph-list-checks',
    subtopics: [
      { id: 'sub-qty', label: '9.1 Quantity Column' },
      { id: 'sub-edit', label: '9.2 Editing & Batches' },
      { id: 'sub-cancel', label: '9.3 Cancellations' },
    ],
  },
];

const currentSectionIndex = computed(() => tocSections.findIndex((s) => s.id === activeSection.value));
const prevSection = computed(() =>
  currentSectionIndex.value > 0 ? tocSections[currentSectionIndex.value - 1] : null
);
const nextSection = computed(() =>
  currentSectionIndex.value >= 0 && currentSectionIndex.value < tocSections.length - 1
    ? tocSections[currentSectionIndex.value + 1]
    : null
);

const route = useRoute();
const router = useRouter();

const syncUrlQuery = (sectionId: string, subtopicId: string) => {
  void router.replace({
    query: {
      ...route.query,
      section: sectionId,
      topic: subtopicId || undefined,
    },
  });
};

const scrollDetailToTop = () => {
  if (detailPaneRef.value && detailPaneRef.value.scrollHeight > detailPaneRef.value.clientHeight) {
    detailPaneRef.value.scrollTo({ top: 0, behavior: 'smooth' });
  } else {
    window.scrollTo({ top: 0, behavior: 'smooth' });
  }
};

const scrollToSubtopicEl = (subtopicId: string) => {
  const el = document.getElementById(subtopicId);
  if (el) {
    el.scrollIntoView({ behavior: 'smooth', block: 'start' });
  }
};

const selectSection = (id: string) => {
  activeSection.value = id;
  const sec = tocSections.find((s) => s.id === id);
  const firstSubtopic = sec?.subtopics[0]?.id ?? '';
  activeSubtopic.value = firstSubtopic;
  syncUrlQuery(id, firstSubtopic);
  void nextTick(() => {
    scrollDetailToTop();
  });
};

const selectSubtopic = (sectionId: string, subtopicId: string) => {
  activeSection.value = sectionId;
  activeSubtopic.value = subtopicId;
  syncUrlQuery(sectionId, subtopicId);
  void nextTick(() => {
    scrollToSubtopicEl(subtopicId);
  });
};

onMounted(() => {
  const rawSection = typeof route.query.section === 'string' ? route.query.section : '';
  const rawTopic = typeof route.query.topic === 'string' ? route.query.topic : '';
  const matchedSection = tocSections.find((s) => s.id === rawSection);

  if (matchedSection) {
    activeSection.value = matchedSection.id;
    const matchedTopic = matchedSection.subtopics.find((t) => t.id === rawTopic);
    activeSubtopic.value = matchedTopic ? matchedTopic.id : matchedSection.subtopics[0]?.id ?? '';
    if (matchedTopic) {
      void nextTick(() => {
        scrollToSubtopicEl(matchedTopic.id);
      });
    }
  } else if (rawTopic) {
    const parentByTopic = tocSections.find((s) => s.subtopics.some((t) => t.id === rawTopic));
    if (parentByTopic) {
      activeSection.value = parentByTopic.id;
      activeSubtopic.value = rawTopic;
      void nextTick(() => {
        scrollToSubtopicEl(rawTopic);
      });
    }
  }
});

const coreRoles = [
  {
    title: '1. App Tenant (Brandwala / BD Office)',
    icon: 'ph ph-buildings',
    iconColor: 'primary',
    boxClass: 'pp-box-blue',
    subtitle: 'Runs the whole system and can also step in to help Customers or Suppliers.',
    points: [
      'Checks product links, prepares shopping carts, and handles cancellations or store problems (missing, broken, or wrong items).',
      'Tracks Cargo flights, checks boxes when they land in Dhaka, and packs & weighs each Customer package.',
      'Creates all Customer, Supplier, and Cargo bills, records Taka payments, and settles Supplier profit shares.',
    ],
  },
  {
    title: '2. Supplier (UK / US / EU Partner)',
    icon: 'ph ph-shopping-cart',
    iconColor: 'warning',
    boxClass: 'pp-box-amber',
    subtitle: 'Buys items from foreign websites and receives boxes abroad. Only 3 simple jobs:',
    points: [
      'Places the order on the website from the cart App Tenant prepared, and enters the real price, order number, and tracking.',
      'Checks incoming boxes from the store and marks items as Good, Damaged, Wrong Item, or Missing.',
      'Hands over Good items to Cargo. Gets paid back for store costs plus a share of the profit.',
    ],
  },
  {
    title: '3. Customer (Buyer in BD)',
    icon: 'ph ph-user',
    iconColor: 'positive',
    boxClass: 'pp-box-green',
    subtitle: 'Someone in Bangladesh who wants to buy products from abroad.',
    points: [
      'Sends product links, how many pieces they want, and an estimated price.',
      'Can cancel items only while the request is still a Draft (before submitting).',
      'Receives their packed box in Bangladesh and pays in Taka (BDT) for the items and cargo weight.',
    ],
  },
  {
    title: '4. Cargo (Cargo Company)',
    icon: 'ph ph-airplane-tilt',
    iconColor: 'grey-7',
    boxClass: 'pp-box-grey',
    subtitle: 'Flies the boxes from abroad to Bangladesh. Does not log into this app.',
    points: [
      'Has zero system tasks — they never use the app or enter any data.',
      'Receives packed boxes from the Supplier and delivers them to the App Tenant in Bangladesh.',
      'App Tenant records all flight handovers, airport checks, arrival counts, and Cargo bills for them.',
    ],
  },
];

const lifecycleSteps = [
  {
    num: '1',
    title: 'Customer Requests',
    desc: 'The Customer sends product links and how many pieces they want (or App Tenant imports a list from Excel).',
  },
  {
    num: '2',
    title: 'Cart & Online Order',
    desc: 'App Tenant prepares the store cart. The Supplier checks out, adds the real price, order number, and tracking.',
  },
  {
    num: '3',
    title: 'Box Arrives Abroad',
    desc: 'When the store delivers the box, the Supplier marks each item as Good, Damaged, or Wrong Item.',
  },
  {
    num: '4',
    title: 'Flies to Bangladesh',
    desc: 'Good items are handed to Cargo for a flight, checked at the airport, and counted again when they land in BD.',
  },
  {
    num: '5',
    title: 'Packed & Weighed in BD',
    desc: 'App Tenant gathers all arrived items for one Customer, packs them into one package, and weighs it.',
  },
  {
    num: '6',
    title: 'Billed & Delivered',
    desc: 'The Customer gets their Taka bills (items + cargo weight), pays, and receives their package.',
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
.pp-manual-page {
  height: calc(100vh - 52px);
  display: flex;
  flex-direction: column;
  overflow: hidden;
}

.pp-manual-container {
  width: 100%;
  max-width: 1280px;
  height: 100%;
  display: flex;
  flex-direction: column;
  min-height: 0;
}

.pp-manual-header,
.pp-manual-sep {
  flex-shrink: 0;
}

.pp-manual-body {
  flex: 1;
  min-height: 0;
  display: flex;
  gap: 20px;
  align-items: stretch;
}

.pp-manual-toc {
  flex: 0 0 240px;
  width: 240px;
  height: 100%;
  overflow-y: auto;
  padding-right: 4px;
}

.pp-manual-content {
  flex: 1;
  min-width: 0;
  height: 100%;
  overflow-y: auto;
  padding-right: 8px;
}

.pp-manual-nav-box {
  padding: 12px;
  border-radius: 10px;
  background: var(--tf-neutral-canvas);
  border: 1px solid var(--tf-neutral-border);
}

.pp-manual-nav-title {
  font-size: 0.78rem;
  font-weight: 700;
  text-transform: uppercase;
  letter-spacing: 0.06em;
  color: var(--tf-neutral-muted);
  padding: 4px 8px 8px;
}

.pp-nav-item {
  width: 100%;
  display: flex;
  align-items: flex-start;
  gap: 8px;
  padding: 8px 10px;
  border: none;
  border-radius: 8px;
  background: transparent;
  color: var(--tf-neutral-ink);
  font-size: 0.9rem;
  font-weight: 600;
  line-height: 1.35;
  text-align: left;
  white-space: normal;
  word-break: break-word;
  cursor: pointer;
  transition: background-color 0.15s ease, color 0.15s ease;
}

.pp-nav-item :deep(.q-icon) {
  margin-top: 2px;
}

.pp-nav-label {
  flex: 1;
  min-width: 0;
}

.pp-nav-item:hover {
  background: var(--tf-hover-bg);
}

.pp-nav-item.is-active {
  background: var(--tf-theme-primary-soft);
  color: var(--tf-theme-primary);
}

.pp-nav-sublist {
  display: flex;
  flex-direction: column;
  gap: 2px;
  padding: 3px 0 6px 24px;
}

.pp-nav-subitem {
  width: 100%;
  text-align: left;
  padding: 5px 8px;
  border: none;
  border-radius: 6px;
  background: transparent;
  color: var(--tf-neutral-muted);
  font-size: 0.84rem;
  line-height: 1.35;
  white-space: normal;
  word-break: break-word;
  cursor: pointer;
  transition: background-color 0.15s ease, color 0.15s ease;
}

.pp-nav-subitem:hover {
  background: var(--tf-hover-bg);
  color: var(--tf-neutral-ink);
}

.pp-nav-subitem.is-active {
  color: var(--tf-theme-primary);
  font-weight: 600;
}

.pp-manual-section {
  scroll-margin-top: 20px;
}

.pp-subtopic {
  scroll-margin-top: 20px;
}

.pp-chapter-title {
  display: flex;
  align-items: center;
  gap: 10px;
  margin: 0 0 20px;
  font-size: 1.45rem;
  font-weight: 700;
  line-height: 1.3;
  color: var(--tf-neutral-ink);
}

.pp-section-heading {
  font-size: 1.15rem;
  font-weight: 700;
  margin-bottom: 12px;
  color: var(--tf-neutral-ink);
}

.pp-manual-text {
  font-size: 1.02rem;
  line-height: 1.7;
  color: var(--tf-neutral-ink);
}

.pp-manual-subtext {
  font-size: 0.95rem;
  line-height: 1.65;
  color: var(--tf-neutral-ink);
}

.pp-role-subtitle {
  font-size: 0.94rem;
  line-height: 1.5;
  color: var(--tf-neutral-muted);
}

.pp-box {
  padding: 16px 20px;
  border-radius: 10px;
  border: 1px solid var(--tf-neutral-border);
}

.pp-box-grey {
  background: var(--tf-neutral-canvas);
}

.pp-box-blue {
  background: color-mix(in srgb, var(--tf-info, #0284c7) 8%, var(--tf-neutral-surface));
  border-color: color-mix(in srgb, var(--tf-info, #0284c7) 28%, var(--tf-neutral-border));
}

.pp-box-green {
  background: color-mix(in srgb, var(--tf-success, #16a34a) 8%, var(--tf-neutral-surface));
  border-color: color-mix(in srgb, var(--tf-success, #16a34a) 28%, var(--tf-neutral-border));
}

.pp-box-amber {
  background: color-mix(in srgb, var(--tf-warning, #d97706) 9%, var(--tf-neutral-surface));
  border-color: color-mix(in srgb, var(--tf-warning, #d97706) 30%, var(--tf-neutral-border));
}

.pp-box-heading {
  display: flex;
  align-items: center;
  gap: 8px;
  font-size: 1.08rem;
  font-weight: 700;
  margin-bottom: 10px;
  color: var(--tf-neutral-ink);
}

.pp-box-heading-inline {
  font-size: 1.04rem;
  font-weight: 700;
  color: var(--tf-neutral-ink);
}

.pp-step-num {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  width: 26px;
  height: 26px;
  border-radius: 999px;
  background: var(--tf-theme-primary);
  color: var(--tf-theme-on-primary, #ffffff);
  font-size: 0.85rem;
  font-weight: 700;
  flex-shrink: 0;
}

.pp-badge-box {
  padding: 10px 12px;
  border-radius: 8px;
  background: var(--tf-neutral-surface);
  border: 1px solid var(--tf-neutral-border);
}

.pp-manual-list {
  margin: 0;
  padding-left: 22px;
}

.pp-manual-list li + li {
  margin-top: 8px;
}

.pp-chapter-footer {
  border-top: 1px solid var(--tf-neutral-border);
}

@media (max-width: 1023px) {
  .pp-manual-page {
    height: auto;
    overflow: visible;
  }

  .pp-manual-container {
    height: auto;
  }

  .pp-manual-body {
    flex-direction: column;
  }

  .pp-manual-toc,
  .pp-manual-content {
    flex: none;
    width: 100%;
    height: auto;
    overflow-y: visible;
    padding-right: 0;
  }
}
</style>
