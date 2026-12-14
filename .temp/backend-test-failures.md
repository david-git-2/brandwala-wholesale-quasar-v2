# Backend test failures

`pnpm backend:test` — 2026-12-14
10 files failed | 80 passed (90)
7 TAP cases failed | 722 passed (729)
Duration 18138ms

## Files

1. `supabase/tests/b1_multi_tenant_rls_access_control.sql` (45/46)
   - B1.45: anon role sees 0 rows across all target tables
   - died: 42501 permission denied for table `tasks` (anon SELECT count)

2. `supabase/tests/dropship_lifecycle_bug_hunt.sql` (25/26)
   - planned 26 tests but ran 25 (suite aborted before the last case)

3. `supabase/tests/golden_dropship_mgmt_payment_received.sql` (0/5)
   - courier AR upsert failed: `access_denied: session tenant required`

4. `supabase/tests/pp_03_ap_billing.sql` (0/6)
   - expected auto-created draft AP bill for ZARA-101

5. `supabase/tests/pp_04_ar_billing_and_cn.sql` (0/6)
   - `access_denied: session tenant required` in `create_pp_ar_bill_from_lines` → `assert_jwt_session_books_tenant`

6. `supabase/tests/pp_05_bundle_boxes.sql` (0/6)
   - `access_denied: session tenant required` in `create_pp_ar_bill_from_lines`

7. `supabase/tests/pp_06_reconciliation_and_rls.sql` (0/10)
   - expected auto-created draft AP bill for ZARA-REC-1

8. `supabase/tests/pp_10_bills_cursor_pagination.sql` (0/20)
   - `access_denied: session tenant required` in `rpc_create_bill_bundle`

9. `supabase/tests/shop_b2_order_checkout_dropship_bug_hunt.sql` (5/18)
   - 2. add_to_shop_cart must reject p_quantity <= 0 (no exception)
   - 3. add_to_shop_cart must not bypass minimum sell price when currency_id is NULL (no exception)
   - 6. submit_dropship_order_from_cart must reject checkout when stock was depleted after add-to-cart (no exception)
   - then: ship failed `access_denied: session tenant required`

10. `supabase/tests/shop_cart_checkout_invariants.sql` (14/17)
    - TC-IDM-04a: submit_dropship_order_from_cart locks shop_carts row with FOR UPDATE
    - TC-IDM-04b: submit_shop_order_from_cart locks shop_carts row with FOR UPDATE
    - TC-PRC-07: submit_shop_order_from_cart rejects price floor violation across differing currency IDs (no exception)

## Clusters

- Session tenant (`access_denied: session tenant required`): golden_dropship_mgmt_payment_received, pp_04, pp_05, pp_10, shop_b2 (ship step)
- Missing auto draft AP bill: pp_03 (ZARA-101), pp_06 (ZARA-REC-1)
- Shop cart guards not raising: shop_b2 cases 2/3/6, shop_cart TC-PRC-07
- Cart row lock assertions: shop_cart TC-IDM-04a, TC-IDM-04b
- Anon RLS: b1 B1.45 on `tasks`
- Early abort (count only): dropship_lifecycle_bug_hunt (25/26)
