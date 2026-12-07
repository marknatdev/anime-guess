# 1. Move the show from PeerJS to Supabase

Date: 2026-12-06. Status: accepted.

## Context

Show mode linked phones to the host page with PeerJS (peer-to-peer, free broker, STUN only). It worked: the program has used it with no connection problems. Shows have more than 10 contestants.

We now want things a peer-to-peer link cannot give cheaply:

- the host controls the game from a phone while the big screen only displays;
- a reload of the big screen or a sleeping phone does not lose the game;
- question sets stored online and opened from any device, behind a Google login;
- buzz order decided by one clock instead of by message arrival at the host's browser.

## Decision

Use Supabase (Postgres, Auth, Realtime) as the backend. The site stays static on GitHub Pages. PeerJS is removed when show mode moves over (milestone M2).

Cloudflare Workers with Durable Objects and Firebase were considered. Cloudflare needs more server code. Firebase's free plan turns the app off for the month if a limit is exceeded. Supabase was chosen by the owner.

## Consequences

- The free plan pauses a project after 7 days without activity. A scheduled GitHub Actions job reads the database every few days to keep it awake.
- The free plan allows 200 concurrent Realtime connections, enough for one show at a time.
- Show mode now needs the Supabase project to be up. There is no peer-to-peer fallback.
- Local development and tests run the Supabase stack in Docker (`supabase start`).
- Clients learn about changes from an empty broadcast that a database trigger sends with `realtime.send` on a public topic, then refetch the state through an RPC. The topic can be guessed, but the ping carries no data, so what each caller sees is still decided by the RPC (M2).
- Production needs, in the dashboard: anonymous sign-ins on; an anonymous sign-in rate limit above the default 30 per hour per IP, because a venue's Wi-Fi puts every contestant behind one IP; and Realtime allowing public channels.
