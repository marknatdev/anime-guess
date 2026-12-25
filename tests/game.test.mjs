// End-to-end checks. Run: npm test   (BASE=http://localhost:PORT npm test to use a server you started)
// Needs the local Supabase stack (npx supabase start) and internet for the CDN scripts.
import {test, before, after} from "node:test";
import assert from "node:assert/strict";
import {spawn} from "node:child_process";
import {createRequire} from "node:module";
import {chromium} from "playwright";

const require = createRequire(import.meta.url);
const data = require("../questions.js");
const media = require("../media.js");
let BASE = process.env.BASE, server, browser;

before(async () => {
  // Pages pick the production database on any other host, and these tests sign in, create rooms and write rows.
  if (BASE && !/^https?:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/.test(BASE)) throw new Error("tests never touch production: BASE must be localhost");
  if (!BASE) {
    server = spawn(process.execPath, ["tools/serve.mjs", "5179"], {stdio: "ignore"});
    BASE = "http://localhost:5179";
    await new Promise(r => setTimeout(r, 500));
  }
  browser = await chromium.launch({channel: process.env.PW_CHANNEL || "chrome"});
});
after(async () => {
  await browser?.close(); server?.kill();
  // drop the allowlist rows test accounts added
  await fetch(data.DB.url + "/rest/v1/allowed_emails?email=like.*%40example.test", {method: "DELETE", headers: {apikey: LOCAL_SECRET}});
  // and any throwaway built-in series a failed run left behind (children first)
  for (const t of ["synopses", "characters", "quotes", "trivia", "series_questions"])
    await fetch(`${data.DB.url}/rest/v1/${t}?series_key=like.zz_test*`, {method: "DELETE", headers: {apikey: LOCAL_SECRET}});
  await fetch(data.DB.url + "/rest/v1/series?key=like.zz_test*", {method: "DELETE", headers: {apikey: LOCAL_SECRET}});
});

// The local stack's secret key, read from `supabase status`: GitHub push protection rejects the key in commits. Tests only ever talk to localhost.
const LOCAL_SECRET = JSON.parse(require("node:child_process").execSync("npx supabase status -o json", {stdio: ["ignore", "pipe", "ignore"]}).toString().replace(/^[^{]*/, "")).SECRET_KEY;
// An email/password account on the local stack stands in for a Google login (docs/adr/0005).
// One account per role per run: password sign-ups are rate limited per IP.
const accounts = {};
const account = (opts = {}) => accounts[JSON.stringify(opts)] ??= newAccount(opts);
const newAccount = async ({allowed = true, admin = false} = {}) => {
  const email = `t${Date.now()}${Math.random().toString(36).slice(2, 7)}@example.test`;
  const r = await fetch(data.DB.url + "/auth/v1/signup", {method: "POST", headers: {apikey: data.DB.key, "content-type": "application/json"}, body: JSON.stringify({email, password: "test-password-1"})});
  const session = await r.json();
  assert.ok(session.access_token, JSON.stringify(session));
  if (allowed) {
    const a = await fetch(data.DB.url + "/rest/v1/allowed_emails", {method: "POST", headers: {apikey: LOCAL_SECRET, "content-type": "application/json"}, body: JSON.stringify({email, is_admin: admin})});
    assert.equal(a.status, 201, await a.text());
  }
  const rpc = async (fn, args) => {
    const res = await fetch(`${data.DB.url}/rest/v1/rpc/${fn}`, {method: "POST", headers: {apikey: data.DB.key, authorization: "Bearer " + session.access_token, "content-type": "application/json"}, body: JSON.stringify(args)});
    assert.ok(res.ok, await res.clone().text());
    return res.json();
  };
  return {email, session, rpc};
};
const signedIn = async (session, p) => {
  p = p || await page();
  await p.addInitScript(s => localStorage.setItem("sb-host", s), JSON.stringify(session));
  return p;
};

// reduced motion: the music queue's animations shrink to short fades, so tests stay quick and steady
const page = async () => {
  const ctx = await browser.newContext({reducedMotion: "reduce"});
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
  await p.goto(BASE + "/solo.html");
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
  assert.match(await p.locator(".tag").innerText(), /^ทายจากอีโมจิ · (ง่าย|กลาง|ยาก)$/);
  await p.click("[data-menu]");
  await p.click('[data-set="cat"][data-v="all"]');
  await p.click('[data-set="lv"][data-v="3"]');
  await p.click('[data-set="mode"][data-v="10"]');
  await p.click("[data-start]");
  for (let i = 0; i < 3; i++) {
    assert.match(await p.locator(".tag").innerText(), / · ยาก$/, "a hard game only asks hard questions");
    await p.click("[data-skip]");
    await p.click("[data-next]");
  }
  assert.deepEqual(p.errors, []);
});

test("difficulty: every built-in question has a level, and 'every level' runs from easy to hard", () => {
  const all = data.build("all", "all", true, 0, 10);
  assert.ok(all.every(q => [1, 2, 3].includes(q.lv)), "levels are 1-3");
  for (let i = 0; i + 10 <= all.length; i += 10) {
    const run = all.slice(i, i + 10).map(q => q.lv);
    assert.deepEqual(run, [...run].sort(), "each run of 10 goes from easy to hard");
  }
  for (const lv of [1, 2, 3]) {
    const only = data.build("all", "all", true, lv);
    assert.ok(only.length > 100 && only.every(q => q.lv === lv), "level " + lv);
  }
  assert.equal(data.build("all", "all", true, 1).length + data.build("all", "all", true, 2).length + data.build("all", "all", true, 3).length, all.length);
});

