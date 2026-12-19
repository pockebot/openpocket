// Run a foreground iOS SwiftUI fixture on a NEW disposable simulator only.
// No Xcode project, real device, model provider, signing account, or npm packages.
import { execFileSync } from "node:child_process";
import { randomUUID } from "node:crypto";
import { copyFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, statfsSync } from "node:fs";
import { arch, tmpdir } from "node:os";
import { join } from "node:path";
import { setTimeout as delay } from "node:timers/promises";
import { fileURLToPath } from "node:url";
import { strict as assert } from "node:assert";

const cwd = fileURLToPath(new URL(".", import.meta.url));
const run = (file, ...args) => execFileSync(file, args, {
  cwd, encoding: "utf8", timeout: 45_000, stdio: ["ignore", "pipe", "inherit"],
}).trim();
const simctl = (...args) => run("xcrun", "simctl", ...args);
const simulatorType = "com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro";
const runtime = "com.apple.CoreSimulator.SimRuntime.iOS-26-5";
const app = "ai.openpocket.qa.model";
const challenge = randomUUID().toUpperCase();
const name = "OpenPocket-Model-QA-" + challenge;
const target = arch() === "arm64" ? "arm64" : "x86_64";
const sources = [
  "Core/Arithmetic.swift", "Core/ModelPlanner.swift", "Core/PocketPlanner.swift",
  "Integrations/DeviceIntegration.swift", "Integrations/SystemActions.swift",
  "Tasks/LocalIntelligence.swift", "Tasks/TaskSession.swift", "Workspace/LocalWorkspace.swift",
].map(path => "../OpenPocket/Sources/" + path);
const disk = statfsSync(tmpdir(), { bigint: true });
assert.ok(disk.bavail * disk.bsize >= 40n * 1024n ** 3n, "At least 40 GiB free required for temporary simulator");
const xcode = run("xcodebuild", "-version");
const sdk = run("xcrun", "--sdk", "iphonesimulator", "--show-sdk-path");
const dir = mkdtempSync(join(tmpdir(), "OpenPocket-ModelQA-"));
const bundle = join(dir, "ModelQA.app");
let sim;
try {
  mkdirSync(bundle);
  copyFileSync(join(cwd, "ModelQA.plist"), join(bundle, "Info.plist"));
  run("xcrun", "--sdk", "iphonesimulator", "swiftc", "-swift-version", "5", "-warnings-as-errors",
    "-target", target + "-apple-ios17.0-simulator", "-sdk", sdk,
    "-module-cache-path", join(dir, "Modules"), "-parse-as-library", ...sources,
    "OfflineModel.swift", "ModelSessionTests.swift", "-o", join(bundle, "ModelQA"));
  run("codesign", "-s", "-", bundle);
  const created = simctl("create", name, simulatorType, runtime);
  assert.match(created, /^[A-F0-9]{8}-(?:[A-F0-9]{4}-){3}[A-F0-9]{12}$/i);
  sim = created;
  console.error("Temporary simulator:", name, sim);
  simctl("bootstatus", sim, "-b");
  simctl("install", sim, bundle);
  simctl("launch", sim, app, challenge);
  const data = simctl("get_app_container", sim, app, "data");
  const receipt = join(data, "Library", "Caches", challenge + ".json");
  for (let n = 0; n < 200 && !existsSync(receipt); n++) await delay(150);
  assert.ok(existsSync(receipt), "Timed out waiting for foreground model QA");
  const result = JSON.parse(readFileSync(receipt, "utf8"));
  console.log(JSON.stringify({ xcode, simulatorType, runtime, challenge, ...result }, null, 2));
  assert.equal(result.failure, undefined);
  assert.equal(result.checks.length, 60);
  assert.equal(result.intercepted.length, 12);
} finally {
  try {
    if (sim) {
      const owned = JSON.parse(simctl("list", "devices", "-j")).devices[runtime]
        .find(device => device.udid === sim && device.name === name);
      assert.ok(owned, "Refusing to clean up an unknown simulator");
      if (owned.state !== "Shutdown") simctl("shutdown", sim);
      simctl("delete", sim);
      console.error("Removed temporary simulator:", sim);
    }
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}
