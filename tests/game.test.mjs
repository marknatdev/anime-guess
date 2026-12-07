// End-to-end checks. Run: npm test   (BASE=https://... npm test to hit the live site)
// Needs the local Supabase stack (npx supabase start) and internet for the CDN scripts.
import {test, before, after} from "node:test";
import assert from "node:assert/strict";
import {spawn} from "node:child_process";
import {createRequire} from "node:module";
import {chromium} from "playwright";

const require = createRequire(import.meta.url);
const data = require("../questions.js");
let BASE = process.env.BASE, server, browser;

before(async () => {
  if (!BASE) {
    server = spawn(process.execPath, ["tools/serve.mjs", "5179"], {stdio: "ignore"});
    BASE = "http://localhost:5179";
    await new Promise(r => setTimeout(r, 500));
  }
  browser = await chromium.launch({channel: process.env.PW_CHANNEL || "chrome"});
});
after(async () => { await browser?.close(); server?.kill(); });

const page = async () => {
  const ctx = await browser.newContext();
  const p = await ctx.newPage();
  p.errors = [];
  p.on("pageerror", e => p.errors.push(String(e)));
  return p;
};

test("question data is well formed", async () => {
  // In Node questions.js points at the local stack.
  const r = await fetch(data.DB.url + "/rest/v1/rpc/solo_deck", {method: "POST", headers: {apikey: data.DB.key, "content-type": "application/json"}, body: "{}"});
  assert.equal(r.status, 200);
  const d = data.setData(await r.json());
  for (const [k, rows] of Object.entries(d.A)) {
    assert.ok(d.TT[k], "title for " + k);
    rows.forEach((r, i) => {
      assert.equal(r[2].length, 3, `${k}#${i} needs 3 distractors`);
      assert.ok(!r[2].includes(r[1]), `${k}#${i} answer repeated in distractors`);
      assert.equal(new Set(r[2]).size, 3, `${k}#${i} duplicate distractor`);
    });
  }
  for (const k of Object.keys(d.EM)) assert.ok(d.TT[k], "emoji title " + k);
  const deck = data.build("all", "all", true);
  assert.ok(deck.length > 800);
  for (const q of deck) assert.equal(q.o.filter(o => o.ok).length, 1, "exactly one right option: " + q.p);
  assert.ok(data.build("e", "all", true).length >= 50);
});

test("solo game: settings, start button, answer, 50:50 and hint", async () => {
  const p = await page();
  await p.goto(BASE + "/index.html");
  assert.equal(await p.locator(".ans").count(), 0, "no question before start");
  await p.click('[data-set="mode"][data-v="5"]');
  await p.click('[data-set="time"][data-v="0"]');
  await p.click('[data-set="life"][data-v="0"]');
  await p.click("[data-start]");
  assert.equal(await p.locator("#timer").isVisible(), false, "no timer when time is off");
  assert.equal(await p.locator("[data-fifty]").count(), 0, "lifelines off");
  assert.match(await p.locator("#stats").innerText(), /1\/5/);
  await p.click("[data-menu]");
  await p.click('[data-set="time"][data-v="20"]');
  await p.click('[data-set="life"][data-v="2"]');
  await p.click("[data-start]");
  await p.click("[data-fifty]");
  assert.equal(await p.locator(".ans.gone").count(), 2);
  await p.click("[data-hint]");
  assert.match(await p.locator("#hint").innerText(), /คำใบ้/);
  await p.locator(".ans:not(.gone)").first().click();
  await p.waitForSelector("[data-next]");
  await p.click("[data-menu]");
  await p.click('[data-set="cat"][data-v="e"]');
  await p.click("[data-start]");
  assert.equal(await p.locator(".tag").innerText(), "ทายจากอีโมจิ");
  assert.deepEqual(p.errors, []);
});

test("solo game falls back to the cached deck when the database is down", async () => {
  const p = await page();
  await p.route("**/rest/v1/rpc/solo_deck", r => r.abort());
  await p.goto(BASE + "/index.html");
  await p.waitForSelector("text=โหลดคำถามไม่ได้");
  assert.equal(await p.locator("[data-start]").count(), 0, "no start button without a deck");
  await p.unroute("**/rest/v1/rpc/solo_deck");
  await p.reload();
  await p.waitForSelector("[data-start]"); // loads and caches the deck
  await p.route("**/rest/v1/rpc/solo_deck", r => r.abort());
  await p.reload();
  await p.click("[data-start]");
  assert.equal(await p.locator(".ans").count(), 4, "plays from the snapshot");
  await p.unroute("**/rest/v1/rpc/solo_deck");
  await p.route("**/rest/v1/rpc/solo_deck", () => {}); // request hangs: the timeout must still fall back
  await p.reload();
  await p.waitForSelector("[data-start]", {timeout: 15000});
  assert.deepEqual(p.errors, []);
});

