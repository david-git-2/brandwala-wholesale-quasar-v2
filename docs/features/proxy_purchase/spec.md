# Proxy purchase — spec

## As-built

| | |
| :--- | :--- |
| Spec | `docs/features/proxy_purchase/spec.md` |
| UI | `web/src/modules/proxy_purchase/` (target) |
| SQL | `supabase/schemas/proxy_purchase/` (target split domain) |
| Model | **Proxy purchase** — customer URL lists → staff bag/price → supplier pay/place → ship + bill. Not BW warehouse, not `shop_order`. See [scopes](../../architecture/scopes.md). |
| State | Vue Query — line list + create page + mutations |
| Access | `app` staff via `effectiveGrants`; `proxy` scope for customer/supplier members |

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
| In | Parties (`customer` \| `supplier` \| `cargo`), requests, lines, `pp_shipment` + `pp_shipment_line`, proxy auth, numbering, line-list UI (group/sort), create page, four bill kinds (supplier AP, cargo AP, product AR, cargo AR), month books report |
| Out | Shop `customer_groups` / procurement `vendors` / `global_shipments`; image upload (URLs only); comments `is_internal` |

## What / who

**Primary UI primitive:** a **line list** of `pp_order_lines` (not request-first). Users may **group** by purchase request, status, brand, or URL host; **sort** by status / date. Create request is a **separate page**.

| Role | Surface | Actions |
| :--- | :--- | :--- |
| App ops | `app` | People groups; same line list filtered by customer group; enrich line; assign supplier; status; group for bill / create bill |
| Proxy customer | `proxy` | Dashboard line list; create request page; view status |
| Proxy supplier | `proxy` | Assigned lines; group by brand / URL; bulk place + status |

## UI flows

### Customer (`proxy`)

1. Login → **dashboard** = line list for own customer group.
2. Controls: group by **purchase request** or **status**; sort; expand group to see lines.
3. **Create** → separate page: add order lines (`url`, `needed_qty`, `description`); set request extras (`bucket_description`, `bucket_image_url`); submit → `request_number` allocated; lines `pending_review`.

### App staff (`app`)

1. Same **line list** chrome; filter by **customer group** (required default or picker); group/sort like customer.
2. On a line (drawer/row expand): set `product_name`, `image_url`, `unit_price`, bag flags, `brand` (for supplier grouping), `pp_supplier_group_id`, status transitions, comments.
3. Select order lines → **Add to shipment** (qty per line; default remaining). Split qty across multiple shipments via `pp_shipment_line`.
4. Select lines → **supplier AP** and **product AR** (per-line qty). Shipment: assign **cargo group** → **cargo AP** from cargo invoice. Weigh boxes (no shipment) → **cargo AR** to customer (preset GBP/kg → BDT; item names on lines).

### Supplier (`proxy`)

1. Login → line list for own supplier group (`assigned`+).
2. Group by **brand** or **URL** (host / path key) to batch same-merchant checkouts.
3. Select group → place order (payment refs, `origin_order_number`, `placed_qty`) → status `order_placed`.

```mermaid
flowchart LR
  CustDash["customer line list"] --> CreatePage["create request page"]
  CreatePage --> AppList["app line list by customer"]
  AppList --> Enrich["name price image brand supplier"]
  Enrich --> SupList["supplier group brand or url"]
  SupList --> Place["bulk order_placed"]
  Place --> Bill["app group create bill"]
```

## Workflow (line status)

| Stage | Actor | Line status | Main fields |
| :--- | :--- | :--- | :--- |
| 1 Create | Customer | `draft` → post → `requested` | `url`, `needed_qty`, `description`; `pp_customer_group_id`; header `bucket_*` |
| 2 Bag & price | App | `processing` + cart flag | `product_name`, `image_url`, `unit_price`, `is_added_to_cart`, `pp_supplier_group_id` |
| 3 Pay & place | Supplier | `placement_status` | `placed_qty`, payment + `origin_order_*` (later) |
| 4 Ship & bill | App | `pp_shipment.status` → received | `pp_shipment_line` qty; supplier AP + product AR on lines; cargo AP on shipment; cargo AR on weigh (no shipment) |

