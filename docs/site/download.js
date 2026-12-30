// Clicking the download button squishes the cat it turns into, and paw prints fly out. Hover and focus are in style.css.
{
  const cat = document.getElementById("cat-button");
  const PAW = `<svg class="paw-print" viewBox="0 0 24 24" aria-hidden="true"><ellipse cx="4.6" cy="11" rx="2.3" ry="3"/><ellipse cx="9.3" cy="6" rx="2.4" ry="3.2"/><ellipse cx="14.7" cy="6" rx="2.4" ry="3.2"/><ellipse cx="19.4" cy="11" rx="2.3" ry="3"/><path d="M12 11c3.4 0 6.4 4 6.4 6.8 0 3.2-3.6 3-6.4 3s-6.4.2-6.4-3C5.6 15 8.6 11 12 11z"/></svg>`;
  if (cat && cat.animate && !matchMedia("(prefers-reduced-motion: reduce)").matches) cat.querySelector(".download").addEventListener("click", () => {
    cat.animate({ scale: ["1 1", "1.08 .78", ".96 1.1", "1.02 .97", "1 1"], offset: [0, .2, .5, .75, 1] }, { duration: 520, easing: "ease-out" });
    const COUNT = 10, w = cat.offsetWidth / 2, h = cat.offsetHeight / 2;
    for (let n = 0; n < COUNT; n++) {
      cat.insertAdjacentHTML("beforeend", PAW);
      const paw = cat.lastElementChild, a = (n + Math.random() * .6) / COUNT * 2 * Math.PI, far = 45 + Math.random() * 40;
      const x = Math.cos(a), y = Math.sin(a), turn = a * 180 / Math.PI + 90; // toes point the way it's going
      const at = (d, s) => `translate(${x * (w + d)}px, ${y * (h + d)}px) rotate(${turn}deg) scale(${s})`;
      paw.animate({ transform: [at(-30, .3), at(far * .8, 1), at(far, .9)], opacity: [1, 1, 0], offset: [0, .5, 1] },
        { duration: 750 + Math.random() * 300, easing: "cubic-bezier(.15, .8, .3, 1)", fill: "forwards" }).finished.then(() => paw.remove());
    }
  });
}
