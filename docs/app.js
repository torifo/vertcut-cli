// vertcut browser demo — loads the WebAssembly core and runs GPX analysis
// fully client-side. Nothing is uploaded.

let ex = null;
const dec = new TextDecoder();
const reduced = window.matchMedia("(prefers-reduced-motion: reduce)").matches;

async function init() {
  const res = await fetch("vertcut.wasm");
  const { instance } = await WebAssembly.instantiateStreaming(res, {});
  ex = instance.exports;
}
const ready = init();

const $ = (id) => document.getElementById(id);
const readStr = (ptr, len) => dec.decode(new Uint8Array(ex.memory.buffer, ptr, len));

// Run the wasm analysis over raw GPX bytes; returns {json, svg} or {error}.
function analyze(bytes) {
  const ptr = ex.inputAlloc(bytes.length);
  if (!ptr) return { error: "Out of memory" };
  new Uint8Array(ex.memory.buffer, ptr, bytes.length).set(bytes);
  const rc = ex.analyze(ptr, bytes.length);
  const out = rc !== 0
    ? { error: readStr(ex.errPtr(), ex.errLen()) }
    : { json: readStr(ex.jsonPtr(), ex.jsonLen()), svg: readStr(ex.svgPtr(), ex.svgLen()) };
  ex.inputFree(ptr, bytes.length);
  return out;
}

const errBox = $("error");
const result = $("result");

function showError(msg) {
  $("error-msg").textContent = msg;
  errBox.style.display = "flex";
  result.style.display = "none";
}

let lastSvg = "";
let lastJson = "";

function fmtDuration(s) {
  if (s == null) return null;
  const neg = s < 0; s = Math.abs(s);
  const pad = (n) => String(n).padStart(2, "0");
  return (neg ? "-" : "") + `${pad(Math.floor(s / 3600))}:${pad(Math.floor((s % 3600) / 60))}:${pad(s % 60)}`;
}

const stat = (kEn, kJa, v) =>
  `<div class="stat"><div class="k"><span class="en">${kEn}</span><span class="ja">${kJa}</span></div><div class="v">${v}</div></div>`;

// Tasteful reveal: draw the elevation curve, fade the area, pop the peak marker.
function animateProfile(svgEl) {
  if (reduced || !svgEl) return;
  const poly = svgEl.querySelector("polyline");
  const area = svgEl.querySelector("polygon");
  const circle = svgEl.querySelector("circle");
  if (area) area.animate([{ opacity: 0 }, { opacity: 1 }], { duration: 700, easing: "ease-out" });
  if (poly) {
    const len = poly.getTotalLength();
    poly.style.strokeDasharray = len;
    poly.style.strokeDashoffset = String(len);
    poly.getBoundingClientRect(); // force reflow so the transition runs
    poly.style.strokeDashoffset = "0";
    poly.animate(
      [{ strokeDashoffset: len }, { strokeDashoffset: 0 }],
      { duration: 1000, easing: "cubic-bezier(.22,1,.36,1)" }
    );
  }
  if (circle) circle.animate([{ opacity: 0 }, { opacity: 0 }, { opacity: 1 }], { duration: 1050, easing: "ease-out" });
}

const PROFILE_LABEL_EN = "Elevation profile";
const PROFILE_LABEL_JA = "標高プロファイル";
const isJa = () => document.body.classList.contains("lang-ja");

// Localize the title baked into the generated SVG to match the UI language.
function localizeProfileSvg(container) {
  const t = [...container.querySelectorAll("text")].find(
    (n) => n.textContent === PROFILE_LABEL_EN || n.textContent === PROFILE_LABEL_JA
  );
  if (t) t.textContent = isJa() ? PROFILE_LABEL_JA : PROFILE_LABEL_EN;
}

