// The support button: Astra reaches over, scratches out "coffee" and props up "cat treats".
// The scribble, claw marks and new sign are CSS animations on .play; this script times her frames to match.
{
  const wrap = document.getElementById("treats"), cat = document.getElementById("mini-astra");
  const COLS = 8, ROWS = 15, IDLE = 0, WAVE = 1, JUMP = 2;
  const still = matchMedia("(prefers-reduced-motion: reduce)").matches;
  let t = 0, playing = false;

  function show(row, col) {
    const w = cat.clientWidth, h = cat.clientHeight;
    cat.style.backgroundSize = `${w * COLS}px ${h * ROWS}px`;
    cat.style.backgroundPosition = `${-col * w}px ${-row * h}px`;
  }
  function steps(list, done) {
    clearTimeout(t);
    let i = 0;
    const next = () => {
      if (i >= list.length) return done && done();
      const [r, c, ms] = list[i++];
      show(r, c);
      t = setTimeout(next, ms);
    };
    next();
  }

  function play() {
    if (playing) return;
    playing = true;
    wrap.classList.remove("play", "done");
    void wrap.offsetWidth; // start the CSS animations over
    wrap.classList.add("play");
    steps([
      [IDLE, 0, 250], [WAVE, 0, 120], [WAVE, 1, 120], [WAVE, 2, 140],            // reaches out
      [WAVE, 3, 110], [WAVE, 2, 110], [WAVE, 3, 110], [WAVE, 2, 110], [WAVE, 3, 110], // scratch, scratch
      [WAVE, 1, 260], [IDLE, 0, 200],                                              // the new sign goes up
      [JUMP, 0, 90], [JUMP, 1, 90], [JUMP, 2, 90], [JUMP, 3, 90], [JUMP, 4, 90],   // pleased with herself
      [IDLE, 2, 450], [IDLE, 0, 10],
    ], () => { playing = false; wrap.classList.add("done"); });
  }

  if (still) {
    wrap.classList.add("done");
    show(IDLE, 0);
  } else {
    show(IDLE, 0);
    new IntersectionObserver((seen, obs) => {
      if (seen.some(e => e.isIntersecting)) { obs.disconnect(); setTimeout(play, 300); }
    }, { threshold: 0.7 }).observe(wrap);
    wrap.addEventListener("pointerenter", play);
    wrap.addEventListener("focusin", play);
  }
  addEventListener("resize", () => show(IDLE, 0));
}
