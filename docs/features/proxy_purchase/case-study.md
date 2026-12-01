# Proxy Purchase — Case Study & Process Guide

**Who this is for:**
- **Stakeholders** (to verify that every real-life situation works the way the business expects)
- **Junior Developers** (to understand the full process, database rules, and edge cases)

**Cast used in all examples:**
- **Tenant / App:** **Brandwala** (BD office, billing, bundle packing/weighing, and settlement)
- **Customers:** **Rose**, **Tanvir**, **Nadia** (buy from Bangladesh, pay in **BDT**)
- **UK Purchasing Suppliers:** **Bob UK** (`50%` profit share, default) and **Sara UK** (`40%` profit share) — buy from UK/US/EU stores in selectable store currencies (`GBP`, `USD`, `EUR`, etc.)
- **Cargo Company:** **SkyCargo** (separate UK → BD freight carrier)

---

## Tasks by Role (Quick Summary)

- **Customer (`Rose`, `Tanvir`, `Nadia`):**
  - Puts order requests (product links, `needed_qty`, estimated price, store currency).
  - Cancels items **only while creating a request in `draft` mode** (once submitted, the customer cannot cancel).
  - Receives packed bundles in BD and pays Store AR Bills + Bundle Cargo AR Bills (`BDT`).
- **UK Supplier (`Bob UK`, `Sara UK`):**
  - Confirms order placed (`origin_order_number`, `placed_qty`, `web_purchase_price`, store fees) on carts prepared by Brandwala.
  - Records what they get from the store (incoming parcels, item conditions, and missing/damaged/wrong/lost flags).
  - Manages store–supplier relations (returning wrong/broken items to the store, chasing replacements and refunds). In the system this is **part of input #2**: they add `return_tracking_number` / comments on the complaint. They **never resolve** complaints. Only Brandwala resolves them.
  - Puts their UK-received items into cargo (direct handover to `SkyCargo`).
- **Cargo Company (`SkyCargo`):**
  - **No system tasks (0 inputs)** — purely an external freight carrier; Brandwala records all cargo check-ins, short-receives, transit losses/claims, and Cargo AP bills.
- **Tenant (`Brandwala`):**
  - **Can do everything** — and **can also act on behalf of different roles** (creating requests for customers, or confirming order placement / inputting received parcels / putting items into cargo on behalf of a supplier).
  - **People & Config:** Manages Customers, UK Suppliers (including `profit_share_pct`), and Cargo Companies.
  - **Cart Preparation & Excel Import:** Prepares and readies all store shopping carts (`cart_qty`) for UK suppliers, and can bulk-import order lines from Excel (`.xlsx`, including optional/nullable `tracking_url` and `tracking_id`). After a request is submitted, **only Brandwala** can cancel the still-unplaced qty (e.g. out of stock / customer asked by phone) → `cancelled_qty`.
  - **Complaints & Refunds:** Resolves all UK complaints (`missing`, `damaged`, `wrong_item`, `parcel_lost`, `store_cancelled_post_checkout`), assigns `liability_party`, applies `refunded_amount` overrides, and issues **AP Vendor Credit Notes**.
  - **Store AP Bills:** Creates, updates, and voids **Store AP Bills** (source currency) grouped by `(supplier, store, order_id)`.
  - **Cargo & Flight Data Entry:** Creates/cancels `pp_shipment` flights, enters Cargo Company check-in counts (`cargo_received_qty`), splits airport short-receives (`returned_to_uk_qty` vs. `cargo_handoff_lost_qty`), records transit damage/loss (`flight_lost_qty`, `local_damaged_qty`), creates **Cargo AP Bills** (selectable currency), and enters **Cargo AP Claim Deductions / Debit Offsets** against the Cargo Company.
  - **BD Warehouse & Bundle Packing:** Records BD arrivals (`local_received_qty`) and BD losses (`local_lost_qty`), packs customer items (`bill_bundle_shipment_lines`, `packed_qty`), weighs outgoing bundles (`bundle_weight_kg`), and records customer handovers (`delivered_qty`).
  - **AR Billing, Bundles & Payments:** Creates **Store AR Bills (`BDT`)** (with live preview, profit %, dynamic `exchange_rate`, and 1st-bill store extras), creates **Bundle Cargo AR Bills (`BDT`)** (`bundle_weight_kg × changeable_rate_per_kg × exchange_rate`), staples bills into **Customer Bundles**, records customer payments on underlying AR `bills`, and performs **Bundle Rollovers** (`rolled_over`).
  - **Supplier Profit-Share Settlement:** Computes each supplier's whole-profit pool (`BDT`) and creates/offsets **Supplier Profit-Share AP Bills (`BDT`)**.

---

## 1. The 4 Actors & `money_kernel` Counterparties

| Actor | Role & Scope | What They Do & How Settlement Works |
| :--- | :--- | :--- |
| **1. Tenant / App (`Brandwala`)** | Full Operational & Data-Entry Owner | • Prepares and readies all store shopping carts (`cart_qty`) for the UK suppliers.<br>• Manages all complaint resolutions, store refund reconciliations, `refunded_amount` overrides, and **AP Vendor Credit Notes**.<br>• **Owns all Cargo & Flight data entry:** Enters Cargo Company check-in counts (`cargo_received_qty`), airport short-receive splits (`returned_to_uk_qty` vs. `cargo_handoff_lost_qty`), in-flight/arrival damage or loss (`flight_lost_qty`, `local_damaged_qty`), **Cargo AP Bills**, and **Cargo AP Claim Deductions**.<br>• Creates and manages all bills in `money_kernel` (**Store AP Bills**, **Supplier Profit-Share AP Bills (`BDT`)**, **Cargo AP Bills**, **Store AR Bills (`BDT`)**, and **Bundle Cargo AR Bills (`BDT`)**).<br>• Handles all BD warehouse receiving (`local_received_qty`), bundle packing/weighing (`bill_bundle_shipment_lines`, `packed_qty`, `bundle_weight_kg`) **before** customer handover (`delivered_qty`), and bundle rollovers. |
| **2. Customer (`Rose`, `Tanvir`, `Nadia`)** | Buyer in BD (`pp_people_group` `type = 'customer'`) | • Submits product URLs, `needed_qty`, estimated `unit_price`, and store currency.<br>• Can cancel items **only while creating a request in `draft` mode** (`pp_purchase_requests.status = 'draft'`); once submitted (`requested`), the customer cannot cancel.<br>• Receives packed bundles in BD and pays **Store AR Bills** + **Bundle Cargo AR Bills** in **BDT** (payments allocate to individual underlying AR `bills`). |
| **3. UK Purchasing Supplier (`Bob UK`, `Sara UK`)** | UK Buyer (`pp_people_group` `type = 'supplier'`) — **Strictly 3 System Inputs** | • Does **not** build carts, create bills, or enter cargo check-in/transit results. Performs only **3 focused system inputs**:<br>  1. **Confirm Order Placement:** Checks out the ready-made carts prepared by Brandwala and confirms `origin_order_number`, `placed_qty`, `web_purchase_price`, and store fees (in selectable currencies: `GBP`, `USD`, `EUR`, etc.).<br>  2. **Input Received Parcels:** Records incoming parcels from the store (`pp_origin_parcels` / `pp_origin_parcel_items` — selecting what arrived and `item_condition`: `good`, `damaged`, `wrong_item`, or reporting a missing/lost parcel).<br>  3. **Put Received Items into Cargo:** Assigns/manifests their own UK-received items (`pp_supplier_group_id` stock only) into cargo for direct handover to the **Cargo Company (`SkyCargo`)** onto `pp_shipment` (no inter-supplier UK transfers).<br>• **Two-Part Payout:**<br>  1. **Checkout Reimbursement (`Store AP Bill` in source currency):** Actual store checkout cost (`web_purchase_price` + actual store shipping/tax/other fees).<br>  2. **Profit Share (`Supplier Profit-Share AP Bill` in `BDT`):** Configurable `profit_share_pct` (default `50%`, editable per supplier) of the **entire BDT profit** generated on their orders (item markup profit + shared-order shipping/fee surplus). |
| **4. Cargo Company (`SkyCargo`)** | External Non-User Freight Entity (`pp_people_group` `type = 'cargo'`) — **0 System Inputs** | • Purely an external freight carrier/facility that receives cargo from UK suppliers, flies it to BD, and bills Brandwala.<br>• **No portal access or system inputs:** `SkyCargo` never logs in or inputs data. Every cargo check-in, short-receive, transit damage/loss, Cargo AP Bill, and Cargo AP Claim Deduction is entered by **Brandwala (Tenant)**.<br>• **Transit Liability:** Liable (`liability_party = 'cargo_company'`) for cargo handoff losses, in-flight losses, and transit crush/water damage; approved claims generate a **Cargo AP Claim Deduction / Debit Offset** entered by Brandwala against `SkyCargo`'s Cargo AP Bill. |

