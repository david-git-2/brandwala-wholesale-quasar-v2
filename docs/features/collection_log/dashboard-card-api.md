# Collection Log — Dashboard Card DB Analysis & API Proposal

## 1. Overview

The Ops Dashboard wireframe ([`layoutWireframeMock.ts`](../../../web/src/modules/workspace/submodules/dashboard/data/layoutWireframeMock.ts) & [`DashboardLayoutWireframe.vue`](../../../web/src/modules/workspace/submodules/dashboard/components/DashboardLayoutWireframe.vue)) defines a **Collection Log** bento card (`id: 'collection_log'`, `rightVisual: 'state_svg'`) with four action tiles:

| Tile Key | Label | Tone | Intent |
| :--- | :--- | :--- | :--- |
| `overdue` | Overdue | `error` | Active items past due (before yesterday) |
| `yesterday` | Yesterday | `warning` | Active items due yesterday (`v_today - 1`) |
| `today` | Today | `info` | Active items due today (`v_today`) |
| `tomorrow` | Tomorrow | `neutral` | Active items due tomorrow (`v_today + 1`) |

This document analyzes the underlying database schema in [`33_money_kernel_collection_logs.sql`](../../../supabase/schemas/money_kernel_v2/33_money_kernel_collection_logs.sql), identifies indexing and bucket-definition nuances, and proposes a dedicated RPC + frontend integration.

---

## 2. Database Analysis (`money_kernel.collection_logs`)

### 2.1 Relevant Columns & Status Model
`money_kernel.collection_logs` stores two `entry_kind` values with distinct status lifecycles and target date columns:

| `entry_kind` | Active (Actionable) Statuses | Terminal / Excluded Statuses | Target Date Column |
| :--- | :--- | :--- | :--- |
| `'cheque'` | `'in_hand'`, `'submitted'` | `'cashed'`, `'bounced'`, `'cancelled'` | `cheque_date` |
| `'cash_reminder'` | `'scheduled'`, `'rescheduled'` | `'not_fulfilled'`, `'collected'`, `'cancelled'` | `scheduled_date` |

- **Date Authority:** Tenant-local "today" is resolved via `money_kernel.fn_tenant_payment_date(p_tenant_id)` (already used by `rpc_daily_collection_log` and `rpc_list_collection_logs`).
- **Null Dates:** Both `cheque_date` and `scheduled_date` are nullable in the table schema. Rows with a `NULL` target date cannot be placed in a day bucket and should be excluded from the 4 date-based tiles.
- **Authorization:** Read access is guarded by `money_kernel.assert_kernel_money_read(p_tenant_id)`.

### 2.2 Existing Indexes & Gap
Current indexes on `money_kernel.collection_logs`:
- `idx_collection_logs_tenant_scheduled`: `(tenant_id, scheduled_date) WHERE status IN ('scheduled', 'rescheduled')` — covers `cash_reminder` rows.
- `idx_collection_logs_tenant_collected_at`: `(tenant_id, collected_at DESC) WHERE collected_at IS NOT NULL`
- `idx_collection_logs_tenant_profile`: `(tenant_id, profile_id) WHERE profile_id IS NOT NULL`

**Gap:** There is **no index** on `(tenant_id, cheque_date)` for active cheques (`status IN ('in_hand', 'submitted')`). Querying active cheques by `cheque_date <= v_today + 1` would otherwise scan all tenant rows or filter after a sequential scan.

**Recommended Index:**
```sql
CREATE INDEX IF NOT EXISTS idx_collection_logs_tenant_active_cheque_date
  ON money_kernel.collection_logs (tenant_id, cheque_date)
  WHERE entry_kind = 'cheque' AND status IN ('in_hand', 'submitted');
```
With `idx_collection_logs_tenant_scheduled` (for `cash_reminder`) and `idx_collection_logs_tenant_active_cheque_date` (for `cheque`), the dashboard query can count both kinds via two small partial-index scans.

### 2.3 Bucket Semantics (Avoiding Double-Counting)
Because **Yesterday** (`v_today - 1`) is chronologically before **Today**, defining `overdue` as `< v_today` would double-count yesterday's items in both `overdue` and `yesterday`.

To keep the four tiles **mutually exclusive**:
- **`overdue`**: `target_date < v_today - 1` (2+ days late)
- **`yesterday`**: `target_date = v_today - 1`
- **`today`**: `target_date = v_today`
- **`tomorrow`**: `target_date = v_today + 1`

*(Note: `rpc_list_collection_logs` with `p_tab = 'today_overdue'` uses `target_date <= v_today`, so drilling down into the Today & Overdue tab will naturally include `overdue`, `yesterday`, and `today`.)*

---

## 3. Proposed API

