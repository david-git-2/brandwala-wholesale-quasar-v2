# Auth, Login & Membership Bug List

Verified against the current codebase (`supabase/schemas/public.sql`, `supabase/schemas/proxy_purchase/02_tables.sql`, `supabase/schemas/proxy_purchase/03_rpcs.sql`, and `web/src/modules/`).

---

## Critical Security Bugs

### 1. Identity Spoofing & Account Enumeration via `p_email` on `SECURITY DEFINER` RPCs
- **Status:** Confirmed
- **Where:**
  - `check_login_membership` (`supabase/schemas/public.sql:7960-8018`, granted to `anon`, `authenticated`, `service_role` at `L66698-66700`)
  - `get_app_login_bundle` (`supabase/schemas/public.sql:16506-16643`, granted to `anon`, `authenticated`, `service_role` at `L67381-67383`)
  - `get_app_bootstrap_context` (`supabase/schemas/public.sql:16312-16438`, granted to `anon`, `authenticated`, `service_role` at `L67368-67370`)
  - `check_shop_login_access` (`supabase/schemas/public.sql:8024-8088`, granted to `anon`, `authenticated`, `service_role` at `L66704-66706`)
  - `get_shop_bootstrap_context` (`supabase/schemas/public.sql:21712-21826`, granted to `anon`, `authenticated`, `service_role` at `L67675-67677`)
  - `check_proxy_login_access` (`supabase/schemas/proxy_purchase/03_rpcs.sql:1536-1607`, no `REVOKE` from `PUBLIC`/`anon`)
  - `get_proxy_bootstrap_context` (`supabase/schemas/proxy_purchase/03_rpcs.sql:1611-1701`, no `REVOKE` from `PUBLIC`/`anon`)
- **Bug:** All seven RPCs are `SECURITY DEFINER` and accept a caller-supplied `p_email` that takes precedence over `current_user_email()` / `auth.jwt() ->> 'email'`. Any `anon` or authenticated caller can pass a victim's email to enumerate their tenants, roles, customer/proxy groups, membership IDs, and full bootstrap/grant payloads.
- **Fix:** Revoke `EXECUTE` from `PUBLIC` and `anon` on all login/bootstrap RPCs (users already hold an OAuth session before these run). Remove `p_email` as a trusted input and derive the caller strictly from `public.current_user_email()` (or assert `lower(trim(p_email)) = public.current_user_email()` and raise an exception on mismatch).

### 2. Account Takeover via Prefix Matching in `membership_email_matches_current_user`
- **Status:** Confirmed
- **Where:** `supabase/schemas/public.sql:36020-36038` (used by `get_investor_bootstrap_context`, `get_effective_grants`, `is_network_owner`, and RLS policies)
- **Bug:** The fallback branch evaluates `lower(trim(u.email)) like lower(trim(p_membership_email)) || '%'`:
  - **Prefix collision:** A membership for `ceo@acme.co` matches an attacker signing in as `ceo@acme.com` or `ceo@acme.co.evil.com`.
  - **Unescaped `LIKE` wildcards:** `_` and `%` in `p_membership_email` act as wildcards (`a_b@x.com` matches `axb@x.com`).
  - **Empty-string edge case:** If `p_membership_email` is empty/whitespace (guarded here by `trim(p_membership_email) = ''`, though any bypass or future refactor would match `u.email LIKE '%'`).
- **Fix:** Remove the `LIKE` branch completely and match strictly on `lower(trim(p_membership_email)) = public.current_user_email()`.

### 3. Broken `allow`/`deny` Grant Precedence in `shop`
- **Status:** Confirmed
- **Where:** `get_shop_effective_grants` (`supabase/schemas/public.sql:22536-22543`)
- **Bug:** The `with_overrides` CTE unions `role_allowed` with `customer_group_member_grants` (`allow`), **but** the next CTE `effective` reads `FROM role_allowed wo` instead of `FROM with_overrides wo`:
  ```sql
  effective AS (
    SELECT wo.module_key, wo.action FROM role_allowed wo
    EXCEPT
    SELECT g.module_key, g.action FROM public.customer_group_member_grants g ...
  )
  ```
  As a result, explicit `allow` overrides in `customer_group_member_grants` are completely ignored.
- **Fix:** Change `FROM role_allowed wo` to `FROM with_overrides wo` to match `get_effective_grants` (`app` scope).

---

## Authorization & Logic Bugs

### 4. Inactive Tenants Still Accessible in `app` and `investor`
- **Status:** Confirmed
- **Where:**
  - `list_tenants_by_membership` (`supabase/schemas/public.sql:35166-35210`)
  - `get_investor_bootstrap_context` (`supabase/schemas/public.sql:19490-19541`)