---

## 2. The Full Story (Step-by-Step Process)

1. **Step 1 — Request (Customers → Brandwala):**  
   Rose requests `2x` Zara Jackets (`£50` est, `GBP`) from `zara.com` and `2x` H&M Hoodies (`$30` est, `USD`) from `hm.com`.

2. **Step 2 — Cart Preparation & Confirming Order Placement (Brandwala → UK Suppliers → Stores):**  
   **Brandwala** prepares and readies all store carts (`cart_qty`). **Bob UK** checks out the ready-made Zara carts and confirms placement for `#ZR-9001` (`1x` Jacket `£50` + `£10` shipping) and `#ZR-9002` (`2nd` Jacket `£55`, `GBP`). **Sara UK** checks out and confirms H&M Order `#HM-5001` (`2x` Hoodies `$30` each = `$60`, `USD`). When adding tracking on an order line, both `tracking_url` (`tracking_urls[]`) and `tracking_id` (`tracking_ids[]`) are nullable/optional; `tracking_id` syncs with `pp_origin_parcels.tracking_number` (falling back to `tracking_url` when `tracking_id` is omitted).

3. **Step 3 — Store AP Bills (Brandwala → UK Supplier, Scoped by Supplier + Store + Order ID):**  
   In Brandwala's **Store AP Bills** screen, orders are grouped by **`(pp_supplier_group_id, store_host, origin_order_number)`**:
   - Payee/vendor on the `money_kernel.bills` row is the **UK Supplier** (`Bob UK` or `Sara UK`); `store_host` is order metadata.
   - `(Bob UK, zara.com, #ZR-9001)` → **Store AP Bill #1** (`£60 GBP`).
   - `(Bob UK, zara.com, #ZR-9002)` → **Store AP Bill #2** (`£55 GBP`).
   - `(Sara UK, hm.com, #HM-5001)` → **Store AP Bill #3** (`$60 USD`).

4. **Step 4 — UK Parcel Input & Brandwala Complaint Resolution:**  
   Each UK supplier only sees and receives their own orders:
   - **Bob UK** and **Sara UK** input received parcels (`pp_origin_parcels` / `pp_origin_parcel_items` with `item_condition`) and flag missing/damaged/wrong/lost parcels.
   - **Brandwala** manages all complaint resolutions, store refund reconciliations, `refunded_amount` overrides, and **AP Vendor Credit Notes**.

