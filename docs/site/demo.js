// The homepage demo: Aster drawn from the app's own frames (aster.webp, made by the 8 x 15 atlas below).
// Everything here is pretend. No microphone, no music, no permissions. The purr only plays after "Sound" is turned on.
{
  const COLS = 8, ROWS = 15;
  const A = { idle: 0, wave: 1, jump: 2, sad: 3, runR: 4, runL: 5, lick: 6, yawn: 7, sleep: 8, petHead: 9, petChinBack: 10, bob: 11, gaze: 13 };
  const still = matchMedia("(prefers-reduced-motion: reduce)").matches;

  const stage = document.getElementById("stage");
  const actor = document.getElementById("actor");
  const pet = document.getElementById("pet");
  const bubble = document.getElementById("bubble");
  const phone = document.getElementById("phone");
  const bar = document.getElementById("bar");
  const yarn = document.getElementById("yarn");
  const soundBtn = document.getElementById("sound");
  const musicBtn = document.getElementById("music");
  const said = document.getElementById("said");

  const thoughts = [
    "I had a plan. Then I had a nap. The nap was better.", "I've been sitting very still. I think it's going well.",
    "Dinner is later. I've decided later should be now.", "I like them. Nobody needs to know that.",
    "My review of this corner: five stars. Would lie down again.", "I've been awake for nine minutes. I'm exhausted.",
    "I don't beg. I stand near food with hope.", "I'm not small. I'm far away.", "They call it the floor. I call it the big bed.",
    "I was brave today. There was a bag.", "Today I found out I have elbows.", "I tasted the plant again. Still plant.",
    "I was in the way first.", "They think they picked me. That's sweet.", "Safari gets both hands. I get one. We should talk.",
    "I'm not jealous of Safari. I'm just sitting closer.",
  ];

  let mode = "idle", timer = 0, x = 0, frame = [A.idle, 0], lastMove = performance.now(), gazeUntil = 0;
  let purr = null, soundOn = false, hasGaze = true, petName = "Aster";

  // Shows one cell of the atlas. Bob and gaze run on into the next row.
  function show(row, col) {
    row += Math.floor(col / COLS); col %= COLS;
    frame = [row, col];
    const w = pet.clientWidth, h = pet.clientHeight;
    pet.style.backgroundSize = `${w * COLS}px ${h * ROWS}px`;
    pet.style.backgroundPosition = `${-col * w}px ${-row * h}px`;
  }
  addEventListener("resize", () => show(...frame));

  function stop() { clearTimeout(timer); timer = 0; }
  // Plays [row, col, ms] steps in order, then calls done.
  function play(steps, done) {
    stop();
    let i = 0;
    const next = () => {
      if (i >= steps.length) { timer = 0; done && done(); return; }
      const [r, c, ms] = steps[i++];
      show(r, c);
      timer = setTimeout(next, ms);
    };
    next();
  }
  const run = (row, cols, ms) => cols.map(c => [row, c, ms]);

  // Sitting: blinks now and then, and licks a paw or yawns if left alone.
  function idle() {
    mode = "idle";
    show(A.idle, 0);
    const wait = 2600 + Math.random() * 2600;
    timer = setTimeout(() => {
      if (mode !== "idle") return;
      const alone = performance.now() - lastMove > 9000;
      if (alone && !still && Math.random() < 0.5) {
        const lick = Math.random() < 0.5;
        play(lick ? [...run(A.lick, [0, 1, 2], 140), ...run(A.lick, [3, 4, 3, 4, 3, 4], 180), ...run(A.lick, [5, 6, 7], 140)]
                  : [...run(A.yawn, [0, 1, 2], 140), [A.yawn, 3, 260], [A.yawn, 4, 700], ...run(A.yawn, [5, 6, 7], 150)], idle);
      } else {
        play(run(A.idle, [1, 2, 3, 4, 5, 6], 110), idle);
      }
    }, wait);
  }

  // Busy with something you pressed: music, petting, yarn and the rest stop each other.
  function begin(m) {
    stop();
    if (mode === "yarn") { // called away mid-chase: back to her spot
      x = 0; actor.style.transform = "";
      yarn.getAnimations().forEach(a => a.cancel()); yarn.hidden = true;
    }
    if (mode === "music" && m !== "music") setMusic(false);
    if (m !== "petting") stopPurr();
    mode = m;
  }

  // Her eyes follow your pointer while she's sitting.
  addEventListener("pointermove", e => {
    lastMove = performance.now();
    if (mode !== "idle" || e.target === pet || !hasGaze) return;
    const r = pet.getBoundingClientRect(), cx = r.left + r.width / 2, cy = r.top + r.height * 0.35;
    const dx = e.clientX - cx, dy = e.clientY - cy;
    if (Math.hypot(dx, dy) < r.width * 0.6) return;
    const dir = (Math.round(Math.atan2(dx, -dy) / (2 * Math.PI) * 16) + 16) % 16;
    stop();
    show(A.gaze, dir);
    gazeUntil = performance.now() + 1400;
    timer = setTimeout(function back() {
      if (mode !== "idle") return;
      if (performance.now() < gazeUntil) { timer = setTimeout(back, 200); return; }
      idle();
    }, 1400);
  });

  // Petting: rub her head, cheeks, chin or back. Each little stretch of rubbing moves the hand along.
  const zones = { head: [A.petHead, [0, 1, 4, 5]], cheek: [A.petHead, [2, 3, 6, 7]], chin: [A.petChinBack, [0, 1, 2, 3]], back: [A.petChinBack, [4, 5, 6, 7]] };
  function zoneAt(e) {
    const r = pet.getBoundingClientRect(), fx = (e.clientX - r.left) / r.width - 0.5, fy = (e.clientY - r.top) / r.height;
    if (fy < 0.4) return "head";
    if (fy < 0.58) return Math.abs(fx) > 0.13 ? "cheek" : "chin";
    return "back";
  }
  let rub = null;
  pet.addEventListener("pointerdown", e => {
    e.preventDefault();
    if (mode === "asleep") return wake();
    begin("petting");
    pet.setPointerCapture(e.pointerId);
    rub = { x: e.clientX, y: e.clientY, travel: 0, step: 0, zone: zoneAt(e), moved: 0 };
    const [row, cols] = zones[rub.zone];
    show(row, cols[0]);
    startPurr();
  });
  pet.addEventListener("pointermove", e => {
    if (!rub) return;
    const d = Math.hypot(e.clientX - rub.x, e.clientY - rub.y);
    rub.x = e.clientX; rub.y = e.clientY; rub.travel += d; rub.moved += d;
    const z = zoneAt(e);
    if (z !== rub.zone) { rub.zone = z; rub.step = 0; }
    if (rub.travel > 16) { rub.travel = 0; rub.step++; }
    const [row, cols] = zones[rub.zone];
    show(row, cols[rub.step % cols.length]);
  });
  const letGo = () => {
    if (!rub) return;
    const tap = rub.moved < 6, zone = rub.zone;
    rub = null;
    if (tap) return pat(zone);
    afterPet();
  };
  pet.addEventListener("pointerup", letGo);
  pet.addEventListener("pointercancel", letGo);
  pet.addEventListener("keydown", e => {
    if (e.key !== "Enter" && e.key !== " ") return;
    e.preventDefault();
    if (mode === "asleep") return wake();
    begin("petting"); startPurr(); pat("head");
  });
  // A tap is a few gentle strokes.
  function pat(zone) {
    const [row, cols] = zones[zone];
    play([...cols.slice(0, 2), ...cols.slice(0, 2), ...cols.slice(0, 2)].map(c => [row, c, 260]), afterPet);
  }
  function afterPet() { stopPurr(); play([[A.idle, 2, 500], [A.idle, 1, 120]], idle); }

  // The purr: a little "purr" floats up, and the sound plays only if you turned it on.
  let floatTimer = 0;
  function startPurr() {
    clearInterval(floatTimer);
    puff("purr", "purr"); floatTimer = setInterval(() => puff("purr", Math.random() < 0.3 ? "♥" : "purr"), 850);
    if (soundOn) {
      purr = purr || Object.assign(new Audio("site/purr.mp3"), { loop: true, volume: 0.6 });
      purr.currentTime = 0; purr.play().catch(() => {});
    }
  }
  function stopPurr() { clearInterval(floatTimer); floatTimer = 0; purr && purr.pause(); }
  soundBtn.addEventListener("click", () => {
    soundOn = !soundOn;
    soundBtn.setAttribute("aria-pressed", soundOn);
    soundBtn.querySelector("span").textContent = soundOn ? "Sound on" : "Sound off";
    if (!soundOn) purr && purr.pause();
  });

  // Little words and notes that float up from her and fade.
  function puff(kind, text) {
    const p = document.createElement("span");
    p.className = "puff " + kind;
    p.textContent = text;
    p.style.left = 40 + Math.random() * 30 + "%";
    actor.appendChild(p);
    setTimeout(() => p.remove(), 1600);
  }

  // Music: she bobs to a pretend beat, the same head bob the app draws.
  let bobTimer = 0, bobStep = 0, noteTimer = 0;
  function setMusic(on) {
    musicBtn.setAttribute("aria-pressed", on);
    clearInterval(bobTimer); clearInterval(noteTimer);
    if (!on) return;
    bobStep = 0;
    bobTimer = setInterval(() => show(A.bob, bobStep++ % 16), 1150 / 16);
    noteTimer = setInterval(() => puff("note", Math.random() < 0.5 ? "♪" : "♫"), 575);
  }
  musicBtn.addEventListener("click", () => {
    if (mode === "music") { setMusic(false); idle(); return; }
    begin("music"); hidePhone(); setMusic(true);
  });

  // A thought bubble, with one of her real lines.
  let bubbleTimer = 0;
  function say(text, ms = 4800) {
    bubble.textContent = text;
    said.textContent = text;
    bubble.hidden = false;
    clearTimeout(bubbleTimer);
    bubbleTimer = setTimeout(() => (bubble.hidden = true), ms);
  }
  let lastThought = -1;
  function think() {
    let i; do { i = Math.floor(Math.random() * thoughts.length); } while (i === lastThought);
    lastThought = i;
    say(thoughts[i]);
  }

  // The phone by her paws while you're on a call.
  let phoneTimer = 0, phoneEnd = 0;
  function showPhone() {
    phone.hidden = false;
    let n = 0;
    clearInterval(phoneTimer); clearTimeout(phoneEnd);
    phoneTimer = setInterval(() => (phone.style.backgroundPositionX = `${-(n++ % 4) * 100 / 3}%`), still ? 600 : 220);
    phoneEnd = setTimeout(hidePhone, 6500);
  }
  function hidePhone() { clearInterval(phoneTimer); clearTimeout(phoneEnd); phone.hidden = true; }

  // Coding agents: a jump when one finishes, a droop when it fails, a coral bar when it needs you.
  function status(text, kind, ms = 3200) {
    bar.textContent = text;
    bar.className = "bar " + kind;
    bar.hidden = false;
    clearTimeout(bar.t);
    bar.t = setTimeout(() => (bar.hidden = true), ms);
  }

  // Yarn: she runs after it, then trots back to her spot.
  function moveTo(target, done) {
    if (still) { x = target; actor.style.transform = `translateX(${x}px)`; return done(); }
    const row = target > x ? A.runR : A.runL;
    let c = 0, last = performance.now();
    const speed = Math.max(stage.clientWidth * 0.55, 260); // px per second
    show(row, 0);
    const step = now => {
      if (mode !== "yarn") return;
      const dt = (now - last) / 1000; last = now;
      const dir = Math.sign(target - x), go = Math.min(Math.abs(target - x), speed * dt);
      x += dir * go;
      actor.style.transform = `translateX(${x}px)`;
      c += dt / 0.08;
      show(row, Math.floor(c) % 8);
      if (Math.abs(target - x) < 0.5) return done();
      requestAnimationFrame(step);
    };
    requestAnimationFrame(step);
  }
  function throwYarn() {
    begin("yarn"); hidePhone();
    const half = stage.clientWidth / 2, room = Math.max(half - pet.clientWidth * 0.55, 60);
    const side = Math.random() < 0.5 ? -1 : 1, to = side * room * (0.75 + Math.random() * 0.25);
    yarn.hidden = false;
    const from = x + side * pet.clientWidth * 0.25;
    yarn.animate([
      { transform: `translate(${from}px, -${pet.clientHeight * 0.55}px) rotate(0deg)` },
      { transform: `translate(${(from + to) / 2}px, -${pet.clientHeight * 0.95}px) rotate(${side * 220}deg)`, offset: 0.4 },
      { transform: `translate(${to}px, 0) rotate(${side * 520}deg)`, offset: 0.75 },
      { transform: `translate(${to + side * 10}px, 0) rotate(${side * 600}deg)` },
    ], { duration: still ? 1 : 1100, easing: "ease-out", fill: "forwards" });
    play([[A.idle, 0, 250], [A.gaze, side > 0 ? 5 : 11, 450]], () => {
      const near = to - side * pet.clientWidth * 0.35;
      moveTo(near, () => {
        play([...run(A.jump, [0, 1, 2, 3, 4], 100), [A.idle, 0, 400], ...run(A.wave, [1, 2, 3, 2], 140), [A.idle, 0, 500]], () => {
          yarn.animate([{ opacity: 1 }, { opacity: 0 }], { duration: 300, fill: "forwards" }).onfinish = () => {
            yarn.hidden = true; yarn.getAnimations().forEach(a => a.cancel());
          };
          moveTo(0, idle);
        });
      });
    });
  }

  // Napping: she curls up until you click her.
  function nap() {
    begin("asleep"); hidePhone();
    play(run(A.sleep, [0, 1, 2, 3, 4, 5, 6, 7], 170), () => {
      show(A.sleep, 7);
      const z = () => { if (mode === "asleep") { puff("zzz", "z"); timer = setTimeout(z, 1100); } };
      z();
    });
  }
  function wake() {
    begin("busy");
    play([...run(A.sleep, [6, 4, 2, 1, 0], 90), ...run(A.yawn, [2, 3], 160), [A.yawn, 4, 500], ...run(A.yawn, [5, 6, 7], 120)], idle);
  }

  const actions = {
    yarn: throwYarn,
    think: () => { if (mode === "asleep") wake(); think(); },
    call: () => { if (mode !== "music") { begin("busy"); play([[A.gaze, 6, 3000], [A.idle, 0, 3000]], idle); } showPhone(); },
    done: () => { begin("busy"); status("Claude Code finished", "good"); play([...run(A.jump, [0, 1, 2, 3, 4], 100), ...run(A.jump, [0, 1, 2, 3, 4], 100), [A.idle, 0, 300]], idle); },
    failed: () => { begin("busy"); status("Claude Code failed", "bad"); play([...run(A.sad, [0, 1, 2, 3, 4, 5, 6, 7], 150), [A.sad, 7, 1400], [A.idle, 0, 200]], idle); },
    needs: () => { begin("busy"); status("Claude Code needs you", "needs", 4200); play([...run(A.wave, [0, 1, 2, 3, 2, 3, 2, 1], 150), [A.idle, 0, 300]], idle); },
    ask: () => { if (mode === "asleep") wake(); else { begin("busy"); play([...run(A.wave, [0, 1, 2, 3, 2, 1], 130), [A.idle, 0, 200]], idle); } say(window.codeCatBrain ? window.codeCatBrain() : "Opening Claude…", 3200); },
    wave: () => { begin("busy"); play([...run(A.wave, [0, 1, 2, 3, 2, 3, 2, 1, 0], 140)], idle); },
    nap,
  };
  document.querySelectorAll("[data-act]").forEach(b => b.addEventListener("click", () => actions[b.dataset.act]()));

  // Another pet to play with, from "Meet the pets". Only Aster has looking-around art, so the others don't follow the pointer.
  const hint = stage.querySelector(".hint");
  window.codeCatSetPet = p => {
    begin("busy"); hidePhone(); bubble.hidden = true; bar.hidden = true;
    pet.style.backgroundImage = `url('${p.sheet}')`;
    hasGaze = p.id === "aster"; petName = p.name;
    const he = p.gender === "male";
    pet.setAttribute("aria-label", `${p.name}. Click or rub ${he ? "him" : "her"} to pet ${he ? "him" : "her"}.`);
    hint.textContent = `Click ${he ? "him" : "her"}, or rub ${he ? "his" : "her"} head, cheeks, chin or back.`;
    play([...run(A.wave, [0, 1, 2, 3, 2, 1], 140)], idle);
  };

  stage.classList.add("live");
  idle();
}
