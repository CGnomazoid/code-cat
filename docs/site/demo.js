// The playground at the top: every pet on screen at once, drawn from the app's own frames.
// Each sheet is the same 8 x 15 atlas (tools/make-site-atlas.py): Aster's has her extra art, the others have stand-ins.
// Pets blink, wander, fidget, follow your pointer (Aster), purr when petted, and can be picked up and dropped.
// The buttons under it act on the pet you picked last. Everything is pretend: no microphone, no music, no permissions,
// and the purr only plays after "Sound" is turned on. One animation loop drives them all.
{
  const COLS = 8, ROWS = 15;
  const A = { idle: 0, wave: 1, jump: 2, sad: 3, runR: 4, runL: 5, lick: 6, yawn: 7, sleep: 8, petHead: 9, petChinBack: 10, bob: 11, gaze: 13 };
  const still = matchMedia("(prefers-reduced-motion: reduce)").matches;

  const stage = document.getElementById("stage");
  const bubble = document.getElementById("bubble"), phone = document.getElementById("phone"), bar = document.getElementById("bar");
  const soundBtn = document.getElementById("sound"), musicBtn = document.getElementById("music"), said = document.getElementById("said");
  const who = document.getElementById("who"), tricks = document.getElementById("tricks");

  const thoughts = [
    "I had a plan. Then I had a nap. The nap was better.", "I've been sitting very still. I think it's going well.",
    "Dinner is later. I've decided later should be now.", "I like them. Nobody needs to know that.",
    "My review of this corner: five stars. Would lie down again.", "I've been awake for nine minutes. I'm exhausted.",
    "I don't beg. I stand near food with hope.", "I'm not small. I'm far away.", "They call it the floor. I call it the big bed.",
    "I was brave today. There was a bag.", "Today I found out I have elbows.", "I tasted the plant again. Still plant.",
    "I was in the way first.", "They think they picked me. That's sweet.", "Safari gets both hands. I get one. We should talk.",
  ];

  const pets = [];
  let selected = null, musicOn = false, soundOn = false, purr = null, beat = 0;
  const W = () => stage.clientWidth, H = () => stage.clientHeight;
  const petSize = () => (W() < 560 ? 92 : W() < 900 ? 116 : 132);
  const many = () => (W() < 560 ? 4 : 6);
  const he = p => p.gender === "male";

  // ---------- drawing ----------
  function show(p, row, col) {
    row += Math.floor(col / COLS); col %= COLS;
    const w = p.el.clientWidth, h = p.el.clientHeight;
    if (p.r === row && p.c === col && p.w === w) return;
    p.r = row; p.c = col; p.w = w;
    p.el.style.backgroundSize = `${w * COLS}px ${h * ROWS}px`;
    p.el.style.backgroundPosition = `${-col * w}px ${-row * h}px`;
  }
  function place(p) { p.wrap.style.transform = `translate3d(${p.x.toFixed(1)}px, ${(-p.lift).toFixed(1)}px, 0)`; }
  const steps = (row, cols, ms) => cols.map(c => [row, c, ms]);
  function play(p, list, done) { p.queue = list.slice(); p.qt = 0; p.done = done || null; if (list.length) show(p, list[0][0], list[0][1]); }
  const busy = p => p.queue.length > 0;

  // ---------- making a pet ----------
  function add(def, x) {
    const wrap = document.createElement("div"); wrap.className = "actor";
    const el = document.createElement("div"); el.className = "pet"; el.tabIndex = 0; el.setAttribute("role", "button");
    el.style.backgroundImage = `url('${def.sheet}')`;
    const tag = document.createElement("span"); tag.className = "tag"; tag.textContent = def.name;
    wrap.append(el, tag); stage.appendChild(wrap);
    const p = { ...def, wrap, el, x, lift: 0, vy: 0, queue: [], qt: 0, done: null, state: "idle", next: 1 + Math.random() * 4, rc: 0, target: 0, gazeUntil: 0, zt: 0 };
    el.setAttribute("aria-label", `${p.name}. Click to pet ${he(p) ? "him" : "her"}. Drag to move ${he(p) ? "him" : "her"}.`);
    show(p, A.idle, 0); place(p); bind(p);
    pets.push(p);
    return p;
  }
  function spread() {
    const n = pets.length, w = petSize();
    pets.forEach((p, i) => { p.x = Math.max(0, Math.min(W() - w, (i + 0.5) / n * W() - w / 2 + (Math.random() - 0.5) * 20)); place(p); });
  }
  function resize() {
    stage.style.setProperty("--w", petSize() + "px");
    pets.forEach(p => { p.x = Math.max(0, Math.min(W() - petSize(), p.x)); p.w = -1; show(p, p.r, p.c); place(p); });
  }
  addEventListener("resize", resize);

  // ---------- picking which pet the buttons talk to ----------
  function select(p) {
    if (selected === p) return;
    selected?.wrap.classList.remove("selected");
    selected = p; p.wrap.classList.add("selected");
    who.textContent = p.name;
    tricks.setAttribute("aria-label", `Things to try with ${p.name}`);
    p.wrap.append(bubble, phone, bar);
    bubble.hidden = true; bar.hidden = true; hidePhone();
  }

  // ---------- what a pet does by itself ----------
  function idle(p) { if (musicOn && !still) { p.state = "music"; return; } p.state = "idle"; p.next = still ? Infinity : 2.5 + Math.random() * 4.5; show(p, A.idle, 0); }
  function decide(p) {
    const r = Math.random(), isAster = p.id === "aster";
    p.next = 3 + Math.random() * 5;
    if (r < 0.32) return play(p, steps(A.idle, [1, 2, 3, 4, 5, 6, 0], 110));
    if (r < 0.62) { // wander to an open spot
      const w = petSize(), room = W() - w;
      let t = Math.random() * room;
      for (let i = 0; i < 6 && pets.some(o => o !== p && Math.abs(o.x - t) < w * 0.7); i++) t = Math.random() * room;
      p.target = t; p.state = "walk"; p.rc = 0;
      return;
    }
    if (r < 0.8) return play(p, isAster
      ? (Math.random() < 0.5
        ? [...steps(A.lick, [0, 1, 2], 140), ...steps(A.lick, [3, 4, 3, 4, 3, 4], 180), ...steps(A.lick, [5, 6, 7], 140), [A.idle, 0, 10]]
        : [...steps(A.yawn, [0, 1, 2], 140), [A.yawn, 3, 260], [A.yawn, 4, 700], ...steps(A.yawn, [5, 6, 7], 150), [A.idle, 0, 10]])
      : [...steps(Math.random() < 0.5 ? A.lick : A.yawn, [0, 1, 2, 3, 4, 5, 6, 7], 160), [A.idle, 0, 10]]);
    if (r < 0.9) return play(p, [...steps(A.wave, [0, 1, 2, 3, 2, 3, 2, 1, 0], 140)]);
    // look over at a friend: a little hop toward them
    const friend = pets.filter(o => o !== p)[Math.floor(Math.random() * (pets.length - 1))];
    if (friend) play(p, [...steps(A.jump, [0, 1, 2, 3, 4], 100), [A.idle, 0, 10]]);
  }

  // ---------- the loop ----------
  let last = performance.now();
  function tick(now) {
    const dt = Math.min(now - last, 60); last = now;
    beat += dt;
    for (const p of pets) {
      // queued frames
      if (busy(p)) {
        p.qt += dt;
        let moved = false;
        while (p.queue.length && p.qt >= p.queue[0][2]) { p.qt -= p.queue[0][2]; p.queue.shift(); moved = true; }
        if (!p.queue.length) { const d = p.done; p.done = null; d ? d() : (p.state === "idle" || p.state === "busy") && idle(p); }
        else if (moved) show(p, p.queue[0][0], p.queue[0][1]);
        if (busy(p)) continue;
      }
      if (p.state === "walk") {
        const speed = petSize() * 1.3 / 1000, go = Math.min(Math.abs(p.target - p.x), speed * dt);
        const right = p.target > p.x;
        p.x += right ? go : -go; place(p);
        p.rc += dt / 80; show(p, right ? A.runR : A.runL, Math.floor(p.rc) % 8);
        if (Math.abs(p.target - p.x) < 0.5) { idle(p); if (p.then) { const t = p.then; p.then = null; t(); } }
      } else if (p.state === "falling") {
        p.vy += 0.0032 * dt; p.lift = Math.max(0, p.lift - p.vy * dt); place(p);
        if (p.lift === 0) { p.state = "busy"; play(p, [...steps(A.jump, [3, 4], 90), [A.idle, 0, 10]]); }
      } else if (p.state === "music") {
        show(p, A.bob, Math.floor(beat / (1150 / 16)) % 16);
      } else if (p.state === "asleep") {
        if (p.id !== "aster") show(p, A.sleep, Math.floor(beat / 220) % 8);
        p.zt -= dt; if (p.zt <= 0) { puff(p, "zzz", "z"); p.zt = 1200; }
      } else if (p.state === "idle") {
        if (now < p.gazeUntil) continue;
        if (p.gazeUntil) { p.gazeUntil = 0; show(p, A.idle, 0); }
        p.next -= dt / 1000;
        if (p.next <= 0) decide(p);
      }
    }
    requestAnimationFrame(tick);
  }

  // Aster's eyes follow your pointer while she's sitting.
  addEventListener("pointermove", e => {
    const p = pets.find(q => q.id === "aster");
    if (!p || p.state !== "idle" || busy(p) || e.target === p.el) return;
    const r = p.el.getBoundingClientRect(), dx = e.clientX - (r.left + r.width / 2), dy = e.clientY - (r.top + r.height * 0.35);
    if (Math.hypot(dx, dy) < r.width * 0.6 || Math.hypot(dx, dy) > 700) return;
    show(p, A.gaze, (Math.round(Math.atan2(dx, -dy) / (2 * Math.PI) * 16) + 16) % 16);
    p.gazeUntil = performance.now() + 1300;
  }, { passive: true });

  // ---------- petting and carrying ----------
  const zones = { head: [A.petHead, [0, 1, 4, 5]], cheek: [A.petHead, [2, 3, 6, 7]], chin: [A.petChinBack, [0, 1, 2, 3]], back: [A.petChinBack, [4, 5, 6, 7]] };
  function zoneAt(p, e) {
    const r = p.el.getBoundingClientRect(), fx = (e.clientX - r.left) / r.width - 0.5, fy = (e.clientY - r.top) / r.height;
    return fy < 0.4 ? "head" : fy < 0.58 ? (Math.abs(fx) > 0.13 ? "cheek" : "chin") : "back";
  }
  function bind(p) {
    p.el.addEventListener("pointerdown", e => {
      e.preventDefault();
      select(p);
      p.el.setPointerCapture(e.pointerId);
      const r = p.el.getBoundingClientRect();
      p.rub = { x: e.clientX, y: e.clientY, travel: 0, step: 0, moved: 0, zone: zoneAt(p, e), box: r, carry: false, dx: e.clientX - r.left, dy: e.clientY - r.top, petting: false };
    });
    p.el.addEventListener("pointermove", e => {
      const rub = p.rub; if (!rub) return;
      const d = Math.hypot(e.clientX - rub.x, e.clientY - rub.y);
      rub.x = e.clientX; rub.y = e.clientY; rub.moved += d; rub.travel += d;
      const b = rub.box, outside = e.clientX < b.left - 16 || e.clientX > b.right + 16 || e.clientY < b.top - 16 || e.clientY > b.bottom + 16;
      if (!rub.carry && outside && p.state !== "asleep") { rub.carry = true; stopPetting(p); p.queue = []; p.state = "held"; p.wrap.classList.add("held"); }
      if (rub.carry) {
        const s = stage.getBoundingClientRect(), w = p.el.clientWidth, h = p.el.clientHeight;
        p.x = Math.max(-w * 0.2, Math.min(W() - w * 0.8, e.clientX - s.left - rub.dx));
        p.lift = Math.max(0, Math.min(H() - h - 10, (s.bottom - 18) - (e.clientY - rub.dy + h)));
        place(p); show(p, A.jump, 2);
        return;
      }
      if (rub.moved < 6 || p.state === "asleep") return;
      if (!rub.petting) startPetting(p);
      const z = zoneAt(p, e);
      if (z !== rub.zone) { rub.zone = z; rub.step = 0; }
      if (rub.travel > 16) { rub.travel = 0; rub.step++; }
      strokeFrame(p, rub.zone, rub.step);
    });
    const letGo = () => {
      const rub = p.rub; if (!rub) return;
      p.rub = null;
      if (rub.carry) { p.wrap.classList.remove("held"); if (p.lift > 0) { p.state = "falling"; p.vy = 0; } else idle(p); return; }
      if (p.state === "asleep") return wake(p);
      if (rub.moved < 6) return pat(p, rub.zone);
      stopPetting(p); p.state = "busy"; play(p, [[A.idle, 2, 500], [A.idle, 1, 120], [A.idle, 0, 10]]);
    };
    p.el.addEventListener("pointerup", letGo);
    p.el.addEventListener("pointercancel", letGo);
    p.el.addEventListener("keydown", e => {
      if (e.key !== "Enter" && e.key !== " ") return;
      e.preventDefault(); select(p);
      if (p.state === "asleep") return wake(p);
      pat(p, "head");
    });
    p.el.addEventListener("focus", () => select(p));
  }
  // Aster has hand art; the others close their eyes and enjoy it.
  function strokeFrame(p, zone, step) {
    if (p.id === "aster") { const [row, cols] = zones[zone]; show(p, row, cols[step % cols.length]); }
    else show(p, A.petHead, 0);
  }
  function pat(p, zone) {
    stopMusicFor(p);
    p.state = "busy"; startPetting(p);
    const list = p.id === "aster" ? (([row, cols]) => [...cols.slice(0, 2), ...cols.slice(0, 2), ...cols.slice(0, 2)].map(c => [row, c, 260]))(zones[zone])
                                  : [[A.petHead, 0, 1300], [A.jump, 3, 120]];
    play(p, [...list, [A.idle, 2, 450], [A.idle, 0, 10]], () => { stopPetting(p); idle(p); });
  }

  // The purr: little words float up, and the sound plays only if you turned it on.
  function startPetting(p) {
    if (p.rub) p.rub.petting = true;
    p.state = p.state === "held" ? "held" : "busy";
    p.queue = []; clearInterval(p.purrTimer);
    puff(p, "purr", "purr");
    p.purrTimer = setInterval(() => puff(p, "purr", Math.random() < 0.35 ? "♥" : "purr"), 800);
    if (soundOn) {
      purr = purr || Object.assign(new Audio("site/purr.mp3"), { loop: true, volume: 0.55 });
      purr.currentTime = 0; purr.play().catch(() => {});
    }
  }
  function stopPetting(p) { clearInterval(p.purrTimer); p.purrTimer = 0; if (!pets.some(q => q.purrTimer)) purr?.pause(); }
  soundBtn.addEventListener("click", () => {
    soundOn = !soundOn;
    soundBtn.setAttribute("aria-pressed", soundOn);
    soundBtn.querySelector("span").textContent = soundOn ? "Sound on" : "Sound off";
    if (!soundOn) purr?.pause();
  });

  function puff(p, kind, text) {
    const s = document.createElement("span");
    s.className = "puff " + kind; s.textContent = text;
    s.style.left = 35 + Math.random() * 35 + "%";
    p.wrap.appendChild(s);
    setTimeout(() => s.remove(), 1600);
  }

  // ---------- the buttons ----------
  // Music: everyone bobs to the same pretend beat, the head bob the app draws.
  let noteTimer = 0;
  function setMusic(on) {
    musicOn = on; musicBtn.setAttribute("aria-pressed", on);
    clearInterval(noteTimer);
    pets.forEach(p => {
      if (on && (p.state === "idle" || p.state === "walk")) { p.queue = []; p.state = "music"; }
      else if (!on && p.state === "music") idle(p);
    });
    if (on) { beat = 0; noteTimer = setInterval(() => { const ps = pets.filter(p => p.state === "music"); ps.length && puff(ps[Math.floor(Math.random() * ps.length)], "note", Math.random() < 0.5 ? "♪" : "♫"); }, 450); }
  }
  function stopMusicFor(p) { if (p.state === "music") p.state = "busy"; }
  musicBtn.addEventListener("click", () => setMusic(!musicOn));

  let bubbleTimer = 0;
  function say(text, ms = 4800) {
    bubble.textContent = text; said.textContent = text; bubble.hidden = false;
    // keep the bubble on screen near the edges
    bubble.style.translate = "-50% 0";
    const r = bubble.getBoundingClientRect(), over = Math.min(0, innerWidth - 8 - r.right) + Math.max(0, 8 - r.left);
    if (over) bubble.style.translate = `calc(-50% + ${over}px) 0`;
    clearTimeout(bubbleTimer); bubbleTimer = setTimeout(() => (bubble.hidden = true), ms);
  }
  let lastThought = -1;
  function think() { let i; do { i = Math.floor(Math.random() * thoughts.length); } while (i === lastThought); lastThought = i; say(thoughts[i]); }

  let phoneTimer = 0, phoneEnd = 0;
  function showPhone() {
    phone.hidden = false; let n = 0;
    clearInterval(phoneTimer); clearTimeout(phoneEnd);
    phoneTimer = setInterval(() => (phone.style.backgroundPositionX = `${-(n++ % 4) * 100 / 3}%`), still ? 600 : 220);
    phoneEnd = setTimeout(hidePhone, 6500);
  }
  function hidePhone() { clearInterval(phoneTimer); clearTimeout(phoneEnd); phone.hidden = true; }

  function status(text, kind, ms = 3200) {
    bar.textContent = text; bar.className = "bar " + kind; bar.hidden = false;
    clearTimeout(bar.t); bar.t = setTimeout(() => (bar.hidden = true), ms);
  }

  function nap(p) {
    stopMusicFor(p); p.state = "busy";
    if (p.id === "aster") play(p, steps(A.sleep, [0, 1, 2, 3, 4, 5, 6, 7], 170), () => { p.state = "asleep"; p.zt = 0; show(p, A.sleep, 7); });
    else { p.state = "asleep"; p.zt = 0; }
  }
  function wake(p) {
    p.state = "busy";
    play(p, p.id === "aster"
      ? [...steps(A.sleep, [6, 4, 2, 1, 0], 90), ...steps(A.yawn, [2, 3], 160), [A.yawn, 4, 500], ...steps(A.yawn, [5, 6, 7], 120), [A.idle, 0, 10]]
      : [...steps(A.jump, [0, 1, 2, 3, 4], 100), [A.idle, 0, 10]]);
  }
  // A pet asleep or bobbing stops for whatever you press next.
  const ready = p => { if (p.state === "asleep") { wake(p); return false; } stopMusicFor(p); p.state = "busy"; return true; };

  const actions = {
    ask: p => { if (ready(p)) play(p, [...steps(A.wave, [0, 1, 2, 3, 2, 1], 130), [A.idle, 0, 200]]); say(window.codeCatBrain ? window.codeCatBrain() : "Opening Claude…", 3200); },
    think: p => { if (p.state === "asleep") wake(p); think(); },
    call: p => { if (ready(p)) play(p, [[p.id === "aster" ? A.gaze : A.idle, p.id === "aster" ? 6 : 0, 3000], [A.idle, 0, 3000]]); showPhone(); },
    done: p => { status("Claude Code finished", "good"); if (ready(p)) play(p, [...steps(A.jump, [0, 1, 2, 3, 4], 100), ...steps(A.jump, [0, 1, 2, 3, 4], 100), [A.idle, 0, 300]]); },
    failed: p => { status("Claude Code failed", "bad"); if (ready(p)) play(p, [...steps(A.sad, [0, 1, 2, 3, 4, 5, 6, 7], 150), [A.sad, 7, 1400], [A.idle, 0, 200]]); },
    needs: p => { status("Claude Code needs you", "needs", 4200); if (ready(p)) play(p, [...steps(A.wave, [0, 1, 2, 3, 2, 3, 2, 1], 150), [A.idle, 0, 300]]); },
    nap: p => (p.state === "asleep" ? wake(p) : nap(p)),
  };
  document.querySelectorAll("[data-act]").forEach(b => b.addEventListener("click", () => selected && actions[b.dataset.act](selected)));

  // "Play with" in Meet the pets: picks that pet here, swapping it in on small screens where not everyone fits.
  window.codeCatSelect = id => {
    let p = pets.find(q => q.id === id);
    if (!p) {
      const def = roster.find(d => d.id === id); if (!def) return;
      const out = pets.filter(q => q.id !== "aster" && q !== selected).pop() || pets[pets.length - 1];
      const x = out.x; out.wrap.remove(); pets.splice(pets.indexOf(out), 1);
      p = add(def, x);
    }
    select(p);
    if (ready(p)) play(p, [...steps(A.wave, [0, 1, 2, 3, 2, 1], 140), [A.idle, 0, 10]]);
  };

  // ---------- start ----------
  const roster = [{ id: "aster", name: "Aster", gender: "female", sheet: "site/aster.webp" }];
  stage.style.setProperty("--w", petSize() + "px");
  select(add(roster[0], (W() - petSize()) / 2));
  stage.classList.add("live");
  requestAnimationFrame(tick);
  fetch("pets/pets.json").then(r => (r.ok ? r.json() : {})).then(data => {
    Object.entries(data || {}).forEach(([id, p]) => {
      if (/^[a-z0-9-]+$/.test(id) && p.name) roster.push({ id, name: String(p.name), gender: p.gender === "male" ? "male" : "female", sheet: `site/pets/${id}.webp` });
    });
    roster.slice(1, many()).forEach(d => add(d, 0));
    // Aster in the middle, the others around her.
    const order = [...pets.slice(1)]; order.splice(Math.floor(order.length / 2), 0, pets[0]);
    pets.length = 0; pets.push(...order);
    spread();
  }).catch(() => {});
}
