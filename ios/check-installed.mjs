// Explicit, single-target check of an already installed development build.
// Terminates OpenPocket only. No install, pairing, permission changes or UI taps.
import { execFileSync } from "node:child_process";
import { randomUUID } from "node:crypto";
import { existsSync, mkdtempSync, readFileSync, statSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { setTimeout as sleep } from "node:timers/promises";
import assert from "node:assert/strict";

const [mode, id, ...extra] = process.argv.slice(2);
const simulator = mode === "--simulator";
if ((!simulator && mode !== "--device") || extra.length ||
    !/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(id ?? "")) {
  throw Error("Usage: node ios/check-installed.mjs --simulator|--device <explicit UUID>");
}
const bundle = "ai.openpocket.mobile";
const token = randomUUID().toUpperCase();
const receipt = "Library/Caches/OpenPocket-SelfTest-" + token + ".json";
const args = [bundle, "--openpocket-acceptance", "--openpocket-check-id", token];
const run = (...args) => execFileSync("xcrun", args, {
  timeout: 25000, encoding: "utf8", stdio: ["ignore", "pipe", "pipe"],
}).trim();

let path;
if (simulator) {
  const info = JSON.parse(run("simctl", "list", "devices", "booted", "-j"));
  assert.ok(Object.values(info.devices).flat().some(d =>
    d.udid === id.toUpperCase() && d.state === "Booted" && /^OpenPocket[ -]/.test(d.name)),
    "Use an explicitly named OpenPocket disposable simulator");
  path = join(run("simctl", "get_app_container", id, bundle, "data"), receipt);
  run("simctl", "launch", "--terminate-running-process", id, ...args);
} else {
  path = join(mkdtempSync(join(tmpdir(), "openpocket-check-")), "result.json");
  run("devicectl", "device", "process", "launch", "--device", id, "--timeout", "20",
    "--terminate-existing", ...args);
}
const deadline = Date.now() + 18000;
do {
  await sleep(simulator ? 250 : 1500);
  if (!simulator) {
    try {
      run("devicectl", "device", "copy", "from", "--device", id, "--timeout", "5",
        "--domain-type", "appDataContainer", "--domain-identifier", bundle,
        "--source", receipt, "--destination", path);
    } catch {
      if (existsSync(path)) throw Error("Incomplete device receipt");
      continue;
    }
  }
  if (!existsSync(path)) continue;
  assert.ok(statSync(path).size <= 8192, "Oversized receipt");
  const checks = JSON.parse(readFileSync(path, "utf8"));
  assert.ok(Array.isArray(checks) && checks.length === 9, "Incomplete self-test");
  assert.ok(checks.every(c => c.passed === true && typeof c.name === "string" && c.name.length));
  assert.equal(new Set(checks.map(c => c.name)).size, checks.length);
  console.log("PASS: OpenPocket cold-start self-test 9/9 (" + mode.slice(2) + ")");
  console.log("Receipt:", path);
  process.exit(0);
} while (Date.now() < deadline);
throw Error("No fresh receipt. Check unlock state and installed build (requires build 2+).");
