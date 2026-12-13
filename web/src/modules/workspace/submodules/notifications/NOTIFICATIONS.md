# Notifications & Dispatch Alerts

In-app inbox plus an edge dispatcher that can push (FCM). Catalog **vendor_catalog** orders already enqueue in-app rows. **Email is not sent.** The bell is **off** in the app (`NOTIFICATIONS_ENABLED = false`).

Commons: `.commons/modules/mod-60-notifications-dispatch-alerts.json` (module 60, milestone 16).

**Not this module:** Task assign ping (58), shop dropship/stock alerts, Telegram (commented as later).

## Who and where

- **Users:** App staff (`/app/notifications`, `/app/settings/notifications`) and shop members (`/shop/:tenantSlug/:shopType/notifications`) when the flag is on. Routes redirect away while the flag is false.
- **Code:** `web/src/modules/workspace/submodules/notifications/`. RPCs: `list_my_notifications_paginated`, `get_my_notification_unread_count`, `mark_notification_read`, preferences. Writes: `enqueue_notification` (**service_role only** after B7 fix).
- **Dispatch:** Trigger `trg_notification_recipients_dispatch` → `notification_dispatch_settings` → edge `dispatch-notification` (`supabase/config.toml`). That function sends **FCM push only**. `channel_email` on preferences is unused. Telegram is not implemented.

```mermaid
flowchart LR
  Catalog[notify_catalog_shop_order] --> Enqueue[enqueue_notification]
  Enqueue --> Recipients[notification_recipients]
  Recipients --> Dispatch[dispatch-notification]
  Dispatch --> FCM[FCM push]
  Dispatch -.-> Email[email not built]
```

## Catalog orders (in-app only)

`notify_catalog_shop_order` runs only when `shop_type_snapshot = vendor_catalog`. It no-ops for dropship/stock.

| Event | Staff | Buyer | Typical caller |
| --- | --- | --- | --- |
| `catalog.order.created` | yes | no | `submit_shop_order_from_cart` |
| `catalog.offer.final` | no | yes | `staff_finalize_catalog_prices` |
| `catalog.order.packed` | no | yes | `staff_set_catalog_ordered_qty` |

Staff link: `/app/shop/orders/:id`. Buyer link in the payload is `/shop/orders/:id` (shop slug/type missing — UI resolver may prefix tenant).

## Rules that must stay true

1. `enqueue_notification` is not callable by anon or a random signed-in user (B7 T47/T48; execute = service_role).
2. Dispatch settings RPC is service_role only (T49).
3. Catalog notify must not fire for non-`vendor_catalog` orders.
4. Event opt-out in `user_notification_preferences.event_preferences` is applied on enqueue (T46).

## Open gaps

No email path. Inbox UI is gated off, so catalog staff may never see `catalog.order.created` unless email is added. Dispatcher requires `FIREBASE_SERVICE_ACCOUNT` and skips when push is off. Do not add dropship/stock email in this module’s current Commons work.

## Tests already in repo

- Vitest: `notificationStoreAndLink.spec.ts`, `pages/__tests__/NotificationPages.ui.spec.ts`, `dispatch-notification/index.test.ts`.
- pgTAP: `supabase/tests/b7_tasks_comments_notifications_bug_hunt.sql` (T34–T49).

Verify: `pnpm --filter web exec vitest run src/modules/workspace/submodules/notifications` and `node scripts/test-backend.mjs --file supabase/tests/b7_tasks_comments_notifications_bug_hunt.sql`.