- **Bug:**
  - `list_tenants_by_membership` does not filter `t.is_active = true` (nor `child.is_active = true`), allowing staff/owners to log into and bootstrap deactivated tenants.
  - `get_investor_bootstrap_context` does not check `v_tenant.is_active = true`. While `resolve_tenant_for_entry` blocks initial login, `silentRebootstrap()` (`web/src/modules/workspace/submodules/auth/stores/authStore.ts:315`) calls `get_investor_bootstrap_context` directly—so deactivating a tenant mid-session does not kick out active investors.
- **Fix:** Enforce `t.is_active = true` inside `list_tenants_by_membership` (or in `get_app_login_bundle` / `get_app_bootstrap_context`) and inside `get_investor_bootstrap_context`.

### 5. `investor` Portal Grants Access Even When `investor_portal` Module Is Disabled
- **Status:** Confirmed
- **Where:** `get_investor_bootstrap_context` (`supabase/schemas/public.sql:19526-19539`) and `useOAuthLogin.ts` (`web/src/modules/workspace/submodules/auth/composables/useOAuthLogin.ts:676-677`) / `authStore.ts:345-346`
- **Bug:** The RPC authenticates the investor even when `investor_portal` is inactive in `tenant_modules` (returning `module_keys: []`), and the frontend defaults `effectiveGrants` to `[{ module_key: 'investor_portal', action: 'view' }]`. Disabling the module does not lock out investors.
- **Fix:** Gate authentication in `get_investor_bootstrap_context` on an active `tenant_modules` row for `'investor_portal'` (matching `proxy`), and return `effective_grants` from the backend rather than synthesizing them on the client.

### 6. Child-Tenant-Only Users Are Locked Out of `app` Scope
- **Status:** Confirmed
- **Where:** `get_app_login_bundle` (`supabase/schemas/public.sql:16565-16598`)
- **Bug:**
  - Without `p_requested_tenant_slug`, the RPC only selects tenants where `t.parent_id IS NULL` (`L16568`), returning `error_code: 'no_tenant_access'` for any user whose only membership is on a child tenant.
  - Even *with* `p_requested_tenant_slug`, when `v_membership_parent_id IS NOT NULL`, workspace resolution checks whether `v_membership_parent_id` exists in `list_tenants_by_membership` (`L16593-16597`) and fails with `error_code: 'no_workspace'` if the user has no membership on the parent tenant.
- **Fix:** Decide whether child-only staff should be able to log directly into their child tenant. If yes, fall back to the first accessible child tenant when no root tenant exists, and use `v_membership_tenant_id` as `v_workspace_tenant_id` when the user does not have access to the parent.

### 7. Cross-Tenant Role Mismatch in `get_app_login_bundle`
- **Status:** Confirmed
- **Where:** `get_app_login_bundle` (`supabase/schemas/public.sql:16524-16615`) and `useOAuthLogin.ts:304-307`
- **Bug:** Step 1 calls `check_login_membership(v_email, 'app')`, which picks the highest-priority role globally across *all* tenants (`owner > manager > staff > viewer`). Step 3 then resolves a specific tenant (`p_requested_tenant_slug` or first root tenant), which may not be the tenant from Step 1. If a user is `viewer` in Tenant A and `staff` in Tenant B, `login.matched_role` (`viewer`) can contradict `bootstrap.member_role` (`staff`)—and `v_membership_id` is nulled out when `v_login.member_tenant_id <> v_workspace_tenant_id`.
- **Fix:** Resolve the target tenant *first* (from `p_requested_tenant_slug` or default tenant), then select the user's membership and role specifically for that tenant.

### 8. Superadmin `is_superadmin()` Branch in `get_effective_grants` Is Unreachable via `app` Login
- **Status:** Confirmed
- **Where:** `check_login_membership` (`supabase/schemas/public.sql:7971-7977`) and `list_tenants_by_membership` (`L35181-35205`) vs. `get_effective_grants` (`L19229-19240`)
- **Bug:** `get_effective_grants` explicitly handles `is_superadmin()` (including `platform`-scoped modules), implying superadmins can enter tenant workspaces. However, `check_login_membership(..., 'app')` excludes `'superadmin'` and `list_tenants_by_membership` only joins `memberships.tenant_id = tenants.id` (superadmins have `tenant_id IS NULL`).
- **Fix:** Either support superadmin tenant-impersonation/entry explicitly in `list_tenants_by_membership` and `get_app_login_bundle`, or remove dead `is_superadmin()` handling from `app` grants if superadmins must always hold an explicit tenant membership.

### 9. `proxy` Strips `admin` Role at Bootstrap
- **Status:** Confirmed
- **Where:** `get_proxy_bootstrap_context` (`supabase/schemas/proxy_purchase/03_rpcs.sql:1685-1688`)
- **Bug:** `pp_people_group_member` supports `role IN ('admin', 'staff')` (`02_tables.sql:62`) and `check_proxy_login_access` prioritizes `admin -> staff` (`03_rpcs.sql:1604`), yet `get_proxy_bootstrap_context` hardcodes `is_admin = false` and `effective_grants = [{'module_key': 'proxy_purchase', 'action': 'view'}]`.
- **Fix:** Set `is_admin = (m.role = 'admin')` and derive grants from `m.role` (or remove the unused `role` distinction if all proxy members are view-only).