### 3.1 RPC Signature & SQL Design
Create a dedicated, lightweight read RPC: **`public.rpc_collection_log_dashboard_summary(p_tenant_id bigint)`**.

```sql
CREATE OR REPLACE FUNCTION public.rpc_collection_log_dashboard_summary(
  p_tenant_id bigint
) RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_today     date := money_kernel.fn_tenant_payment_date(p_tenant_id);
  v_yesterday date := v_today - 1;
  v_tomorrow  date := v_today + 1;
  v_overdue   integer := 0;
  v_yest_cnt  integer := 0;
  v_today_cnt integer := 0;
  v_tom_cnt   integer := 0;
BEGIN
  PERFORM money_kernel.assert_kernel_money_read(p_tenant_id);

  WITH active_items AS (
    SELECT cl.cheque_date AS target_date
    FROM money_kernel.collection_logs cl
    WHERE cl.tenant_id = p_tenant_id
      AND cl.entry_kind = 'cheque'
      AND cl.status IN ('in_hand', 'submitted')
      AND cl.cheque_date IS NOT NULL
      AND cl.cheque_date <= v_tomorrow

    UNION ALL

    SELECT cl.scheduled_date AS target_date
    FROM money_kernel.collection_logs cl
    WHERE cl.tenant_id = p_tenant_id
      AND cl.entry_kind = 'cash_reminder'
      AND cl.status IN ('scheduled', 'rescheduled')
      AND cl.scheduled_date IS NOT NULL
      AND cl.scheduled_date <= v_tomorrow
  )
  SELECT
    count(*) FILTER (WHERE target_date <  v_yesterday)::integer,
    count(*) FILTER (WHERE target_date =  v_yesterday)::integer,
    count(*) FILTER (WHERE target_date =  v_today)::integer,
    count(*) FILTER (WHERE target_date =  v_tomorrow)::integer
  INTO v_overdue, v_yest_cnt, v_today_cnt, v_tom_cnt
  FROM active_items;

  RETURN jsonb_build_object(
    'as_of_date', v_today,
    'overdue',    coalesce(v_overdue, 0),
    'yesterday',  coalesce(v_yest_cnt, 0),
    'today',      coalesce(v_today_cnt, 0),
    'tomorrow',   coalesce(v_tom_cnt, 0)
  );
END;
$$;
```

**Why `UNION ALL` + single `COUNT(*) FILTER`?**
- Each branch of the `UNION ALL` directly matches one of the two partial indexes (`idx_collection_logs_tenant_active_cheque_date` and `idx_collection_logs_tenant_scheduled`) with `target_date <= v_tomorrow`.
- No `CASE` expression in the `WHERE` clause, so the planner never falls back to a sequential scan.
- Returns a compact ~90-byte JSON payload in a single round trip.

### 3.2 Grants
Lock down execution to `authenticated` and `service_role`, matching the other RPCs in `33_money_kernel_collection_logs.sql`:
```sql
REVOKE ALL ON FUNCTION public.rpc_collection_log_dashboard_summary(bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_collection_log_dashboard_summary(bigint) TO authenticated, service_role;
```

### 3.3 Response Contract
```json
{
  "as_of_date": "2026-12-22",
  "overdue": 2,
  "yesterday": 1,
  "today": 4,
  "tomorrow": 3
}
```

---

## 4. Frontend Integration Plan

1. **Repository & Query Composable:**
   - Add `getDashboardSummary(tenantId: number)` to [`collectionLogsRepository.ts`](../../../web/src/modules/finance/submodules/bills_pays/repositories/collectionLogsRepository.ts) calling `supabase.rpc('rpc_collection_log_dashboard_summary', { p_tenant_id: tenantId })`.
   - Wrap with TanStack Query (`useCollectionLogDashboardQuery(tenantId)`) with `staleTime: 30_000` (30s) and invalidate its query key whenever `rpc_create_collection_log`, `rpc_update_collection_log`, or `rpc_realize_collection_log` succeeds.
2. **Permission Gating:**
   - `rpc_collection_log_dashboard_summary` enforces `assert_kernel_money_read(p_tenant_id)`. On the dashboard, gate the Collection Log card (or query `enabled`) on the user's finance/money-kernel read permission so non-finance staff do not trigger 403/permission errors.
3. **Tile Click Navigation:**
   - Route tile clicks via [`useAppDashboardRoutes.ts`](../../../web/src/modules/workspace/submodules/dashboard/composables/useAppDashboardRoutes.ts) (`collectionLogs()` -> `app-collections-page`).
   - Optionally pass a query filter (e.g., `?bucket=overdue|yesterday|today|tomorrow`) if `CollectionLogsPage.vue` should pre-select the corresponding tab/date range on arrival.
