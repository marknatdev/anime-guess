# 7. The music queue has its own tables, and the player screen advances it

Date: 2026-12-13. Status: accepted.

## Context

The music queue (CONTEXT: Music queue) reuses the show's pieces: anonymous sign-in, security definer RPCs, a trigger ping plus a refetch, a secret screen link (docs/adr/0006) and the YouTube player in `media.js`. But a jukebox shares nothing with a show's game state, and only the player screen knows when a song has ended or failed to play.

## Decision

- Separate tables `jukeboxes` and `requests`, closed to clients like the show's. Codes are 5 letters so they never meet a 4-letter show code, and the landing page's join box sends 5-letter codes to `queue.html`. The ping goes on `jukebox:CODE`.
- The current song lives on the jukebox row. One helper promotes the next queued request when nothing is playing; add, approve, remove, skip and the screen's "ended" all call it, so an empty queue resumes by itself.
- The player screen (anonymous, key in its link) calls `jukebox_ended(code, key, request_id)`; the owner's skip passes the request it saw. Both do nothing unless that request is still the one playing, so an "ended" racing a skip, or two open screens, never skips two songs.
- The song limit and the duplicate warning are checked in the add RPC with the jukebox row locked, so two quick taps cannot get past the limit. A duplicate returns `'duplicate'` and adds nothing unless the guest confirms.
- Order is a `pos` number set from the request time, also for pending requests, so an approved request lands where its request time puts it. Reordering only rewrites `pos`.

## Consequences

- A screen that is closed stops the queue from moving on; the owner can still skip.
- Videos that cannot be embedded fail on the screen (YouTube errors 101/150) and are skipped as if ended.
- No song length limit and no Apple Music (docs/adr/0008).
