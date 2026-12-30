// Small touches: sections and cards fade up as they come into view, and each feature card's little Astra
// plays her move while you hover it (or once when it scrolls in, on touch screens).
{
  const still = matchMedia("(prefers-reduced-motion: reduce)").matches;

  // Fade-ins. Cards in a row arrive one after another.
  const targets = [...document.querySelectorAll("main > section > h2, .launch video, main > section > p, .talk, .features li, .pets li, .make, .desk, .split > *, .note, .treats-wrap")];
  targets.forEach(el => {
    el.classList.add("reveal");
    const sibs = el.parentElement ? [...el.parentElement.children].filter(c => c.matches("li")) : [];
    if (sibs.length) el.style.setProperty("--delay", `${(sibs.indexOf(el) % 3) * 0.08}s`);
  });
  if (still || !("IntersectionObserver" in window)) targets.forEach(el => el.classList.add("in"));
  else {
    const io = new IntersectionObserver(seen => seen.forEach(e => { if (e.isIntersecting) { e.target.classList.add("in"); io.unobserve(e.target); } }), { rootMargin: "0px 0px -8% 0px" });
    targets.forEach(el => io.observe(el));
    // Cards added later (Meet the pets) get the same treatment.
    new MutationObserver(list => list.forEach(m => m.addedNodes.forEach(n => {
      if (n.nodeType === 1 && n.matches(".pets li")) { n.classList.add("reveal"); io.observe(n); }
    }))).observe(document.getElementById("pet-list"), { childList: true });
  }

  // Feature card sprites, from the same atlas as the playground: 8 columns x 15 rows.
  document.querySelectorAll(".feat-pet").forEach(el => {
    const row = +el.dataset.row, cols = el.dataset.cols.split(",").map(Number), ms = +el.dataset.ms || 120;
    const card = el.closest("li, .make");
    let t = 0, i = 0;
    const show = c => {
      const w = el.clientWidth, h = el.clientHeight, r = row + Math.floor(c / 8);
      el.style.backgroundSize = `${w * 8}px ${h * 15}px`;
      el.style.backgroundPosition = `${-(c % 8) * w}px ${-r * h}px`;
    };
    show(cols[0]);
    // Some of them say something: a bubble pops up beside her, with the next line each time.
    const lines = el.dataset.says ? el.dataset.says.split("|") : [], says = document.createElement("span");
    let line = 0;
    says.className = "feat-says"; says.setAttribute("aria-hidden", "true");
    if (lines.length) { says.textContent = lines[0]; el.after(says); }
    const speak = on => {
      if (on && lines.length && !says.classList.contains("on")) says.textContent = lines[line++ % lines.length];
      says.classList.toggle("on", on);
    };
    if (still) { if ("chatty" in el.dataset) speak(true); return; }
    const go = () => { speak(true); clearInterval(t); t = setInterval(() => show(cols[++i % cols.length]), ms); };
    const halt = () => { speak(false); clearInterval(t); i = 0; show(cols[0]); };
    card.addEventListener("pointerenter", go);
    card.addEventListener("pointerleave", halt);
    if ("chatty" in el.dataset && "IntersectionObserver" in window) { // thoughts just come to her, while she's on screen
      let think = 0;
      const thought = () => { if (card.matches(":hover")) return; go(); setTimeout(() => { if (!card.matches(":hover")) halt(); }, 3400); };
      new IntersectionObserver(seen => { clearInterval(think); if (seen.at(-1).isIntersecting) { thought(); think = setInterval(thought, 5200); } }, { threshold: 0.6 }).observe(card);
    } else if (matchMedia("(hover: none)").matches) { // phones: play a few loops when it scrolls in
      new IntersectionObserver((seen, o) => { if (seen[0].isIntersecting) { o.disconnect(); go(); setTimeout(halt, cols.length * ms * 3); } }, { threshold: 0.6 }).observe(card);
    }
  });
}
