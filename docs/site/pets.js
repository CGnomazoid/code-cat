// "Meet the pets": Aster plus the pets in pets/pets.json (made by tools/pets/make_pets.py), each sitting and
// blinking on hover, with a button to play with them in the demo at the top. If the file is missing, the section stays hidden.
{
  const list = document.getElementById("pet-list"), section = document.getElementById("pets"), chooser = document.getElementById("chooser");
  const esc = s => String(s ?? "").replace(/[&<>"']/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]);
  const safe = p => (typeof p === "string" && /^pets\/[\w\-.]+\.(png|webp)$/i.test(p) ? p : null);
  const aster = { id: "aster", name: "Aster", gender: "female", about: "A tabby kitten who naps on your windows and purrs when you pet her. She comes with the app.",
                  idle: null, picture: null };

  fetch("pets/pets.json").then(r => (r.ok ? r.json() : {})).then(data => {
    const pets = [aster, ...Object.entries(data || {}).filter(([id]) => /^[a-z0-9-]+$/.test(id)).map(([id, p]) => ({
      id, name: p.name, gender: p.gender, about: p.about, picture: safe(p.picture),
      idle: safe(p.moves?.idle?.strip), frames: Math.min(Math.max(p.moves?.idle?.frames | 0, 1), 8),
    })).filter(p => p.name && p.picture)];
    if (pets.length < 2) return;

    list.innerHTML = pets.map(p => {
      const art = p.id === "aster"
        ? `<div class="mini aster-mini" role="img" aria-label="${esc(p.name)}"></div>`
        : `<div class="mini" data-frames="${p.frames}" style="background-image:url('${esc(p.idle || p.picture)}')" role="img" aria-label="${esc(p.name)}"></div>`;
      return `<li>${art}<h3>${esc(p.name)}</h3><p>${esc(p.about)}</p><button type="button" class="play-with" data-pet="${esc(p.id)}">Play with ${esc(p.name)}</button></li>`;
    }).join("");
    section.hidden = false;

    // Which pet the demo at the top shows.
    chooser.innerHTML = pets.map(p => `<button type="button" role="radio" data-pet="${esc(p.id)}" aria-checked="${p.id === "aster"}">` +
      `<span class="face" style="background-image:url('${p.id === "aster" ? "site/aster.webp" : esc(p.picture)}')"></span>${esc(p.name)}</button>`).join("");
    chooser.hidden = false;
    document.getElementById("chooser-label").hidden = false;
    const choose = id => {
      const p = pets.find(x => x.id === id) || aster;
      chooser.querySelectorAll("[data-pet]").forEach(b => b.setAttribute("aria-checked", b.dataset.pet === p.id));
      window.codeCatSetPet && window.codeCatSetPet({ id: p.id, name: p.name, gender: p.gender, sheet: p.id === "aster" ? "site/aster.webp" : `site/pets/${p.id}.webp` });
    };
    chooser.addEventListener("click", e => { const b = e.target.closest("[data-pet]"); b && choose(b.dataset.pet); });
    list.addEventListener("click", e => {
      const b = e.target.closest(".play-with"); if (!b) return;
      choose(b.dataset.pet);
      document.getElementById("stage").scrollIntoView({ behavior: matchMedia("(prefers-reduced-motion: reduce)").matches ? "auto" : "smooth", block: "center" });
    });

    // Each card blinks through its sitting row while you hover over it.
    list.querySelectorAll("li").forEach(card => {
      const el = card.querySelector(".mini"), isAster = el.classList.contains("aster-mini");
      const frames = isAster ? 7 : +el.dataset.frames || 1;
      let n = 0, t = 0;
      const size = () => {
        const w = el.clientWidth, h = w * 208 / 192;
        el.style.height = h + "px";
        el.style.backgroundSize = isAster ? `${w * 8}px ${h * 15}px` : `${w * frames}px ${h}px`;
      };
      size(); addEventListener("resize", size);
      const go = () => { clearInterval(t); t = setInterval(() => (el.style.backgroundPositionX = `${-(++n % frames) * el.clientWidth}px`), 120); };
      const halt = () => { clearInterval(t); n = 0; el.style.backgroundPositionX = "0px"; };
      card.addEventListener("pointerenter", go); card.addEventListener("pointerleave", halt);
      card.addEventListener("focusin", go); card.addEventListener("focusout", halt);
    });
  }).catch(() => {});
}
