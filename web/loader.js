// F1CS web loader: bundles the CSJS client library and starts the game for the XP web shell.
//  - game files: gamefiles.zip (the valve.zip from CSJS `make assets`), cached in IndexedDB in 64 MB chunks and
//    mounted as a pk3 without extraction; optional extra/content.zip (mod pack content) is extracted on top.
//  - per-map lazy content: extra/lazy.json + /lazy/cstrike/<path> (downloaded when the engine asks for a map).
//  - exposes window.__engine (Cmd_ExecuteString, FS) for the shell.
// Part of F1CS (https://github.com/duNa-isTaken/f1cs-cs16-web). Based on CSJS by LK.
import { createCSClient } from "../game/client/dist/index.js";
import { Uint8ArrayReader, Uint8ArrayWriter, ZipReader } from "@zip.js/zip.js";

const $ = (id) => document.getElementById(id);
const loadingStatus = $("loading-status");
const progressBar = $("progress-bar");
const playButton = $("play-button");
const playerNameInput = $("player-name-input");

function updateStatus(text) { if (loadingStatus) loadingStatus.innerText = text; }
function updateProgress(value, max) { if (progressBar) { progressBar.max = max; progressBar.value = value; } }

const PLAYER_NAME_KEY = "player-name";
try { const saved = localStorage.getItem(PLAYER_NAME_KEY); if (saved && playerNameInput && !playerNameInput.value) playerNameInput.value = saved; } catch {}
const getPlayerName = () => (playerNameInput?.value || "").trim();
const cachePlayerName = (name) => { try { localStorage.setItem(PLAYER_NAME_KEY, name); } catch {} };

const pendingCommands = [];
let client = null;
const engine = {
  Cmd_ExecuteString(cmd) {
    if (client) { try { client.command(String(cmd)); } catch (e) { console.warn("[f1cs] command:", e); } }
    else pendingCommands.push(String(cmd));
  },
  em: { FS: null },
  get client() { return client; },
};
window.__engine = engine;

const nativeExitPointerLock = document.exitPointerLock?.bind(document);
if (nativeExitPointerLock) {
  document.exitPointerLock = () => { window.__f1csNoMenuUntil = performance.now() + 1500; return nativeExitPointerLock(); };
}
window.__f1csTeamMenu = () => { try { window.showTeamSel?.(); } catch {} };
window.dispatchEvent(new CustomEvent("cs-engine-ready"));

const DBN = "cs16cache", STORE = "files", CH = 64 * 1024 * 1024;
const FILE_KEY = "gamefiles.zip";
const EXTRA_URL = "extra/content.zip";
const openDB = () => new Promise((res, rej) => {
  const r = indexedDB.open(DBN, 1);
  r.onupgradeneeded = () => r.result.createObjectStore(STORE);
  r.onsuccess = () => res(r.result);
  r.onerror = () => rej(r.error);
});
const iGet = (db, k) => new Promise((res, rej) => {
  const q = db.transaction(STORE, "readonly").objectStore(STORE).get(k);
  q.onsuccess = () => res(q.result); q.onerror = () => rej(q.error);
});
const iPut = (db, k, v) => new Promise((res, rej) => {
  const tx = db.transaction(STORE, "readwrite");
  tx.objectStore(STORE).put(v, k);
  tx.oncomplete = () => res(); tx.onerror = () => rej(tx.error);
});

async function pacedFetch(url, label, slack = 0) {
  let total = 0, ranges = false;
  try {
    const h = await fetch(url, { method: "HEAD", cache: "no-store" });
    total = parseInt(h.headers.get("Content-Length") || "0", 10);
    ranges = (h.headers.get("Accept-Ranges") || "").includes("bytes");
  } catch {}
  if (!total || !ranges) {
    const r = await fetch(url, { cache: "no-store" });
    if (!r.ok) throw new Error("status " + r.status);
    const ab = new Uint8Array(await r.arrayBuffer());
    if (!slack) return ab;
    const big = new Uint8Array(ab.length + slack); big.set(ab);
    return big.subarray(0, ab.length);
  }
  const out = new Uint8Array(total + slack);
  let off = 0, shown = 0;
  while (off < total) {
    const end = Math.min(off + 8 * 1024 * 1024, total) - 1;
    let ok = false, err;
    for (let k = 0; k < 6 && !ok; k++) {
      try {
        const r = await fetch(url, { headers: { Range: `bytes=${off}-${end}` }, cache: "no-store" });
        if (r.status !== 206) throw new Error("status " + r.status);
        const ab = new Uint8Array(await r.arrayBuffer());
        if (!ab.length) throw new Error("empty chunk");
        out.set(ab.subarray(0, total - off), off);
        off += ab.length; ok = true;
      } catch (x) { err = x; await new Promise((z) => setTimeout(z, 500 * (k + 1))); }
    }
    if (!ok) throw err;
    const now = performance.now();
    if (now - shown > 500) { shown = now; updateStatus(`${label}: ${(off / 1048576) | 0}/${(total / 1048576) | 0} MB`); updateProgress(off, total); }
  }
  return out.subarray(0, total);
}

