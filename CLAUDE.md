# ทายอนิเมะ (anime guess)

Static site on GitHub Pages: solo quiz (`index.html`), show mode host screen (`host.html`) and player phone screen (`play.html`).

- `questions.js` — all question data plus shared deck helpers (`build`, `serQs`, `hintFor`). Loaded by index/host as a classic script and by tests via `require`.
- Show mode uses PeerJS (free cloud broker, STUN only) from jsDelivr. The host page is the only authority: it decides buzz order by arrival, scores, and never sends the correct index to phones before reveal.
- Data rows: `A[series] = [question, answer, [3 distractors], spoilerFlag?]`. Keep distractors distinct and different from the answer (the test checks this).

Commands:
- `npm run serve` — local server on http://localhost:5177
- `npm test` — data checks + Playwright E2E (uses installed Chrome; needs internet for the PeerJS broker). `BASE=https://marknatdev.github.io/anime-guess npm test` runs against the live site.
