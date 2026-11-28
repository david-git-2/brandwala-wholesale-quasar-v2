# Proxy purchase — gap close (phased)

**Follow this file.** Spec: [proxy_purchase/spec.md](../features/proxy_purchase/spec.md). Do not re-invent statuses, qty formulas, or bill kinds.

**Business goal:** BD tenant is middle man. Customer sends UK URLs + ordered qty. Staff bags/prices/assigns UK supplier. Supplier pays at UK address. Pieces that exist go cargo → BD. Customer is billed only for **local good**. Tenant pays supplier (minus website refunds) and cargo. Month books in BDT.

**Decided (conversation):**

| Topic | Decision |
| :--- | :--- |
| Brand catalog | **No.** Merchant key = **URL host** (already on line `url`). Do not add `brand` column or a staff-maintained brand list. Group supplier/AP by host. Optional later: display name derived from host, not a typed catalog. |
| Payment / origin | **Yes.** Store on `pp_order_lines`. Supplier bulk place stamps the same values. |
| Partial AP/AR | **Yes.** Remaining qty = cap − billed. `bill_id` / `ar_bill_id` = latest pointer, not “fully billed”. Gate on remaining, not stamp presence. |
| Receive defaults | **Auto.** Box → `cargo_warehouse`: `cargo_received_qty` defaults to allocated `qty` if still 0. Box → `local_warehouse`: `local_received_qty` defaults to cargo if still 0. Staff can edit. |
| Local DB | `pnpm run backend:local` after migrations. Never auto-reset. |

**Cleanup rule (anti-drift):** one source of truth per qty. Do not keep parallel fields “for compatibility” in UI. If a column is retired as truth, stop writing it in RPCs and hide it in app/supplier/AR screens in the same phase.

---

## Qty truth (do not mix)

| Question | Formula | Store? |
| :--- | :--- | :--- |
| Customer ordered | `needed_qty` | yes |
| UK refund | `uk_refund_qty` | yes |
| UK lost | `uk_lost_qty` | yes |
| Allocated on a box | `pp_shipment_line.qty` | yes |
| Cargo / local good / damaged | receive columns on `pp_shipment_line` | yes |
| Cargo loss | `qty − cargo_received_qty` | no |
| In-flight loss | `cargo − local − damaged` | no |
| Open to ship | `needed − refund − lost − active allocated` | no |
| AP remaining | `(placed − uk_refund) − ap_billed_qty` | billed from `money_kernel.bill_lines` |
| AR remaining | `sum(local_received) − ar_billed_qty` | same |
| Line `received_qty` | **not truth** | stop using |
| Line `shipment_id` | **not truth** | use `pp_shipment_line` |

**Box statuses:** `draft` \| `cargo_warehouse` \| `in_flight` \| `local_warehouse` \| `delivered` \| `cancelled`.

**Staff fulfillment write:** `added_to_cart` \| `order_placed` \| `cancelled` only. Transit is derived + chips.

---

## Already in code (do not rebuild)

- UK qty columns; shipment receive columns; new box statuses; `set_pp_shipment_line_receive`; `pp_recompute_order_line_placement`; alloc cap helper.
- App line UK inputs; derived fulfillment; shipment chips; shipment page receive table.
- AP/AR create RPCs use remaining helpers; cargo AP on shipment; bills list cargo tab.
- URL host parse + group-by-store + AP same-host rule.

**Stale:** spec “As-built / Gap” row (old statuses). Stories US-4 / US-6 / US-9 checkboxes lag code. Fix in Phase 0.

---

## Out of this plan (still spec, later epic)

Do not sneak these into cleanup phases.

- **Cargo AR** (`proxy_purchase_cargo_ar`, weigh kg × GBP/kg × books FX, no shipment FK) — US-11.
- **Month books report** (invoice month, BDT, product vs cargo margin) — US-12.
- **Comments** `CommentPanel` on request/line — notes only.
- **Customer line-list group/sort** — US-2 later.
- Hard **route split** customer vs supplier beyond dashboard role branch — US-7 polish.

---

## Phase 0 — Spec + docs truth

**Goal:** Agents read current product, not the old Gap paragraph.

**Files:** `docs/features/proxy_purchase/spec.md`; this file.

**Change:**

- Replace As-built **Gap** with: qty-bucket model is in schema/RPCs/app table; remaining work = this plan.
- Tick US-4 UK + chips, US-9 receive UI, US-6 AP/AR cap RPC as done where code exists; leave remaining boxes.
- Spec: merchant grouping = URL host; `brand` column **not required**. Payment/origin remain required.

**Done when:** Gap row cannot send an agent to re-add `in_transit` / `received` or a brand table.

---

## Phase 1 — Kill dual qty (cleanup)

**Goal:** UI and staff writes match formulas above. No `received_qty` as bill/ops truth.

**Files:**

- `PpAppEditOrderLineDialog.vue` — drop received field.
- `PpSupplierOrderLineRow.vue` — drop readonly “Received” or show **local sum** label only (read, not write).
- `ppStaffOrderLineUpdate.ts`, `ppPurchaseRequestRepository.ts` — stop sending `p_received_qty` unless RPC still requires it (then pass null / omit).
- `ppBillQuantities.ts` `normalizePpArBillWorkingLine` — init from `ppArBillableQty`, not `received_qty ?? placed ?? needed`.
- `ProxyPurchaseCreateArBillPage.vue` / `EditArBillPage.vue` — qty column = remaining AR, not `line.received_qty`.
- Optional same phase: staff RPC stop persisting `received_qty` (leave column unused until a later drop migration).

