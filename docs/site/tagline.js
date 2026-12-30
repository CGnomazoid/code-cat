// The tagline takes turns naming the assistants she knows: "and knows Claude", then ChatGPT, Siri and so on.
// Without this script, or with Reduce Motion on, it simply says Claude.
{
  const BRAINS = { claude: "Claude", chatGPT: "ChatGPT", siri: "Siri", ollama: "Ollama", apple: "Siri AI" };
  const KEYS = Object.keys(BRAINS), NAMES = Object.values(BRAINS), HOLD = 2200, MOVE = 450;
  const knows = document.getElementById("knows");
  if (knows && knows.animate && !matchMedia("(prefers-reduced-motion: reduce)").matches) {
    const span = (cls, text) => Object.assign(document.createElement("span"), { className: cls, textContent: text });
    const name = n => { const w = span("knows-word", NAMES[n]); w.dataset.knows = KEYS[n]; return w; }; // style.css colors it
    const slot = span("knows-slot", "");
    let word = name(0), i = 0;
    const glows = document.querySelectorAll(".glow"); // the header takes on a little of each name's color
    const glow = () => glows.forEach(g => g.classList.toggle("on", g.dataset.for === KEYS[i]));
    slot.setAttribute("aria-hidden", "true");
    slot.append(word);

    const next = () => {
      if (document.hidden) return;
      const old = word, from = slot.offsetWidth, timing = { duration: MOVE, easing: "cubic-bezier(.2, .7, .2, 1)" };
      word = name(i = (i + 1) % NAMES.length);
      glow();
      old.classList.add("leaving"); // out of the flow, so the slot takes the new name's width
      slot.append(word);
      slot.animate({ width: [`${from}px`, `${slot.offsetWidth}px`] }, timing);
      word.animate({ translate: ["0 80%", "0 0"], opacity: [0, 1] }, timing);
      old.animate({ translate: ["0 0", "0 -80%"], opacity: [1, 0] }, { ...timing, fill: "forwards" }).finished.then(() => old.remove());
    };
    // Screen readers get the whole list once instead of a name that keeps changing.
    knows.replaceChildren(span("sr", `${NAMES.slice(0, -1).join(", ")} and ${NAMES.at(-1)}`), slot);
    glow();
    setInterval(next, HOLD + MOVE);
  }
}
