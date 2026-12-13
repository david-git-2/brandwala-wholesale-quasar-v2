# Contextual Comments

Plain-text notes on a record (`entity_type` + `entity_id`). One timeline per record. Not threads, not chat, not Commons Goal comments.

Commons: `.commons/modules/mod-59-contextual-comments.json` (module 59, milestone 16).

**Not this module:** Task list (58), notification dispatch, Koba/Thrift.

## Who and where

- **Users:** App-scoped members of the books tenant. List/add/delete go through RPCs (`has_active_app_tenant_membership`). Viewers can **write** today (same helper as read). Shop-scoped members cannot (B7 T32 after `20261209273000_fix_b7_tasks_comments_notifications_bugs.sql`).
- **UI:** `CommentPanel.vue` is mounted only on `TaskDetailDrawer` (`entity-type="task"`). Tests also use `shop_order`. No panel on shop orders, costing files, bills, or people.
- **Data:** `public.comments` in `supabase/schemas/comments/`. RPCs: `list_comments`, `add_comment`, `soft_delete_comment`. Client: `commentsRepository.ts`.

```mermaid
flowchart LR
  Panel[CommentPanel] --> List[list_comments]
  Panel --> Add[add_comment]
  Author[author email] --> Del[soft_delete_comment]
```

Author is `current_user_email()`. Delete is author-only. Soft-deleted rows stay off the list. Body cannot be blank.

## Rules that must stay true

1. Other companies cannot list or add comments on this book (B7 T24–T28).
2. Direct table INSERT is denied (T30). Writes go through RPCs.
3. `list_comments` trims type/id the same way as `add_comment` (T31).
4. Shop-scoped members cannot comment on app records (T32).
5. Only the author can soft-delete their row (T27, T29).

## Open gaps

`GRANT ALL` on the table, sequence, and RPCs to **anon**. Any `entity_type` / `entity_id` is stored with **no allowlist and no row check** (B7 T22 posts `shipment` / `999`). Viewers can post. The panel is not on orders or costing files even though the module promise is “notes on orders and costing.” `SELECT` RLS is whole-tenant: any app member can dump all comments. List is an unbounded `jsonb_agg`.

## Tests already in repo

- Vitest: `web/src/modules/comments/__tests__/useCommentMutations.spec.ts`, `components/__tests__/CommentPanel.ui.spec.ts`.
- pgTAP: `supabase/tests/b7_tasks_comments_notifications_bug_hunt.sql` T21–T33.

Verify: `pnpm --filter web exec vitest run src/modules/comments` and `node scripts/test-backend.mjs --file supabase/tests/b7_tasks_comments_notifications_bug_hunt.sql`.