**Done when:** grep `received_qty` in `web/src/modules/proxy_purchase` is parse/legacy JSON only, not editable ops.

**Risk:** old rows with `received_qty` filled and zero shipment receive — AR will follow **local received**, not the old column. That is intended.

---

## Phase 2 — Partial bills + unbilled ops

**Goal:** Second AP/AR for leftover qty. List/prep uses remaining, not placement slug.

**Files:**

- `ppApBillSelection.ts` / `ppArBillSelection.ts` — allow stamp if remaining > 0; block only when remaining ≤ 0 (except editing that same bill id).
- Create/update AP/AR RPCs: keep remaining helpers; do not reject solely because `bill_id` is set. Stamp latest `bill_id` / `ar_bill_id` after each create (already).
- `list_pp_order_lines` + filter types + drawer: **unbilled AP** / **unbilled AR** (remaining > 0). No fake `p_unbilled` that means “null stamp”.
- `ProxyPurchaseHomePage.vue` AR prep: filter remaining AR > 0 (client after list, or new list param). Stop `placement_statuses: ['local_warehouse']` as AR proxy.

**Done when:** line billed 5 of 8 AP remaining can be selected for a new AP; AR same for local good.

---

## Phase 3 — Shipment receive defaults + freeze

**Goal:** Spec receive ladder without typing zeros.

**Files:** `update_pp_shipment` in `supabase/schemas/proxy_purchase/03_rpcs.sql` + migration; `ProxyPurchaseShipmentPage.vue` (already has gated inputs).

**Change:**

- On status → `cargo_warehouse`: for each line, if `cargo_received_qty = 0` then set = `qty`. Recompute placement.
- On status → `local_warehouse`: if `local_received_qty = 0` then set = `cargo_received_qty`. Recompute.
- `in_flight`: cargo inputs stay disabled (UI already `ppShipmentStatusAtLeast`). Do not overwrite cargo on later status changes if staff already typed.
- Cancelled box already excluded from alloc cap.

**Done when:** moving a box with qty 3 to cargo warehouse shows cargo 3 without typing; local warehouse then local 3.

---

## Phase 4 — Payment / origin + supplier bulk place

**Goal:** UK supplier records checkout once for a host group.

**Schema (`pp_order_lines`):**

| Column | Meaning |
| :--- | :--- |
| `origin_order_number` | Website order id |
| `payment_ref` | One text: txn id / last4 / note |

No brand column.

**RPCs:**

- `update_pp_order_line_supplier` — write those fields + existing placed/placement.
- `bulk_place_pp_order_lines_supplier` (name in migration; do not invent extras) — `p_line_ids`, same origin + payment + optional `placed_qty`, set `order_placed`. Same supplier membership + same URL host.

**UI:**

- `PpSupplierOrderLineRow` — origin + payment (compact).
- Supplier list: select lines in a host group → one place action.
- App row: read-only origin/payment if useful; staff does not replace supplier checkout.

**Done when:** supplier can stamp five Cult Beauty lines with one order number.

---

## Phase 5 — Legacy `shipment_id` on the line

**Goal:** list JSON and filters use `pp_shipment_line` only.

**Change:** stop joining `l.shipment_id` in `list_pp_order_lines` for status. Do not write `shipment_id` in staff/shipment RPCs. Drop column in a **later** migration only after grep shows no readers (can be Phase 5b).

**Done when:** no RPC writes `pp_order_lines.shipment_id`.

---

## Phase 6 — Left-over product (only if still blocking ops)

Do **one** of these per pass, not all:

1. **US-1** — people UI: assign members only on supplier/customer groups (cargo already rejected in RPC).
2. **Line `done`** — recompute sets lifecycle `done` when refund + UK lost + local + losses + damaged covers `needed_qty` (spec). Confirm `pp_recompute` vs `pp_derive_order_line_status_from_placement`.
3. **Cargo AP pay path** — US-10 books pay (finance module; do not invent a second cargo bill UI).

Then **stop**. Cargo AR and month books are new epics, not cleanup.

---

## Implementation rules

- Schema: `supabase/schemas/proxy_purchase/` then migration (`backend:schema:sync` if it works; else handwritten like qty-buckets). Then `backend:local` + `backend:types`.
- Grep `database.types.ts`; never full-read.
- Surfaces: app staff vs proxy supplier vs proxy customer — do not restyle customer/supplier tables unless the phase names them.
- Pause if a phase exceeds ~3 files / 150 lines unless it is schema+types+one UI (then still keep the phase atomic).
- After each phase: tick this file; if spec stories change, tick spec in the same commit.

---

## Phase order (do not skip 0–2)

```
0 spec truth → 1 dual qty → 2 remaining bills → 3 receive defaults → 4 origin/payment bulk → 5 line shipment_id → 6 leftovers
```

Cargo AR / month books / comments: **new plans**, not this file.
