# ทายอนิเมะ (anime guess)

Static site on GitHub Pages with a Supabase backend: solo quiz (`index.html`), show mode host controller (`host.html`), big screen (`screen.html`), player phone screen (`play.html`), question-set editor (`sets.html`) and admin page (`admin.html`). Terms: `CONTEXT.md`. Decisions: `docs/adr/`.

- `questions.js` builds decks (`build`, `serQs`, `hintFor`). Call `loadDeck()` first: it fetches the built-in deck from the `solo_deck()` RPC and caches it in localStorage as a fallback. Uses the local Supabase on localhost and in Node, production elsewhere (project `anime-guess`, ref `noiaxubuvqtzmpsroyfp`, Study_plan org, free plan; the publishable key is public).
- Built-in questions live in tables seeded by `supabase/migrations/` (they mirror the old data shape). Admins edit them on `admin.html`, and edits are logged in `deck_changes`. Migrations change the schema or add rows, never rewrite seed rows (that would overwrite admins' edits in production). Table checks enforce three distinct distractors different from the answer.
- Show mode runs on Supabase (`supabase/migrations/*_show_rooms.sql`). Host and phones sign in anonymously (separate session keys `sb-host`/`sb-play`). All changes go through `security definer` RPCs (only the `authenticated` role may call them); tables are closed to clients. A trigger sends an empty `changed` broadcast on `room:CODE` and pages refetch `room_state()`, which never gives phones the options or answer before the reveal. Host RPCs take the current `q_no` so stale or double clicks do nothing. `show.js` has the shared client (`showClient`, `watchRoom`); presence shows who is online.
- Phones are buzzer-only: the host reads the choices aloud and marks right or wrong.
- `media.js` holds the big screen's picture/music logic: `ytOf` parses YouTube links, `mediaPlan` decides load/play/pause/restart from two room states (unit-tested in node), and two players (YouTube IFrame API, `<audio>`) share one interface. E2E tests route `https://media.test/**` and the YouTube API script to fakes, so they need no real media.
- Google login and the allowlist: `supabase/migrations/*_question_sets.sql`, docs/adr/0005. Host-side pages share the `sb-host` session. In tests an email/password account on the local stack stands in for Google (`account()` and `signedIn()` in `tests/game.test.mjs`).

Roadmap (one milestone at a time, tests green before the next): M1 built-in deck in DB (done), M2 show mode on Supabase with buzzer-only phones (done), M3 question-set editor with Google login, allowlist page and built-in deck editor (done), M4 teams and steal rules (done, `*_teams_steal.sql`), M5 host controls from a phone and the big screen only displays (done, `*_big_screen.sql`, docs/adr/0006), M6 picture/music round using links (done, `*_media_links.sql`, `media.js`).

Commands:
- `npx supabase start -x studio,imgproxy,vector,logflare,edge-runtime,storage-api,postgres-meta,mailpit,supavisor`: local Supabase in Docker (applies migrations)
- `npm run serve`: local server on http://localhost:5177
- `npm test`: deck checks and Playwright E2E (needs local Supabase, uses installed Chrome, needs internet for the CDN scripts)
- `npm run test:db`: pgTAP tests in `supabase/tests/`
- `npx supabase db reset`: re-apply all migrations locally (after editing `supabase/config.jsonc`, run `npx supabase stop` then start instead)

Rules:
- E2E tests only edit throwaway rows (`zz_test_*` series, `@example.test` accounts) and clean them up; the local database is not reset between runs.
- Pushing to main deploys to https://marknatdev.github.io/anime-guess/. Apply new migrations to production first: `npx supabase db push --remote` (the repo is linked; the database password is outside the repo). Production dashboard settings (set 2026-12-07): Google login through the Google Cloud project `anime-guess` (redirect `https://noiaxubuvqtzmpsroyfp.supabase.co/auth/v1/callback`), published to production with only basic scopes and no logo (home page and `privacy.html` set on its Branding page; adding a logo or scopes would need Google verification), email/password provider off (docs/adr/0005; never `supabase config push` the local `config.jsonc`), anonymous sign-ins on with a 300/hour/IP limit, site URL and `https://marknatdev.github.io/anime-guess/**` redirects, Realtime public channels on. The first admin's `allowed_emails` row is added by the owner in the SQL editor. `.github/workflows/keep-alive.yml` calls `solo_deck()` twice a week so the free project does not pause.
- Tests never touch the production database.
