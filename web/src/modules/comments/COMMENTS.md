# Contextual Comments

Plain-text notes on a record (`entity_type` + `entity_id`). One timeline per record. Not threads, not chat, not Commons Goal comments.

Commons: `.commons/modules/mod-59-contextual-comments.json` (module 59, milestone 16).

**Not this module:** Task list (58), notification dispatch, Koba/Thrift.

## Who and where

- **Users:** App-scoped members of the books tenant. List uses `has_active_app_tenant_membership`; add/delete use `can_write_app_tenant_tasks` (viewers read-only). Shop-scoped members cannot (B7 T32).
- **UI:** `CommentPanel.vue` on `TaskDetailDrawer` (`task`), `StaffOrderRecordCommentsDialog` on staff shop order detail (`shop_order`), `CostingFileCommentsSection` on staff costing file detail (`costing_file`). Not on shop surface, bills, or people yet.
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

List is an unbounded `jsonb_agg`.

## Grants

`comments` table/sequence and comment RPCs are not granted to `anon` (B7 T26c–T26f). `authenticated` has `EXECUTE` on RPCs only (T26g); no direct table access (T30/T30b).

## Tests already in repo

- Vitest: `web/src/modules/comments/__tests__/useCommentMutations.spec.ts`, `components/__tests__/CommentPanel.ui.spec.ts`.
- pgTAP: `supabase/tests/b7_tasks_comments_notifications_bug_hunt.sql` T21–T33d (plus T26 privilege checks).

Verify: `pnpm --filter web exec vitest run src/modules/comments` and `node scripts/test-backend.mjs --file supabase/tests/b7_tasks_comments_notifications_bug_hunt.sql`.
