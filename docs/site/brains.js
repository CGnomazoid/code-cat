// The assistant picker: the same choices as the app's welcome guide. Picking one re-colors the page and is remembered on this browser.
{
  const NAMES = { claude: "Claude", chatGPT: "ChatGPT", siri: "Siri", apple: "Apple Intelligence", ollama: "Ollama", server: "Another server" };
  // What happens when you ask her something, in the app's own words (Sources/Brain.swift).
  const ABOUT = {
    claude: "Opening a new chat in the Claude app…",
    chatGPT: "Opening a new chat in the ChatGPT app…",
    siri: "Opening Siri with your message ready to paste…",
    apple: "Thinking it over with the model built into your Mac…",
    ollama: "Asking the model running on your Mac…",
    server: "Asking your own server…",
  };
  const root = document.documentElement, buttons = [...document.querySelectorAll(".brains [data-brain]")];

  function pick(b, save) {
    if (!NAMES[b]) b = "claude";
    root.dataset.brain = b;
    buttons.forEach(x => { const on = x.dataset.brain === b; x.setAttribute("aria-checked", on); x.tabIndex = on ? 0 : -1; });
    document.querySelectorAll("[data-brain-name]").forEach(e => (e.textContent = b === "server" ? "your server" : NAMES[b]));
    if (save) try { localStorage.setItem("codecat-brain", b); } catch (e) {}
  }
  buttons.forEach((x, i) => {
    x.addEventListener("click", () => pick(x.dataset.brain, true));
    x.addEventListener("keydown", e => { // arrow keys move through the choices, like any radio group
      const d = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 }[e.key];
      if (!d) return;
      e.preventDefault();
      const n = buttons[(i + d + buttons.length) % buttons.length];
      n.focus(); pick(n.dataset.brain, true);
    });
  });
  pick(root.dataset.brain || "claude", false);

  // Real icons from Resources/assistant-icons, which the Website workflow copies to assistant-icons/ when it publishes.
  // Any that are missing keep the drawn symbol. Icons that are a shape on a clear background get a white tile.
  buttons.forEach(x => {
    const tile = x.querySelector(".tile"), img = new Image();
    img.alt = ""; img.decoding = "async";
    img.onload = () => {
      try {
        const c = document.createElement("canvas"); c.width = c.height = 16;
        const g = c.getContext("2d"); g.drawImage(img, 0, 0, 16, 16);
        const d = g.getImageData(0, 0, 16, 16).data; let a = 0;
        for (let i = 3; i < d.length; i += 4) a += d[i];
        if (a / (d.length / 4) / 255 < 0.75) tile.classList.add("glyph");
      } catch (e) {}
      tile.classList.add("has-icon"); tile.prepend(img);
    };
    img.src = `assistant-icons/${x.dataset.brain}.png`;
  });
  window.codeCatBrain = () => ABOUT[root.dataset.brain] || ABOUT.claude;
}
