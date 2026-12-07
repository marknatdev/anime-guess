# 3. Built-in questions move into the database

Date: 2026-12-06. Status: accepted.

## Context

All questions lived in `questions.js`, loaded as a script by the solo game and the host page. The owner wants every question in the database, editable online by admins.

## Decision

The built-in deck is stored in tables that mirror the old data shape: series, synopses, characters, quotes, trivia and per-series questions. One RPC, `solo_deck()`, returns the whole deck as JSON in the shape the existing deck builder (`build`, `serQs`, `hintFor`) already expects. The builder code stays in `questions.js`, and the data is gone from it.

Hosts' own question sets go in a separate table that only the owner can read. Keeping them apart means a public read policy on built-ins can never expose a host's answers. A built-in question copied into a set gets its options frozen at copy time.

The solo game caches the last deck it loaded (the snapshot) in `localStorage` and uses it when the database cannot be reached. A first-time visitor with no snapshot sees an error message.

## Consequences

- The solo game needs the database on first visit.
- Data checks move from a Node test to database constraints (three distinct distractors, answer not among them).
- The seed is generated once from the old `questions.js` exports, and its parity with the old file was checked by per-category counts.
- Since M3b, admins edit built-in content on `admin.html` (`admin_deck`, `deck_save`, `deck_delete`), and every change is logged in `deck_changes` with who made it and the old row. From then on, migrations change the schema or add rows. They never rewrite seed rows, which would overwrite admins' edits in production. A local `supabase db reset` restores the seed, not production's content.
