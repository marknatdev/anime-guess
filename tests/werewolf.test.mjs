// The werewolf moderator's notes. Needs no Supabase. Run: node --test tests/werewolf.test.mjs
import {test, before, after} from "node:test";
import assert from "node:assert/strict";
import {spawn} from "node:child_process";
import {chromium} from "playwright";

const BASE = "http://localhost:5181";
let server, browser;
before(async () => {
  server = spawn(process.execPath, ["tools/serve.mjs", "5181"], {stdio: "ignore"});
  browser = await chromium.launch({channel: process.env.PW_CHANNEL || "chrome"});
  for (let i = 0; i < 50; i++) try { await fetch(BASE); break } catch { await new Promise(r => setTimeout(r, 100)) }
});
after(async () => { await browser?.close(); server?.kill(); });

const EVIL = "<img src=x onerror=boom()>"; // 24 characters is the longest name kept
const open = async (list = ["เอ", "บี", "ซี", "ดี", "อี", "เอฟ", "จี", EVIL]) => {
  const p = await (await browser.newContext({viewport: {width: 360, height: 740}, reducedMotion: "reduce"})).newPage();
  p.errors = [];
  p.on("pageerror", e => p.errors.push(String(e)));
  await p.goto(BASE + "/werewolf.html");
  await p.fill("#names", list.join("\n"));
  return p;
};
const title = p => p.locator("#title").innerText();
const next = p => p.click("#fwd");
const fits = async p => assert.ok(await p.evaluate(() => document.documentElement.scrollWidth <= innerWidth), "no sideways scroll at 360px");

test("setup: refuses repeated names and too few players, and counts villagers", async () => {
  const p = await open(["เอ", "เอ", "บี", "ซี"]);
  assert.match(await p.locator("#counts").innerText(), /ผู้เล่น 4 คน · ชาวบ้าน 0 คน/); // 2 wolves, seer, bodyguard
  await p.click("#setup [type=submit]");
  assert.match(await p.locator("#err").innerText(), /"เอ" ซ้ำ/);
  await p.fill("#names", "เอ\nบี\n\n ซี ");
  await p.click("#setup [type=submit]");
  assert.match(await p.locator("#err").innerText(), /ผู้เล่น 3 คน น้อยกว่า/);
  await p.fill("#wolves", "1");
  await p.click("#setup [type=submit]");
  assert.match(await title(p), /คืนที่ 1 · หลับตา/);
  assert.deepEqual(p.errors, []);
});

test("a game: wake order, script, notes that change nobody's status, reload, and a dead role still called", async () => {
  const p = await open();
  for (const r of ["witch", "cupid", "jester"]) await p.click("#on-" + r);
  await fits(p);
  await p.click("#setup [type=submit]");
  assert.deepEqual(await p.locator(".order li").allInnerTexts(), ["หลับตา", "คิวปิด", "บอดี้การ์ด", "หมาป่า", "แม่มด", "หมอดู", "เช้า"]);
  assert.ok(await p.locator("#back").isDisabled());

  await next(p);
  assert.match(await p.locator(".say").innerText(), /คิวปิดลืมตา/);
  for (const i of [0, 1, 2]) await p.click("#pick-love-" + i);
  assert.match(await p.locator("#notes").innerText(), /คู่รัก: บี, ซี/, "a third lover replaces the first");
  await next(p); await next(p);
  assert.match(await title(p), /หมาป่า/);
  await p.click("#holder-0"); await p.click("#holder-3");
  assert.equal(await p.inputValue("#role-3"), "wolf");
  await p.click("#pick-wolf-1");
  await fits(p);

  await p.reload();
  assert.match(await title(p), /คืนที่ 1 · หมาป่า/, "a reload keeps the step");
  assert.equal(await p.getAttribute("#pick-wolf-1", "aria-pressed"), "true");
  await next(p);
  assert.match(await p.locator("#bitten").innerText(), /บี/, "the witch step names the victim");
  await p.click("#pick-heal-1"); await p.click("#pick-poison-7");
  await next(p);
  assert.match(await p.locator("#pick-seer-0").innerText(), /หมาป่า/, "the seer step shows the role to answer with");
  await next(p);
  assert.match(await title(p), /กลางวันที่ 1/);
  assert.match(await p.locator("#notes").innerText(), /หมาป่ากัด: บี[\s\S]*แม่มดช่วย: บี[\s\S]*แม่มดวางยา: <img/);
  assert.match(await p.locator("#app").innerText(), /ยังอยู่ 8\/8/, "notes never kill anyone");
  assert.equal(await p.locator("#app img").count(), 0, "a name is text, not HTML");

  for (const i of [0, 3]) await p.click("#life-" + i);
  assert.match(await p.locator("#app").innerText(), /ยังอยู่ 6\/8/);
  await p.click("#life-3"); await p.click("#life-3"); // undo and redo
  await fits(p);
  await next(p);
  assert.match(await title(p), /คืนที่ 2/);
  assert.ok(!(await p.locator(".order").innerText()).includes("คิวปิด"), "cupid wakes on the first night only");
  await next(p); await next(p);
  assert.match(await title(p), /หมาป่า/, "a role whose holders are dead is still called");
  assert.ok(await p.locator("#gone").isVisible());

  for (let i = 0; i < 3; i++) await p.click("#back");
  assert.match(await title(p), /กลางวันที่ 1/, "back crosses into the day before");
  p.once("dialog", d => d.dismiss());
  await p.click("[data-new]");
  assert.match(await title(p), /กลางวันที่ 1/, "cancelling keeps the game");
  p.once("dialog", d => d.accept());
  await p.click("[data-new]");
  assert.match(await p.inputValue("#names"), /^เอ\nบี\n/, "names stay for the next game");
  assert.deepEqual(p.errors, []);
});