async function getGameFiles(db) {
  if (db) {
    try {
      const m = await iGet(db, FILE_KEY + ":meta");
      let srv = 0;
      try { const h = await fetch(FILE_KEY, { method: "HEAD" }); srv = parseInt(h.headers.get("Content-Length") || "0", 10); } catch {}
      if (m && m.n && (!srv || srv === m.size)) {
        updateStatus("Loading cached game files...");
        const out = new Uint8Array(m.size + PK3_SLACK); let off = 0, ok = true;
        for (let i = 0; i < m.n; i++) {
          const c = await iGet(db, FILE_KEY + ":" + i); if (!c) { ok = false; break; }
          out.set(new Uint8Array(c), off); off += c.byteLength;
        }
        if (ok && off === m.size) return out.subarray(0, m.size);
      }
    } catch {}
  }
  updateStatus("Downloading game files...");
  const buf = await pacedFetch(FILE_KEY, "Downloading game files", PK3_SLACK);
  if (db) {
    try {
      const n = Math.ceil(buf.byteLength / CH);
      for (let i = 0; i < n; i++) await iPut(db, FILE_KEY + ":" + i, buf.buffer.slice(buf.byteOffset + i * CH, buf.byteOffset + Math.min((i + 1) * CH, buf.byteLength)));
      await iPut(db, FILE_KEY + ":meta", { n, size: buf.byteLength });
    } catch {}
  }
  return buf;
}

async function getExtra(db) {
  let sz = 0, lm = "";
  try {
    const h = await fetch(EXTRA_URL, { method: "HEAD", cache: "no-store" });
    if (!h.ok) return null;
    sz = parseInt(h.headers.get("Content-Length") || "0", 10);
    lm = h.headers.get("Last-Modified") || "";
  } catch { return null; }
  const key = sz + "|" + lm;
  if (db) {
    try { if ((await iGet(db, "extra:meta")) === key) { const b = await iGet(db, "extra:data"); if (b) return new Uint8Array(b); } } catch {}
  }
  const buf = await pacedFetch(EXTRA_URL, "Downloading extra content");
  if (db) { try { await iPut(db, "extra:data", buf.buffer); await iPut(db, "extra:meta", key); } catch {} }
  return buf;
}

async function extractZip(fs, bytes, label) {
  const reader = new ZipReader(new Uint8ArrayReader(bytes), { useWebWorkers: false });
  try {
    const entries = (await reader.getEntries()).filter((e) => !e.directory);
    let i = 0;
    for (const entry of entries) {
      const name = entry.filename.replace(/^\/+/, "");
      if (!name || name.split("/").some((p) => p === "..")) continue;
      const path = "/rodir/" + name;
      fs.mkdirTree(path.slice(0, path.lastIndexOf("/")));
      fs.writeFile(path, await entry.getData(new Uint8ArrayWriter()));
      knownFiles.add(name.toLowerCase());
      if (++i % 50 === 0 || i === entries.length) { updateStatus(`${label} (${i}/${entries.length})`); updateProgress(i, entries.length); }
    }
  } finally { await reader.close(); }
}

const PK3_SLACK = 4 * 1024 * 1024;