5. **Step 5 — Putting Items into Cargo & Brandwala Cargo Entry (`SkyCargo`):**  
   - **Bob UK** and **Sara UK** put their own UK-received items into cargo (direct handover to **SkyCargo** onto **Flight 1 (`FLT-01`)**, scoped to each supplier's own `pp_supplier_group_id` stock).
   - **SkyCargo** is an external carrier with **zero system inputs**. **Brandwala** enters all cargo check-in counts (`cargo_received_qty`), airport short-receive splits (`returned_to_uk_qty` vs. `cargo_handoff_lost_qty`), transit damage/loss (`flight_lost_qty`, `local_damaged_qty`), the **Cargo AP Bill** (`5.0 kg`, selectable currency), and any **Cargo AP Claim Deductions** against **SkyCargo**.

6. **Step 6 — BD Receiving, Bundle Packing & Weighing, AR Bills & Supplier Profit-Share:**  
   - **BD Receiving:** Items land in BD (`local_received_qty`).
   - **Pack & Weigh First (Before Handover):** BD staff gathers Rose's items in the BD warehouse, packs them (`packed_qty` recorded in `bill_bundle_shipment_lines`), and weighs the outgoing bundle (`bundle_weight_kg = 4.0 kg`).
   - **Store AR Bills (`BDT`) + Bundle Cargo AR Bill (`BDT`):**
     - **Zara AR Bill #1** (source `GBP` → converted to `BDT` at selected `exchange_rate`) + **H&M AR Bill #1** (source `USD` → converted to `BDT` at selected `exchange_rate`).
     - **Bundle Cargo AR Bill:** `4.0 kg × changeable_rate_per_kg (e.g. 7.2) × exchange_rate` (or `1.0` if rate is in `BDT`).
     - Rose sees the exact combined **Bundle** total before/at physical handover (`delivered_qty`).
   - **Supplier Profit-Share AP Bills (`BDT`):** Once a store order is **closed** (every placed unit is AR-billed, refunded, or written off; see Case 39), Brandwala calculates that order's BDT profit pool (item markup profit + shared-order shipping/fee surplus) and generates a **Supplier Profit-Share AP Bill in `BDT`**:
     - `Bob UK`: `50%` of Bob UK's BDT order profit.
     - `Sara UK`: `40%` of Sara UK's BDT order profit.

---

## 3. Visual Flow Charts & ERD

### 3.1 End-to-End Business Flow (4 Actors)

```mermaid
flowchart TD
    R["Customers (Rose, Tanvir, Nadia) submit Requests (needed_qty)"] --> C["Brandwala prepares & readies Store Carts (cart_qty)"]
    C --> P1["Bob UK confirms Order Placement (origin_order_number, placed_qty)"]
    C --> P2["Sara UK confirms Order Placement (origin_order_number, placed_qty)"]

    P1 --> AP_S1["Brandwala creates Store AP Bills: Payee = Bob UK"]
    P2 --> AP_S2["Brandwala creates Store AP Bills: Payee = Sara UK"]

    P1 --> UK1["Bob UK inputs Received Parcels & flags issues"]
    P2 --> UK2["Sara UK inputs Received Parcels & flags issues"]

    UK1 -->|"Bob UK puts items into Cargo"| FLT["SkyCargo (External Carrier — 0 system inputs; cargo check-in & loss entered by Brandwala)"]
    UK2 -->|"Sara UK puts items into Cargo"| FLT

    FLT --> CG_AP["Brandwala creates Cargo AP Bill (Payee = SkyCargo, selectable currency)"]
    FLT -->|"Transit loss/damage (Brandwala enters claim)"| CG_CLM["Cargo AP Claim Deduction / Debit Offset"]
    CG_CLM --> CG_AP

    FLT --> BD["Brandwala BD Receiving (local_received_qty)"]
    BD --> PACK["Brandwala BD Packing & Weighing (packed_qty, bundle_weight_kg)"]

    PACK --> AR_ST["Brandwala creates Store AR Bills (BDT)"]
    PACK --> AR_CG["Brandwala creates Bundle Cargo AR Bill (BDT)"]

    AR_ST --> BND["Customer Bundle (Store AR Bills + Bundle Cargo AR Bill)"]
    AR_CG --> BND
    BND --> DELIV["Handover to Customer (delivered_qty) & Payments on underlying bills"]

    AR_ST --> PS1["Brandwala creates Supplier Profit-Share AP Bill (BDT: Bob UK 50%)"]
    AR_ST --> PS2["Brandwala creates Supplier Profit-Share AP Bill (BDT: Sara UK 40%)"]
```

### 3.2 Quantity Split & Loss Flow (Per Item Lifecycle)

```mermaid
flowchart LR
    NEED["needed_qty (Requested)"] -->|"Purchased"| PLACED["placed_qty (Bought)"]
    NEED -->|"Cancelled before buying (draft: customer; after submit: Brandwala only)"| CANC["cancelled_qty"]

    PLACED -->|"Store cancelled post-checkout (parcel_id = NULL)"| POST_CANC["store_cancelled_post_checkout (uk_refund_qty)"]
    PLACED -->|"Box arrived (item_condition = 'good')"| UK_REC["uk_good_received"]
    PLACED -->|"Missing / Damaged / Wrong / Lost box"| UK_CMP["open_complaint_qty (Blocked)"]
    UK_CMP -->|"Replacement (item_condition = 'good')"| UK_REC
    UK_CMP -->|"Refunded (refunded_amount)"| UK_REF["uk_refund_qty"]
    UK_CMP -->|"Write-off"| UK_LOST["uk_lost_qty"]

    UK_REC -->|"Manifested to SkyCargo"| SHP["shipment_line.qty (immutable manifested_qty)"]
    SHP -->|"Returned to supplier UK pool"| SHP_RET["returned_to_uk_qty"]
    SHP_RET -->|"Back in supplier's UK-ready pool (can go on a later flight)"| UK_REC
    SHP -->|"Lost at airport handoff"| SHP_HLOST["cargo_handoff_lost_qty (Cargo Claim)"]
    SHP -->|"SkyCargo checked in"| CRG["cargo_received_qty"]

    CRG -->|"Lost on plane"| FLT_LOST["flight_lost_qty (Cargo Claim)"]
    CRG -->|"Arrived broken in BD"| LOC_DMG["local_damaged_qty (Cargo Claim)"]
    CRG -->|"Arrived good in BD"| LOC_REC["local_received_qty"]

    LOC_REC -->|"Lost in BD (blocked if already packed / AR billed)"| LOC_LOST["local_lost_qty"]
    LOC_REC -->|"Waiting in BD warehouse"| BD_WH["local_warehouse_qty"]
    LOC_REC -->|"Packed & weighed for Bundle"| PACK["packed_qty (bill_bundle_shipment_lines)"]
    PACK -->|"Store AR + Bundle Cargo AR created (ar_billed_qty <= packed_qty)"| AR_BILLED["AR Billed (BDT)"]
    PACK -->|"Bundle handed to Customer"| DELIV["delivered_qty"]
```

### 3.3 Data Model ERD

```mermaid
erDiagram
    pp_people_group ||--o{ pp_purchase_batches : "UK supplier (profit_share_pct)"
    pp_people_group ||--o{ pp_purchase_requests : "customer"
    pp_purchase_requests ||--o{ pp_order_lines : "has items"
    pp_order_lines ||--o{ pp_purchase_batches : "bought in (currency_code, web_purchase_price)"

    pp_purchase_batches ||--o{ pp_origin_parcel_items : "arrives in (item_condition)"
    pp_origin_parcels ||--o{ pp_origin_parcel_items : "contains"
    pp_purchase_batches ||--o{ pp_uk_complaints : "issues + liability_party + refunded_amount"
    pp_origin_parcels ||--o{ pp_uk_complaints : "optional parcel ref (NULL if pre-shipment cancel)"
    pp_uk_complaints ||--o{ bill_lines : "AP Vendor Credit Note (refunded_amount)"

    pp_purchase_batches ||--o{ pp_shipment_line : "manifested_qty (immutable)"
    pp_shipment ||--o{ pp_shipment_line : "carries"
    pp_people_group ||--o{ pp_shipment : "Cargo Company (SkyCargo)"

    pp_purchase_batches ||--o{ bill_lines : "Store AP billed + AP Credit Notes"
    pp_shipment_line ||--o{ bill_lines : "Store AR billed + AR Credit Notes + Cargo Claim lines"
    pp_shipment ||--o{ bills : "Cargo AP bill + Claim Debit Offset"

    bill_bundles ||--o{ bill_bundle_shipment_lines : "packing manifest (packed_qty, item_weight_kg)"
    pp_shipment_line ||--o{ bill_bundle_shipment_lines : "packed into bundle"

    bills ||--o{ bill_lines : "contains"
    bill_bundles ||--o{ bill_bundle_items : "staples (supports rolled_over)"
    bill_bundles ||--o| bills : "1 Bundle Cargo AR bill (BDT)"
    bills ||--o{ bill_bundle_items : "belongs to (max 1 active)"
    pp_people_group ||--o{ bills : "Supplier Profit-Share AP Bill (BDT)"
```

### 3.4 Master Quantity Ledger (Single Source of Truth)

Every quantity lives on **exactly one** level and is never copied or overwritten by billing. Each unit is always in exactly one bucket. "Open" buckets drop to `0` when the stage closes, and then the `≤` becomes `=`.

| Level | Conservation rule |
| :--- | :--- |
| **Order line** (`pp_order_lines`) | `needed_qty = Σ batch.placed_qty + unplaced_open_qty + cancelled_qty` (Σ `placed_qty` can never exceed `needed_qty`; to buy more, Brandwala raises `needed_qty` first) |
| **Purchase batch** (`pp_purchase_batches`) | `placed_qty = uk_pending_qty + uk_good_received + open_complaint_qty + uk_refund_qty + uk_lost_qty` |
| **UK-ready pool** (per batch) | `uk_ready_qty = uk_good_received + Σ returned_to_uk_qty − Σ shipment_line.qty` (only non-cancelled shipments count) — must stay `≥ 0` |
| **Shipment line** – UK airport | `qty (manifested, immutable) = cargo_pending_qty + cargo_received_qty + returned_to_uk_qty + cargo_handoff_lost_qty` |
| **Shipment line** – flight / arrival | `cargo_received_qty = in_flight_qty + flight_lost_qty + local_damaged_qty + local_received_qty` |
| **Shipment line** – BD warehouse | `local_received_qty = bd_warehouse_qty + local_lost_qty + packed_qty` |
| **Bundle packing** (`bill_bundle_shipment_lines`) | `packed_qty = packed_waiting_qty + delivered_qty`, and `ar_billed_qty ≤ packed_qty` |

**Derived (read-only) buckets:** `uk_pending_qty`, `uk_ready_qty`, `in_flight_qty`, `bd_warehouse_qty`, and the per-stage UI breakdown (Case 22) are **computed** from the rows above. They are never typed in by hand.

### 3.5 Global Billing Rules (apply to every bill)

1. **Bill ↔ item links live only in `money_kernel.bill_lines`** (`source_entity` + `source_id` = batch or shipment line). Order lines and batches do **not** hold a single `bill_id` / `ar_bill_id`, because one item can be split across several bills (Cases 3, 16, 31).
2. **Billing never writes item quantities.** Creating or editing a bill never changes `placed_qty`, `received_qty`, `packed_qty`, etc.
3. **Server-side caps:** the RPC rejects any requested qty above the remaining billable qty (`AP: placed_qty − uk_refund_qty − ap_billed_qty`; `AR: packed_qty − ar_billed_qty`). The UI cap is only a convenience.
4. **Billed qty excludes `voided` bills** everywhere (billable qty, store-extras groups, profit pools).
5. **Idempotency key = client request nonce** (a UUID created when the form opens). A double-click returns the same bill. A new, identical-looking bill (same lines, qty, profit %, rate) is still created as a new bill. A voided bill's key must never block a re-create.
6. **One bill = one group, one currency:** Store AP = `(supplier, store_host, origin_order_number)`. Store AR = `(customer, supplier, store_host, origin_order_number)`. All lines in a bill share the group's `currency_code`.
7. **Paid bills are never voided.** If a bill has any payment/settlement, it is corrected by a **Credit Note** (AR) or **Vendor Credit Note** (AP).
8. **Rounding:** source-currency amounts round to 4 dp. BDT amounts round to whole Taka **per line** (bill total = Σ rounded lines).

### 3.6 Liability Matrix (who absorbs each loss)

| Loss / issue | `liability_party` | Money effect | Customer AR |
| :--- | :--- | :--- | :--- |
| Store refunds (cancel, missing, damaged, wrong) | `store` | Store refunds the supplier's card → **AP Vendor Credit Note** to the supplier | Never billed |
| Lost / damaged while in the supplier's custody | `uk_supplier` | **AP Vendor Credit Note** for the item cost (deducted from the supplier's next payout) | Never billed |
| UK courier loss with the claim rejected, or Brandwala decides to absorb | `brandwala` | Supplier is still reimbursed in full. Brandwala books a write-off expense | Never billed |
| Airport handoff loss, in-flight loss, transit damage | `cargo_company` | **Cargo AP Claim Deduction** (Case 19). Any excess over open Cargo AP becomes a SkyCargo receivable | Never billed |
| Lost in the BD warehouse | `brandwala` | Brandwala write-off (no claim) | Never billed |

Lost/refunded units are **excluded from the supplier profit pool** (Case 39). Their cost is settled only through the row above.

---

## 4. Cases in Each Step

### Step 1 & 2: Request & Buying (Customers → Brandwala → UK Suppliers → Stores)