Line **lifecycle** `status`: `draft` \| `requested` \| `processing` \| `done` \| `cancelled`. **Placement:** `none` \| `order_placed` \| `not_available`. Partial place = `order_placed` + `placed_qty < needed_qty`. Transit labels from linked `pp_shipment` rows (`pp_shipment_line`). Parent request header: `draft` \| `requested`. **Split ship:** one line, multiple shipments; sum of line qtys ≤ `placed_qty` (else `needed_qty`).

**Supplier bulk place:** one RPC stamps the same payment / origin fields on selected lines.

**Billing:** four independent bills (see **Bills**). Partial product AP/AR by remaining qty. Cargo AP one per shipment. Cargo AR from selected lines + kg, not from shipment.

## Bills

Cargo **AP** and cargo **AR** never share a shipment key. AP pays the cargo invoice. AR charges the customer for weighed kg at a preset rate. Margin is a **month books** view, not a shipment P&L.

| Kind | Kernel | Party | Currency | Source | Stamp |
| :--- | :--- | :--- | :--- | :--- | :--- |
| Supplier AP | `proxy_purchase_ap` | Tenant → supplier profile | Line txn (often GBP; changeable) | Selected `pp_order_lines` | `pp_order_lines.bill_id` (partial qty OK) |
| Cargo AP | `proxy_purchase_cargo` | Tenant → cargo profile | **GBP default**, changeable | Cargo **invoice** on `pp_shipment` | `pp_shipment.cargo_bill_id` only (no line stamp) |
| Product AR | `proxy_purchase_ar` | Customer → tenant | **BDT** (`profit_pct` + `books_exchange_rate`; meta `txn_currency_code`) | Lines at `local_warehouse` | `pp_order_lines.ar_bill_id` (partial qty OK) |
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
- **`brand`:** text on line (staff-filled in bag step) so supplier can group; URL-group uses parsed host from `url`.
- **Shipments:** `pp_shipment` + `pp_shipment_line` (order_line_id, shipment_id, qty) — not `global_shipments`. Optional `pp_cargo_group_id` on shipment. Staff UI: select lines → add to shipment (no per-row single shipment dropdown).
- **Bill:** four kinds in **Bills**. Soft stamps: supplier AP → `bill_id`; product AR → `ar_bill_id`; cargo AP → `pp_shipment.cargo_bill_id`. Cargo AR does not use shipment FKs.
- **Comments:** `entity_type` `pp_purchase_request` \| `pp_order_line`; no `pp_comments`.
- **Numbering:** `next_document_number` — see below.
- **Images:** URL text fields in v1.

### Document `doc_type`s

| doc_type | Stored on | Example |
| :--- | :--- | :--- |
| `proxy_purchase_request` | `request_number` | `PPR-251105-0042` |
| `proxy_shipment` | `shipment_code` | `PPS-251105-0007` |

### Target tables (summary)

| Table | Purpose |
| :--- | :--- |
| `pp_people_group` / `_member` | Customer/supplier orgs + email members; cargo groups have **no members** |
| `pp_purchase_requests` | Header + bucket + `request_number` |
| `pp_order_lines` | Line ops incl. bag, supplier, payment, `bill_id`, `ar_bill_id`, status |
| `pp_shipment` | Logistics header; optional `pp_cargo_group_id`; cargo AP bill target |
| `pp_shipment_line` | Qty of a line on a shipment |

### Target RPCs (intent)

| RPC | Purpose |
| :--- | :--- |
| `get_proxy_bootstrap_context` | Proxy login |
| `list_pp_order_lines` | Shared list; filters: group, status, supplier, customer, unbilled |
| `create_pp_purchase_request_draft` / `post_pp_purchase_request` | Draft create (allocates `request_number`) + customer **Post** |
| `update_pp_order_line_*` | Enrich, assign, bulk place, ship, bill stamp |
| `create_pp_shipment` | Ship number; optional cargo group |
| `add_pp_shipment_lines` / `remove_pp_shipment_line` | Split qty onto shipments |
| `create_pp_ap_bill_from_lines` / `create_pp_ar_bill_from_lines` | Supplier AP / product AR (`p_quantities`) |
| `get_pp_shipment` | Single shipment header |
| `set_pp_shipment_line_qty` | Absolute qty on shipment (0 removes) |
| `create_pp_cargo_bill_from_shipment` | Cargo AP from shipment invoice (GBP default; no line stamp) |
| `create_pp_cargo_ar_bill_from_lines` (target) | Cargo AR: kg + rate + FX; item descriptions; no shipment |

