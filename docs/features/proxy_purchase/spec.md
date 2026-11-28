# Proxy purchase — spec

## As-built

| | |
| :--- | :--- |
| Spec | `docs/features/proxy_purchase/spec.md` |
| UI | `web/src/modules/proxy_purchase/` (target) |
| SQL | `supabase/schemas/proxy_purchase/` (target split domain) |
| Model | **Proxy purchase** — customer URL lists → staff bag/price → UK supplier pay/receive → cargo to BD → bill. Not BW warehouse, not `shop_order`. See [scopes](../../architecture/scopes.md). |
| State | Vue Query — line list + create page + mutations |
| Access | `app` staff via `effectiveGrants`; `proxy` scope for customer/supplier members |
| Gap | Qty-bucket model, partial AP/AR, origin/payment bulk, receive **defaults**, and list-via-`pp_shipment_line` are live. Remaining: [docs/fix/proxy_purchase_gap_plan.md](../../fix/proxy_purchase_gap_plan.md) **phases 7–10** (line `done` must not treat draft alloc as cargo loss; freeze cargo in `in_flight` in UI+RPC; UK qty vs alloc; AP remaining from `placed` only; cargo AP pay). **Do not** resurrect line `in_transit` / `received`, `received_qty` as ops truth, or a staff **brand catalog** — merchant grouping = **URL host** on `url`. Cargo AR + month books are separate epics. |

## Where to look

| Need | Path |
| :--- | :--- |
| Tables, RPCs, RLS | `supabase/schemas/proxy_purchase/` (target) |
| Document numbers | [document-numbering](../../architecture/document-numbering.md) — `next_document_number` |
| Comments | [comments spec](../comments/spec.md), `CommentPanel` |
| Parties (not reused) | `customer_groups`, `vendors` |
| Proxy login | Pattern: investor / shop bootstrap |
| Pages / grant | `proxy_purchase` in `moduleRegistry` |

## Scope

| | |
| :--- | :--- |
| Surfaces | **`app`** — people admin, line ops, bill grouping; **`proxy`** — customer + supplier portal |
| In | Parties, requests, lines (`uk_refund_qty` / `uk_lost_qty`), `pp_shipment` + `pp_shipment_line` (receive + damaged), proxy auth, numbering, line-list UI, create page, four bill kinds, month books |
| Out | Shop `customer_groups` / procurement `vendors` / `global_shipments`; image upload (URLs only); comments `is_internal`; splitting one product into two order lines; comments as qty/status |

## What / who

Tenant (BD) is the **middle man**. Customer sends **UK website links** and ordered qty. Tenant bags, prices, and assigns a **UK supplier**. Website orders ship to the **supplier address** (UK). Supplier pays the site; parcels can split, refund, or vanish. What they actually get goes to **cargo → BD**. Tenant pays supplier and cargo. Customer is billed only for pieces **in hand locally**.

**Primary UI primitive:** a **line list** of `pp_order_lines` (not request-first). One line = one customer product (URL). Split pieces stay on `pp_shipment_line`. Users may **group** by purchase request, status, or **URL host**; **sort** by status / date. Create request is a **separate page**.

| Role | Surface | Actions |
| :--- | :--- | :--- |
| App ops | `app` | People groups; line list; enrich; assign supplier; set `uk_refund_qty` / `uk_lost_qty`; add to shipment; cargo/local receive; bills |
| Proxy customer | `proxy` | Dashboard line list; create request page; view status |
| Proxy supplier | `proxy` | Assigned lines; group by **URL host**; bulk place + status (pay/receive at UK address) |

## UI flows

### Customer (`proxy`)

1. Login → **dashboard** = line list for own customer group.
2. Controls: group by **purchase request** or **status**; sort; expand group to see lines.
3. **Create** → separate page: add order lines (`url`, `needed_qty`, `description`); set request extras (`bucket_description`, `bucket_image_url`); submit → `request_number` allocated; lines `pending_review`.

### App staff (`app`)

1. Same **line list** chrome; filter by **customer group** (required default or picker); group/sort like customer.
2. On a line: set `product_name`, `image_url`, `unit_price`, bag flags, `pp_supplier_group_id`, comments. Pre-ship fulfillment only (`added_to_cart` / `order_placed` / `cancelled`). Set **`uk_refund_qty`** and **`uk_lost_qty`** (before cargo). Transit is **derived**.
3. Select order lines → **Add to shipment** (qty per line; default remaining vs ordered minus UK refund/lost minus already allocated). Split via `pp_shipment_line`.
4. Shipment detail: **box** status; per line **cargo received** then **local received** (good) and optional **damaged**. Loss = gaps. Line-list chips show box status + those qtys plus UK refund/lost.
5. Select lines → **supplier AP** (`placed_qty − uk_refund_qty`) and **product AR** (sum `local_received_qty`). Cargo AP on shipment invoice. Cargo AR from weigh.