const startShow = async () => {
  const host = await page();
  await host.addInitScript(() => { if (!sessionStorage.wiped) { localStorage.clear(); sessionStorage.wiped = 1; } });
  await host.goto(BASE + "/host.html");
  await host.waitForFunction(() => /พร้อม/.test(document.getElementById("net").textContent) && window.__host.st, null, {timeout: 20000});
  const code = await host.locator("#code").innerText();
  const join = async name => {
    const p = await page();
    await p.goto(`${BASE}/play.html?room=${code}`);
    await p.fill("#nm", name);
    await p.click("#jf button");
    await p.waitForFunction(() => window.__play.online && window.__play.st, null, {timeout: 20000});
    return p;
  };
  const a = await join("อาย"), b = await join("บี");
  await host.waitForFunction(() => window.__host.st.players.length === 2 && window.__host.online.length === 2);
  return {host, a, b};
};
const scoresOf = host => host.evaluate(() => Object.fromEntries(window.__host.st.players.map(p => [p.name, p.score])));

test("show mode: buzzer race, wrong answer reopens, right answer scores, phones never see the choices", async () => {
  const {host, a, b} = await startShow();
  await host.click("[data-start]");
  await a.waitForSelector("[data-buzz]:not([disabled])");
  // the phone gets the prompt but no options or answer while the question is open
  const st = await a.evaluate(() => window.__play.st);
  assert.ok(st.question.p, "phone sees the prompt");
  assert.equal(st.question.o, undefined, "no options on the phone");
  assert.equal(st.answer, null, "no answer before the reveal");
  assert.equal(await a.locator("[data-pick], .answers").count(), 0, "no choice buttons on the phone");
  await a.click("[data-buzz]");
  await host.waitForFunction(() => window.__host.st.phase === "locked");
  await b.waitForFunction(() => window.__play.st.phase === "locked");
  assert.equal(await b.locator("[data-buzz]").isDisabled(), true, "loser's bell locks");
  await host.click('[data-judge="0"]');
  await host.waitForFunction(() => window.__host.st.phase === "open");
  assert.equal(await a.locator("[data-buzz]").isDisabled(), true, "wrong player is out");
  await b.waitForSelector("[data-buzz]:not([disabled])");
  await b.click("[data-buzz]");
  await host.waitForFunction(() => window.__host.st.phase === "locked");
  await host.click('[data-judge="1"]');
  await host.waitForFunction(() => window.__host.st.phase === "reveal");
  assert.deepEqual(await scoresOf(host), {"อาย": -50, "บี": 100});
  await b.waitForFunction(() => window.__play.st.phase === "reveal");
  assert.match(await b.locator(".big-msg").innerText(), /ถูกต้อง/);
  assert.match(await a.locator(".big-msg").innerText(), /เฉลย/);
  for (const p of [host, a, b]) assert.deepEqual(p.errors, []);
});

test("show mode: game ends by itself after the chosen number of questions", async () => {
  const {host, a} = await startShow();
  await host.click('[data-set="count"][data-v="5"]');
  await host.click("[data-start]");
  for (let i = 1; i <= 5; i++) {
    await host.waitForFunction(n => window.__host.st.phase === "open" && window.__host.st.q_no === n, i, {timeout: 10000});
    await host.click("[data-reveal]");
    await host.click("[data-next]");
  }
  await host.waitForFunction(() => window.__host.st.phase === "end");
  await a.waitForFunction(() => window.__play.st.phase === "end");
  assert.equal(await host.locator("#setup").isVisible(), true, "settings come back after the game");
});

test("show mode: host and player reloads keep the room, players and scores", async () => {
  const {host, a, b} = await startShow();
  await host.click("[data-start]");
  await a.waitForSelector("[data-buzz]:not([disabled])");
  await a.click("[data-buzz]");
  await host.waitForFunction(() => window.__host.st.phase === "locked");
  await host.click('[data-judge="1"]');
  await host.waitForFunction(() => window.__host.st.phase === "reveal");
  const code = await host.locator("#code").innerText();
  await host.reload();
  await host.waitForFunction(() => window.__host.st?.phase === "reveal" && window.__host.online.length === 2, null, {timeout: 20000});
  assert.equal(await host.locator("#code").innerText(), code, "same room code after refresh");
  assert.deepEqual(await scoresOf(host), {"อาย": 100, "บี": 0});
  // a phone reload keeps its score and the host still sees two players
  await a.reload();
  await a.waitForFunction(() => window.__play.online && window.__play.st, null, {timeout: 20000});
  assert.match(await a.locator(".me").innerText(), /100 คะแนน/);
  await host.click("[data-next]");
  await a.waitForSelector("[data-buzz]:not([disabled])");
  assert.equal(await host.evaluate(() => window.__host.st.players.length), 2);
  for (const p of [host, a, b]) assert.deepEqual(p.errors, []);
});
