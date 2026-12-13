# 8. YouTube search goes through an Edge Function; limits and cache live in Postgres

Date: 2026-12-13. Status: accepted.

## Context

Guests search YouTube by name. The YouTube Data API is free but has a daily quota of 10,000 units, and one search costs 100, so about 100 searches a day for the whole site. Jukeboxes open anonymously, so the key must not be usable by anyone who reads the page. The owner also asked about Apple Music: full-song playback that we can control needs MusicKit JS and a paid Apple Developer membership, and the free embed has no API to tell when a song ends, so Apple Music is left out.

## Decision

- An Edge Function `yt-search` holds the API key as a secret. It verifies the caller's JWT and calls the `search_gate(code, q)` RPC with the caller's token. That RPC checks the caller is in the jukebox, counts searches (10 per person per hour) and returns cached results from the last 24 hours. Only on a miss does the function call `search.list` (`type=video`, `videoEmbeddable=true`) and store the results with `search_store`.
- Pasted links cost no quota: the function looks up the title with YouTube's oEmbed.
- Tests never call YouTube: Playwright routes the function's URL to a fake, and pgTAP tests the gate.

## Consequences

- A person can get a new anonymous user id (300 sign-ins per hour per IP) and search again. Good enough for a party; a per-jukebox hourly cap would bound it if quota runs out.
- When the daily quota is used up, search fails until midnight Pacific time and pasting links still works.
- Deploying needs the owner: a YouTube API key in Google Cloud, `supabase secrets set YOUTUBE_API_KEY=...`, `supabase functions deploy yt-search`.
