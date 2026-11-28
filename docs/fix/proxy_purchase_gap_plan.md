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
| Cargo loss | `qty − cargo_received_qty` | no — only after cargo counted (`cargo_warehouse`+) |
| In-flight loss | `cargo − local − damaged` | no — only after local counted (`local_warehouse`+) |
| Open to ship | `needed − refund − lost − active allocated` | no |
| AP remaining | `(placed − uk_refund) − ap_billed_qty` | billed from `money_kernel.bill_lines`; **no** fallback to `needed_qty` |
| AR remaining | `sum(local_received) − ar_billed_qty` | same |
| Line `received_qty` | **not truth** | stop using |
| Line `shipment_id` | **not truth** | use `pp_shipment_line` |

**Box statuses:** `draft` \| `cargo_warehouse` \| `in_flight` \| `local_warehouse` \| `delivered` \| `cancelled`.

**Staff fulfillment write:** `added_to_cart` \| `order_placed` \| `cancelled` only. Transit is derived + chips.

---

## Already in code (do not rebuild)

- Qty buckets; UK refund/lost; box statuses; receive defaults on status change; `set_pp_shipment_line_receive`; alloc cap; chips.
- Partial AP/AR remaining helpers + unbilled AP/AR list filters; cargo AP create on shipment; bills cargo tab.
- Origin/payment + `bulk_place_pp_order_lines_supplier`; URL host grouping; people: no cargo members.
- Line JSON `shipment_id` is **primary box from `pp_shipment_line`**, not the line column. Staff RPCs do not write `pp_order_lines.shipment_id`.
- `received_qty` is parse/legacy JSON only, not an ops write.

---

## Out of this plan (still spec, later epic)

Do not sneak these into cleanup phases.

- **Cargo AR** (`proxy_purchase_cargo_ar`, weigh kg × GBP/kg × books FX, no shipment FK) — US-11.
- **Month books report** (invoice month, BDT, product vs cargo margin) — US-12.
- **Comments** `CommentPanel` on request/line — notes only.
- **Customer line-list group/sort** — US-2 later.
- Hard **route split** customer vs supplier beyond dashboard role branch — US-7 polish.

---

## Done phases (0–6) — do not reopen

| Phase | What shipped |
| :--- | :--- |
| 0 | Spec Gap + merchant = URL host; no brand catalog |
| 1 | Dual qty killed; AR from local remaining |
| 2 | Partial AP/AR; unbilled = remaining > 0 |
| 3 | Receive **defaults** on cargo/local status (freeze was **wrong** — see 8) |
| 4 | Origin/payment + supplier bulk place |
| 5 | List/status from `pp_shipment_line`; no RPC write of line `shipment_id` |
| 6 | US-1 cargo no members. Line `done` **ticket was wrong** (recompute treats draft alloc as cargo loss). Cargo AP pay still open → phase 10 |

---

## Phase 7 — Line done only after real close

**Goal:** Lifecycle `done` when spec close formula is true. Draft (and uncounted) alloc is **not** loss.

**Bug:** `pp_recompute_order_line_placement` sums `qty − cargo_received` on every non-cancelled box. Draft cargo is 0 → full alloc counts as lost → `delivered` / `done`.

**Files:** `supabase/schemas/proxy_purchase/03_rpcs.sql` (`pp_recompute_order_line_placement`) + migration.

**Change:**

- Cargo loss: only boxes with status `cargo_warehouse` or later (`in_flight` / `local_warehouse` / `delivered`).
- In-flight loss: only boxes at `local_warehouse` or `delivered`.
- Draft (and cancelled) never contribute loss. Draft alloc stays open.
- Keep: `refund + uk_lost + local good + those losses + damaged >= needed` → placement `delivered` → `pp_derive_order_line_status_from_placement` → `done`.

**Done when:** allocate 8 on a **draft** box → line stays `order_placed` / `processing`, not `done`.

---

## Phase 8 — Receive freeze + status gate

**Goal:** Spec ladder. Cargo frozen in flight. RPC matches UI.

**Bug:** UI uses `ppShipmentStatusAtLeast(..., 'cargo_warehouse')` so cargo stays editable on `in_flight` / local / delivered. `set_pp_shipment_line_receive` has no box-status check. Skip `draft → in_flight` never defaults cargo; with phase-7-unfixed, line can `done` at 0 received.

**Files:** `ProxyPurchaseShipmentPage.vue`; `set_pp_shipment_line_receive` + `update_pp_shipment` in `03_rpcs.sql` + migration.

**Change:**

- Cargo inputs **only** when box status is `cargo_warehouse` (not `atLeast`).
- Local / damaged **only** when `local_warehouse`.
- RPC: reject cargo writes unless `cargo_warehouse`; reject local/damaged unless `local_warehouse`.
- Do not skip receive: either block `draft → in_flight` / `local_warehouse` / `delivered`, or apply the same cargo default when leaving `draft` the first time (prefer **block skip**; defaults already fire on enter cargo/local).

**Done when:** in-flight cargo field disabled; RPC rejects a cargo patch on `in_flight`.

---

## Phase 9 — UK qty vs alloc + AP placed-only

**Goal:** Cap and supplier AP match spec.

**Bugs:** Staff UK update only checks `refund + lost ≤ needed`, not vs active alloc. AP helper / `ppApBillableQty` use `COALESCE(placed_qty, needed_qty)` so unplaced lines can be billed.

**Files:** `update_pp_order_line_staff` (and supplier UK path if any); `_pp_order_line_ap_billable_qty`; `ppApBillMath.ts`; `normalizePpApBillWorkingLine` (stop stuffing `needed` into `placed`).

**Change:**

- Reject UK write if `uk_refund + uk_lost + sum(active shipment qty) > needed_qty`.
- AP remaining = `(COALESCE(placed_qty, 0) − uk_refund) − billed`. Never substitute `needed_qty`.

**Done when:** cannot raise refund over leftover after alloc; unplaced line AP remaining = 0.

---

## Phase 10 — Cargo AP pay (US-10)

**Goal:** Pay cargo AP from tenant books. No second cargo bill UI.

**Change:** Confirm `proxy_purchase_cargo` pays through existing finance AP payout (same as supplier AP). Wire kind if kernel/list excludes it. Do not invent a shipment pay screen.

**Done when:** staff can settle a cargo AP from bills/pays.

Then **stop**. Cargo AR and month books are new epics, not this file.

---

## Implementation rules

- Schema: `supabase/schemas/proxy_purchase/` then migration (`backend:schema:sync` if it works; else handwritten like qty-buckets). Then `backend:local` + `backend:types`.
- Grep `database.types.ts`; never full-read.
- Surfaces: app staff vs proxy supplier vs proxy customer — do not restyle customer/supplier tables unless the phase names them.
- Pause if a phase exceeds ~3 files / 150 lines unless it is schema+types+one UI (then still keep the phase atomic).
- After each phase: tick this file; if spec stories change, tick spec in the same commit.

---

## Phase order (do not skip 7–8)

```
0–6 done → 7 line-done formula → 8 receive freeze/RPC → 9 UK cap + AP placed-only → 10 cargo AP pay
```

Cargo AR / month books / comments: **new plans**, not this file.
