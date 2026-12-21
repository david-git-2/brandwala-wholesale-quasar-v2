# Collection Log & Uncashed Cheque System — Feature Specification

**Status:** Finalized (Ready for Implementation)  
**Module:** Finance → Bills & Pays (`money_kernel_v2`)  
**Target Path:** `docs/features/collection_log/spec.md`

---

## 1. Problem Statement & Goals

Currently, `money_kernel.pays` only records **posted/realized** money movements (`deposit`, `withdrawal`, `transfer`, `payment`), and cheque details are stored as `meta` fields on already-posted rows.

- **Daily Encashment & Collection Visibility:** Staff need to see **uncashed cheques** (not cashed yet), **Today & Overdue** items (cheques due on/before today + cash collection reminders), and **Collected / Cashed Today, Yesterday, or by Date Range**. (`rpc_withdraw` / general cashbook withdrawals are out of scope.)
- **Multiple Events per Customer & Date:** A single customer can have multiple collection events on the same date (e.g., a cheque + a cash collection reminder).
- **Flexible Cash Reminders:** `expected_amount` is optional (customer may or may not state an amount). On follow-up/visit, staff can record partial/actual money received (deposited) or mark **not fulfilled** (no deposit, with note/optional reschedule).
- **Customer Profile or External:** Works with a customer `profile_id` OR as **external** (`external_name`, `external_phone`, `notes`, etc.) without requiring a customer profile.
- **Seamless Settlement:** Once money is actually collected or a cheque is cashed, it deposits into `money_kernel` (under the customer profile, or the tenant's external holding profile when external) so customer deposits can be used for bill payments. Bounced cheques are simply marked `bounced` with no deposit.

---

## 2. Core System Design

### Principle: Pre-Kernel Operational Log → Atomic Kernel Settlement
Keep `money_kernel.pays` strictly for **realized** money. Introduce a pre-kernel `collection_logs` table that tracks cheques and collection promises from creation through realization, and atomically settles into `public.rpc_deposit` (or `public.rpc_collect_and_pay_bills`) when cash is actually received.

```
┌─────────────────────────────────────────────────────────────────────────┐
│ Pre-Kernel: money_kernel.collection_logs                                │
│                                                                         │
│  [cheque]    in_hand ──▶ submitted ──▶ cashed ────┐                     │
│                             │                     │                     │
│                             └──▶ bounced          ▼                     │
│                                            rpc_realize_collection_log() │
│  [cash_reminder] scheduled ──▶ rescheduled / not_fulfilled              │
│                  (call / visit)      └──▶ collected ──▶ rpc_deposit()   │
│                                                        └▶ rpc_pay_bills()│
└─────────────────────────────────────────────────────────────────────────┘
```

### Entry Types (`entry_kind`)
1. **`cheque` (Pending Clearing Instrument: Cheque, Pay Order, BEFTN, Bank Deposit Slip)**
   - Captures `instrument_type` (`cheque` | `pay_order` | `beftn` | `deposit_slip`), `cheque_number` / reference #, `bank_name`, `cheque_date` (maturity/expected clearing date), `expected_amount`, `currency_code`, and `submitted_at`.
   - Statuses: `in_hand` → `submitted` → `cashed` | `bounced` | `cancelled`.
   - **Due & Overdue Surfacing:** Any pending instrument with `cheque_date <= CURRENT_DATE` and `status IN ('in_hand', 'submitted')` automatically surfaces in the **Today & Overdue** queue until cashed, bounced, or cancelled.
   - **Bounce:** Marks status = `bounced`; **no deposit** is created.
2. **`cash_reminder` (Collection Reminder — Visit or Call)**
   - Captures `reminder_action` (`call` | `visit`), `scheduled_date`, `expected_amount` (**optional open field** — customer may or may not mention an amount), `assigned_to`, and `notes`.
   - When marked `collected`, records `collection_method` (`cash`, `bkash`, `nagad`, `rocket`, `upay`, `bank_transfer`, `rtgs`, `npsb`, etc.) and passes it into `rpc_deposit` `meta`.
   - Statuses: `scheduled` → `rescheduled` | `not_fulfilled` → `collected` | `cancelled`.
   - **Partial or Unfulfilled Outcomes:**
     - If customer pays full or partial cash (`collected_amount > 0`): deposits `collected_amount`, marks `collected` (and optionally creates a follow-up reminder for any remaining balance).
     - If customer cannot pay (`not_fulfilled`): logs the attempt note without creating a deposit, with an option to reschedule to a new `scheduled_date`.

### Party Scope (Customer Profile or External)
- **Customer Profile (`profile_id IS NOT NULL`):** Linked to `public.profiles`. Multiple events (cheques and/or cash reminders) can exist for the same customer on the same date. When realized, deposits into that customer's `'main'` `money_kernel` cashbook location by default (`p_location_code = 'main'`) so it can be used for bill payments.
- **External Party (`profile_id IS NULL`):** No customer profile is required from the user. Stores `external_name`, `external_phone`, and `notes`/details. When realized, the system lazily resolves/provisions a per-tenant system **"External Collections"** `public.profiles` row and calls `rpc_deposit` into its `'main'` location, storing `external_name`, `external_phone`, `notes`, and `collection_log_id` in `pays.meta`.

---

## 3. Database Schema (Supabase / Postgres)

### Table: `money_kernel.collection_logs`

```sql
CREATE TABLE IF NOT EXISTS money_kernel.collection_logs (
  id                bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  tenant_id         bigint NOT NULL REFERENCES public.tenants (id),

  -- Entry classification
  entry_kind        text NOT NULL CHECK (entry_kind IN ('cheque', 'cash_reminder')),
  status            text NOT NULL,

  -- Party: either a customer profile or external contact
  profile_id        bigint REFERENCES public.profiles (id),
  external_name     text,
  external_phone    text,

  -- Amounts & currency
  currency_code     text NOT NULL DEFAULT 'BDT' REFERENCES public.global_currencies (code),
  expected_amount   numeric(18, 4) CHECK (expected_amount IS NULL OR expected_amount > 0),
  collected_amount  numeric(18, 4) CHECK (collected_amount IS NULL OR collected_amount > 0),

  -- Pending instrument fields (cheque, pay_order, beftn, deposit_slip)
  instrument_type   text CHECK (instrument_type IS NULL OR instrument_type IN ('cheque', 'pay_order', 'beftn', 'deposit_slip')),
  cheque_number     text,
  bank_name         text,
  cheque_date       date,
  submitted_at      timestamptz,

  -- Collection reminder fields
  reminder_action   text CHECK (reminder_action IS NULL OR reminder_action IN ('call', 'visit')),
  scheduled_date    date,
  assigned_to       uuid,
  collection_method text, -- e.g. cash, bkash, nagad, rocket, upay, bank_transfer, rtgs, npsb

  -- Realization & Money Kernel linkage
  collected_at      timestamptz,
  collected_by      uuid,
  deposit_pays_id   bigint REFERENCES money_kernel.pays (id),
  payment_pays_id   bigint REFERENCES money_kernel.pays (id),
  idempotency_key   text,

  -- Lineage & attempt tracking (for partial remainders and call/visit attempts)
  parent_log_id     bigint REFERENCES money_kernel.collection_logs (id),
  attempt_count     integer NOT NULL DEFAULT 0,

  notes             text,
  meta              jsonb NOT NULL DEFAULT '{}'::jsonb, -- stores attempts[] history, external details, etc.
  created_by        uuid,
  created_at        timestamptz NOT NULL DEFAULT now(),
  updated_at        timestamptz NOT NULL DEFAULT now(),

  CONSTRAINT chk_collection_party CHECK (
    profile_id IS NOT NULL OR (external_name IS NOT NULL AND btrim(external_name) <> '')
  ),
  CONSTRAINT chk_collection_status CHECK (
    (entry_kind = 'cheque' AND status IN ('in_hand', 'submitted', 'cashed', 'bounced', 'cancelled'))
    OR
    (entry_kind = 'cash_reminder' AND status IN ('scheduled', 'rescheduled', 'not_fulfilled', 'collected', 'cancelled'))
  )
);

-- Indexes for daily logs and follow-up queues
CREATE INDEX IF NOT EXISTS idx_collection_logs_tenant_scheduled
  ON money_kernel.collection_logs (tenant_id, scheduled_date)
  WHERE status IN ('scheduled', 'rescheduled');

CREATE INDEX IF NOT EXISTS idx_collection_logs_tenant_collected_at
  ON money_kernel.collection_logs (tenant_id, collected_at DESC)
  WHERE collected_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_collection_logs_tenant_profile
  ON money_kernel.collection_logs (tenant_id, profile_id)
  WHERE profile_id IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS uq_collection_logs_idempotency
  ON money_kernel.collection_logs (tenant_id, idempotency_key)
  WHERE idempotency_key IS NOT NULL;

-- Block duplicate active cheques/instruments per tenant
CREATE UNIQUE INDEX IF NOT EXISTS uq_collection_logs_active_cheque
  ON money_kernel.collection_logs (tenant_id, lower(btrim(bank_name)), lower(btrim(cheque_number)))
  WHERE entry_kind = 'cheque'
    AND status IN ('in_hand', 'submitted')
    AND cheque_number IS NOT NULL
    AND bank_name IS NOT NULL;
```

### Security & RLS
- Enable RLS on `money_kernel.collection_logs` scoped by `tenant_id` (consistent with `money_kernel` tables).
- All writes go through `SECURITY DEFINER` RPCs enforcing `public.assert_kernel_money_access(p_tenant_id, ...)` and `public.money_kernel_assert_profile_in_tenant(...)` when `profile_id` is set.

---

## 4. RPCs & Money Kernel Integration

| RPC | Purpose |
| :--- | :--- |
| `public.rpc_create_collection_log(p_payload jsonb)` | Creates an uncashed `cheque` (`in_hand`) or `cash_reminder` (`scheduled`) entry for a `profile_id` or external contact. Supports creating multiple entries for the same customer/date. |
| `public.rpc_update_collection_log(p_id bigint, p_action text, p_payload jsonb)` | Handles state transitions: `submit_cheque`, `bounce_cheque` (no deposit), `reschedule`, `mark_not_fulfilled` (no deposit + appends attempt to `meta.attempts` & increments `attempt_count`), `revert_realization` (reopens a `cashed`/`collected` log if its `deposit_pays_id` was voided in `money_kernel.pays`), `cancel`. |
| `public.rpc_realize_collection_log(...)` | Atomically marks entry `cashed` or `collected`, stamps `collected_at` (actual encashment/collection timestamp, supporting backdated dates while `pays.payment_date` uses the immutable ledger posting date), resolves `profile_id` or the tenant's system **"External Collections"** profile, calls `public.rpc_deposit(..., p_location_code => 'main')` (or `public.rpc_collect_and_pay_bills(...)` if bill allocations are passed), optionally creates a child `cash_reminder` (`parent_log_id`) for partial-payment remainders, and stores `deposit_pays_id` (and `payment_pays_id`). |
| `public.rpc_daily_collection_log(p_tenant_id, p_from_date, p_to_date)` | Returns realized collections & cashed cheques (`collected_at` within Today / Yesterday / custom date range) with party details and `deposit_pays_id` links. (`rpc_withdraw` is out of scope.) |

---

## 5. Frontend Architecture (Quasar + TanStack Query)

### Location & Navigation
- **Module:** `web/src/modules/finance/submodules/bills_pays/`
- **Dedicated Separate Page:** `CollectionLogsPage.vue` (standalone Finance route, e.g. `/finance/collections`, in the Finance navigation alongside `PaymentsPage.vue` and `CollectPayPage.vue`). Not embedded inside `CashbookPartyPage.vue`.

### Page Structure, Built-in Manual & UX
Conform to `docs/PAGE_LAYOUT_AND_LOADERS.md` and `docs/TANSTACK_QUERY_GUIDE.md`:
- **Header (`TfPageHeader`):** Title *"Collection Log"*, secondary **"Guide / Help"** button (opens the built-in manual), and primary action **"+ Log Cheque / Reminder"**.
- **Built-in Manual & Field Guidance (`CollectionGuideDialog.vue` + inline hints):**
  - Accessible via the header **"Guide / Help"** button (or first-time expandable banner) so staff unfamiliar with banking/MFS terms have a clear reference right on the page:
    - **Pending Instruments explained:** Plain-language guide for `Cheque` (post-dated/clearing cheque), `Pay Order` (bank-guaranteed order), `BEFTN` (1–2 day inter-bank transfer), and `Deposit Slip` (cash/cheque deposited at bank counter awaiting verification), plus their statuses (`In Hand` → `Submitted` → `Cashed` / `Bounced`).
    - **Collection Reminders explained:** When to log a `Call` vs `Visit` reminder, how to record partial payments, and how to mark `Not Fulfilled`.
    - **Collection Methods explained:** Quick descriptions for `Cash`, `bKash`, `Nagad`, `Rocket`, `Upay`, `Bank Transfer`, `RTGS` (high-value same-day), and `NPSB` (instant inter-bank).
  - **Inline Form Hints:** Short helper captions/tooltips next to `instrument_type` and `collection_method` dropdowns in the create/realize dialogs.
- **Quick-Filter Tabs:**
  1. **Today & Overdue:** Surfaces all `cash_reminder` items with `scheduled_date <= today` (`scheduled`, `rescheduled`) **plus** all uncashed `cheque` items with `cheque_date <= today` (`in_hand`, `submitted`). Quick actions: **Collect & Deposit**, **Reschedule**, **Not Fulfilled**, **Submit/Cash Cheque**.
  2. **Uncashed Cheques:** Shows all `in_hand`, `submitted`, and `bounced` cheques with cheque #, bank, cheque date, and **Submit to Bank** / **Mark Cashed & Deposit** / **Mark Bounced** actions.
  3. **Collected / Cashed Log:** Preset chips for **Today**, **Yesterday**, **Last 7 Days**, and **Custom Range**, showing total cash collected/cashed and itemized rows (customer or external) with links to `PayDetailPage`.
- **Skeleton Loaders:** Use `q-skeleton` matching list/table row geometry while TanStack Query fetches.
- **TanStack Query Keys & Invalidations:**
  - Queries: `['collection-logs', tenantId, tab, filters]`, `['daily-collection-log', tenantId, fromDate, toDate]`.
  - On `rpc_realize_collection_log` success: invalidate `collection-logs`, `daily-collection-log`, `cashbook`, and `bills` query keys so customer balances and open bills update immediately.

---

## 6. Finalized Design Decisions

1. **Due & Overdue Surfacing:** Both `cash_reminder` (`scheduled_date <= today`) and uncashed `cheque` (`cheque_date <= today`) surface in **Today & Overdue** until resolved.
2. **Multiple Events per Customer/Date:** Allowed with no per-date uniqueness restriction; staff can log both cheques and cash reminders for the same customer on the same date.
3. **Open Amount & Fulfillment Outcomes:** `expected_amount` is optional on `cash_reminder`. Staff can record actual/partial amounts collected (deposited) or mark `not_fulfilled` (no deposit, with note and optional reschedule).
4. **Scope:** General `money_kernel` cash withdrawals (`rpc_withdraw`) are out of scope. The log focuses on **uncashed cheques**, **cash collection reminders**, and **cashed/collected deposits** (Today, Yesterday, Date Range).
5. **External Parties & Bounced Cheques:** External collections do **not** require a customer profile (stored with `external_name`, `external_phone`, `notes`, and deposited via an external holding profile). Bounced cheques simply mark status = `bounced` with no deposit.
6. **Bangladesh Payment Methods:** Pending clearing instruments (`instrument_type`: `cheque`, `pay_order`, `beftn`, `deposit_slip`) share the `cheque` clearing workflow; `cash_reminder` realizations capture `collection_method` (`cash`, `bkash`, `nagad`, `rocket`, `upay`, `bank_transfer`, `rtgs`, `npsb`, etc.) and pass it to `rpc_deposit` `meta`.
7. **Separate Page & Built-in Manual:** Collection Log is a standalone Finance page (`CollectionLogsPage.vue`) with an on-page **Guide / Help** manual and inline dropdown hints explaining every instrument type, status, and collection method for staff.
8. **Ledger & Data Integrity Guardrails:**
   - **External Profile:** Lazily provisioned per-tenant system `"External Collections"` `public.profiles` row so external realizations create valid `money_kernel.pays` deposits.
   - **Dates:** `collection_logs.collected_at` stores the actual collection/encashment date (supports backdating), while `money_kernel.pays.payment_date` preserves the immutable ledger posting date (`today`).
   - **Default Location:** Deposits target `'main'` cashbook location by default.
   - **Duplicate Block:** Partial unique index blocks duplicate active `(bank_name, cheque_number)` while `in_hand` or `submitted`.
   - **Attempt History & Void Recovery:** `parent_log_id` links partial-payment remainders, `meta.attempts[]` + `attempt_count` preserve call/visit history, and `revert_realization` reopens a log if its `deposit_pays_id` is voided.