### Supplier (`proxy`)

1. Login → line list for own supplier group (`assigned`+).
2. Group by **URL host** to batch same-merchant checkouts.
3. Select group → place order at supplier address (**required** `origin_order_number`, `payment_ref`, `placed_qty`) → status `order_placed`.

```mermaid
flowchart LR
  CustDash["customer line list"] --> CreatePage["create request page"]
  CreatePage --> AppList["app line list by customer"]
  AppList --> Enrich["name price image supplier"]
  Enrich --> SupList["UK supplier pay receive"]
  SupList --> Cargo["cargo then local receive"]
  Cargo --> Bill["AP shrink AR local qty"]
```

## Workflow (line status)

| Stage | Actor | Line status | Main fields |
| :--- | :--- | :--- | :--- |
| 1 Create | Customer | `draft` → post → `requested` | `url`, **`needed_qty` (customer ordered)**, `description`; `pp_customer_group_id`; header `bucket_*` |
| 2 Bag & price | App | `processing` + cart flag | `product_name`, `image_url`, `unit_price`, `is_added_to_cart`, `pp_supplier_group_id` |
| 3 Pay & place | Supplier | `order_placed` | `placed_qty`, **`origin_order_number`**, **`payment_ref`** (required) |
| 3b UK close | App / supplier | still one line | **`uk_refund_qty`**, **`uk_lost_qty`** (never a shipment row) |
| 4 Cargo | App | box `cargo_warehouse` / `in_flight` | shipment line `qty`, `cargo_received_qty` |
| 5 Local & bill | App | box `local_warehouse` / `delivered` | `local_received_qty`, optional `local_damaged_qty`; product AR on local good |

Line **lifecycle** `status`: `draft` \| `requested` \| `processing` \| `done` \| `cancelled`. Parent request header: `draft` \| `requested`.

**Three status layers (do not mix):**

| Layer | Table | Answers |
| :--- | :--- | :--- |
| Line fulfillment | `pp_order_lines.placement_status` | Summary of the product. Staff set only pre-ship. After place, **derived**. Mixed pieces stay `order_placed` + chips |
| Box | `pp_shipment.status` | Where the **consignment** is |
| Item transit | `pp_shipment_line` qtys | Where **this product’s pieces** on that box are |

Do not split the customer line into two products. Do not put UK refund/lost on `pp_shipment_line`.

**UK refund vs UK lost (on the line, before cargo):**

| Field | Meaning | Money |
| :--- | :--- | :--- |
| `uk_refund_qty` | Website/supplier **money back** | Supplier AP **shrinks** by this qty |
| `uk_lost_qty` | Placed/paid but **never handed to cargo** | AP does **not** shrink unless there is also a refund. Product AR never includes it |

**Cap (remaining to allocate onto shipments):**  
`needed_qty − uk_refund_qty − uk_lost_qty − sum(active shipment qty)`.

**Still open (UK, not gone, not on a box):** same remaining.

**Split ship:** one line, many `pp_shipment_line` rows. Chips show the mix (e.g. `ordered 2 · refund 1 · ship 1 · local 1`). Line is `done` when `uk_refund + uk_lost + local good + cargo/in-flight loss + damaged` covers `needed_qty`.

**Shipment statuses (target):** `draft` \| `cargo_warehouse` \| `in_flight` \| `local_warehouse` \| `delivered` \| `cancelled`.

**Receive ladder (target, per shipment line):**

| Field | Meaning |
| :--- | :--- |
| `qty` | Allocated onto this shipment (slice of ordered) |
| `cargo_received_qty` | Count at cargo warehouse; ≤ `qty` |
| `local_received_qty` | Good pieces **in hand in BD**; ≤ `cargo_received_qty` |
| `local_damaged_qty` | Arrived but not sellable; does not count as local good |
| Cargo loss | `qty − cargo_received_qty` (derived, do not store) |
| In-flight loss | `cargo_received_qty − local_received_qty − local_damaged_qty` (derived) |

`draft`: allocated `qty` only. `cargo_warehouse`: enter cargo received (default = `qty`). `in_flight`: cargo frozen. `local_warehouse`: enter local received (default = cargo received). `delivered`: header for customer handoff. `cancelled`: exclude from cap and roll-up.