test("Marvel universe: its own deck, no anime in it and no film among the anime", async () => {
  const get = async body => (await fetch(data.DB.url + "/rest/v1/rpc/solo_deck", {method: "POST", headers: {apikey: data.DB.key, "content-type": "application/json"}, body})).json();
  const anime = await get("{}"), films = await get('{"p_universe":"marvel"}');
  assert.deepEqual(Object.keys(films.TT).filter(k => anime.TT[k]), []);
  data.setData(films);
  const names = new Set(Object.values(films.TT).map(t => t[0]));
  const deck = data.build("all", "all", true);
  assert.ok(deck.length > 300);
  for (const q of deck) {
    assert.equal(q.o.filter(o => o.ok).length, 1, q.p);
    for (const o of q.o) if (o.e) assert.ok(names.has(o.t), o.t + " is a film");
  }
  for (const lv of [1, 2, 3]) assert.ok(data.build("all", "all", true, lv).length >= 50, "level " + lv);
  for (const k of Object.keys(films.TT)) assert.ok(films.A[k].length >= 5, k);
  data.setData(anime); // the tests below use the anime deck
});

test("solo: switching universe swaps the whole deck, even when the other one answers late", async () => {
  const p = await page();
  let release; const held = new Promise(r => { release = r; });
  await p.route("**/rest/v1/rpc/solo_deck", async r => { if (r.request().postData() === "{}") await held; await r.continue(); });
  await p.goto(BASE + "/solo.html");
  await p.goto(BASE + "/solo.html?universe=marvel");
  await p.waitForSelector('#ser option[value="ironman"]', {state: "attached"});
  await p.click('[data-set="uni"][data-v="anime"]'); // held back
  assert.equal(await p.locator("[data-start]").count(), 0, "no start while the deck loads");
  await p.evaluate(() => loadDeck(null, "marvel").then(() => { window.back = true; })); // back to Marvel before anime answers
  const late = p.waitForResponse(r => r.url().includes("solo_deck") && r.request().postData() === "{}");
  release(); await (await late).finished();
  await p.waitForTimeout(200);
  assert.ok(await p.evaluate(() => !!TT.ironman && !TT.naruto), "the late anime deck is dropped");
  await p.goto(BASE + "/solo.html?universe=marvel");
  await p.waitForSelector("[data-start]");
  assert.match(await p.locator("h1").innerText(), /หนัง Marvel/);
  assert.equal(await p.locator('[data-set="cat"][data-v="q"]').count(), 0, "no quote category without quotes");
  await p.click('[data-set="cat"][data-v="s"]');
  await p.click("[data-start]");
  const films = await p.evaluate(() => Object.values(TT).map(t => t[0]));
  for (const t of await p.locator(".ans .t").allInnerTexts()) assert.ok(films.includes(t), t);
  await p.click("[data-menu]");
  await p.click('[data-set="uni"][data-v="anime"]');
  await p.waitForSelector('#ser option[value="naruto"]', {state: "attached"});
  assert.equal(await p.locator('#ser option[value="ironman"]').count(), 0);
  assert.deepEqual(p.errors, []);
});

test("host: a Marvel show asks only about films, also after the host page reloads", async () => {
  const {host, a} = await startShow();
  await host.click('[data-set="uni"][data-v="marvel"]');
  await host.waitForSelector('#ser option[value="ironman"]', {state: "attached"});
  await host.click('[data-set="cat"][data-v="s"]');
  await host.click("[data-start]");
  const isFilm = async () => {
    const o = await host.evaluate(() => ({u: window.__host.st.question.u, all: window.__host.st.question.o.every(x => Object.values(TT).some(t => t[0] === x.t)), film: !!TT.ironman}));
    assert.deepEqual(o, {u: "marvel", all: true, film: true});
  };
  await host.waitForFunction(() => window.__host.st.phase === "open", null, {timeout: 10000});
  await isFilm();
  // another device of the same account has its own saved settings: the room's universe wins
  await host.evaluate(() => { const c = JSON.parse(localStorage.getItem("show-cfg")); c.uni = "anime"; localStorage.setItem("show-cfg", JSON.stringify(c)); });
  await host.reload();
  await host.waitForFunction(() => window.__host.st && window.__host.st.phase === "open", null, {timeout: 20000});
  await host.click("#ctl [data-next]");
  await host.waitForFunction(() => window.__host.st.q_no === 2, null, {timeout: 10000});
  await isFilm();
  // the next round in the same room may use the other universe
  await host.click("[data-reveal]");
  await host.click("[data-end]");
  await host.waitForSelector("#ctl [data-start]");
  await host.click('[data-set="uni"][data-v="anime"]');
  await host.waitForSelector('#ser option[value="naruto"]', {state: "attached"});
  await host.click("#ctl [data-start]");
  await host.waitForFunction(() => window.__host.st.phase === "open", null, {timeout: 10000});
  assert.deepEqual(await host.evaluate(() => [window.__host.st.question.u, !!TT.naruto]), ["anime", true]);
  assert.deepEqual(host.errors, []); assert.deepEqual(a.errors, []);
});

test("landing page: counts from the deck, links to every mode, joins a room by code", async () => {
  const p = await page();
  await p.goto(BASE + "/");
  await p.waitForSelector("#counts span");
  assert.match(await p.locator("#counts").innerText(), /\d+ เรื่อง\s*[\d,]+ คำถาม/);
  assert.match(await p.locator("#lv3").innerText(), /ข้อ/);
  for (const href of ["solo.html", "solo.html?universe=marvel", "host.html", "sets.html", "werewolf.html", "privacy.html"])
    assert.ok(await p.locator(`a[href="${href}"]`).count(), href);
  // the hamburger menu opens, closes on Escape and on a click outside
  assert.ok(!(await p.locator("#menu").isVisible()));
  await p.click("#burger");
  assert.ok(await p.locator('#menu a[href="queue-host.html"]').isVisible(), "the menu shows every mode");
  assert.equal(await p.getAttribute("#burger", "aria-expanded"), "true");
  await p.keyboard.press("Escape");
  assert.ok(!(await p.locator("#menu").isVisible()), "Escape closes it");
  await p.click("#burger"); await p.click("h1");
  assert.ok(!(await p.locator("#menu").isVisible()), "a click outside closes it");
  await p.fill("#room", "ab12");
  await p.click("#join button");
  await p.waitForURL(/play\.html\?room=AB12$/);
  assert.deepEqual(p.errors, []);
});

