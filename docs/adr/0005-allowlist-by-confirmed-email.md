# 5. Allowlist by confirmed email; password logins stand in for Google in tests

Date: 2026-12-07. Status: accepted.

## Context

Hosts log in with Google to write question sets, and only allowlisted accounts may. Admins manage the allowlist from the site (`admin.html`) and, from M3b, edit the built-in deck. Emails are personal data and must not be committed to the repo. Google login cannot run in local tests without a real Google client.

## Decision

- The allowlist is a table of lower-case emails with an admin flag. A caller matches only through `auth.users`: a confirmed, non-anonymous account whose email is on the list. Everything is checked in `security definer` RPCs; the tables are closed to clients.
- The first admin is added by the owner in the Supabase dashboard. After that, admins add and remove emails on `admin.html`. An admin cannot remove or demote themself, so the last admin cannot lock everyone out by accident.
- Production enables only the Google provider. The local stack keeps email/password sign-up with auto-confirm, and the Playwright tests create such accounts to stand in for Google logins. They put the session in the page's storage before it loads, so the pages carry no test-only login code.
- Host-side pages (`host.html`, `sets.html`, `admin.html`) share one session key, `sb-host`, so one login covers all three. `host.html` still works anonymously with the built-in deck.

## Consequences

- If email/password sign-up were left on in production, anyone could register an allowlisted address without proving they own it. Turning that provider off is part of the production setup, and `supabase/config.jsonc` (which keeps it on, auto-confirmed, for tests) must never be pushed to production with `supabase config push` as-is.
- The Google button itself is not exercised by the tests.
- A host who logs in on `host.html` gets a new room, because the room belongs to the account that opened it.