#### Case 1: Normal Full Order
- **What happened:** Rose asks for `2` Jackets; Bob UK buys `2` in Order `#ZR-9001` (`GBP`).
- **Stakeholder check:** Order shows 2 of 2 bought. Both can be Store AP-billed and received in UK.
- **Jr Dev check:** `needed_qty = 2`, `placed_qty = 2`, `origin_order_number = 'ZR-9001'`, `currency_code = 'GBP'`. Optional `tracking_url` / `tracking_urls[]` and `tracking_id` / `tracking_ids[]` are both nullable on `pp_order_lines`.

#### Case 2: Store Only Has 1 (Partial Buy)
- **What happened:** Rose asks for `2` Jackets; Zara only lets Bob UK buy `1`.
- **Stakeholder check:** Store AP Bill only pays Bob UK for `1`. Rose is never billed for the `1` that wasn't bought.
- **Jr Dev check:** AP billable qty is based on `placed_qty` (`1`), never `needed_qty` (`2`). If `placed_qty` is `NULL`/`0` (not checked out yet), AP billable qty = `0`. There is **no fallback** to `needed_qty`. The unbought `1` stays `unplaced_open_qty` until Brandwala buys it later (new batch) or cancels it (`cancelled_qty`).

#### Case 3: Bought in Two Different Store Orders, Suppliers, or Currencies
- **What happened:** Rose asks for `2` Jackets. Bob UK buys `1` in `#ZR-9001` (`£50 GBP`) and Sara UK (or Bob UK) buys `1` later in `#ZR-9002` (`$70 USD`).
- **Stakeholder check:** Both `#ZR-9001` and `#ZR-9002` show up separately in Store AP Bills under their own supplier, currency, and price.
- **Jr Dev check:** Each `pp_purchase_batches` row keeps its own `pp_supplier_group_id`, `origin_order_number`, `currency_code`, `placed_qty`, and `web_purchase_price`. The order line keeps only the request data (`needed_qty`, estimated `unit_price`). Supplier, order, currency, and price fields on `pp_order_lines` are request-time hints only, never billing truth.

#### Case 4: Price Changed at Checkout
- **What happened:** Rose estimated `£50`, but Bob UK actually paid `£55` (or got a discount to `£45`).
- **Stakeholder check:** Store AP Bill reimburses Bob UK the actual `web_purchase_price` (`£55`). The Store AR Bill charges Rose on the **actual** `web_purchase_price` (`£55`) + profit %, **not** her estimate. `unit_price` is only for quoting and cart prep.
- **Jr Dev check:** `create_pp_ap_bill_from_lines` and `create_pp_ar_bill_from_lines` both read `pp_purchase_batches.web_purchase_price`. The AR RPC fails if it is missing (no silent fallback to `unit_price`). Supplier Profit-Share uses actual AP cost vs. AR billed BDT.

#### Case 5: Customer Cancellation (Draft Mode Only) vs. Post-Checkout Store Cancellation
- **What happened:**
  - *Draft mode only:* Rose cancels `1` of `3` shirts while creating her request in `draft` mode (`pp_purchase_requests.status = 'draft'`, `needed_qty` drops to `2`). Once she submits the request (`requested`), Rose can no longer cancel items.
  - *Post-checkout pre-shipment:* Zara cancels `1` item after checkout before shipping any parcel (`store_cancelled_post_checkout`, `parcel_id = NULL`).
  - *After submit, before buying:* Zara is out of stock. **Brandwala** (not Rose) cancels the `1` unplaced unit (`cancelled_qty = 1`).
- **Stakeholder check:** Customers can only cancel items while their request is in `draft` mode. After that, only Brandwala cancels *unplaced* qty. Post-checkout store cancellations reduce the **AP** obligation immediately (draft AP bill updates in place; posted AP bill → AP Vendor Credit Note, Case 28) without fake UK parcel records. There is no AR effect, because AR is only created at BD packing.
- **Jr Dev check:** Customer cancellation is allowed only when `pp_purchase_requests.status = 'draft'`. Brandwala cancellation is capped at `unplaced_open_qty`. `pp_uk_complaints` supports `issue_type = 'store_cancelled_post_checkout'` with `parcel_id IS NULL`, `liability_party = 'store'`, and on resolution increments `uk_refund_qty`.

#### Case 6: In Cart vs. Checked Out
- **What happened:** **Brandwala** prepares `cart_qty = 2` in the Zara cart, and **Bob UK** confirms `placed_qty = 1` at checkout.
- **Stakeholder check:** Screen shows `1` in cart and `1` bought. Only `1` can be Store AP-billed. The other `1` stays visible as **not bought**, so Brandwala can buy it later or cancel it.
- **Jr Dev check:** `cart_qty = 2`, `placed_qty = 1`, `unplaced_open_qty = 1`. `cart_qty` is a prep hint only and never drives billing.

---

### Step 4: UK Parcel Input (Suppliers) & Complaint Resolution (Brandwala)

#### Case 7: 1 Order ID = 1 Box (Everything Arrived)
- **What happened:** `#ZR-9001` has 3 different items; `Box 1` arrives at Bob UK's door with everything inside.
- **Stakeholder check:** Bob UK opens `#ZR-9001` (scoped to Bob UK), inputs `Box 1` received, and all items are ready to put into cargo.
- **Jr Dev check:** `pp_origin_parcel_items` (`item_condition = 'good'`) equals `placed_qty`. Cargo allocatable qty = `uk_ready_qty = uk_good_received + Σ returned_to_uk_qty − Σ shipment_line.qty` (non-cancelled shipments only, see §3.4).

#### Case 8: 1 Order ID = 2 Boxes (Different Items)
- **What happened:** `Box 1` arrives with Jackets; `Box 2` arrives next week with the Bag.
- **Stakeholder check:** Bob UK inputs `Box 1` and can put the Jackets into SkyCargo on Flight 1 right away without waiting for the Bag.
- **Jr Dev check:** `pp_origin_parcels` + `pp_origin_parcel_items` tracks each box's items independently.

#### Case 9: 1 Order ID = 2 Boxes (Same Item Split Across Boxes)
- **What happened:** Rose ordered `2` Jackets in `#ZR-9001`. `Box 1` arrives with `1` Jacket; `Box 2` has the `2nd` Jacket later.
- **Stakeholder check:** `1` Jacket can go into Flight 1 now. The `2nd` Jacket stays `pending` and cannot be put into cargo until `Box 2` arrives.
- **Jr Dev check:** Cargo allocation is capped strictly by `uk_ready_qty` (built from `uk_good_received WHERE item_condition = 'good'`), never `needed_qty` or `placed_qty`.

#### Case 10: Unknown Box Contents Until Opened
- **What happened:** Store sends 2 tracking numbers without packing slips. Bob UK opens `Box 1` and inputs what is inside.
- **Stakeholder check:** Bob UK picks which items/qtys from `#ZR-9001` were inside `Box 1`; everything else stays `pending`.
- **Jr Dev check:** `pp_origin_parcel_items` records `(parcel_id, batch_id, received_qty, item_condition)` at box-open time.

#### Case 11: Missing Item Inside a Sealed Box (Complaint)
- **What happened:** The last box of `#ZR-9001` arrives sealed, but `1` Bag is missing.
- **Stakeholder check:** Bob UK flags a **Missing** issue with a **comment** (*"Box sealed, Bag missing"*), blocking that `1` Bag from cargo until **Brandwala** resolves it.
- **Jr Dev check:** `pp_uk_complaints`: `issue_type = 'missing'`, `qty = 1`, `comment`, `status = 'open'`.

#### Case 12: Broken or Wrong Item at UK (Replacement Without Double-Counting)
- **What happened:** Bob UK opens a box and inputs `1` wrong size (`item_condition = 'wrong_item'`) or broken item (`item_condition = 'damaged'`). Bob UK returns it (`return_tracking_number`) and the store ships a replacement in a new parcel (`item_condition = 'good'`).
- **Stakeholder check:** The wrong/broken unit is never counted as shippable, and when the replacement arrives, `uk_good_received` counts `1` (not `2`). **Brandwala** oversees the complaint resolution.
- **Jr Dev check:** `pp_origin_parcel_items.item_condition` (`'good' | 'damaged' | 'wrong_item'`) ensures `uk_good_received` strictly sums `WHERE item_condition = 'good'`. Saving a `damaged`/`wrong_item` parcel item **auto-opens** a `pp_uk_complaints` row for that qty (so it lands in `open_complaint_qty` and the §3.4 batch equation still balances). The complaint tracks `return_tracking_number` and `return_status`, and closes with resolution `replaced` when the replacement `good` item is input.

