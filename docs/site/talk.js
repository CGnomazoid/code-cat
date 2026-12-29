// The little chat in "What she does". Pick a question and Astra answers with a canned line and a move, so visitors can see
// what talking to her is like. The app does it for real (Sources/PetChats.swift, Lookups.swift and Actions.swift).
{
  const box = document.querySelector(".talk-demo"), you = document.getElementById("talk-you"), her = document.getElementById("talk-her"), pet = document.getElementById("talk-pet");
  const buttons = [...box.querySelectorAll("[data-ask]")], still = matchMedia("(prefers-reduced-motion: reduce)").matches;
  const seq = (n, from = 0) => Array.from({ length: n }, (_, i) => i + from);
  // row, frames and speed are from the same sheet the playground uses: 8 columns by 15 rows.
  const ANSWERS = {
    battery: { says: ["82% and charging. The charger is warm. I'm keeping it."], row: 1, cols: [0, 1, 2, 3, 2, 3, 2, 1, 0], ms: 140 },
    purr: { says: ["Usually because we're happy, sometimes to calm ourselves down. With me it's mostly chin scratches."], source: "Wikipedia", row: 9, cols: [0, 1, 0, 1, 6, 7, 6, 7], ms: 220 },
    jazz: { says: ["Playing jazz in Music. I'll handle the nodding."], row: 11, cols: [...seq(16), ...seq(16), ...seq(16)], ms: 72 },
    dark: { says: ["Dark Mode's on. I could see fine before, but this is cozier.", "Lights back on. I was mid-blink."], row: 7, cols: seq(8), ms: 170 },
  };
  let timer = 0, turn = 0;
  const show = (row, c) => {
    const w = pet.clientWidth, h = pet.clientHeight;
    pet.style.backgroundPosition = `${-(c % 8) * w}px ${-(row + Math.floor(c / 8)) * h}px`;
  };
  const move = a => {
    clearInterval(timer);
    if (still) return;
    let i = 0;
    timer = setInterval(() => { if (i < a.cols.length) show(a.row, a.cols[i++]); else { clearInterval(timer); show(0, 0); } }, a.ms);
  };
  const pop = el => { el.classList.remove("pop"); void el.offsetWidth; el.classList.add("pop"); };

  buttons.forEach(b => b.addEventListener("click", () => {
    const a = ANSWERS[b.dataset.ask], mine = ++turn;
    buttons.forEach(x => x.setAttribute("aria-pressed", x === b));
    you.textContent = b.textContent; pop(you);
    her.textContent = "…"; pop(her);
    clearInterval(timer); show(13, 1); // she looks up while she thinks
    setTimeout(() => {
      if (mine !== turn) return;
      let line = a.says[0];
      if (b.dataset.ask === "dark") {
        line = a.says[box.classList.toggle("night") ? 0 : 1];
        b.textContent = box.classList.contains("night") ? "Turn the lights back on" : "Make it dark in here";
      }
      her.textContent = line;
      if (a.source) her.append(Object.assign(document.createElement("span"), { className: "source", textContent: a.source }));
      pop(her);
      if (still) show(0, 0); else move(a);
    }, 700);
  }));
}
