// Starts the header's chase once Aster's picture is ready and someone can see it, and rests it while it's scrolled away.
// The motion itself is in style.css. Without this script, or with Reduce Motion on, she's simply in her pose.
{
  const top = document.getElementById("masthead"), pictures = [...top.querySelectorAll(".leap img")];
  const seen = new Promise(go => document.hidden ? document.addEventListener("visibilitychange", go, { once: true }) : go());
  const ready = Promise.race([Promise.allSettled(pictures.map(p => p.decode())), new Promise(go => setTimeout(go, 3000))]);
  Promise.all([seen, ready]).then(() => top.classList.add("go"));
  if ("IntersectionObserver" in window) new IntersectionObserver(e => top.classList.toggle("away", !e.at(-1).isIntersecting)).observe(top);
}