**Comments:** notes only (“supplier said Friday”). Not the system of record for qty or loss.

**Supplier bulk place:** one RPC stamps the same payment / origin fields on selected lines.

**Billing:** four independent bills (see **Bills**). Product AR remaining = local received minus already billed. Supplier AP remaining **shrinks** after refunds. Cargo AP one per shipment. Cargo AR from selected lines + kg, not from shipment.

## Bills

Cargo **AP** and cargo **AR** never share a shipment key. AP pays the cargo invoice. AR charges the customer for weighed kg at a preset rate. Margin is a **month books** view, not a shipment P&L.

Tenant cash out = supplier AP + cargo AP. Tenant cash in = product AR + cargo AR.

| Kind | Kernel | Party | Currency | Source | Stamp |
| :--- | :--- | :--- | :--- | :--- | :--- |
| Supplier AP | `proxy_purchase_ap` | Tenant → supplier profile | Line txn (often GBP; changeable) | Qty = `placed_qty − uk_refund_qty` | `pp_order_lines.bill_id` (partial qty OK) |
| Cargo AP | `proxy_purchase_cargo` | Tenant → cargo profile | **GBP default**, changeable | Cargo **invoice** on `pp_shipment` | `pp_shipment.cargo_bill_id` only (no line stamp) |
| Product AR | `proxy_purchase_ar` | Customer → tenant | **BDT** (`profit_pct` + `books_exchange_rate`; meta `txn_currency_code`) | Sum **`local_received_qty`** only (good in hand). UK refund/lost, cargo loss, damaged: not billed | `pp_order_lines.ar_bill_id` (partial qty OK) |
| Cargo AR | `proxy_purchase_cargo_ar` (target) | Customer → tenant | **BDT** (kg × GBP/kg preset × books rate) | Staff **weigh** + selected lines; **no shipment** | Line meta `pp_order_line_id` for reference; no `pp_shipment_id` |

**Cargo AP:** from the cargo company’s invoice. Default bill currency **GBP**. One bill per shipment while `cargo_bill_id` is empty. Amount is the invoice lump (not kg × rate).

**Cargo AR:** weigh boxes, apply tenant **preset rate** (typical **7.2 GBP/kg**, editable on the bill). Convert GBP → **BDT** with `books_exchange_rate`. Create from **selected order lines of one customer** (same create path as product AR, not the shipment screen). Header/meta: `kg`, `rate_gbp_per_kg`, `books_exchange_rate`. **No shipment relation** on bill or lines.

**Cargo AR lines:** one row per included order line so the customer can see **what the charge is for**. Description = `product_name` else customer `description` else URL. Qty = pieces on this bill. Money stays **kg × rate × FX** on the bill (v1: one freight total; item rows are justification, not SKU price or product profit). Do not copy supplier unit price onto cargo AR.

**Preset:** tenant default GBP/kg for cargo AR (staff can override per bill).

**Reporting:** create bills from lines / shipment / weigh. **Report by month** (invoice date) in **books BDT**, not per shipment. Columns: supplier AP (to BDT), cargo AP (GBP→BDT), product AR, cargo AR, product margin, cargo margin. Filter customer / cargo party. Shipment is ops only (“missing cargo AP”).

## Rules (only what is not in `docs/README.md`)

- **Tenant:** `tenant_id bigint`; RPCs lead with `p_tenant_id`.
- **Parties:** `pp_people_group` (`customer` \| `supplier` \| `cargo`). Customer/supplier: email members + proxy portal. **Cargo:** name + `pp_cargo` profile only (**no members**, **no cashbook**, **no proxy portal**). Profiles: `pp_customer` \| `pp_supplier` \| `pp_cargo` on `subject_id` = group id.
- **Proxy scope:** `/:slug/proxy/*`, `theme-proxy`, bootstrap by membership + group type.
- **App nav:** grant `proxy_purchase`.
- **List-first UX:** shared line-list component; create request is its own route.
- **Merchant grouping:** parsed **URL host** from `url` (same host for AP same-store rule and supplier batch place). No `brand` column or staff-maintained brand catalog.
- **Shipments:** see **Data model**. Not `global_shipments`. Staff: select lines → add to shipment.
- **Bill:** four kinds in **Bills**. AP qty = placed − UK refund. AR qty = local good. Cargo AP on shipment. Cargo AR no shipment FK.
- **Comments:** `entity_type` `pp_purchase_request` \| `pp_order_line`; no `pp_comments`. Notes only.
- **Numbering:** `next_document_number` — see below.
- **Images:** URL text fields in v1.

### Document `doc_type`s

