// "She naps on your windows": a pretend desktop. Astra trots along the bottom, hops onto a window and curls up.
// Drag a window by its title bar and she rides along. Pick her up and drop her on another window. Click to wake her.
{
  const desk = document.getElementById("desk"), cat = document.getElementById("napper");
  const wins = [...desk.querySelectorAll(".win")];
  const still = matchMedia("(prefers-reduced-motion: reduce)").matches;
  const COLS = 8, ROWS = 15, A = { idle: 0, wave: 1, jump: 2, runR: 4, runL: 5, yawn: 7, sleep: 8 };

  let x = 0, y = 0, on = null, offset = 0, state = "floor", timer = 0, z = 10, started = false;
  const cw = () => cat.clientWidth, ch = () => cat.clientHeight;
  const floorY = () => desk.clientHeight - ch() - 10;

  let shown = [0, 0];
  function show(row, col) {
    shown = [row, col];
    const w = cw(), h = ch();
    cat.style.backgroundSize = `${w * COLS}px ${h * ROWS}px`;
    cat.style.backgroundPosition = `${-col * w}px ${-row * h}px`;
  }
  function put() { cat.style.transform = `translate(${x}px, ${y}px)`; }
  function stop() { clearTimeout(timer); timer = 0; }
  function play(steps, done) {
    stop();
    let i = 0;
    const next = () => { if (i >= steps.length) return done && done(); const [r, c, ms] = steps[i++]; show(r, c); timer = setTimeout(next, ms); };
    next();
  }
  const run = (row, cols, ms) => cols.map(c => [row, c, ms]);

  // The highest a window's top edge may go: room for her whole sprite sitting on it, under the menu bar.
  const minTop = () => 26 + ch() * 0.86 + 10;
  // Windows start where their data-x / data-y say, as shares of the desk.
  function layout() {
    const W = desk.clientWidth, H = desk.clientHeight;
    wins.forEach(w => {
      w.style.width = Math.min(+w.dataset.w * W, +w.dataset.max || 9999) + "px";
      w.style.left = Math.min(+w.dataset.x * W, W - w.offsetWidth - 8) + "px";
      w.style.top = Math.max(minTop(), Math.min(+w.dataset.y * H, H - w.offsetHeight - 30)) + "px";
    });
  }
  layout();
  const box = w => ({ l: w.offsetLeft, t: w.offsetTop, w: w.offsetWidth, h: w.offsetHeight });
  // Where she sits on a window: her paws on its top edge.
  const perchY = w => box(w).t - ch() * 0.86;
  const perchX = w => box(w).l + offset;

  // Every frame: if she's on a window, she goes where it goes.
  function follow() {
    if (on && (state === "perched" || state === "asleep")) { x = perchX(on); y = perchY(on); put(); }
    requestAnimationFrame(follow);
  }

  function walkTo(tx, done) {
    if (still) { x = tx; put(); return done(); }
    const row = tx > x ? A.runR : A.runL;
    let c = 0, last = performance.now();
    state = "walking";
    const step = now => {
      if (state !== "walking") return;
      const dt = Math.min((now - last) / 1000, 0.05); last = now;
      const go = Math.min(Math.abs(tx - x), 240 * dt);
      x += Math.sign(tx - x) * go; put();
      c += dt / 0.08; show(row, Math.floor(c) % 8);
      if (Math.abs(tx - x) < 0.5) return done();
      requestAnimationFrame(step);
    };
    requestAnimationFrame(step);
  }
  // A hop in an arc from where she is to the top of a window, then a nap.
  function hopOnto(w) {
    const b = box(w);
    offset = Math.max(4, Math.min(b.w - cw() - 4, b.w * 0.55 - cw() / 2));
    if (still) { on = w; state = "asleep"; x = perchX(w); y = perchY(w); put(); show(A.sleep, 7); return; }
    state = "hopping";
    const x0 = x, y0 = y, t0 = performance.now(), dur = 520;
    play(run(A.jump, [0, 1], 90), () => {
      const step = now => {
        if (state !== "hopping") return;
        const t = Math.min((now - t0 - 180) / dur, 1);
        if (t < 0) return requestAnimationFrame(step);
        const tx = perchX(w), ty = perchY(w);
        x = x0 + (tx - x0) * t; y = Math.max(26, y0 + (ty - y0) * t - Math.sin(Math.PI * t) * 70); put();
        show(A.jump, t < 0.5 ? 2 : 3);
        if (t < 1) return requestAnimationFrame(step);
        on = w; state = "perched"; show(A.jump, 4);
        timer = setTimeout(nap, 300);
      };
      requestAnimationFrame(step);
    });
  }
  function nap() {
    if (state !== "perched") return;
    play([[A.idle, 0, 700], [A.idle, 2, 300], [A.idle, 0, 400], ...run(A.sleep, [0, 1, 2, 3, 4, 5, 6, 7], 170)], () => {
      state = "asleep"; show(A.sleep, 7); zzz();
    });
  }
  function zzz() {
    if (state !== "asleep") return;
    const p = document.createElement("span");
    p.className = "puff zzz"; p.textContent = "z";
    p.style.left = x + cw() * 0.62 + "px"; p.style.top = y + ch() * 0.45 + "px";
    desk.appendChild(p); setTimeout(() => p.remove(), 1600);
    timer = setTimeout(zzz, 1200);
  }
  function wake(then) {
    state = "perched";
    play([...run(A.sleep, [6, 4, 2, 1, 0], 80), ...run(A.yawn, [2, 3], 140), [A.yawn, 4, 450], ...run(A.yawn, [5, 6, 7], 110), ...run(A.wave, [0, 1, 2, 3, 2, 1], 140), [A.idle, 0, 10]], then);
  }
  // The window she'd like next: the topmost one that isn't the one she's on.
  const nextWindow = () => wins.filter(w => w !== on).sort((a, b) => (+b.style.zIndex || 0) - (+a.style.zIndex || 0))[0] || wins[0];

  function begin() {
    started = true;
    x = 8; y = floorY(); put(); show(A.idle, 0);
    if (still) return hopOnto(wins[0]);
    const target = wins[0], b = box(target);
    play([[A.idle, 0, 500], ...run(A.idle, [1, 2, 3, 4, 5, 6], 100)], () =>
      walkTo(Math.min(desk.clientWidth - cw() - 8, b.l + b.w * 0.55 - cw() / 2), () => hopOnto(target)));
  }
  new IntersectionObserver((seen, obs) => { if (seen.some(e => e.isIntersecting)) { obs.disconnect(); begin(); } }, { threshold: 0.45 }).observe(desk);

  // Dragging a window by its title bar. She rides along on her own; follow() keeps her there.
  wins.forEach(w => {
    const bar = w.querySelector(".titlebar");
    w.addEventListener("pointerdown", () => (w.style.zIndex = ++z));
    bar.addEventListener("pointerdown", e => {
      e.preventDefault(); bar.setPointerCapture(e.pointerId);
      const sx = e.clientX - w.offsetLeft, sy = e.clientY - w.offsetTop;
      const move = ev => {
        w.style.left = Math.max(-w.offsetWidth * 0.5, Math.min(desk.clientWidth - w.offsetWidth * 0.5, ev.clientX - sx)) + "px";
        w.style.top = Math.max(minTop(), Math.min(desk.clientHeight - 40, ev.clientY - sy)) + "px";
      };
      const up = () => { bar.removeEventListener("pointermove", move); bar.removeEventListener("pointerup", up); bar.removeEventListener("pointercancel", up); };
      bar.addEventListener("pointermove", move); bar.addEventListener("pointerup", up); bar.addEventListener("pointercancel", up);
    });
  });

  // Picking her up. Drop her on a window's top edge and she naps there; anywhere else she lands on the floor.
  cat.addEventListener("pointerdown", e => {
    e.preventDefault();
    if (!started) begin();
    stop(); cat.setPointerCapture(e.pointerId);
    const r = desk.getBoundingClientRect(), sx = e.clientX - r.left - x, sy = e.clientY - r.top - y;
    let moved = 0, lx = e.clientX, ly = e.clientY;
    const wasAsleep = state === "asleep";
    const move = ev => {
      moved += Math.hypot(ev.clientX - lx, ev.clientY - ly); lx = ev.clientX; ly = ev.clientY;
      if (moved < 5) return;
      state = "carried"; on = null;
      x = Math.max(-cw() * 0.3, Math.min(desk.clientWidth - cw() * 0.7, ev.clientX - r.left - sx));
      y = Math.max(26, Math.min(floorY(), ev.clientY - r.top - sy)); put(); show(A.jump, 2);
    };
    const up = () => {
      cat.removeEventListener("pointermove", move); cat.removeEventListener("pointerup", up); cat.removeEventListener("pointercancel", up);
      if (moved < 5) { // a click
        if (wasAsleep) return wake(() => (timer = setTimeout(nap, 2500)));
        if (state === "perched") return nap();
        return;
      }
      drop();
    };
    cat.addEventListener("pointermove", move); cat.addEventListener("pointerup", up); cat.addEventListener("pointercancel", up);
  });
  function drop() {
    const feetX = x + cw() / 2, feetY = y + ch() * 0.86;
    const hit = wins.filter(w => { const b = box(w); return feetX > b.l + 6 && feetX < b.l + b.w - 6 && feetY > b.t - 34 && feetY < b.t + 30; })
      .sort((a, b) => (+b.style.zIndex || 0) - (+a.style.zIndex || 0))[0];
    if (hit) {
      on = hit; offset = Math.max(4, Math.min(box(hit).w - cw() - 4, x - box(hit).l));
      state = "perched"; show(A.jump, 4); timer = setTimeout(nap, 500);
      return;
    }
    // Falls to the floor, sits a moment, then heads for the nearest window again.
    on = null; state = "falling";
    const y0 = y, t0 = performance.now(), fy = floorY();
    const step = now => {
      if (state !== "falling") return;
      const t = Math.min((now - t0) / 380, 1); y = y0 + (fy - y0) * t * t; put();
      if (t < 1) return requestAnimationFrame(step);
      state = "floor"; show(A.idle, 0);
      timer = setTimeout(() => {
        if (state !== "floor") return;
        const w = nextWindow(), b = box(w);
        walkTo(Math.max(4, Math.min(desk.clientWidth - cw() - 4, b.l + b.w * 0.55 - cw() / 2)), () => hopOnto(w));
      }, still ? 0 : 2500);
    };
    requestAnimationFrame(step);
  }

  // With the keyboard: Enter wakes her, or moves her to the next window if she's awake.
  cat.addEventListener("keydown", e => {
    if (e.key !== "Enter" && e.key !== " ") return;
    e.preventDefault();
    if (!started) return begin();
    if (state === "asleep") return wake(() => (timer = setTimeout(nap, 2500)));
    if (state === "perched" || state === "floor") { const w = nextWindow(); on = null; hopOnto(w); }
  });

  addEventListener("resize", () => { layout(); if (!on) { y = floorY(); put(); } show(...shown); });
  x = 8; y = floorY(); put(); show(A.idle, 0);
  requestAnimationFrame(follow);
}
