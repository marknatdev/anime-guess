// Adds ?v=<content hash> to every page's links to our own scripts and CSS, so a browser never pairs a new page
// with an old cached script (GitHub Pages lets browsers cache files for 10 minutes).
// node tools/stamp.mjs        rewrite the pages
// node tools/stamp.mjs --check fail if a page is out of date (npm test runs this)
import {readFileSync, writeFileSync, readdirSync} from "node:fs";
import {createHash} from "node:crypto";
import {join} from "node:path";
const root = join(import.meta.dirname, ".."), check = process.argv.includes("--check");
const assets = ["style.css", "questions.js", "show.js", "media.js", "queue.css", "queue-motion.js", "vendor/supabase.js"];
// LF and CRLF checkouts give the same hash
const hash = f => createHash("sha256").update(readFileSync(join(root, f), "utf8").replace(/\r\n/g, "\n")).digest("hex").slice(0, 8);
const stamps = Object.fromEntries(assets.map(f => [f, hash(f)]));
const stale = [];
for (const page of readdirSync(root).filter(f => f.endsWith(".html"))) {
  const before = readFileSync(join(root, page), "utf8");
  const after = before.replace(new RegExp(`(src|href)="(${assets.map(f => f.replace(/[./-]/g, "\\$&")).join("|")})(\\?v=[0-9a-f]*)?"`, "g"),
    (_, attr, f) => `${attr}="${f}?v=${stamps[f]}"`);
  if (after === before) continue;
  stale.push(page);
  if (!check) writeFileSync(join(root, page), after);
}
if (check && stale.length) { console.error("Script/CSS versions out of date in " + stale.join(", ") + ". Run: node tools/stamp.mjs"); process.exit(1); }
if (!check) console.log(stale.length ? "stamped " + stale.join(", ") : "up to date");
