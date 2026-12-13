# Operating manuals (not a Help Center)

Staff need a **how-to for the screen they are on**, like Proxy Purchase. They do **not** need a separate Help Center, onboarding portal, or buyer FAQ.

Commons: `.commons/modules/mod-61-help-center-operating-manuals.json` (module 61, milestone 16).

This file is **as-built plus questions**. **Do not add implementation tasks** until stakeholders pick which modules get a Manual and whether `/help` / `/operating-manual` stay.

**Not this module:** Platform architecture `/docs` (kernels, VPC). Product specs (`TASKS.md`, `PBC_COSTING.md`, …). Koba/Thrift unless a module owner asks.

## What “like proxy purchase” means

Proxy Purchase is the pattern to copy:

1. A **Manual** button on the module home (`ProxyPurchaseHomePage` → opens a new tab).
2. A route **inside the module**, same login and module guard: `/app/proxy-purchase/manual` (`proxy-purchase-manual-page`).
3. A dedicated page (`ProxyPurchaseManualPage.vue`) with chapters, EN/BN, copy in `proxyPurchaseManualCopy.ts`.

That is an **operating module** for one product area. It is not `/help`.

```mermaid
flowchart LR
  Home[Module home] --> Btn[Manual]
  Btn --> Page["/app/.../manual"]
```

## What exists today (as-built)

| Surface | Path | What it is |
| --- | --- | --- |
| Proxy Purchase manual | `/app/proxy-purchase/manual` | **Keep.** Real staff how-to. |
| Empty Help Center | `/help`, `/app/help` | `HelpHomePage.vue` is a blank page. Landing still links `/help`. |
| Public operating-manual site | `/operating-manual` | Markdown site (`docs/submodules/operating_manual`). Today: index + document numbers. Nav item “Operating manual” opens it in a new tab. **Public** (`meta.public`). |
| Platform guide | `/docs` | Product/architecture, not day-to-day steps. |

Help i18n still says “Help Center”. That name should die if this spec holds.

## Direction (draft — confirm)

- **Do:** one Manual per **app module** that staff actually run (same shape as Proxy Purchase).
- **Do not:** grow `/help` or a searchable company-wide Help Center.
- **Undecided:** keep `/operating-manual` as a thin index of module manuals, or drop it and only use per-module routes.

## Research questions (workshop)

Record answers here before writing Commons implementation tasks.

### A. Product

1. Confirm: **no Help Center** — no `/help` content, no buyer help, no in-app search over all docs?
2. Which modules get a Manual **first** after Proxy Purchase? Suggested list to tick: shop orders (catalog/dropship), product-based costing, warehouse counts, global stock, bills/cashbook, catalog/products, tasks. What is out?
3. Must the Manual button sit on that module’s **home** (PP style), or is a link in the page header enough?

### B. Place and access

4. Each manual lives at `/app/<module>/manual` **behind that module’s guard** (PP), so people without the module cannot open it?
5. Is a **public** `/operating-manual` still wanted (share a URL without login), or is that a leak of procedures?
6. Keep `/docs` as engineer/platform guide only, unlinked from staff nav?

### C. Shape of a manual

7. Copy the PP page (Vue + `*ManualCopy.ts`, EN/BN, chapter nav), or Markdown like `/operating-manual` (faster to edit, weaker layout)?
8. Bangla required on day one for every new manual?
9. Who **writes** steps — ops, or engineers from the spec files?

### D. Cleanup

10. Remove `/help` and `/app/help` and landing “Help” links once we agree there is no Help Center?
11. Rename Commons module 61 title away from “Help Center”?
12. One shared shell component extracted from `ProxyPurchaseManualPage`, or copy-paste until a second manual exists?

### E. Draft “done” (confirm)

- Proxy Purchase Manual stays the example.
- No Help Center screens with content.
- Each chosen module has a Manual button → guarded `/manual` how-to for **that** workflow only.
- Other companies’ staff still only see manuals after they can open that module.