| doc_type | Stored on | Example |
| :--- | :--- | :--- |
| `proxy_purchase_request` | `request_number` | `PPR-251105-0042` |
| `proxy_shipment` | `shipment_code` | `PPS-251105-0007` |

### Data model (target)

Same tables. New qty columns. No second order line. No UK fake shipment.

```mermaid
flowchart TB
  req[pp_purchase_requests]
  line[pp_order_lines]
  ship[pp_shipment]
  sl[pp_shipment_line]
  req --> line
  ship --> sl
  line --> sl
```

**`pp_order_lines` — customer product (one row)**

Keep: `url`, `needed_qty` (customer ordered; do not shrink), `unit_price`, `currency_code`, groups, `placed_qty`, `bill_id`, `ar_bill_id`, lifecycle `status`.

| Column | Default | Meaning |
| :--- | :--- | :--- |
| `uk_refund_qty` | 0 | Website/supplier money back |
| `uk_lost_qty` | 0 | Never handed to cargo |
| `origin_order_number` | — | Website order id; **required** when supplier places |
| `payment_ref` | — | Checkout reference (txn id / last4 / note); **required** when supplier places |

`placement_status`: summary only. After `order_placed`, derived. Staff may set `added_to_cart` \| `order_placed` \| `cancelled`.

Stop using as source of truth: line `received_qty` (use sum of `local_received_qty`); line `shipment_id` (use `pp_shipment_line`).

Check: `uk_refund_qty + uk_lost_qty + sum(active shipment qty) ≤ needed_qty`.

**`pp_shipment` — cargo box**

Keep: `name`, `shipment_code`, `pp_cargo_group_id`, `cargo_bill_id`.

`status`: `draft` \| `cargo_warehouse` \| `in_flight` \| `local_warehouse` \| `delivered` \| `cancelled`.

**`pp_shipment_line` — item on that box**

Keep: `order_line_id`, `shipment_id`, `qty` (allocated).

Add:

| Column | Default | Meaning |
| :--- | :--- | :--- |
| `cargo_received_qty` | 0 | Counted at cargo UK; ≤ `qty` |
| `local_received_qty` | 0 | Sellable in hand in BD |
| `local_damaged_qty` | 0 | Arrived, not sellable |

Check: `0 ≤ local_received_qty + local_damaged_qty ≤ cargo_received_qty ≤ qty`.

Derived (do not store): cargo loss = `qty − cargo_received_qty`; in-flight loss = `cargo_received_qty − local_received_qty − local_damaged_qty`.

**Compute (do not extra-store)**

| Question | Formula |
| :--- | :--- |
| Ordered | `needed_qty` |
| Still open | `needed_qty − uk_refund_qty − uk_lost_qty − allocated` |
| In BD good | sum `local_received_qty` |
| Supplier AP qty | `placed_qty − uk_refund_qty` |
| Product AR qty | sum `local_received_qty` minus already billed |
| Line done | refund + UK lost + local good + cargo/in-flight loss + damaged covers `needed_qty` |

**Unchanged:** `pp_people_group` / `_member`, `pp_purchase_requests`, comments kernel (`pp_purchase_request` \| `pp_order_line`), four bill kernels.

**Also:** `pp_people_group` / `_member` — customer/supplier orgs + email members; cargo groups have **no members**. `pp_purchase_requests` — header + bucket + `request_number`.

### Target RPCs (intent)

| RPC | Purpose |
| :--- | :--- |
| `get_proxy_bootstrap_context` | Proxy login |
| `list_pp_order_lines` | Shared list; filters: group, status, supplier, customer, unbilled; include shipment chips + receive qtys |
| `create_pp_purchase_request_draft` / `post_pp_purchase_request` | Draft create (allocates `request_number`) + customer **Post** |
| `update_pp_order_line_*` | Enrich, assign, bulk place; set `uk_refund_qty` / `uk_lost_qty`; reject staff-set transit fulfillment |
| `create_pp_shipment` | Ship number; optional cargo group |
| `add_pp_shipment_lines` / `remove_pp_shipment_line` | Split qty onto shipments vs remaining ordered |
| `create_pp_ap_bill_from_lines` / `create_pp_ar_bill_from_lines` | AP cap `placed − uk_refund`; AR cap local received remaining |
| `get_pp_shipment` | Single shipment header |
| `set_pp_shipment_line_qty` | Absolute allocated qty (0 removes) |
| `set_pp_shipment_line_receive` (target) | Cargo / local / damaged received; recompute line fulfillment |
| `create_pp_cargo_bill_from_shipment` | Cargo AP from shipment invoice (GBP default; no line stamp) |
| `create_pp_cargo_ar_bill_from_lines` (target) | Cargo AR: kg + rate + FX; item descriptions; no shipment |