test("solo game falls back to the cached deck when the database is down", async () => {
  const p = await page();
  await p.route("**/rest/v1/rpc/solo_deck", r => r.abort());
  await p.goto(BASE + "/solo.html");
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
  await p.route("**/rest/v1/rpc/solo_deck", () => {}); // request hangs: with a snapshot the page does not wait for it
  await p.reload();
  await p.waitForSelector("[data-start]", {timeout: 3000});
  // a fresh deck that differs from the snapshot redraws the setup screen
  await p.unroute("**/rest/v1/rpc/solo_deck");
  await p.route("**/rest/v1/rpc/solo_deck", async r => {
    const res = await r.fetch(), d = await res.json();
    d.TT.zz_test_fresh = ["เรื่องทดสอบ", "Test"]; d.A.zz_test_fresh = d.A[Object.keys(d.A)[0]];
    await r.fulfill({response: res, json: d});
  });
  await p.reload();
  await p.waitForSelector('#ser option[value="zz_test_fresh"]', {state: "attached"});
  assert.deepEqual(p.errors, []);
});

const startShow = async session => {
  const host = await page();
  await host.addInitScript(() => { if (!sessionStorage.wiped) { localStorage.clear(); sessionStorage.wiped = 1; } });
  if (session) await signedIn(session, host);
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
  // the big screen, opened from the host's secret link
  const screen = await page();
  await screen.goto(await host.locator("#screenlink").getAttribute("href"));
  await screen.waitForFunction(() => window.__screen.st?.players.length === 2);
  return {host, a, b, screen};
};
const scoresOf = host => host.evaluate(() => Object.fromEntries(window.__host.st.players.map(p => [p.name, p.score])));

