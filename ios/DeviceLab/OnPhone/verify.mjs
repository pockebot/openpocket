// Verifies evidence, NOT the ability to send input. Use --require-ready to
// fail when either on-phone visual check or the local model is unavailable.
import assert from "node:assert/strict";
import { readFileSync, readdirSync, statSync } from "node:fs";
import { join } from "node:path";

const [dir, mode, ...rest] = process.argv.slice(2);
if (!dir || (mode && mode !== "--require-ready") || rest.length) {
  throw Error("Usage: node verify.mjs <probe receipts directory> [--require-ready]");
}
function read(file) {
  const path = join(dir, file);
  assert.ok(statSync(path).size < 16384, "Oversized receipt");
  return JSON.parse(readFileSync(path, "utf8"));
}
const tests = read("self-test-6.json");
assert.equal(tests.length, 9);
assert.equal(new Set(tests.map(t => t.name)).size, 9);
assert.ok(tests.every(t => t.passed === true && typeof t.name === "string" && t.name.length > 0));
const files = readdirSync(dir).filter(name => /^probe-[0-9A-F]{8}(?:-[0-9A-F]{4}){3}-[0-9A-F]{12}\.json$/.test(name));
const reports = files.map(name => {
  const data = read(name);
  assert.equal(name, "probe-" + data.run + ".json");
  assert.equal(data.source, "synthetic");
  assert.equal(data.version, "0.2.4");
  return data;
}).filter(data => data.build === "6");
assert.ok(reports.length > 0, "No receipt for installed diagnostic build 6");
let ready = true;
for (const record of reports) {
  const match = /^Please use the calculate operation to add (\d+) and (\d+)\.$/.exec(record.prompt);
  assert.ok(match && +match[1] >= 21 && +match[1] <= 43 && +match[2] >= 3 && +match[2] <= 12);
  assert.equal(record.target, String(+match[1] + +match[2]));
  assert.ok(/^(verified|failed|timeout|unexpected-plan|wrong-provider|unexpected-action|unavailable)$/.test(record.model));
  assert.ok(typeof record.availability === "string" && record.availability.length);
  for (const key of ["policy", "reference"]) {
    assert.ok(typeof record[key] === "string" && /^(verified$|step [0-2]: |negative 0: |cancelled$)/.test(record[key]));
  }
  const variations = record.vision.split("\n").filter(x => /^(540|810|1080|1620) (light|dark) /.test(x));
  assert.equal(new Set(variations.map(x => x.split(" ").slice(0, 2).join(" "))).size, 8);
  const vision = record.policy === "verified" && record.reference === "verified";
  const model = record.model === "verified";
  console.log("Probe " + record.target + ": self-test 9/9; model " + record.model +
              "; synthetic vision " + (vision ? "verified" : "NOT verified") + "; real input NOT tested");
  ready &&= vision && model;
}
if (mode && !ready) process.exitCode = 1;
