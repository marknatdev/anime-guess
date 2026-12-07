# 2. Game rules live in Postgres functions

Date: 2026-12-06. Status: accepted.

## Context

Under PeerJS the host page was the authority: it ordered buzzes by arrival, kept scores and held back the correct answer until reveal. With a server in the middle, the rules can move to the server, so any screen can reload and the host can control from a phone.

## Decision

Game state lives in tables. Every action (join, buzz, mark right/wrong, next question, reveal) is a `security definer` RPC that checks who is calling. Row-level security hides answers from the big screen and contestants until reveal. Clients learn about changes through Supabase Realtime and never compute scores themselves.

Edge Functions were the alternative. They add a second runtime and a deploy step, while the rules are small enough for SQL.

## Consequences

- Buzz order uses the database clock, which is fairer than arrival order at one browser.
- Rules are tested in SQL with pgTAP (`supabase test db`). Pages are tested end to end with Playwright against the local stack.
- Changing a rule means a new migration.
