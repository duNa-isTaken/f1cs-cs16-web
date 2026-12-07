// Bundles the CSJS client library + web/loader.js into one ES module -> out/web/f1cs/csjs-f1cs.js (+ runtime/).
import { build } from "esbuild";
import { cp, mkdir, rm } from "node:fs/promises";
import path from "node:path";
import { pathToFileURL } from "node:url";
const root = path.resolve(path.dirname(new URL(import.meta.url).pathname), "..");
const out = path.join(root, "out/web/f1cs");
await rm(out, { recursive: true, force: true });
await mkdir(out, { recursive: true });
await build({
  entryPoints: [path.join(root, "f1cs/loader.js")],
  bundle: true, format: "esm", target: "es2022", minify: true, sourcemap: false,
  outfile: path.join(out, "csjs-f1cs.js"),
  external: ["./runtime/xash.js"],
  nodePaths: [path.join(root, "game/client/node_modules")],
  logLevel: "warning",
});
await cp(path.join(root, "game/client/dist/runtime"), path.join(out, "runtime"), { recursive: true });
// hidden-tab main loop: Chrome throttles setTimeout in background tabs (1/s, then 1/min) -> see patch_bgloop.mjs
const { patchBgLoop } = await import(pathToFileURL(path.join(root, "f1cs/patch_bgloop.mjs")).href);
patchBgLoop(path.join(out, "runtime/xash.js"));
console.log("f1cs bundle ->", out);
