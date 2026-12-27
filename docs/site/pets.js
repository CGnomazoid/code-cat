// "Meet the pets": filled from pets/pets.json when it exists; otherwise the section stays hidden.
// Each entry: { "name": "...", "kind": "a robot", "about": "One line about them.",
//               "sheet": "pets/<id>/spritesheet.png" (a pet sheet, 8 columns of 192x208 cells)
//               or "picture": "pets/<id>.png" (a still picture) }
// With a sheet, the card shows the first sitting frame and plays the sitting row while you hover or focus it.
{
  const list = document.getElementById("pet-list"), section = document.getElementById("pets");
  const esc = s => String(s ?? "").replace(/[&<>"']/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]);
  const safe = p => typeof p === "string" && /^pets\/[\w\-./]+\.(png|webp|gif)$/i.test(p) && !p.includes("..") ? p : null;

  fetch("pets/pets.json").then(r => (r.ok ? r.json() : [])).then(pets => {
    if (!Array.isArray(pets) || !pets.length) return;
    list.innerHTML = pets.map((p, i) => {
      const sheet = safe(p.sheet), picture = safe(p.picture);
      if (!sheet && !picture) return "";
      const art = sheet
        ? `<div class="mini" data-i="${i}" style="background-image:url('${esc(sheet)}')" role="img" aria-label="${esc(p.name)}"></div>`
        : `<img src="${esc(picture)}" alt="${esc(p.name)}" loading="lazy">`;
      return `<li tabindex="0">${art}<h3>${esc(p.name)}</h3>${p.kind ? `<p class="kind">${esc(p.kind)}</p>` : ""}${p.about ? `<p>${esc(p.about)}</p>` : ""}</li>`;
    }).join("");
    if (!list.children.length) return;
    section.hidden = false;

    list.querySelectorAll(".mini").forEach(el => {
      const img = new Image();
      img.onload = () => {
        const w = el.clientWidth, cell = img.naturalWidth / 8, rows = Math.round(img.naturalHeight / (cell * 208 / 192)), h = w * 208 / 192;
        el.style.height = h + "px";
        el.style.backgroundSize = `${w * 8}px ${h * rows}px`;
        // How many sitting frames the first row has: the first fully empty cell ends it.
        const c = document.createElement("canvas"); c.width = img.naturalWidth; c.height = Math.ceil(cell * 208 / 192);
        let frames = 8;
        try {
          const g = c.getContext("2d"); g.drawImage(img, 0, 0);
          for (let k = 1; k < 8; k++) {
            const d = g.getImageData(Math.floor(k * cell), 0, Math.floor(cell), c.height).data;
            let any = false; for (let j = 3; j < d.length; j += 16) if (d[j] > 20) { any = true; break; }
            if (!any) { frames = k; break; }
          }
        } catch (e) {}
        let n = 0, t = 0;
        const card = el.closest("li");
        const go = () => { clearInterval(t); t = setInterval(() => (el.style.backgroundPositionX = `${-(++n % frames) * w}px`), 130); };
        const halt = () => { clearInterval(t); n = 0; el.style.backgroundPositionX = "0px"; };
        card.addEventListener("pointerenter", go); card.addEventListener("pointerleave", halt);
        card.addEventListener("focus", go); card.addEventListener("blur", halt);
      };
      img.src = el.style.backgroundImage.slice(5, -2);
    });
  }).catch(() => {});
}