#### Case 13: Courier Lost the Box Before It Reached the Supplier (Complaint)
- **What happened:** Local UK courier marks `Parcel #2` delivered, but Bob UK never got the box.
- **Stakeholder check:** Bob UK flags `Parcel #2` as **Lost in UK** (`parcel_lost`) with a comment. **Brandwala** chases the store/courier, sets `liability_party` (`store` if refunded | `uk_supplier` | `brandwala`), and resolves it (see §3.6 for the money effect). The box's items are blocked from cargo.
- **Jr Dev check:** `pp_origin_parcels.status = 'lost'` + `pp_uk_complaints` (`issue_type = 'parcel_lost'`, `liability_party`).

#### Case 14: How a Complaint Ends (Brandwala Resolution & Exact Promo Refunds)
- **What happened:**
  - **Store sends replacement:** New tracking → supplier inputs arrival with `item_condition = 'good'` → ready for cargo.
  - **Store refunds money:** **Brandwala** resolves the complaint (`uk_refund_qty += 1`) with an optional `refunded_amount` override (e.g. *"Buy 1 at £80, 2nd at £40"* refunds exactly `£40` instead of the averaged `£60`). If the Store AP Bill is still `draft`, it updates in place. If it is `posted`/`paid`, Brandwala issues an **AP Vendor Credit Note** for `refunded_amount`.
  - **Written off as lost:** **Brandwala** records `uk_lost_qty += 1` and the `liability_party` (§3.6). If `uk_supplier`, an AP Vendor Credit Note recovers the item cost. If `brandwala`, the supplier keeps the reimbursement.
- **Stakeholder check:** Complaint closes with Brandwala's resolution note and exact refund amount. Refunded or lost items are never billed to the customer.
- **Jr Dev check:** Conservation (§3.4): `uk_pending_qty + uk_good_received + open_complaint_qty + uk_refund_qty + uk_lost_qty = placed_qty`, so `uk_pending_qty` must never go negative. Each resolved complaint has exactly one `resolution` (`replaced` | `refunded` | `written_off`), and only `refunded`/`written_off` move qty out of `open_complaint_qty` into `uk_refund_qty`/`uk_lost_qty`.

---

### Step 5: Putting Items into Cargo (Suppliers) & Flight Data Entry (Brandwala)

#### Case 15: Multi-Supplier Direct Handover onto One Flight
- **What happened:** Bob UK puts `2` Jackets (`zara.com`) and Sara UK puts `2` Hoodies (`hm.com`) into cargo by handing them over directly to **SkyCargo** for **Flight 1 (`FLT-01`)**. (No inter-supplier UK transfer, and SkyCargo has 0 system inputs.)
- **Stakeholder check:** Bob UK only sees/manifests Bob UK items; Sara UK only sees/manifests Sara UK items; **Brandwala** manages `FLT-01` and SkyCargo's Cargo AP Bill.
- **Jr Dev check:** Flight manifest UI/RPCs filter by `pp_supplier_group_id`; `pp_shipment_line` allows lines from multiple suppliers on the same `pp_shipment`.

#### Case 16: Split Across Multiple Flights
- **What happened:** `1` Jacket goes on Flight 1; the `2nd` Jacket goes on Flight 2 next week.
- **Stakeholder check:** Each flight shows `qty = 1` independently.
- **Jr Dev check:** Two `pp_shipment_line` rows for the same `purchase_batch_id` (different `shipment_id`).

