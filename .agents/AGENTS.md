# Workspace Agent Rules

- **Discipline:** `.cursor/rules/core.mdc` — code first; do not open `docs/` unless the user names a doc.
- **UI:** `.cursor/rules/quasar-ui.mdc` + `docs/guides/OpsListPage.skeleton.vue`.
- **Conventions:** `.cursor/rules/.development-flow.mdc` when editing `web/` / `supabase/` / `docs/`.
- **Local Supabase:** `.cursor/rules/supabase-local-backend.mdc` — default `backend:local`. **NEVER reset the local database** (do not run `pnpm run backend:reset` or `supabase db reset`).
- **Skills:** read `.agents/skills/<name>/SKILL.md` only when invoked or clearly needed.
- **Search:** prefer `git grep` (or `grep --exclude-dir={.temp,dist,node_modules,.dumps}`) when `rg` is unavailable; never run bare `grep -r` over `supabase/` or `web/`.
- **Commons:** when running `pnpm commons done <id>`, omit `--note` (`resolution_note`) and `--ref` (`external_ref`) unless explicitly asked.
