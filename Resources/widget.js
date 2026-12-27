const NAME = "__NAME__";
__ART__
const FULL = { maxWidth: "infinity", maxHeight: "infinity" };
const DUSK = { light: "#14273A", dark: "#F3EEE2" };
const HOURS = [
  { from: 6, word: "Hello", icon: "sun-horizon", sky: { light: "#CDEBE6", dark: "#123A3A" }, disc: "#FFC94D" },
  { from: 10, word: "Curious", icon: "sun", sky: { light: "#BFE3F5", dark: "#143650" }, disc: "#FFC94D" },
  { from: 16, word: "Dreamy", icon: "cloud-sun", sky: { light: "#FFD9A8", dark: "#4A2A16" }, disc: "#EF8436" },
  { from: 19, word: "Cozy", icon: "moon", sky: { light: "#D8CDEE", dark: "#2B2350" }, disc: "#FFF6DC" },
  { from: 22, word: "Asleep", icon: "moon-stars", sky: { light: "#1B2440", dark: "#1B2440" }, disc: "#F2E3B3", ink: "#F3EEE2", shut: true },
];
const PET_MS = 60000;
const petted = ctx => ctx.state.petAt > 0 && ctx.now >= ctx.state.petAt && ctx.now - ctx.state.petAt < PET_MS;
const dayKey = ctx => new Intl.DateTimeFormat("en-CA", { timeZone: ctx.timeZone, year: "numeric", month: "2-digit", day: "2-digit" }).format(new Date(ctx.now));

widget = {
  layout: 2,
  initialState: { petAt: 0, day: "", pets: 0 },
  refreshMinutes: RELOAD,
  timeline(ctx) {
    const d = new Date(ctx.now), out = [ctx.state.petAt + PET_MS + 1000];
    for (let n = 0; n < 3; n++) for (const h of [0, ...HOURS.map(p => p.from)]) out.push(new Date(d.getFullYear(), d.getMonth(), d.getDate() + n, h).getTime() + 1000);
    return out.filter(at => at > ctx.now).sort((a, b) => a - b).slice(0, AHEAD).map(at => ({ at, state: {} }));
  },
  actions: {
    pet(ctx) {
      const s = ctx.state, today = dayKey(ctx);
      s.pets = s.day === today ? s.pets + 1 : 1;
      s.day = today;
      s.petAt = ctx.now;
    },
  },
  render(ctx) {
    const W = ctx.width, H = ctx.height, f = ctx.family, s = ctx.state;
    const hr = Number(new Intl.DateTimeFormat("en-US", { timeZone: ctx.timeZone, hour: "numeric", hourCycle: "h23" }).format(new Date(ctx.now)));
    const hour = [...HOURS].reverse().find(p => hr >= p.from) ?? HOURS[4], happy = petted(ctx);
    const word = happy ? "Happy" : hour.word, ink = hour.ink ?? DUSK, gray = { color: ink, opacity: 0.75 };
    const pets = s.day === dayKey(ctx) ? s.pets : 0;
    const t = (text, font, weight, o = {}) => Text(text, { font, weight, color: ink, lineLimit: 1, ...o });
    const at = (x, y, w, h, ...kids) => ZStack({ align: "topLeading", width: w, height: h, frameAlign: "topLeading", offset: { x, y } }, kids);
    // cx is the pet's middle, feet where it sits, h its height. Its body takes the tap.
    const pet = (cx, feet, h, d, dx, dy) => {
      const w = Math.round(h * SHAPE), tw = Math.round(h * 0.56), th = Math.round(h * 0.8);
      return [
        at(dx, dy, d, d, Circle({ fill: hour.disc, width: d, height: d })),
        at(cx - w / 2, feet - h, w, h, picture(happy || !!hour.shut, w, h, NAME + ", " + word)),
        at(cx - tw / 2, feet - th, tw, th, Button({ action: "pet", style: "plain" }, Rectangle({ fill: "clear", width: tw, height: th, label: "Pet " + NAME }))),
      ];
    };
    const said = t(pets ? pets + (pets === 1 ? " pet today" : " pets today") : "No pets yet today", 15, "regular", { color: gray, contentTransition: "numericText" });
    const mood = VStack({ align: "leading", spacing: 3 }, t(NAME, 15, "regular", { color: gray, minScale: 0.7 }), t(word, 34, "bold", { accentable: true }), said);
    const chat = Link("https://claude.ai/new", HStack({ spacing: 6, height: 36, padding: { leading: 14, trailing: 18 }, background: ink, clip: "capsule" }, Icon("chat", { font: 17, weight: "semibold", color: hour.sky }), t("New chat", 15, "semibold", { color: hour.sky })));
    const root = (...kids) => ZStack({ align: "topLeading", frameAlign: "topLeading", fullBleed: true, padding: 0, containerBackground: { linear: [hour.sky, hour.sky] }, tint: ink, color: ink, design: "rounded", ...FULL }, kids);

    if (f === "small") return root(pet(W / 2 + 12, H - 12, 104, 30, 18, 62), at(20, 20, 86, 22, t(NAME, 17, "semibold", { minScale: 0.7 })),
      at(W - 48, 16, 32, 32, Link("https://claude.ai/new", Icon("chat", { label: "New Claude chat", font: 17, weight: "semibold", color: hour.sky, width: 32, height: 32, background: ink, clip: "circle" }))));
    if (f === "medium") return root(pet(W - 86, H - 14, 134, 38, W - 180, 24), at(20, 16, 140, 88, mood), at(16, H - 52, 150, 36, chat));
    // Large sizes add its whole day, the present part strong.
    const day = HStack({ spacing: 0, maxWidth: "infinity" }, HOURS.map(p => VStack({ spacing: 6, maxWidth: "infinity" },
      Icon(p.icon, { font: 17, style: "fill", color: p === hour ? ink : { color: ink, opacity: 0.45 }, label: p.word + (p === hour ? ", now" : "") }), t(p.word, 13, p === hour ? "bold" : "regular", { color: p === hour ? ink : gray }))));
    return root(pet(W / 2, H - 84, f === "large" ? 170 : 300, 60, 24, f === "large" ? 130 : 160), at(20, H - 62, W - 40, 44, day), at(20, 20, 160, 88, mood), at(W - 160, 16, 144, 36, HStack({ width: 144, frameAlign: "trailing" }, chat)));
  },
};
