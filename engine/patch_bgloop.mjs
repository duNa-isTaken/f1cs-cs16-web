// F1CS: hidden-tab main loop fix for the Emscripten glue (runtime/xash.js).
//
// host.c (Host_VisibilityChangeCallback) switches the main loop to EM_TIMING_SETTIMEOUT(16 ms) while
// the tab is hidden. Chrome throttles timers in hidden tabs: ~1 wake-up/s plus a CPU budget
// (-> one engine frame every ~2 s) and, after 5 minutes hidden, one wake-up per MINUTE (intensive
// throttling; the old WebRTC client was exempt, WebSocket pages are not). The client then read packets
// and sent commands every ~2 s / ~60 s, so the server measured 1.5 s ... 120 s pings for alt-tabbed
// players (most of the [F1CS-NET] log) and they got a catch-up freeze on return.
// Timers inside a dedicated Worker are not throttled, so while hidden the loop is driven by a tiny blob
// worker at ~30 Hz (half the CPU of foreground). Visible tabs are untouched (rAF). If the worker cannot
// be created or fails, it falls back to the original setTimeout path.
//
// Usage: node patch_bgloop.mjs <path/to/xash.js>   (idempotent; exits 2 if the glue changed)
// engine/build.mjs calls patchBgLoop() on out/web/f1cs/runtime/xash.js after copying the runtime.
import { readFileSync, writeFileSync } from "node:fs";
import { pathToFileURL } from "node:url";

const MARK = "F1CS_BGLOOP_V1";
const ANCHOR_FN = "  var _emscripten_set_main_loop_timing = (mode, value) => {\n";
const ANCHOR_TIMEOUT =
  "          setTimeout(MainLoop.runner, timeUntilNextTick); // doing this each time means that on exception, we stop\n";

const HELPER = `  // ${MARK}: unthrottled timer for the hidden-tab main loop (see engine/patch_bgloop.mjs in F1CS).
  var F1CS_BG_MIN_MS = 33;
  var f1csBg = { w: null, seq: 0, cbs: new Map() };
  var f1csBgFail = () => {
      f1csBg.w = false;
      var pending = [...f1csBg.cbs.values()];
      f1csBg.cbs.clear();
      for (var cb of pending) setTimeout(cb, 0);
    };
  var f1csBgTimeout = (cb, ms) => {
      if (f1csBg.w === false) return false;
      try {
        if (!f1csBg.w) {
          var src = 'onmessage=function(e){var d=e.data;setTimeout(function(){postMessage(d[0])},d[1])}';
          var w = new Worker(URL.createObjectURL(new Blob([src], { type: 'text/javascript' })));
          w.onmessage = (e) => {
            var f = f1csBg.cbs.get(e.data);
            f1csBg.cbs.delete(e.data);
            if (f) f();
          };
          w.onerror = (e) => { try { e.preventDefault(); } catch (x) {} f1csBgFail(); };
          f1csBg.w = w;
        }
        var id = ++f1csBg.seq;
        f1csBg.cbs.set(id, cb);
        f1csBg.w.postMessage([id, ms]);
        return true;
      } catch (e) {
        f1csBg.w = false;
        return false;
      }
    };
`;

const HIDDEN_BRANCH =
  "          if (typeof document != 'undefined' && document.hidden && " +
  "f1csBgTimeout(MainLoop.runner, Math.max(0, MainLoop.tickStartTime + Math.max(value, F1CS_BG_MIN_MS) - _emscripten_get_now())|0)) return; // " +
  MARK + "\n";

export function patchBgLoop(file) {
  let s = readFileSync(file, "utf8");
  if (s.includes(MARK)) return false;
  for (const a of [ANCHOR_FN, ANCHOR_TIMEOUT]) {
    if (s.split(a).length !== 2) {
      throw new Error(`patchBgLoop: anchor not found exactly once in ${file} (Emscripten glue changed?): ${a.trim()}`);
    }
  }
  s = s.replace(ANCHOR_FN, HELPER + ANCHOR_FN);
  s = s.replace(ANCHOR_TIMEOUT, HIDDEN_BRANCH + ANCHOR_TIMEOUT);
  writeFileSync(file, s); // in place (same inode)
  return true;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const file = process.argv[2];
  if (!file) { console.error("usage: node patch_bgloop.mjs <xash.js>"); process.exit(1); }
  try {
    console.log(patchBgLoop(file) ? `patched ${file}` : `already patched ${file}`);
  } catch (e) {
    console.error(e.message);
    process.exit(2);
  }
}