async function mountGamePk3(fs, zip) {
  const len = zip.byteLength;
  if (zip.buffer.byteLength - zip.byteOffset < len + 64 * 1024) throw new Error("pk3: no free space");
  const big = new Uint8Array(zip.buffer, zip.byteOffset, zip.buffer.byteLength - zip.byteOffset);
  const dv = new DataView(big.buffer, big.byteOffset, big.byteLength);
  let e = len - 22;
  while (e >= 0 && dv.getUint32(e, true) !== 0x06054b50) e--;
  if (e < 0) throw new Error("pk3: no EOCD");
  const count = dv.getUint16(e + 10, true);
  let p = dv.getUint32(e + 16, true);
  const groups = new Map(), loose = new Set();
  const dec = new TextDecoder("latin1");
  for (let i = 0; i < count; i++) {
    if (dv.getUint32(p, true) !== 0x02014b50) throw new Error("pk3: corrupt central directory");
    const nl = dv.getUint16(p + 28, true), xl = dv.getUint16(p + 30, true), cl = dv.getUint16(p + 32, true);
    const name = dec.decode(big.subarray(p + 46, p + 46 + nl));
    const rec = p; p += 46 + nl + xl + cl;
    const slash = name.indexOf("/");
    if (slash <= 0 || name.endsWith("/") || name.split("/").some((x) => x === "..")) continue;
    const game = name.slice(0, slash), rest = name.slice(slash + 1);
    if (!rest.includes("/") && !/\.(wad|pak|pk3)$/i.test(rest)) { loose.add(name); continue; }
    if (/^(dlls|cl_dlls)\//i.test(rest)) continue;
    if (!groups.has(game)) groups.set(game, []);
    groups.get(game).push({ rec, cut: slash + 1, nl });
    knownFiles.add(name.toLowerCase());
  }
  let w = len;
  const ends = [];
  for (const [game, list] of groups) {
    const start = w;
    for (const r of list) {
      const nnl = r.nl - r.cut;
      if (w + 46 + nnl + 22 > big.byteLength) throw new Error("pk3: not enough free space");
      big.copyWithin(w, r.rec, r.rec + 46);
      dv.setUint16(w + 28, nnl, true); dv.setUint16(w + 30, 0, true); dv.setUint16(w + 32, 0, true);
      big.copyWithin(w + 46, r.rec + 46 + r.cut, r.rec + 46 + r.nl);
      w += 46 + nnl;
    }
    const size = w - start;
    dv.setUint32(w, 0x06054b50, true); dv.setUint16(w + 4, 0, true); dv.setUint16(w + 6, 0, true);
    dv.setUint16(w + 8, list.length, true); dv.setUint16(w + 10, list.length, true);
    dv.setUint32(w + 12, size, true); dv.setUint32(w + 16, start, true); dv.setUint16(w + 20, 0, true);
    w += 22;
    ends.push([game, w, list.length]);
  }
  for (const [game, end, n] of ends) {
    fs.mkdirTree("/rodir/" + game);
    fs.writeFile("/rodir/" + game + "/f1cs_base.pk3", big.subarray(0, end), { canOwn: true });
    console.log(`[f1cs] pk3 mounted: ${game} (${n} files)`);
  }
  const reader = new ZipReader(new Uint8ArrayReader(zip), { useWebWorkers: false });
  try {
    for (const entry of await reader.getEntries()) {
      if (!loose.has(entry.filename)) continue;
      knownFiles.add(entry.filename.toLowerCase());
      const path = "/rodir/" + entry.filename;
      fs.mkdirTree(path.slice(0, path.lastIndexOf("/")));
      fs.writeFile(path, await entry.getData(new Uint8ArrayWriter()));
    }
  } finally { await reader.close(); }
}

let gameZip = null, extraZip = null;

const knownFiles = new Set();
let lazyIndex = null, lazyLower = null, cacheDb = null, gameFS = null;
async function loadLazyIndex() {
  try {
    const r = await fetch("extra/lazy.json", { cache: "no-store" });
    if (!r.ok) return;
    lazyIndex = await r.json();
    lazyLower = new Map(Object.keys(lazyIndex.files || {}).map((k) => [k.toLowerCase(), k]));
  } catch (x) { console.warn("[f1cs] lazy.json:", x); }
}
function lazyBadge(text) {
  let el = document.getElementById("f1cs-lazy");
  if (!text) { el?.remove(); return; }
  if (!el) {
    el = document.createElement("div"); el.id = "f1cs-lazy";
    el.style.cssText = "position:fixed;left:50%;bottom:18%;transform:translateX(-50%);z-index:10005;background:rgba(10,11,15,.85);color:#eee;font:600 15px Tahoma,sans-serif;padding:10px 18px;border-top:3px solid #f0b030;border-radius:3px;pointer-events:none";
    document.body.appendChild(el);
  }
  el.textContent = text;
}
async function onMapResources(map, resources) {
  if (!lazyIndex || !gameFS) return;
  const fs = gameFS, files = lazyIndex.files || {};
  const want = new Set(lazyIndex.maps?.[String(map).toLowerCase()] || []);
  for (const r of resources || []) { const real = lazyLower.get(String(r).toLowerCase()); if (real) want.add(real); }
  const todo = [...want].filter((p) => files[p] && !knownFiles.has("cstrike/" + p.toLowerCase()) && !knownFiles.has("valve/" + p.toLowerCase()));
  if (!todo.length) return;
  const total = todo.reduce((a, p) => a + files[p][0], 0);
  let done = 0, bytes = 0, failed = 0;
  const show = () => lazyBadge(`Preparing map content (${map}): ${done}/${todo.length} · ${(bytes / 1048576).toFixed(1)}/${(total / 1048576).toFixed(1)} MB`);
  show();
  if (!cacheDb) { try { cacheDb = await openDB(); } catch {} }
  const one = async (p) => {
    const ver = files[p].join("|"), key = "lazy:" + p;
    let data = null;
    if (cacheDb) { try { const c = await iGet(cacheDb, key); if (c && c.v === ver && c.d) data = c.d; } catch {} }
    if (!data) {
      for (let k = 0; k < 3 && !data; k++) {
        try {
          const r = await fetch("lazy/cstrike/" + p.split("/").map(encodeURIComponent).join("/"), { cache: "no-store" });
          if (!r.ok) throw new Error("status " + r.status);
          data = await r.arrayBuffer();
        } catch (x) { if (k === 2) { console.warn("[f1cs] download failed:", p, x); failed++; } else await new Promise((z) => setTimeout(z, 400 * (k + 1))); }
      }
      if (data && cacheDb) { try { await iPut(cacheDb, key, { v: ver, d: data }); } catch {} }
    }
    if (data) {
      const path = "/rodir/cstrike/" + p;
      fs.mkdirTree(path.slice(0, path.lastIndexOf("/")));
      fs.writeFile(path, new Uint8Array(data));
      knownFiles.add("cstrike/" + p.toLowerCase());
    }
    done++; bytes += files[p][0]; show();
  };
  const queue = todo.slice();
  await Promise.all([0, 1, 2, 3].map(async () => { while (queue.length) await one(queue.shift()); }));
  console.log(`[f1cs] map content: ${map} ${todo.length - failed}/${todo.length} files`);
  lazyBadge(null);
}

async function initApp() {
  try {
    updateStatus("Preparing game engine...");
    let db = null;
    try { db = await openDB(); } catch {}
    gameZip = await getGameFiles(db);
    cacheDb = db;
    await loadLazyIndex();
    try { extraZip = await getExtra(db); } catch (x) { console.warn("extra content:", x); }
    updateStatus("Game ready!");
    updateProgress(1, 1);
    playButton.addEventListener("click", (ev) => { ev.preventDefault(); start(); });
    playButton.disabled = false;
  } catch (e) {
    console.error("Failed to load game:", e);
    updateStatus("The game could not be loaded. Please try again later.");
  }
}

function serverUrl() {
  return (location.protocol === "https:" ? "wss://" : "ws://") + location.host + "/ws";
}

async function start() {
  if (client || start.busy) return;
  start.busy = true;
  document.getElementById("desktop")?.remove();
  const name = getPlayerName() || "Player";
  cachePlayerName(name);
  const canvas = $("canvas");
  const touch = !window.matchMedia("(hover: hover)").matches;
  try {
    await createCSClient({
      canvas,
      server: { websocketUrl: serverUrl() },
      player: { name, touchControls: touch },
      additionalArguments: [
        "+_vgui_menus", "0",
        "+cl_test_bandwidth", "0",
        "+cl_dlmax", "32000",
        "+rate", "100000",
        "+cl_updaterate", "100",
        "+cl_cmdrate", "100",
        "+ex_interp", "0.05",
        "+voice_enable", "0",
      ],
      prepareFiles: async (fs) => {
        gameFS = fs;
        updateStatus("Preparing game files...");
        let pk3ok = false;
        try { await mountGamePk3(fs, gameZip); pk3ok = true; }
        catch (x) { console.warn("[f1cs] pk3 mount failed, falling back to zip extraction:", x); }
        if (!pk3ok) await extractZip(fs, gameZip, "Loading game files");
        if (extraZip) {
          try { await extractZip(fs, extraZip, "Loading extra content"); } catch (x) { console.warn("extra content:", x); }
        }
        gameZip = extraZip = null;
      },
      onMapResources,
      onConsole: (level, line) => { (level === "error" ? console.error : console.log)(line); },
      onReady: (c) => {
        client = c;
        engine.em.FS = c.filesystem;
        const queued = pendingCommands.splice(0);
        for (const cmd of queued) { try { c.command(cmd); } catch {} }
        window.dispatchEvent(new CustomEvent("cs-engine-ready"));
      },
      onError: (error) => {
        console.log("[f1cs] " + (error?.message || error));
        try { window.showDisconnect?.(error?.message || "Disconnected."); } catch {}
      },
      onExit: () => { try { window.showDisconnect?.("Disconnected."); } catch {} },
    });
  } catch (e) {
    console.error("[f1cs] game failed to start:", e);
    try { window.showDisconnect?.("Game failed to start: " + (e?.message || e)); } catch {}
  } finally { start.busy = false; }
  window.addEventListener("beforeunload", (t) => { t.preventDefault(); t.returnValue = ""; return ""; });
}

initApp();