test("show mode: buzzer race, wrong answer reopens, right answer scores, phones never see the choices", async () => {
  const {host, a, b, screen} = await startShow();
  await host.click("[data-start]");
  await a.waitForSelector("[data-buzz]:not([disabled])");
  // the big screen shows the options but not the answer; the host's controller marks the answer
  await screen.waitForFunction(() => window.__screen.st.phase === "open");
  assert.equal(await screen.locator(".ans").count(), 4);
  assert.equal(await screen.locator(".ans.ok").count(), 0, "no answer on the big screen before the reveal");
  assert.equal(await screen.locator("[data-judge], [data-next], [data-reveal], [data-start]").count(), 0, "the big screen has no controls");
  assert.equal(await host.locator(".ans.ok").count(), 1, "the host sees the answer");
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
  await screen.waitForFunction(() => window.__screen.st.phase === "reveal");
  assert.equal(await screen.locator(".ans.ok").count(), 1, "the big screen shows the answer at the reveal");
  assert.match(await screen.locator("#status").innerText(), /บี ตอบถูก \+100/);
  for (const p of [host, a, b, screen]) assert.deepEqual(p.errors, []);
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

test("question sets: an allowlisted host writes a set with both kinds of question", async () => {
  const {session} = await account();
  const p = await signedIn(session);
  await p.goto(BASE + "/sets.html");
  await p.click("[data-new]");
  await p.fill("#title", "รอบพิเศษ");
  await p.fill('[data-f="prompt"][data-i="0"]', "ใครคือกัปตันหมวกฟาง");
  await p.fill('[data-f="answer"][data-i="0"]', "ลูฟี่");
  await p.fill('[data-f="d0"][data-i="0"]', "โซโล");
  await p.fill('[data-f="d1"][data-i="0"]', "ซันจิ");
  await p.fill('[data-f="d2"][data-i="0"]', "ลูฟี่");
  await p.click("[data-save]");
  assert.match(await p.locator("#msg").innerText(), /ข้อ 1: ตัวเลือกห้ามซ้ำ/);
  await p.fill('[data-f="d2"][data-i="0"]', "อุซป");
  await p.click("[data-add]");
  await p.click('[data-kind="open"][data-i="1"]');
  assert.equal(await p.locator('[data-f="d0"][data-i="1"]').count(), 0, "open questions have no options");
  await p.fill('[data-f="prompt"][data-i="1"]', "ผลปีศาจของลูฟี่ชื่ออะไร");
  await p.fill('[data-f="answer"][data-i="1"]', "ยางยืด");
  await p.fill('[data-f="image"][data-i="1"]', "http://img.example/a.png");
  await p.click("[data-save]");
  assert.match(await p.locator("#msg").innerText(), /ข้อ 2: ลิงก์ต้องขึ้นต้นด้วย https/);
  await p.fill('[data-f="image"][data-i="1"]', "https://img.example/a.png");
  await p.check('[data-f="plain"][data-i="1"]');
  await p.fill('[data-f="audio"][data-i="1"]', "https://youtu.be/abcdefghijk");
  await p.fill('[data-f="start"][data-i="1"]', "1:23");
  await p.click("[data-save]");
  await p.waitForSelector("#msg.ok");
  await p.click("[data-back]");
  assert.match(await p.locator("#sets").innerText(), /รอบพิเศษ\s*2 ข้อ/);
  await p.click("[data-open]");
  assert.equal(await p.inputValue('[data-f="d2"][data-i="0"]'), "อุซป", "saved as written");
  assert.equal(await p.locator('[data-kind="open"][data-i="1"]').getAttribute("aria-pressed"), "true");
  assert.equal(await p.inputValue('[data-f="start"][data-i="1"]'), "1:23", "the start time reads back");
  assert.ok(await p.isChecked('[data-f="plain"][data-i="1"]'));
  assert.deepEqual(p.errors, []);
});

test("Google login asks Google for an ID token back to the page, and a cancelled login changes nothing", async () => {
  const p = await page();
  let asked = null;
  await p.context().route("https://accounts.google.com/**", r => {
    asked = new URL(r.request().url());
    // Google's reply when the user backs out of the chooser
    r.fulfill({status: 302, headers: {location: `${BASE}/sets.html#error=access_denied&state=${encodeURIComponent(asked.searchParams.get("state"))}`}});
  });
  await p.goto(BASE + "/sets.html");
  await p.click("[data-login]");
  await p.waitForSelector("[data-login]"); // back, still signed out
  const q = Object.fromEntries(asked.searchParams);
  assert.equal(q.response_type, "id_token");
  assert.equal(q.scope, "openid email profile");
  assert.equal(q.redirect_uri, BASE + "/sets.html");
  assert.match(q.nonce, /^[0-9a-f]{64}$/, "Google gets the SHA-256 of the nonce");
  assert.equal(new URL(p.url()).hash, "", "the reply is cleared from the address bar");
  assert.equal(await p.evaluate(() => sessionStorage.getItem("google-login")), null);
  assert.deepEqual(p.errors, []);
});

test("question sets: only allowlisted accounts edit, only admins manage the allowlist", async () => {
  const anon = await page();
  await anon.goto(BASE + "/sets.html");
  await anon.waitForSelector("[data-login]");
  assert.equal(await anon.locator("[data-new]").count(), 0, "signed-out visitors get no editor");
  const stranger = await account({allowed: false});
  const s = await signedIn(stranger.session);
  await s.goto(BASE + "/sets.html");
  await s.waitForSelector("text=บัญชีนี้ยังสร้างชุดคำถามไม่ได้");
  const host = await account();
  const h = await signedIn(host.session);
  await h.goto(BASE + "/admin.html");
  await h.waitForSelector("text=หน้านี้สำหรับผู้ดูแลเท่านั้น");
  const admin = await account({admin: true});
  const a = await signedIn(admin.session);
  await a.goto(BASE + "/admin.html");
  await a.fill("#em", stranger.email);
  await a.click("#add button[type=submit]");
  await a.waitForSelector(`#emails li:has-text("${stranger.email}")`);
  await s.reload();
  await s.waitForSelector("[data-new]");
  a.once("dialog", d => d.accept());
  await a.click(`[data-rm="${stranger.email}"]`);
  await a.waitForSelector(`#emails li:has-text("${stranger.email}")`, {state: "detached"});
  for (const p of [anon, s, h, a]) assert.deepEqual(p.errors, []);
});

test("show mode: host plays their own set in order; an open answer shows only at the reveal", async () => {
  const acct = await account();
  await acct.rpc("save_set", {p_id: null, p_title: "ชุดทดสอบ", p_questions: [
    {kind: "mc", prompt: "ข้อแรก", answer: "ถูก", distractors: ["ผิด1", "ผิด2", "ผิด3"]},
    {kind: "open", prompt: "ข้อสอง", answer: "คำตอบลับ", note: "โน้ต"}]});
  const {host, a, screen} = await startShow(acct.session);
  await host.selectOption("#src", {label: "ชุดทดสอบ (2 ข้อ)"});
  await host.click("[data-start]");
  await host.waitForFunction(() => window.__host.st.phase === "open" && window.__host.st.q_no === 1, null, {timeout: 10000});
  assert.match(await host.locator(".prompt").innerText(), /ข้อแรก/);
  assert.equal(await host.locator(".ans").count(), 4);
  assert.match(await host.locator(".qno").innerText(), /1\/2/);
  await host.click("[data-reveal]");
  await host.click("[data-next]");
  await host.waitForFunction(() => window.__host.st.phase === "open" && window.__host.st.q_no === 2);
  await screen.waitForFunction(() => window.__screen.st.q_no === 2);
  assert.equal(await screen.locator(".ans").count(), 0, "no answer on the big screen before the reveal");
  assert.match(await host.locator(".ans.ok").innerText(), /คำตอบลับ/, "the host sees it");
  await a.waitForFunction(() => window.__play.st.q_no === 2);
  const st = await a.evaluate(() => window.__play.st);
  assert.equal(st.question.p, "ข้อสอง");
  assert.equal(st.question.o, undefined, "the phone gets no answer");
  assert.equal(st.answer, null);
  await host.click("[data-reveal]");
  await screen.waitForFunction(() => window.__screen.st.phase === "reveal");
  assert.match(await screen.locator(".ans.ok").innerText(), /คำตอบลับ/);
  assert.match(await screen.locator("#status").innerText(), /โน้ต/);
  await a.waitForFunction(() => window.__play.st.phase === "reveal");
  assert.match(await a.locator(".big-msg").innerText(), /คำตอบลับ/);
  await host.click("[data-next]");
  await host.waitForFunction(() => window.__host.st.phase === "end");
  for (const p of [host, a]) assert.deepEqual(p.errors, []);
});

test("admin edits the built-in deck: a new series and question reach the solo deck, then go again", async () => {
  // Only a throwaway series is touched: the local database is not reset between runs.
  const admin = await account({admin: true});
  const key = "zz_test_" + Date.now();
  const soloDeck = async () => (await fetch(data.DB.url + "/rest/v1/rpc/solo_deck", {method: "POST", headers: {apikey: data.DB.key, "content-type": "application/json"}, body: "{}"})).json();
  const save = async () => { await a.evaluate(() => { document.getElementById("msg").className = "msg"; }); await a.click('#rowform button[type=submit]'); await a.waitForSelector("#msg.ok, #msg.no"); return a.locator("#msg").innerText(); };
  const a = await signedIn(admin.session);
  a.on("dialog", d => d.accept());
  await a.goto(BASE + "/admin.html");
  await a.click('[data-tab="deck"]');
  await a.click('[data-kind="series"]');
  await a.click("[data-addrow]");
  await a.fill('#rowform [name="key"]', key);
  await a.fill('#rowform [name="th"]', "เรื่องทดสอบ");
  await a.fill('#rowform [name="en"]', "Test Series");
  assert.match(await save(), /บันทึกแล้ว/);
  await a.click('[data-kind="series_questions"]');
  await a.click("[data-addrow]");
  await a.selectOption('#rowform [name="series_key"]', key);
  await a.fill('#rowform [name="question"]', "คำถามทดสอบ?");
  await a.fill('#rowform [name="answer"]', "ถูก");
  await a.fill('#rowform [name="d0"]', "ผิด1");
  await a.fill('#rowform [name="d1"]', "ผิด2");
  await a.fill('#rowform [name="d2"]', "ถูก");
  assert.match(await save(), /ตัวเลือกผิดต้องมี 3 ตัว/);
  await a.fill('#rowform [name="d2"]', "ผิด3");
  assert.match(await save(), /บันทึกแล้ว/);
  await a.selectOption("#fser", key);
  await a.click("#rows [data-edit]");
  await a.fill('#rowform [name="question"]', "คำถามแก้แล้ว?");
  assert.match(await save(), /บันทึกแล้ว/);
  let d = await soloDeck();
  assert.equal(d.TT[key][0], "เรื่องทดสอบ");
  assert.equal(d.A[key][0][0], "คำถามแก้แล้ว?", "the edit reaches the solo deck");
  // a series with content cannot go; once empty it can
  await a.click('[data-kind="series"]');
  await a.fill("#fq", key);
  await a.click("#rows [data-edit]");
  await a.evaluate(() => { document.getElementById("msg").className = "msg"; });
  await a.click("[data-delrow]");
  await a.waitForSelector("#msg.no");
  assert.match(await a.locator("#msg").innerText(), /ลบเรื่องที่ยังมีเนื้อหาไม่ได้/);
  await a.click('[data-kind="series_questions"]');
  await a.click("#rows [data-edit]");
  await a.evaluate(() => { document.getElementById("msg").className = "msg"; });
  await a.click("[data-delrow]");
  await a.waitForSelector("#msg.ok");
  await a.click('[data-kind="series"]');
  await a.click("#rows [data-edit]");
  await a.click("[data-delrow]");
  await a.waitForFunction(() => /ลบแล้ว/.test(document.getElementById("msg").textContent) && !document.querySelector("#rows [data-edit]"));
  d = await soloDeck();
  assert.equal(d.TT[key], undefined, "the series is gone");
  assert.deepEqual(a.errors, []);
});

test("show mode: teams with queue steals; a wrong answer puts the whole team out", async () => {
  const host = await page();
  await host.addInitScript(() => { if (!sessionStorage.wiped) { localStorage.clear(); sessionStorage.wiped = 1; } });
  await host.goto(BASE + "/host.html");
  await host.waitForFunction(() => /พร้อม/.test(document.getElementById("net").textContent) && window.__host.st, null, {timeout: 20000});
  await host.click('[data-set="teams"][data-v="2"]');
  await host.click('[data-set="steal"][data-v="queue"]');
  await host.waitForFunction(() => window.__host.st.teams === 2 && window.__host.st.steal === "queue");
  const code = await host.locator("#code").innerText();
  const join = async (name, team) => {
    const p = await page();
    await p.goto(`${BASE}/play.html?room=${code}`);
    await p.fill("#nm", name);
    await p.click("#jf button");
    await p.click(`[data-team="${team}"]`);
    await p.waitForFunction(t => window.__play.st?.players.find(x => x.id === window.__play.st.me)?.team === t, team, {timeout: 20000});
    return p;
  };
  const a = await join("อาย", 1), b = await join("บี", 1), cc = await join("ซี", 2);
  await host.waitForFunction(() => window.__host.online.length === 3);
  await host.click("[data-start]");
  await a.waitForSelector("[data-buzz]:not([disabled])");
  await a.click("[data-buzz]");
  await b.waitForSelector("[data-buzz]:not([disabled])", {timeout: 5000}); // others can still line up
  await b.click("[data-buzz]");
  await cc.waitForSelector("[data-buzz]:not([disabled])");
  await cc.click("[data-buzz]");
  await host.waitForFunction(() => window.__host.st.queue.length === 2);
  await cc.waitForFunction(() => window.__play.st.queue.length === 2);
  assert.match(await cc.locator("[data-buzz]").innerText(), /อยู่คิวที่ 2/);
  assert.match(await host.locator("#status").innerText(), /คิวถัดไป: บี, ซี/);
  // A is wrong: team 1 is out, so B is skipped and C answers
  await host.click('[data-judge="0"]');
  await host.waitForFunction(() => window.__host.st.phase === "locked" && window.__host.st.players.find(p => p.id === window.__host.st.buzzer)?.name === "ซี");
  await b.waitForFunction(() => window.__play.st.out_teams.includes(1));
  assert.match(await b.locator("[data-buzz]").innerText(), /ทีมคุณตอบผิดแล้ว/);
  assert.equal(await b.locator("[data-buzz]").isDisabled(), true);
  await host.click('[data-judge="1"]');
  await host.waitForFunction(() => window.__host.st.phase === "reveal");
  assert.match(await host.locator("#board li.team").first().innerText(), /ทีมน้ำเงิน\s*100/);
  // the host moves A to team 2: points move with them
  const aId = await a.evaluate(() => window.__play.st.me);
  await host.selectOption(`[data-move="${aId}"]`, "2");
  await host.waitForFunction(id => window.__host.st.players.find(p => p.id === id).team === 2, aId);
  assert.match(await host.locator("#board li.team").first().innerText(), /ทีมน้ำเงิน\s*50/);
  await a.waitForFunction(() => window.__play.st.players.find(p => p.id === window.__play.st.me).team === 2);
  await host.click("[data-end]");
  await cc.waitForFunction(() => window.__play.st.phase === "end");
  assert.match(await cc.locator(".big-msg").innerText(), /ทีมคุณได้อันดับ 1/);
  for (const p of [host, a, b, cc]) assert.deepEqual(p.errors, []);
});

test("big screen: a wrong key shows nothing; a second device on the host's account controls the same room", async () => {
  const acct = await account();
  const one = await signedIn(acct.session);
  await one.goto(BASE + "/host.html");
  await one.waitForFunction(() => window.__host.st?.is_host, null, {timeout: 20000});
  const code = await one.locator("#code").innerText();
  const bad = await page();
  await bad.goto(`${BASE}/screen.html?room=${code}&key=wrong`);
  await bad.waitForSelector("text=ลิงก์จอใหญ่ไม่ถูกต้อง");
  assert.equal(await bad.locator(".ans").count(), 0);
  const two = await signedIn(acct.session); // e.g. the host's phone, signed in to the same Google account
  await two.goto(BASE + "/host.html");
  await two.waitForFunction(() => window.__host.st?.is_host, null, {timeout: 20000});
  assert.equal(await two.locator("#code").innerText(), code, "the second device picks up the same room");
  await two.click("[data-start]");
  await one.waitForFunction(() => window.__host.st.phase === "open", null, {timeout: 15000});
  for (const p of [one, two, bad]) assert.deepEqual(p.errors, []);
});

test("media links: YouTube ids and start times, and when the big screen plays, pauses and restarts", () => {
  assert.deepEqual(media.ytOf("https://youtu.be/abcdefghijk?t=1m23s"), {id: "abcdefghijk", t: 83});
  assert.deepEqual(media.ytOf("https://www.youtube.com/watch?v=abcdefghijk&t=90"), {id: "abcdefghijk", t: 90});
  assert.deepEqual(media.ytOf("https://music.youtube.com/watch?v=abcdefghijk"), {id: "abcdefghijk", t: 0});
  assert.deepEqual(media.ytOf("https://youtube.com/shorts/abcdefghijk"), {id: "abcdefghijk", t: 0});
  for (const u of ["https://files.example/song.mp3", "https://youtube.com/watch?v=short", "not a link"]) assert.equal(media.ytOf(u), null, u);
  const q = {p: "Q", au: "https://youtu.be/abcdefghijk"}, s = (phase, q_no = 1, media_seq = 0, question = q) => ({phase, q_no, media_seq, question});
  const plan = (a, b) => media.mediaPlan(a, b);
  assert.deepEqual(plan(null, s("open")), {load: true, key: 1, restart: false, run: "play"}, "a new question loads and plays");
  assert.deepEqual(plan(s("open"), s("locked")), {load: false, key: 1, restart: false, run: "pause"}, "a buzz pauses");
  assert.equal(plan(s("locked"), s("locked")).run, "pause", "a wrong answer passed down the queue stays paused");
  assert.equal(plan(s("locked"), s("open")).run, "play", "buzzing reopens: play on");
  assert.equal(plan(s("open"), s("reveal")).run, "play", "plays on at the reveal");
  assert.equal(plan(s("reveal"), s("reveal", 1, 1)).restart, true, "the host's replay restarts");
  assert.equal(plan(s("reveal", 1, 1), s("open", 2, 1)).load, true, "the next question replaces the media");
  assert.deepEqual(plan(s("reveal"), s("end")), {load: true, key: null, restart: false, run: "stop"}, "the end stops it");
  assert.equal(plan(null, s("count", 0, 0, null)).run, "stop", "nothing plays in the countdown");
});

// Fake media hosts for the big screen: a 1x1 picture, a second of silence and a YouTube API that records its calls.
const fakeMedia = async p => {
  const png = Buffer.from("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==", "base64");
  const n = 8000, wav = Buffer.alloc(44 + n * 2);
  wav.write("RIFF", 0); wav.writeUInt32LE(36 + n * 2, 4); wav.write("WAVEfmt ", 8); wav.writeUInt32LE(16, 16); wav.writeUInt16LE(1, 20); wav.writeUInt16LE(1, 22);
  wav.writeUInt32LE(8000, 24); wav.writeUInt32LE(16000, 28); wav.writeUInt16LE(2, 32); wav.writeUInt16LE(16, 34); wav.write("data", 36); wav.writeUInt32LE(n * 2, 40);
  await p.context().route("https://media.test/**", r => r.fulfill(r.request().url().endsWith(".png") ? {contentType: "image/png", body: png} : {contentType: "audio/wav", body: wav}));
  await p.context().route("https://www.youtube.com/iframe_api", r => r.fulfill({contentType: "text/javascript", body: `
    window.YT = {Player: class { constructor(el, o) { window.__yt = {o, calls: [], end: () => o.events.onStateChange({data: 0}), fail: c => o.events.onError({data: c})}; setTimeout(() => o.events.onReady({target: this})); }
      playVideo() { __yt.calls.push("play"); } pauseVideo() { __yt.calls.push("pause"); } seekTo(t) { __yt.calls.push("seek " + t); } destroy() { __yt.calls.push("destroy"); }
      setVolume(v) { __yt.volume = v; } mute() { __yt.muted = true; } unMute() { __yt.muted = false; } }};
    onYouTubeIframeAPIReady();`}));
};

test("picture/music round: the picture unblurs, music pauses on a buzz and plays at the reveal, phones get neither", async () => {
  const acct = await account();
  await acct.rpc("save_set", {p_id: null, p_title: "รอบภาพและเพลง", p_questions: [
    {kind: "open", prompt: "ภาพนี้จากเรื่องอะไร", answer: "เรื่องหนึ่ง", image: "https://media.test/pic.png", audio: "https://media.test/song.wav"},
    {kind: "open", prompt: "เพลงนี้จากเรื่องอะไร", answer: "เรื่องสอง", image: "https://media.test/pic.png", plain: true, audio: "https://youtu.be/abcdefghijk?t=30"}]});
  await acct.rpc("create_room", {}); // the account is shared with earlier tests: start from an empty room, which my_room() picks up
  const {host, a, screen} = await startShow(acct.session);
  await fakeMedia(screen);
  await screen.click("#snd"); // the venue taps once to allow sound
  await host.selectOption("#src", {label: "รอบภาพและเพลง (2 ข้อ)"});
  await host.click("[data-start]");
  await screen.waitForFunction(() => window.__screen.st.phase === "open" && window.__screen.st.q_no === 1, null, {timeout: 10000});
  const playing = () => screen.waitForFunction(() => document.querySelector("#media audio")?.paused === false);
  await playing();
  assert.equal(await screen.locator("#media.blur .pic img").count(), 1, "the picture starts blurred");
  assert.equal(await host.locator("img.thumb").count(), 1, "the host sees the picture");
  const pst = await a.evaluate(() => window.__play.st.question);
  assert.ok(!("img" in pst) && !("au" in pst), "the phone gets no links");

  await a.click("[data-buzz]");
  await screen.waitForFunction(() => window.__screen.st.phase === "locked");
  await screen.waitForFunction(() => document.querySelector("#media audio").paused && document.querySelector("#media").classList.contains("hold"));
  await host.click("[data-replay]");
  await screen.waitForFunction(() => window.__screen.st.media_seq === 1);
  assert.ok(await screen.evaluate(() => document.querySelector("#media audio").paused), "a replay while someone answers stays paused");
  await host.click('[data-judge="0"]');
  await screen.waitForFunction(() => window.__screen.st.phase === "open");
  await playing();
  await screen.evaluate(() => { const p = window.__screen.media.player, r = p.restart; window.__restarts = 0; p.restart = () => { window.__restarts++; r(); }; });
  await host.click("[data-replay]");
  await screen.waitForFunction(() => window.__restarts === 1);
  await playing();
  await host.click("[data-reveal]");
  await screen.waitForFunction(() => window.__screen.st.phase === "reveal" && document.querySelector("#media").classList.contains("rev"));
  await playing();

  await host.click("[data-next]");
  await screen.waitForFunction(() => window.__screen.st.q_no === 2 && window.__yt?.calls.includes("play"));
  assert.equal(await screen.locator("#media audio").count(), 0, "the last question's music is gone");
  assert.deepEqual([await screen.evaluate(() => window.__yt.o.videoId), await screen.evaluate(() => window.__yt.o.playerVars.start)], ["abcdefghijk", 30]);
  assert.equal(await screen.locator("#media.blur").count(), 0, "a plain picture is not blurred");
  assert.ok(await screen.locator(".tune .cover").isVisible(), "the video is covered");
  await a.click("[data-buzz]");
  await screen.waitForFunction(() => window.__yt.calls.at(-1) === "pause");
  await host.click("[data-reveal]");
  await screen.waitForFunction(() => window.__screen.st.phase === "reveal" && window.__yt.calls.at(-1) === "play");
  assert.ok(!(await screen.locator(".tune .cover").isVisible()), "the reveal uncovers the video");
  for (const p of [host, a, screen]) assert.deepEqual(p.errors, []);
});

// Music queue (CONTEXT: Music queue). The search function is faked: tests never call YouTube.
const fakeSearch = async p => {
  const png = Buffer.from("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==", "base64");
  await p.context().route("https://i.ytimg.com/**", r => r.fulfill({contentType: "image/png", body: png}));
  await p.context().route("**/functions/v1/yt-search", r => {
    if (r.request().method() === "OPTIONS") return r.fulfill({status: 200, headers: {"access-control-allow-origin": "*", "access-control-allow-headers": "*"}});
    const b = r.request().postDataJSON(), cors = {"access-control-allow-origin": "*"};
    if (b.url) return r.fulfill({headers: cors, contentType: "application/json", body: JSON.stringify({title: "Pasted song"})});
    if (b.q === "too many") return r.fulfill({status: 429, headers: cors, contentType: "application/json", body: '{"error":"search limit"}'});
    r.fulfill({headers: cors, contentType: "application/json", body: JSON.stringify({results: [1, 2, 3].map(i => ({video: `vid${i}aaaaaaa`.slice(0, 11), title: `${b.q} ${i}`, channel: "Ch"}))})});
  });
};
const guest = async (code, name) => {
  const g = await page();
  await fakeSearch(g);
  g.on("dialog", d => d.accept());
  await g.goto(`${BASE}/queue.html?q=${code}`);
  await g.fill("#nm", name);
  await g.click("#jf button");
  await g.waitForFunction(() => window.__queue.st);
  return g;
};
const find = async (g, q) => { await g.fill("#q", q); await g.click("#ff button"); };
const added = (g, title) => g.waitForFunction(t => document.getElementById("note").textContent.includes(t), title);

test("music queue: guests search and queue, the screen plays in order, the owner moves, skips and approves", async () => {
  const owner = await page();
  await fakeSearch(owner);
  owner.on("dialog", d => d.accept());
  await owner.goto(BASE + "/queue-host.html");
  await owner.waitForFunction(() => window.__owner.st?.screen_key);
  const code = await owner.evaluate(() => window.__owner.st.code);
  assert.match(code, /^[A-Z0-9]{5}$/);

  const screen = await page();
  await fakeMedia(screen); await fakeSearch(screen);
  await screen.goto(await owner.locator("#screenlink").getAttribute("href"));
  await screen.waitForFunction(() => window.__jscreen.st);
  assert.ok(await screen.locator("#idle").isVisible(), "an empty queue shows the big QR");
  await screen.click("#tap");

  // the landing page sends a 5-letter code to the guest page
  const a = await page();
  await fakeSearch(a);
  a.on("dialog", d => d.accept());
  await a.goto(BASE + "/index.html");
  await a.fill("#room", code);
  await a.press("#room", "Enter");
  await a.waitForURL(/queue\.html\?q=/);
  await a.fill("#nm", "Ann"); await a.click("#jf button");
  await a.waitForFunction(() => window.__queue.st);

  await find(a, "idol");
  await a.click('[data-add="vid1aaaaaaa"]');
  await screen.waitForFunction(() => window.__yt?.o.videoId === "vid1aaaaaaa" && window.__yt.calls.includes("play"));
  assert.ok(await screen.locator(".cut").count(), "a cut covers the change of song");
  await screen.waitForSelector("#np.on", {timeout: 5000}); // the now-playing circle follows the cut
  await find(a, "idol"); await a.click('[data-add="vid2aaaaaaa"]'); await added(a, "idol 2");
  await screen.waitForFunction(() => document.getElementById("tk").textContent.includes("Ann ขอเพลง: idol 2")); // the new-request strip
  await find(a, "idol"); await a.click('[data-add="vid3aaaaaaa"]'); await added(a, "idol 3");
  await find(a, "idol"); await a.click('[data-add="vid2aaaaaaa"]'); // a third waiting song is over the limit
  await a.waitForFunction(() => /ครบ 2 เพลง/.test(document.getElementById("note").textContent));

  const b = await guest(code, "Ben");
  await find(b, "idol"); await b.click('[data-add="vid2aaaaaaa"]'); // a duplicate: the dialog is accepted
  await b.waitForFunction(() => window.__queue.st.queue.length === 3);
  await find(b, "https://youtu.be/pastedaaaaa");
  await b.waitForFunction(() => window.__queue.st.queue.some(q => q.title === "Pasted song"));
  await find(b, "too many");
  await b.waitForFunction(() => /ค้นครบ 10 ครั้ง/.test(document.getElementById("note").textContent));

  // the owner moves Ben's pasted song to play next, then the screen's song ends
  await owner.waitForFunction(() => window.__owner.st.queue.length === 4);
  const pasted = await owner.evaluate(() => window.__owner.st.queue.find(q => q.title === "Pasted song").id);
  await owner.click(`[data-to="${pasted}"][data-i="0"]`);
  await owner.waitForFunction(() => window.__owner.st.queue[0].title === "Pasted song");
  await screen.evaluate(() => window.__yt.end());
  await screen.waitForFunction(() => window.__yt.o.videoId === "pastedaaaaa");
  await a.waitForFunction(() => window.__queue.st.playing?.title === "Pasted song");

  // a video that cannot be embedded is skipped; the owner skips too
  await screen.evaluate(() => window.__yt.fail(150));
  await screen.waitForFunction(() => window.__jscreen.st.playing?.title === "idol 2");
  await owner.waitForFunction(() => window.__owner.st.playing?.title === "idol 2");
  await owner.click("[data-skip]");
  await screen.waitForFunction(() => window.__jscreen.st.playing?.title === "idol 3");

  // approval mode: pending shows only to the owner and the guest who asked
  await owner.check("#approval");
  await owner.waitForFunction(() => window.__owner.st.approval);
  await find(a, "later"); await a.click('[data-add="vid1aaaaaaa"]');
  await a.waitForFunction(() => /รอเจ้าของคิวอนุมัติ/.test(document.getElementById("note").textContent));
  await owner.waitForFunction(() => window.__owner.st.queue.some(q => q.status === "pending"));
  assert.ok(!(await b.evaluate(() => window.__queue.st.queue.some(q => q.status === "pending"))), "other guests do not see it");
  await owner.click("[data-approve]");
  await b.waitForFunction(() => window.__queue.st.queue.some(q => q.title === "later 1"));

  // a guest removes their own song
  await b.waitForFunction(() => document.querySelector("#queue [data-del]"));
  const before = await b.evaluate(() => window.__queue.st.queue.length);
  await b.click("#queue [data-del]");
  await b.waitForFunction(n => window.__queue.st.queue.length === n - 1, before);

  await owner.click("[data-pause]");
  await screen.waitForFunction(() => window.__jscreen.st.paused && window.__yt.calls.at(-1) === "pause");

  // the owner's volume reaches the screen's player
  await owner.evaluate(() => { const v = document.getElementById("vol"); v.focus(); v.value = 30; v.dispatchEvent(new Event("change", {bubbles: true})); });
  await screen.waitForFunction(() => window.__yt.volume === 30 && window.__yt.muted === false);
  await owner.click("[data-mute]");
  await screen.waitForFunction(() => window.__yt.muted === true);
  await owner.waitForFunction(() => document.querySelector("[data-mute]").getAttribute("aria-pressed") === "true");

  // the owner's phone scans the host QR and controls the same queue; the key leaves the address bar
  const hostLink = await owner.evaluate(() => new URL(`queue-host.html?q=${__owner.st.code}&own=${__owner.st.host_key}`, location.href).href);
  const phone = await page();
  await phone.goto(hostLink);
  await phone.waitForFunction(code => window.__owner.st?.is_owner && window.__owner.st.code === code && location.search === "", await owner.evaluate(() => __owner.st.code));
  await phone.click("[data-pause]");
  await screen.waitForFunction(() => !window.__jscreen.st.paused);
  const stranger = await page();
  await stranger.goto(hostLink.replace(/own=\w+/, "own=wrong"));
  await stranger.waitForFunction(code => window.__owner.st && window.__owner.st.code !== code, await owner.evaluate(() => __owner.st.code));
  for (const p of [owner, screen, a, b, phone, stranger]) assert.deepEqual(p.errors, []);
});