---

## Freshness & Session Revocation Gaps

### 10. `platform` (Superadmin) Sessions Never Expire on Revocation
- **Status:** Confirmed
- **Where:** `authStore.ts:423-442`
- **Gap:** `checkFreshness()` returns immediately when `tenantId.value` is falsy (`L424`), and `platform` sets `tenant: null` (`useOAuthLogin.ts:352`). Revoking a superadmin's `memberships.is_active` leaves their frontend session alive indefinitely until manual logout or hard refresh.
- **Fix:** Add a global/platform permission version (or lightweight `is_superadmin()` check) to `checkFreshness()` when `scope === 'platform'`.

### 11. Parent-to-Child Permission Version Drift (`shop` and `app`)
- **Status:** Confirmed
- **Where:** `get_tenant_permission_version` (`supabase/schemas/public.sql:24718-24731`), `bump_tenant_permission_version` (`L7139-7150`), and `authStore.ts:432-438`
- **Gap:** `bump_tenant_permission_version` only increments the row for `p_tenant_id` without cascading to child tenants, and `get_tenant_permission_version` only reads `p_tenant_id`:
  - In `shop`, `customer_groups` and `customer_group_members` live on `resolve_books_tenant_id(p_tenant_id)` (the parent tenant), while the user's session polls the *child* tenant's permission version. Revoking a customer group member on the parent will not trigger `silentRebootstrap()` on child-tenant shop sessions.
  - In `app`, revoking a parent `owner` membership has the same issue if the owner is operating inside a child tenant via `is_network_owner`.
- **Fix:** Have `get_tenant_permission_version(p_tenant_id)` return a composite version (e.g., `parent_version + child_version` or `greatest(...)`), or cascade `bump_tenant_permission_version` from parent to all active child tenants.

### 12. Stale State on Multi-Group Picker Screens
- **Status:** Confirmed
- **Where:** `useOAuthLogin.ts:528-564` (`shop`), `useOAuthLogin.ts:716-750` (`proxy`), `ShopCustomerGroupSelectPage.vue:142-155`, `ProxySelectGroupPage.vue:108-121`, and `authStore.ts:425-426`
- **Gap:** When `matches.length > 1`, a pending snapshot is saved with `customerGroup: null`. Because `checkFreshness()` skips when `!customerGroupId.value`, no freshness check runs while sitting on the group picker. Furthermore, both `ShopCustomerGroupSelectPage.vue` and `ProxySelectGroupPage.vue` only show an error notification on bootstrap failure (`!snapshot` or exception) without clearing the pending `authStore` snapshot or redirecting back to login.
- **Fix:** Clear the pending `authStore` snapshot and redirect to login (or re-fetch available groups) when bootstrap fails on the group-selection pages.

---

## Consistency & Hardening Gaps

| Area | Gap (Verified) | Recommended Fix |
| --- | --- | --- |
| **`shop` check vs. bootstrap** | `check_shop_login_access` (`public.sql:8024-8088`) does not join `tenants` or check `t.is_active = true` (only `get_shop_bootstrap_context` does). Calling it with `p_tenant_id = NULL` leaks inactive-tenant memberships. | Join `tenants t` and enforce `t.is_active = true` in `check_shop_login_access`. |
| **Email verification** | `current_user_email()` (`public.sql:4934-4985`) and `useOAuthLogin.ts:814-822` check non-empty `email`, not `email_confirmed_at` / JWT `email_verified`. Safe while Google OAuth is the sole provider, but risky if email/password or other IdPs are added. | Enforce `(auth.jwt() -> 'user_metadata' ->> 'email_verified')::boolean IS TRUE` or `auth.users.email_confirmed_at IS NOT NULL` in `current_user_email()`. |
| **Client-fabricated grants** | `platform` (`isAdmin: true` at `useOAuthLogin.ts:357`) and `investor` (`[{ module_key: 'investor_portal', action: 'view' }]` at `useOAuthLogin.ts:677`) synthesize grants on the frontend instead of returning them from bootstrap RPCs. | Return canonical `is_admin` and `effective_grants` from every scope's bootstrap RPC (including a lightweight `get_platform_bootstrap_context`). |
| **Multi-group UX parity** | `shop` remembers `lastGroupId` (`useOAuthLogin.ts:521-526`) to skip the group picker; `proxy` (`useOAuthLogin.ts:714`) forces `ProxySelectGroupPage` on every login when `matches.length > 1`. | Persist `lastProxyGroupId` per tenant (with fallback to picker if revoked) unless forced selection is an intentional compliance requirement. |
| **`pp_people_group` suspension** | `customer_groups` has both `is_active` and `deleted_at`; `pp_people_group` (`02_tables.sql:3-16`) only has `deleted_at`, preventing temporary suspension without soft-deleting. | Add `is_active boolean not null default true` to `pp_people_group` and filter on it in both `proxy` RPCs. |