## Stories

### US-1: Proxy people groups (app)
- Create customer/supplier groups and members by email.
  - [ ] Assign only to `type = supplier` groups.

### US-2: Customer dashboard (proxy)
- **Requests | Order lines** tabs (customer): list all group purchase requests; open request page; **Add request**.
  - [x] Requests tab + list RPC; empty state links to create page.
  - [x] Order lines tab: group line list via `list_pp_order_lines_for_customer` + shared list UI.
  - [ ] Group / sort on order lines tab (later).

### US-3: Create purchase request page (proxy)
- Route `/:slug/proxy/requests/:id`: draft RPC → add lines + bucket instructions → **Post** to admin.
  - [x] Allocates `request_number` on draft create; post sets header and lines → `requested`.

### US-4: App line list and enrich
- Same list; filter by customer group; set name, image URL, price, brand, bag, supplier, status.
  - [ ] `CommentPanel` on line.

### US-5: Supplier group and place (proxy)
- Group assigned lines by brand or URL; bulk place + status.
  - [ ] Same payment/origin fields on selection.

### US-6: Supplier AP and product AR
- Select unbilled placed/shipped lines → supplier AP → stamp `bill_id`.
  - [x] Create bill from staff line selection → `proxy_purchase_ap` draft; config Bills list.
  - [ ] Badge when `bill_id` set; unbilled filter works.
- Local warehouse lines → product AR to customer (`proxy_purchase_ar`, BDT; meta: `profit_pct`, `books_exchange_rate`, `txn_currency_code`).
  - [x] Line `currency_code`; staff bulk set; create AR with profit % and BDT rate; stamp `ar_bill_id`.
  - [x] Config Bills: filter AR / AP / all.
  - [x] Edit draft AR: profit %, rate, lines, note, invoice date (`get_pp_ar_bill`, `update_pp_ar_bill_draft`).

### US-7: Proxy login
- `/:slug/proxy/login`; role home by group type.
  - [ ] Customer cannot open supplier place UI (and vice versa).

### US-8: Cargo people (app)
- Create cargo groups as **bill-party profiles only** (name + `pp_cargo`; **no members**, **no cashbook**, **no proxy portal**).
  - [x] People tab `cargo`; drawer hides members; RPC rejects cargo members.

### US-9: Split shipment qty
- Add selected lines to shipment with qty; row shows shipment chips + remaining.
  - [x] Filter list by shipment via `pp_shipment_line`.
  - [x] Config shipment list → **detail page**: items on shipment, edit qty (`set_pp_shipment_line_qty`); add lines only from home line list.

### US-10: Cargo AP (shipment)
- Shipment has cargo group; create `proxy_purchase_cargo` from **cargo invoice**. Currency **GBP default**, changeable. Stamp `cargo_bill_id` on shipment only.
  - [x] Cargo AP on shipment detail page (amount + currency); RPC default GBP.
  - [ ] Bills list cargo filter; pay from tenant books.

### US-11: Cargo AR (weigh, no shipment)
- Select customer order lines → enter **kg** → apply **preset GBP/kg** (typical 7.2, editable) → books rate → **BDT** `proxy_purchase_cargo_ar`. **No `pp_shipment_id`.** Bill lines: item description + qty as customer justification; charge is kg × rate, not product price/profit.
  - [ ] Preset rate; create RPC; Bills list filter.

### US-12: Month books report
- Report AP/AR (product + cargo) by **invoice month** in BDT. Not shipment P&L. Product margin and cargo margin separate.
  - [ ] Month report UI.