#### Case 17 & 18: Immutable Flight Manifest & Airport Short-Receive Split (Entered by Brandwala)
- **What happened:** Bob UK put `2` Jackets into cargo on `FLT-01`, but SkyCargo only checked in `1` (`cargo_received_qty = 1`, entered by **Brandwala**).
- **Stakeholder check:** The original manifest (`2`) is never erased. **Brandwala** explicitly records the `1` missing unit as either **returned to Bob UK** (goes back to Bob UK's cargo pool) or **lost at airport handoff** (triggers a Cargo AP Claim Deduction against SkyCargo).
- **Jr Dev check:** Keep `pp_shipment_line.qty` immutable as `manifested_qty` after `draft`. Enforce `cargo_received_qty + returned_to_uk_qty + cargo_handoff_lost_qty ≤ qty` (it must be `=` before the flight can move to `in_flight`). `returned_to_uk_qty` flows back into the supplier's `uk_ready_qty` (§3.4). `cargo_handoff_lost_qty` requires `liability_party = 'cargo_company'` + `claim_amount`.

#### Case 19: In-Flight Damage / Loss & Cargo AP Claim Deduction (Entered by Brandwala)
- **What happened:** `2` items left UK on `FLT-01`; `1` arrives crushed/water-damaged (`local_damaged_qty = 1`) or lost on the plane (`flight_lost_qty = 1`) — entered by **Brandwala** (`SkyCargo` never logs in).
- **Stakeholder check:** Customer is **not** AR-billed for the damaged/lost unit. Because `liability_party = 'cargo_company'`, **Brandwala** enters a **Cargo AP Claim Deduction / Debit Offset** against **SkyCargo's Cargo AP Bill**.
- **Jr Dev check:** `liability_party = 'cargo_company'` + `claim_amount` (entered in the Cargo AP Bill's currency) generates a negative offset/debit line against `SkyCargo`'s Cargo AP bill in `money_kernel`. The offset can never push a bill below `0`. Any excess stays as an **open SkyCargo debit balance** that auto-offsets the next Cargo AP Bill, or is collected as a receivable (see Simulation §5.2 step 3).

#### Case 20: Flight Cancelled (Entered by Brandwala)
- **What happened:** **Brandwala** cancels a `draft` flight, or a `cargo_warehouse` flight that SkyCargo has not checked in yet.
- **Stakeholder check:** All items immediately return to each supplier's own UK-ready pool. Once SkyCargo has checked in anything, the flight can no longer be cancelled. Brandwala uses the short-receive split instead (Case 17/18: `returned_to_uk_qty`).
- **Jr Dev check:** Allocation queries ignore `pp_shipment.status = 'cancelled'`. Cancel is blocked if any line has `cargo_received_qty > 0`, or if a Cargo AP Bill exists that is not voided (void it first).

---

### Step 6a: BD Warehouse, Packing & Weighing Before Handover

#### Case 21: Pack & Weigh Before Handover
- **What happened:** Flight 1 lands in BD with `2` Jackets (`local_received_qty = 2`). BD staff gathers Rose's items, packs them (`packed_qty = 2`), weighs the bundle (`bundle_weight_kg`), generates Rose's **Store AR Bill + Bundle Cargo AR Bill**, and then hands the bundle to Rose (`delivered_qty = 2`).
- **Stakeholder check:** Rose sees the exact combined Bundle total before/at handover; `0` left in BD warehouse after handover.
- **Jr Dev check:** `bill_bundle_shipment_lines` records `(bundle_id, shipment_line_id, packed_qty, item_weight_kg)`. Enforce `delivered_qty ≤ packed_qty` and `Σ packed_qty + local_lost_qty ≤ local_received_qty` per shipment line. `delivered_qty` is set by the bundle handover action and is never typed per item.

#### Case 22: Staggered Delivery Across Flights
- **What happened:** Flight 1's Jacket is packed & delivered to Rose; Flight 2's Jacket is still in the air.
- **Stakeholder check:** Screen clearly shows `1 delivered, 1 in flight`.
- **Jr Dev check:** UI displays a per-stage count breakdown (`delivered`, `packed`, `bd_warehouse`, `in_flight`, `cargo_pending`, `uk_ready`, `uk_pending`, `open_complaint`, `unplaced_open`), plus terminal buckets (`cancelled`, `uk_refund`, `uk_lost`, `cargo_lost`, `local_damaged`, `local_lost`). All buckets are **derived** from §3.4, and their sum must equal `needed_qty`.

#### Case 23: Partial Packing from the Same Flight
- **What happened:** Flight 1 brings `2` Jackets to BD. Rose asks for `1` today (`packed_qty = 1`, `delivered_qty = 1`) and leaves `1` in BD warehouse for next week.
- **Stakeholder check:** Brandwala bills `1` today on Bundle #1 and still sees `1` in BD warehouse.
- **Jr Dev check:** `Σ packed_qty + local_lost_qty ≤ local_received_qty` and `ar_billed_qty ≤ packed_qty`. `bd_warehouse_qty = local_received_qty − local_lost_qty − Σ packed_qty`.

#### Case 24: Broken on Arrival in BD
- **What happened:** Flight 1 lands with `1` good item and `1` broken item (`local_damaged_qty = 1`).
- **Stakeholder check:** Customer is only AR-billed for `1` good item; `1` broken item triggers a Cargo Claim against SkyCargo (`liability_party = 'cargo_company'`).
- **Jr Dev check:** `local_received_qty + local_damaged_qty + flight_lost_qty ≤ cargo_received_qty` (it must be `=` before the flight can move to `delivered`/closed).

#### Case 25: Lost in BD Warehouse (Guarded Against Already-Billed Items)
- **What happened:** `1` item arrived in BD, then got lost in the BD warehouse before packing/handover.
- **Stakeholder check:** BD stock drops to `0`. The customer is not billed for it, and Brandwala absorbs the loss (`liability_party = 'brandwala'`, §3.6). Only **unpacked** warehouse stock can be marked lost. If the item was already packed (and therefore possibly AR-billed), staff must first unpack it. If its AR bill is still unpaid, they void it. If it is paid, they issue an **AR Credit Note**. Only then can they mark it lost in BD.
- **Jr Dev check:** Block a `local_lost_qty` increment by `Δ` when `local_lost_qty + Δ > local_received_qty − Σ packed_qty` (i.e. `Δ > bd_warehouse_qty`). Unpacking is blocked while `ar_billed_qty > packed_qty − unpack_qty`.

---

### Step 3 (Detail): Store AP Bills (Brandwala → UK Supplier)

#### Case 26: Store AP Bills Grouped by `(Supplier, Store, Order ID)`
- **What happened:** Bob UK places `nike.com` Order `#NK-100`, and Sara UK also places a `nike.com` Order `#NK-100` (different suppliers, same store/order number format).
- **Stakeholder check:** Both appear as two separate Store AP groups (`Bob UK · nike.com · #NK-100` and `Sara UK · nike.com · #NK-100`) and never collide. The bill's payee is the **UK Supplier** (`Bob UK` or `Sara UK`), while `store_host` is metadata.
- **Jr Dev check:** Group key is `(pp_supplier_group_id, store_host, origin_order_number)`. The "AP bill already exists for this order" guard **must include `pp_supplier_group_id`** (and exclude `voided`). Otherwise Sara's `#NK-100` would be wrongly blocked by Bob's. Every line in the bill must belong to that exact group and share its `currency_code`.

#### Case 27: Updating a Draft Store AP Bill
- **What happened:** Brandwala generated a `draft` Store AP Bill for `(Bob UK, zara.com, #ZR-9001)` and another line from `#ZR-9001` is added before posting.
- **Stakeholder check:** Clicking **Update** adds the new item into that Order ID's single Store AP bill. If the bill is already `posted`, a late item gets a **second** Store AP bill for the same group (allowed only for not-yet-billed qty). The posted bill is never edited.
- **Jr Dev check:** `syncApBillDraftFromOrder` updates the existing `draft` bill only. The "one bill per group" guard applies to `draft` bills. Posted bills plus new supplemental bills are allowed as long as `Σ ap_billed_qty ≤ placed_qty − uk_refund_qty`.

#### Case 28: Post-Posting Store Refunds (`AP Vendor Credit Note`)
- **What happened:** Brandwala already `posted` or `paid` Bob UK's Store AP Bill #1 for `2` items, and Zara later refunds `1` (`uk_refund_qty = 1`).
- **Stakeholder check:** If the bill is still `draft`, it updates in place. If already `posted`/`paid`, Brandwala issues an **AP Vendor Credit Note** (`refunded_amount`) reducing Bob UK's balance on the next payout.
- **Jr Dev check:** Never leave a negative unbilled qty on a posted AP bill. Generate an AP Vendor Credit Note in `money_kernel` linked to the complaint (`source_entity = pp_uk_complaints`). The credited qty counts against `ap_billed_qty`, so `ap_billable_qty = placed_qty − uk_refund_qty − (ap_billed_qty − ap_credited_qty)` never goes negative and never re-opens the refunded unit for billing.

#### Case 29: Store Shipping, Tax & Other Fees (Actual Store Cost)
- **What happened:** `#ZR-9001` had `£10` store shipping + `£5` tax.
- **Stakeholder check:** Store AP Bill reimburses Bob UK for those actual fees (`store_shipping_fee`, `store_tax_fee`, `store_other_fee`), **once per order** (on the order's first non-voided Store AP bill).
- **Jr Dev check:** Stored as charge lines in `money_kernel.bill_lines` with `meta.kind`. These AP fee amounts are the "actual store fee cost" used by Case 33 (AR defaults) and Case 39 (profit pool).

#### Case 30: Voiding a Store AP Bill
- **What happened:** Store AP Bill #1 was made by mistake and gets voided, then re-created with exactly the same lines and amounts.
- **Stakeholder check:** Those items immediately become available to Store AP-bill again, and the re-created bill saves without error. A `paid`/partially paid AP bill cannot be voided; it is corrected with an AP Vendor Credit Note.
- **Jr Dev check:** Billed qty queries exclude `status = 'voided'`. The idempotency key is a request nonce (§3.5 rule 5), never `md5(line_ids)`, so the voided bill's key cannot collide with the re-created bill.

---

### Step 6 (Detail): Store AR Bills, Profit Share & Bundles

#### Case 31: Packing-Driven AR Billing (Dynamic Currencies & Non-Colliding Splits)
- **What happened:**
  - Flight 1's `1` Jacket (`#ZR-9001`, `GBP`) is packed in BD → **Store AR Bill #1** (`packed_qty = 1`).
  - Next week, Flight 2's `2nd` Jacket from the **same** `#ZR-9001` is packed → **Store AR Bill #2** (`packed_qty = 1`). This happens even though the line, qty, profit %, and exchange rate are identical to Bill #1. (If the 2nd Jacket came from a different order, e.g. `#ZR-9002` in `USD`, it would be a different AR group anyway.)
- **Stakeholder check:** Customer is only billed for packed units. Creating AR Bill #2 always creates a new bill and never silently returns Bill #1. Bill #1 still shows its own line after Bill #2 exists.
- **Jr Dev check:** `idempotency_key` = client request nonce (§3.5 rule 5). It must not be a hash of `(line_ids, qty, profit, rate, fees)`, because that collides here. AR bill lines link to `pp_shipment_line.id` via `bill_lines.source_id`. The order line has no single `ar_bill_id` that Bill #2 would overwrite. Billing RPCs never overwrite `pp_order_lines` / batch / shipment-line quantities (§3.5 rule 2).

#### Case 32: Dynamic Multi-Currency AR Calculation & Live Preview
- **How the math works (works for ANY source currency `GBP`, `USD`, `EUR`, `BDT`):**
  - Suppose source currency = `currency_code` (e.g. `USD`), source price = actual `web_purchase_price` `$30`, Profit = `10%`, Exchange rate = `125 BDT / USD`, Packed qty = `2`.
  - **Step 1 (Add profit in source currency, round 4 dp):** `30 × (1 + 10/100) = $33.0000`
  - **Step 2 (Convert to `BDT`, round 4 dp):** `33 × 125 = 4,125.0000 BDT` (if source is `BDT`, rate is forced to `1.0`)
  - **Step 3 (Multiply by qty, then round the line to whole Taka):** `round(4,125 × 2) = 8,250 BDT`
  - **Step 4 (Store extras in source currency):**
    - `fee_bdt = round(round(fee_source * (1 + (apply_profit_on_fees ? profit_pct : 0) / 100), 4) * exchange_rate, 0)`
  - **Bill total** = Σ rounded item lines + Σ rounded fee lines (no second rounding pass).
- **Live Preview (Before Creating Draft Bill):**
  - Top bar: `Selected`, `Items (<currency_code>)`, `After X%`, `Bill total (BDT)`.
  - Each row: `Local WH`, `Avail`, editable `Qty`, `Source price (<currency_code>)`, `After profit`, `Line (BDT)`.
- **Jr Dev check:** Remove all hardcoded `GBP` strings. `ppArBillMath.ts` and `create_pp_ar_bill_from_lines` read `currency_code` and `web_purchase_price` from the purchase batch, and must produce **identical** numbers (the server recomputes and is the source of truth; the preview only mirrors it).

#### Case 33: Store Shipping/Tax Added Once Per `(Customer, Supplier, Store, Order ID)`
- **What happened:**
  - Bob UK's `#ZR-9010` (`£10` shipping) is shared by **Rose** and **Tanvir**.
  - Rose's **1st AR Bill** for `(Rose, Bob UK, zara.com, #ZR-9010)` gets `£10` shipping; Rose's **2nd AR Bill** in that same group defaults to `0`.
  - Tanvir's **1st AR Bill** for `(Tanvir, Bob UK, zara.com, #ZR-9010)` **also** gets `£10` shipping once.
  - If Rose's 1st AR bill is **voided**, `£10` becomes billable again on her replacement AR bill.
- **Stakeholder check:** Each customer pays store extras **once** on their 1st non-voided AR bill per `(Customer, Supplier, Store, Order ID)` group; shared-order shipping surplus flows into Brandwala + Supplier profit pool.
- **Jr Dev check:** `existing_group_ar_bill_count` for `pp_ar_bill_group_key` (`customer::supplier::store_host::origin_order_number`) **must exclude `status = 'voided'`**. When count = `0`, the UI pre-fills the order's actual Store AP fees (in the order's `currency_code`, editable); when count `> 0`, it defaults to `0`.

#### Case 34: Damaged or Lost Items Are Not Billed to Customer
- **What happened:** `2` ordered, `1` arrived good in BD, `1` arrived broken.
- **Stakeholder check:** `Avail` shows `1`, so customer is only billed for `1`.
- **Jr Dev check:** `packed_qty` is capped by `local_received_qty − local_lost_qty` (never includes `local_damaged_qty`), and `ar_billable_qty = packed_qty − ar_billed_qty`.

#### Case 35: Customer Bundle & Safe Partially-Paid Rollover
- **What happened:** Rose receives Flight 1 items (`Bundle #1`: `Zara AR #1` = `10,000 BDT` paid in full + `Cargo AR #1` = `5,000 BDT` unpaid) and pays `10,000 BDT` allocated to `Zara AR #1`. Next week Flight 2 delivers `Zara AR #2` (`8,000 BDT`) + `Cargo AR #2` (`2,000 BDT`).
- **Stakeholder check:** All customer payments allocate to **individual underlying AR `bills`**. When rolling over `Bundle #1` (`status = 'rolled_over'`), fully paid `Zara AR #1` stays locked inside closed `Bundle #1`, and only unpaid/partially paid bills (`Cargo AR #1` with `due_amount = 5,000 BDT`) move into `Bundle #2` — summing `due_amount`, never double-counting already-paid amounts. (If a bill is partially paid, e.g. `6,000` paid on `10,000`, it rolls over with `due_amount = 4,000 BDT`.)
- **Jr Dev check:** `bill_bundle_items` rollover query filters `due_amount > 0`, and bundle summary sums `due_amount` of active bills. The 1-active-bundle-per-bill guard checks `bb2.status NOT IN ('voided', 'rolled_over')` so rolled-over bills can join `Bundle #2`.

#### Case 36: Voiding an AR Bill
- **What happened:** Store AR Bill #1 was wrong and gets voided.
- **Stakeholder check:** Its qty returns to `Avail` (and store extras restore if it was the 1st AR bill in the group), and any linked Supplier Profit-Share AP Bill is voided or offset. A `paid` or partially paid AR bill cannot be voided — it is corrected with an **AR Credit Note** (§3.5 rule 7).
- **Jr Dev check:** Billed qty and `existing_group_ar_bill_count` exclude `status = 'voided'`. Voiding removes/unlinks the bill from any `open` bundle.

---

### Cargo Bills & Supplier Profit-Share AP Bills

#### Case 37: Cargo AP Bill (Per Flight, Dynamic Currency) vs. Bundle Cargo AR Bill (BD Packing Weight)
- **What happened:**
  - **Cargo AP (`pp_shipment`):** SkyCargo charges `FLT-01` freight in selectable currency (e.g. `GBP` or `USD` or `BDT`). Brandwala creates **1 Cargo AP Bill** payable to `SkyCargo`.
  - **Bundle Cargo AR (`bill_bundles`):** In BD, staff packs Rose's items (`bill_bundle_shipment_lines`), weighs the bundle (`bundle_weight_kg = 4.0 kg`), and multiplies `round(bundle_weight_kg × changeable_rate_per_kg × exchange_rate, 0)` (where `exchange_rate = 1.0` if rate is in `BDT`) to create **1 Bundle Cargo AR Bill** (`BDT`).
- **Stakeholder check:** Cargo AP settles with SkyCargo per flight; Bundle Cargo AR bills each customer for their exact packed bundle weight in BD, with an auditable packing manifest preventing double-weighing.
- **Jr Dev check:** `pp_shipment.cargo_bill_id` links Cargo AP to `SkyCargo` (if voided, a replacement Cargo AP bill can be linked); `bill_bundle_shipment_lines` links `bill_bundles` ↔ `pp_shipment_line` (`packed_qty`, `item_weight_kg`). Each bundle has at most `1` active Bundle Cargo AR Bill (`BDT`).

#### Case 38: Multi-Store & Multi-Supplier Items Combined in One Flight → Bundle
- **What happened:** Rose ordered from **Zara** (`Bob UK`, `GBP`) and **H&M** (`Sara UK`, `USD`). Both arrive in BD on `FLT-01`. In BD, staff packs them together into `Bundle #1`.
- **Stakeholder check:** Rose gets **1 Bundle** containing **2 Store AR Bills** (Zara + H&M) + **1 Bundle Cargo AR Bill**.
- **Jr Dev check:** `pp_shipment_line` supports multiple stores/suppliers on one `pp_shipment`; `bill_bundles` staples all customer Store AR Bills + 1 Bundle Cargo AR Bill.

#### Case 39: Whole-Profit Pool & Supplier Profit-Share AP Bill (`BDT`)
- **What happened:** Once a store order `(pp_supplier_group_id, store_host, origin_order_number)` is **closed** (every `placed_qty` unit is AR-billed, refunded, or written off), Brandwala settles the UK Supplier's profit share in `BDT`:
  $$\text{Order Profit (BDT)} = \bigl(\text{Store AR Items BDT} - \text{Actual Store AP Items Cost in BDT}\bigr) + \bigl(\text{Store AR Store Fees BDT} - \text{Actual Store AP Store Fees in BDT}\bigr)$$
  $$\text{Supplier Profit-Share AP Bill (BDT)} = \max\bigl(0,\; \text{Order Profit (BDT)}\bigr) \times \text{profit\_share\_pct}$$
- **Stakeholder check:** Includes **both** item markup profit and shared-order store shipping/fee surplus (Case 33). Only delivered/AR-billed units enter the profit pool (refunded/lost units are excluded and settled via §3.6). Defaults to `50%` and is editable per supplier (`Bob UK` = `50%`, `Sara UK` = `40%`). If `Order Profit ≤ 0`, no Profit-Share AP Bill is generated. Voiding/crediting a Store AR Bill voids or offsets (via AP Vendor Credit Note) the corresponding Profit-Share AP Bill.
- **Jr Dev check:** Generated in `BDT` payable to `pp_supplier_group_id` using `pp_people_group.profit_share_pct`. Each AR-billed unit's AP cost and the order's actual AP fees convert to `BDT` at the Store AR Bill's `exchange_rate` (or configured settlement rate).

---

## 5. Stress-Test Simulation (2 UK Suppliers, 1 Cargo Company, 3 Customers, 4 Stores, `GBP` & `USD`)

**Setup:**
- **UK Suppliers:** **Bob UK** (`profit_share_pct = 50%`), **Sara UK** (`profit_share_pct = 40%`)
- **Cargo Company:** **SkyCargo** (`£7.20/kg` freight)
- **Customers:** **Rose**, **Tanvir**, **Nadia**
- **FX Rates for Simulation:** `1 GBP = 160 BDT`, `1 USD = 125 BDT`

### 5.1 Multi-Currency Checkouts & Store AP Bills

| Customer | Requested (`needed_qty`) | Supplier | Store & Currency | Order ID | Actual Checkout (`placed_qty × web_purchase_price`) | Store Extras | Store AP Bill (Payee = Supplier) |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **Rose** | `2x` Trench Coat (`£80` est)<br>`1x` Vitamin C Serum (`£30` est) | **Bob UK**<br>**Sara UK** | `zara.com` (`GBP`)<br>`boots.com` (`GBP`) | `#ZR-9010` *(shared)*<br>`#ZR-9011`<br>`#BT-3001` *(shared)* | `1x` Coat @ **`£85`**<br>`1x` Coat @ **`£80`**<br>`1x` Serum @ **`£30`** | `£10` ship *(shared)*<br>`£5` ship<br>`£0` | **AP #1 (`Bob UK`, `£165 GBP`)**<br>**AP #2 (`Bob UK`, `£85 GBP`)**<br>**AP #5 (`Sara UK`, `£80 GBP`)** |
| **Tanvir** | `1x` Wool Blazer (`£70` est)<br>`2x` Air Max 90 (`$140` est) | **Bob UK**<br>**Sara UK** | `zara.com` (`GBP`)<br>`nike.com` (`USD`) | `#ZR-9010` *(shared)*<br>`#NK-4001` | `1x` Blazer @ **`£70`**<br>`2x` Air Max @ **`$140`** | *(in AP #1)*<br>`$0` | *(in AP #1)*<br>**AP #3 (`Sara UK`, `$280 USD`)** |
| **Nadia** | `3x` Satin Dress (`£40` est)<br>`1x` Glass Perfume (`£50` est) | **Bob UK**<br>**Sara UK** | `asos.com` (`GBP`)<br>`boots.com` (`GBP`) | `#AS-7001`<br>`#BT-3001` *(shared)* | `3x` Dress @ **`£40`**<br>`1x` Perfume @ **`£50`** | `£4` ship<br>`£0` | **AP #4 (`Bob UK`, `£124 GBP`)**<br>*(in AP #5)* |

### 5.2 UK Receiving, Direct Handover, Flights & BD Packing Walkthrough

*(Operational boundaries in this simulation: **Brandwala** prepares all carts; **Bob UK** and **Sara UK** strictly confirm order placements, input received parcels, and put items into cargo; **SkyCargo** has zero system inputs; **Brandwala** enters all cargo check-ins, short-receives, transit claims, Store/Cargo/Profit-Share bills, BD bundle weighing, and bundle rollovers.)*

1. **Pre-Shipment Cancellation (`#AS-7001`):** Before shipping, ASOS cancels `1x` Satin Dress (`store_cancelled_post_checkout`, `parcel_id = NULL`, `uk_refund_qty = 1`). Because `AP #4` (`Bob UK`) is already `posted`, **Brandwala** issues a **`£40` AP Vendor Credit Note** to Bob UK.
2. **UK Parcel Inputs (by Suppliers) & Resolutions (by Brandwala):**
   - **Boots `#BT-3001` (`Sara UK`):** Sara UK inputs `P-BT1` arriving crushed — Rose's Serum is `good`, Nadia's Perfume is `damaged`. **Brandwala** resolves the refund (`£50`) and issues Sara UK a **`£50` AP Vendor Credit Note**.
   - **ASOS `#AS-7001` (`Bob UK`):** Bob UK inputs `P-AS1` (`1x` Size M `good`, `1x` Size XXL `wrong_item`), returns Size XXL (`return_tracking_number`), and inputs replacement `P-AS2` (`good`, so `uk_good_received = 2`, no double-counting).
   - **Nike `#NK-4001` (`Sara UK`):** Sara UK inputs `P-NK1` (`1x` Air Max `good`) and flags `P-NK2` as lost by UK courier (`parcel_lost`). Nike rejects the claim, so **Brandwala** writes it off (`uk_lost_qty = 1`).
3. **Flight 1 (`FLT-01` — `SkyCargo`, `8.0 kg` Cargo AP = `£57.60 GBP`):**
   - **Bob UK** puts into cargo: Rose's Coat #1 (`#ZR-9010`), Tanvir's Blazer (`#ZR-9010`), Nadia's Dress #1 (`#AS-7001`). All 3 land good in BD (`local_received_qty = 1` each).
   - **Sara UK** puts into cargo: Rose's Serum (`#BT-3001`), Tanvir's Air Max #1 (`#NK-4001`).
   - **Brandwala** enters SkyCargo check-in (`cargo_received_qty = 1` each) and **In-Flight Crush (`SkyCargo` Liability):** Rose's Serum (`£30.00`) and Tanvir's Air Max (`$140.00` = `£109.38 GBP` at `125 / 160`) are crushed in transit (`local_damaged_qty = 1` each, `liability_party = 'cargo_company'`). **Brandwala** enters a **Cargo AP Claim Deduction** of `£139.38 GBP`: `£57.60` zeros out `FLT-01`'s Cargo AP Bill (`due = £0`), and the excess `£81.78 GBP` stays as an open SkyCargo debit balance.
4. **Flight 2 (`FLT-02` — `SkyCargo`, `2.5 kg` Cargo AP = `£18.00 GBP` → auto-offset to `£0`):**
   - **Bob UK** puts into cargo: Rose's Coat #2 (`#ZR-9011`, `£80`) + Nadia's replacement Dress #2 (`#AS-7001`).
   - **Brandwala** records SkyCargo's airport short-receive on Nadia's Dress #2 (`returned_to_uk_qty = 1`, `manifested_qty` stays `1`, so Dress #2 returns to Bob UK's UK-ready pool for `FLT-03`). Meanwhile, Nadia's Dress #1 (from `FLT-01`, still unpacked in BD warehouse) is lost in the BD warehouse *before* packing (`local_lost_qty = 1`), so it is never packed or AR-billed (and BD guards against `local_lost_qty` increments after packing/AR billing). Rose's Coat #2 (`#ZR-9011`) lands good in BD (`local_received_qty = 1`). `£18.00` from SkyCargo's open debit balance auto-offsets `FLT-02`'s Cargo AP (`due = £0`, leaving `£63.78 GBP` receivable from SkyCargo).
5. **BD Packing, Store AR, Bundle Cargo AR (`7.2/kg`), & Bundle Rollover (Rose):**
   - Rose's `FLT-01` Coat #1 (`£85` + `10%` profit + `£10` Zara `#ZR-9010` shipping = `£103.50 × 160` = `16,560 BDT`) is packed in **Bundle #1** (`1.5 kg × £7.20/kg × 160` = `1,728 BDT` Bundle Cargo AR). Total **Bundle #1 = `18,288 BDT`**.
   - Rose pays **`16,560 BDT`** (allocated to `Zara AR #1`, leaving `Cargo AR #1` unpaid `due = 1,728 BDT`).
   - When `FLT-02` delivers Rose's Coat #2 (`#ZR-9011`: `(£80 × 1.10 + £5 shipping) × 160` = `14,880 BDT` `Zara AR #2` + `1.5 kg × £7.20/kg × 160` = `1,728 BDT` `Bundle #2 Cargo AR`), Brandwala sets `Bundle #1` to `rolled_over`: paid `Zara AR #1` stays locked in `Bundle #1`, and unpaid `Cargo AR #1` (`due = 1,728 BDT`) rolls into **Bundle #2** (`1,728 + 14,880 + 1,728 = 18,336 BDT` due).
6. **Whole-Profit Pool & Supplier Profit-Share AP Bill (`#ZR-9010` Example — `Bob UK` @ `50%`):**
   - **Store AR BDT (Rose + Tanvir on `#ZR-9010`):**
     - Rose Coat #1: `£85 × 1.10 × 160 = 14,960 BDT` + Rose `#ZR-9010` shipping: `£10 × 160 = 1,600 BDT`
     - Tanvir Blazer: `£70 × 1.10 × 160 = 12,320 BDT` + Tanvir `#ZR-9010` shipping: `£10 × 160 = 1,600 BDT`
     - *Total AR BDT = `27,280` (items) + `3,200` (fees) = `30,480 BDT`*
   - **Actual Store AP Cost in BDT (`Bob UK` `#ZR-9010`):**
     - Items: `(£85 + £70) × 160 = 24,800 BDT` | Store Shipping: `£10 × 160 = 1,600 BDT`
   - **Whole Profit Pool (BDT):**
     - `(27,280 - 24,800) + (3,200 - 1,600) = 2,480 + 1,600 = 4,080 BDT`
   - **Bob UK Profit-Share AP Bill (`50%`):**
     - `4,080 × 50% = 2,040 BDT` (issued as a `BDT` AP Bill payable to **Bob UK**; `Sara UK` uses `40%` on her orders).
