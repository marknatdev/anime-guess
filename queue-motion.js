// Motion for the music queue pages (docs/adr/0009). Pages re-render with innerHTML, so motion runs only on
// change: snap() the list before a render, flip() after it. With prefers-reduced-motion, moves are instant
// and entries and exits are a short fade.
const motion = (() => {
  const mq = matchMedia("(prefers-reduced-motion: reduce)");
  const calm = () => mq.matches;
  const spring = "cubic-bezier(.2,1.3,.4,1)";
  const wait = ms => new Promise(r => setTimeout(r, ms));
  const done = a => a.finished.catch(() => {});
  // where each keyed row of a list is now; null when the list is not on the page (first render: no motion)
  const snap = root => root ? new Map([...root.querySelectorAll("[data-id]")].map(el => [el.dataset.id, el.getBoundingClientRect().top])) : null;
  // a highlighter swept left to right across a row with a background gradient
  const sweep = el => el.animate([{backgroundSize: "0% 100%"}, {backgroundSize: "100% 100%"}], {duration: calm() ? 1 : 600, easing: "ease-out"});
  // after a render: rows that moved slide from where they were, new rows drop in
  const flip = (before, root, onEnter) => {
    if (!before || !root) return;
    root.querySelectorAll("[data-id]").forEach(el => {
      const top = before.get(el.dataset.id);
      if (top === undefined) {
        el.animate(calm() ? [{opacity: 0}, {opacity: 1}] : [{opacity: 0, transform: "translateY(-12px) scale(.97)"}, {opacity: 1, transform: "none"}],
          {duration: calm() ? 200 : 360, easing: spring});
        if (el.classList.contains("mine")) sweep(el);
        (onEnter==null?void 0:onEnter(el));
        return;
      }
      const dy = top - el.getBoundingClientRect().top;
      if (dy && !calm()) el.animate([{transform: `translateY(${dy}px)`}, {transform: "none"}], {duration: 320, easing: spring});
    });
  };
  // a pen tick drawn on a button; resolves when it is done
  const TICK = `<svg class="tick" viewBox="0 0 24 24" aria-hidden="true"><path d="M4 13l5 5L20 6"/></svg><span class="vh">เรียบร้อย</span>`;
  const tick = btn => {
    if (!btn) return Promise.resolve();
    btn.disabled = true;
    btn.innerHTML = TICK;
    return wait(calm() ? 120 : 420);
  };
  // a row leaving: "strike" crosses it out and folds it away, "slide" throws it off to the left
  const out = async (el, kind) => {
    if (!el) return;
    if (calm()) return done(el.animate([{opacity: 1}, {opacity: 0}], {duration: 150, fill: "forwards"}));
    if (kind === "strike") {
      el.classList.add("struck");
      await wait(220);
      return done(el.animate([{height: el.offsetHeight + "px", opacity: 1}, {height: "0px", opacity: 0, paddingTop: 0, paddingBottom: 0, borderWidth: 0}],
        {duration: 220, easing: "ease-in", fill: "forwards"}));
    }
    return done(el.animate([{transform: "none", opacity: 1}, {transform: "translateX(-60%) rotate(-4deg)", opacity: 0}], {duration: 280, easing: "ease-in", fill: "forwards"}));
  };
  // a count that went up
  const pop = el => (el==null?void 0:el.animate(calm() ? [{opacity: .3}, {opacity: 1}] : [{transform: "scale(.4)"}, {transform: "scale(1.2)"}, {transform: "none"}], {duration: 360, easing: spring}));
  // search results written in one line at a time, all in by 0.5 s
  const stagger = root => (root==null?void 0:root.querySelectorAll("li").forEach((el, i) => el.animate(
    calm() ? [{opacity: 0}, {opacity: 1}] : [{opacity: 0, transform: "translateY(8px)"}, {opacity: 1, transform: "none"}],
    {duration: 200, delay: Math.min(i * 40, 300), easing: "ease-out", fill: "backwards"})));
  return {calm, wait, snap, flip, sweep, TICK, tick, out, pop, stagger};
})();