## Stories

### US-1: Proxy people groups (app)
- Create customer/supplier groups and members by email.
  - [x] Members only on customer/supplier groups (cargo bill-party only; RPC + drawer).

### US-2: Customer dashboard (proxy)
- **Requests | Order lines** tabs (customer): list all group purchase requests; open request page; **Add request**.
  - [x] Requests tab + list RPC; empty state links to create page.
  - [x] Order lines tab: group line list via `list_pp_order_lines_for_customer` + shared list UI.
  - [ ] Group / sort on order lines tab (later).

### US-3: Create purchase request page (proxy)
- Route `/:slug/proxy/requests/:id`: draft RPC → add lines + bucket instructions → **Post** to admin.
  - [x] Allocates `request_number` on draft create; post sets header and lines → `requested`.

### US-4: App line list and enrich
- Same list; filter by customer group; set name, image URL, price, bag, supplier; pre-ship fulfillment only; chips show UK refund/lost + shipment receive/loss.
  - [ ] `CommentPanel` on line.
  - [x] Derived transit fulfillment; chips include cargo/local received.
  - [x] Edit `uk_refund_qty` and `uk_lost_qty` on the line (not on a shipment).

### US-5: Supplier group and place (proxy)
- Group assigned lines by **URL host**; bulk place + status (pay/receive at UK address).
  - [x] Same payment/origin fields on selection (`bulk_place_pp_order_lines_supplier` + supplier UI).

### US-6: Supplier AP and product AR
- Select unbilled placed lines → supplier AP → stamp `bill_id`. Qty = `placed_qty − uk_refund_qty`.
  - [x] Create bill from staff line selection → `proxy_purchase_ap` draft; config Bills list.
  - [x] Unbilled AP filter (remaining > 0); line may still show latest `bill_id` stamp.
  - [ ] Badge when `bill_id` set (optional UI polish).
  - [x] AP qty follows refunds (shrink); RPC + `ppApBillableQty` use `placed − uk_refund` minus billed.
- Sum **local received** (good) → product AR. Not whole-line `local_warehouse`. UK refund/lost, cargo loss, and damaged are not billed to the customer.
  - [x] Line `currency_code`; staff bulk set; create AR with profit % and BDT rate; stamp `ar_bill_id`.
  - [x] Config Bills: filter AR / AP / all.
  - [x] Edit draft AR: profit %, rate, lines, note, invoice date (`get_pp_ar_bill`, `update_pp_ar_bill_draft`).
  - [x] AR cap = local received remaining (`_pp_order_line_ar_billable_qty` + `ppArBillableQty`).

### US-7: Proxy login
- `/:slug/proxy/login`; role home by group type.
  - [ ] Customer cannot open supplier place UI (and vice versa).

### US-8: Cargo people (app)
- Create cargo groups as **bill-party profiles only** (name + `pp_cargo`; **no members**, **no cashbook**, **no proxy portal**).
  - [x] People tab `cargo`; drawer hides members; RPC rejects cargo members.

### US-9: Split shipment qty
- Add selected lines to shipment with qty vs **customer ordered**; row shows shipment chips + remaining.
  - [x] Filter list by shipment via `pp_shipment_line`.
  - [x] Config shipment list → **detail page**: items on shipment, edit allocated qty (`set_pp_shipment_line_qty`); add lines only from home line list.
  - [x] Cargo received, local received, damaged; show derived loss; box statuses `cargo_warehouse` / `in_flight` / `local_warehouse` / `delivered`.

### US-10: Cargo AP (shipment)
- Shipment has cargo group; create `proxy_purchase_cargo` from **cargo invoice**. Currency **GBP default**, changeable. Stamp `cargo_bill_id` on shipment only.
  - [x] Cargo AP on shipment detail page (amount + currency); RPC default GBP.
  - [x] Bills list cargo filter.
  - [ ] Pay from tenant books.

### US-11: Cargo AR (weigh, no shipment)
- Select customer order lines → enter **kg** → apply **preset GBP/kg** (typical 7.2, editable) → books rate → **BDT** `proxy_purchase_cargo_ar`. **No `pp_shipment_id`.** Bill lines: item description + qty as customer justification; charge is kg × rate, not product price/profit.
  - [ ] Preset rate; create RPC; Bills list filter.

### US-12: Month books report
- Report AP/AR (product + cargo) by **invoice month** in BDT. Not shipment P&L. Product margin and cargo margin separate.
  - [ ] Month report UI.
