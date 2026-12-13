# 9. The music queue has its own notebook theme and motion, apart from the game's

Date: 2026-12-13. Status: accepted.

## Context

The three music queue pages (`queue.html`, `queue-host.html`, `queue-screen.html`) shared the quiz game's manga look from `style.css`. The owner wanted the queue themed after their SMTE class (science, maths, technology and environment) without showing the name, plus animation on all three pages. The pages re-render with `innerHTML` on every state ping, so CSS animations on list rows would replay on every ping.

## Decision

- A separate stylesheet `queue.css`, loaded after `style.css` on the queue pages only, sets the theme: graph paper, navy ink, highlighters, washi tape. The fonts are Mali for display and JetBrains Mono for codes. The game pages are unchanged.
- `queue-motion.js` holds the motion. Pages take `motion.snap()` of a list before a render and call `motion.flip()` after it, so only rows that moved or are new animate. It also has a pen tick, a strike-out, a slide-out, a highlighter sweep and a stagger. Exits run before the RPC call (about 0.3 s).
- The player screen shows a cut of about 2.4 s between songs, cycling through a plotted graph, a filling beaker and a turning page. The next song already plays underneath. New queued songs run along a strip between the QR and the now-playing dish, one at a time, and five or more waiting songs are collapsed into "+N".
- With prefers-reduced-motion, moves are instant and everything else is a short fade. The E2E tests run with reduced motion.

## Consequences

- Two more files go through `npm run stamp`.
- An owner action now waits for its exit animation before the RPC goes out.
- A theme change for the queue never touches the game, and the reverse holds too. Shared rules such as `.btn` and `.card` are overridden in `queue.css`, so a big change to them in `style.css` needs a look at the queue pages.