function render(out, name) {
  if (out.error) return showError(out.error);
  errBox.style.display = "none";
  lastSvg = out.svg;
  lastJson = out.json;

  $("src-name").innerHTML =
    `<span class="en">Elevation profile</span><span class="ja">標高プロファイル</span>`;
  // The name comes from the dropped file, so it must stay plain text.
  if (name) $("src-name").append(` · ${name}`);
  const profile = $("profile");
  profile.innerHTML = out.svg;
  localizeProfileSvg(profile);
  animateProfile(profile.querySelector("svg"));

  const d = JSON.parse(out.json);
  $("json").textContent = JSON.stringify(d, null, 2);

  const net = d.gain_m - d.loss_m;
  const range = d.ele_max != null && d.ele_min != null ? d.ele_max - d.ele_min : null;
  const kmh = d.elapsed_s ? (d.distance_m / d.elapsed_s) * 3.6 : null;
  const cells = [
    stat("Distance", "距離", `${(d.distance_m / 1000).toFixed(2)} <small>km</small>`),
    stat("Climb", "獲得・損失", `<span class="up">↑${Math.round(d.gain_m)}</span> <span class="down">↓${Math.round(d.loss_m)}</span> <small>m</small>`),
    stat("Net", "正味", `${net >= 0 ? "+" : ""}${Math.round(net)} <small>m</small>`),
    range != null ? stat("Elevation", "標高", `${Math.round(d.ele_min)}–${Math.round(d.ele_max)} <small>m</small>`) : "",
    d.elapsed_s != null ? stat("Duration", "時間", `${fmtDuration(d.elapsed_s)}${kmh ? ` <small>· ${kmh.toFixed(1)} km/h</small>` : ""}`) : "",
    stat("Max grade", "最大勾配", `${d.grade_max >= 0 ? "+" : ""}${d.grade_max.toFixed(1)} <small>%</small>`),
    stat("Steep", "急勾配", `${d.steep_pct.toFixed(1)} <small>%</small>`),
    stat("Points", "点数", `${d.point_count}`),
  ].filter(Boolean).join("");
  const statsEl = $("stats");
  statsEl.innerHTML = cells;
  if (!reduced) {
    [...statsEl.children].forEach((el, i) =>
      el.animate(
        [{ opacity: 0, transform: "translateY(6px)" }, { opacity: 1, transform: "translateY(0)" }],
        { duration: 340, delay: i * 40, easing: "ease-out", fill: "backwards" }
      )
    );
  }

  result.style.display = "block";
}

async function handleFile(file) {
  if (!file) return;
  await ready;
  try {
    const buf = new Uint8Array(await file.arrayBuffer());
    render(analyze(buf), file.name);
  } catch (e) {
    showError("Could not read file: " + e.message);
  }
}

function download(name, text, type) {
  const blob = new Blob([text], { type });
  const url = URL.createObjectURL(blob);
  const a = document.createElement("a");
  a.href = url; a.download = name;
  a.click();
  URL.revokeObjectURL(url);
}

// --- wiring ---
const drop = $("drop");
const fileInput = $("file");
drop.addEventListener("click", (e) => { if (e.target.tagName !== "BUTTON") fileInput.click(); });
drop.addEventListener("keydown", (e) => { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); fileInput.click(); } });
$("pick").addEventListener("click", (e) => { e.stopPropagation(); fileInput.click(); });
fileInput.addEventListener("change", (e) => handleFile(e.target.files[0]));

["dragenter", "dragover"].forEach((ev) =>
  drop.addEventListener(ev, (e) => { e.preventDefault(); drop.classList.add("over"); }));
["dragleave", "drop"].forEach((ev) =>
  drop.addEventListener(ev, (e) => { e.preventDefault(); drop.classList.remove("over"); }));
drop.addEventListener("drop", (e) => handleFile(e.dataTransfer.files[0]));

$("sample").addEventListener("click", async (e) => {
  e.stopPropagation();
  await ready;
  try {
    const res = await fetch("sample.gpx");
    render(analyze(new Uint8Array(await res.arrayBuffer())), "sample.gpx");
  } catch (err) {
    showError("Could not load sample: " + err.message);
  }
});

$("dl-svg").addEventListener("click", () => {
  const svg = isJa() ? lastSvg.replace(`>${PROFILE_LABEL_EN}<`, `>${PROFILE_LABEL_JA}<`) : lastSvg;
  download("elevation-profile.svg", svg, "image/svg+xml");
});
$("dl-json").addEventListener("click", () => download("vertcut.json", lastJson, "application/json"));
$("copy-json").addEventListener("click", (e) => {
  navigator.clipboard.writeText(lastJson);
  const b = e.currentTarget;
  b.classList.add("done");
  setTimeout(() => b.classList.remove("done"), 1400);
});

// --- language toggle (Japanese-first, remembers the choice) ---
function setLang(l) {
  const ja = l === "ja";
  document.body.classList.toggle("lang-ja", ja);
  document.documentElement.lang = ja ? "ja" : "en";
  $("lang-en").setAttribute("aria-pressed", String(!ja));
  $("lang-ja").setAttribute("aria-pressed", String(ja));
  localizeProfileSvg($("profile")); // keep the rendered figure's title in sync
  try { localStorage.setItem("vc-lang", l); } catch (_) {}
}
$("lang-en").addEventListener("click", () => setLang("en"));
$("lang-ja").addEventListener("click", () => setLang("ja"));
try { if (localStorage.getItem("vc-lang") === "en") setLang("en"); } catch (_) {}
