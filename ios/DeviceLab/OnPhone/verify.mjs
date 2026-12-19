// Evidence validity, synthetic screen recognition and model availability are
// separate. None of these checks establishes real input delivery.
import assert from "node:assert/strict";
import { lstatSync, readFileSync, readdirSync } from "node:fs";
import { basename, dirname, join, resolve } from "node:path";
import { pathToFileURL } from "node:url";

const names = [
  "多步规划和写入前确认", "旧确认无法批准下一步", "计算和搜索", "受保护的测试文件重读",
  "退到后台取消待确认任务", "无效步骤不会写入", "阻止跨应用后继续执行", "联网前单次确认",
  "拒绝不安全链接且不请求模型"
];
const probe = /^probe-[0-9A-F]{8}(?:-[0-9A-F]{4}){3}-[0-9A-F]{12}\.json$/;
const models = new Set(["verified", "failed", "timeout", "unexpected-plan", "wrong-provider",
                       "unexpected-action", "unavailable"]);
const available = "可使用系统的本机模型，不需要 API 密钥。";
const builds = ["6", "7", "8", "9", "10"];

export function argumentsFor([dir, ...args]) {
  const usage = "Usage: node verify.mjs <receipts> [--build " + builds.join("|") + "] [--require-vision|--require-ready]";
  if (!dir || dir.startsWith("-")) throw Error(usage);
  const parent = basename(dirname(resolve(dir)));
  const inferred = /^Build(\d+)$/.exec(parent)?.[1] ?? (parent === "ios-probe" ? "6" : undefined);
  let build, mode;
  while (args.length) {
    const arg = args.shift();
    if (arg === "--build" && !build && args.length) build = args.shift();
    else if (!mode && ["--require-ready", "--require-vision"].includes(arg)) mode = arg;
    else throw Error(usage);
  }
  build ??= inferred ?? "6";
  if (!builds.includes(build) || (inferred && build !== inferred)) throw Error(usage);
  return { dir, build, mode };
}

function inspect(record, build) {
  const match = /^Please use the calculate operation to add ([1-9]\d*) and ([1-9]\d*)\.$/.exec(record.prompt);
  assert.ok(match && +match[1] >= 21 && +match[1] <= 43 && +match[2] >= 3 && +match[2] <= 12);
  assert.equal(record.target, String(+match[1] + +match[2]));
  assert.ok(models.has(record.model));
  assert.ok(typeof record.availability === "string" && record.availability.trim());
  if (record.model === "verified") assert.equal(record.availability, available);
  for (const key of ["policy", "reference"]) {
    assert.ok(typeof record[key] === "string" &&
      /^(?:verified|(?:step [0-2]|negative 0): .+|cancelled)$/.test(record[key]));
    // Only a rejection with a readable frame carries intermediate evidence.
    // These diagnostic matches never make a rejected step a success.
    if (build === "10" && record[key].includes(" columns:")) {
      assert.match(record[key], / glyphs:\S+ native:(?:consistent|rejected)(?: [^:]*)? scaled:(?:missing|(?:consistent|rejected)(?: [^:]*)?)$/);
    }
  }
  const variations = record.vision.split("\n").filter(x => /^(540|810|1080|1620) (light|dark) .+/.test(x));
  assert.equal(variations.length, 8);
  assert.equal(new Set(variations.map(x => x.split(" ").slice(0, 2).join(" "))).size, 8);
  if (build !== "6") {
    assert.ok(variations.every(x => / columns:\S+ rows:\S+/.test(x)), "Missing visual diagnostics");
  }
  if (build === "9" || build === "10") {
    const details = record.vision.split("\n").filter(line => /^(device|bundled) /.test(line));
    assert.equal(details.length, 8);
    for (const origin of ["device", "bundled"]) {
      for (const width of [540, 810, 1080, 1620]) {
        const prefix = origin + " " + width + " ";
        const [detail] = details.filter(x => x.startsWith(prefix));
        assert.ok(detail && /^(consistent|rejected)(?: [^\n]*)?$/.test(detail.slice(prefix.length)));
      }
    }
  }
  return { target: record.target, model: record.model,
           vision: record.policy === "verified" && record.reference === "verified" };
}

export function validate(files, read, build) {
  assert.ok(builds.includes(build));
  const self = "self-test-" + build + ".json";
  assert.ok(files.includes(self), "Missing build-specific self-test");
  const tests = read(self);
  assert.deepEqual(tests.map(t => t.name).sort(), [...names].sort());
  assert.ok(tests.every(t => t.passed === true));
  const reports = [];
  for (const file of files) {
    if (file === self || !file.endsWith(".json")) continue;
    assert.match(file, probe);
    const data = read(file);
    assert.equal(data.kind, undefined, "Progress is not a diagnostic receipt");
    assert.equal(file, "probe-" + data.run + ".json");
    assert.equal(data.source, "synthetic");
    assert.equal(data.version, "0.2.4");
    // The original build-6 directory also archives earlier probe attempts.
    if (build === "6" && ["3", "4", "5"].includes(data.build)) continue;
    assert.equal(data.build, build);
    reports.push(inspect(data, build));
  }
  assert.ok(reports.length, "Missing matching diagnostic receipt");
  return reports;
}

export function meetsRequirement(reports, mode) {
  return reports.length > 0 && reports.every(({ vision, model }) =>
    !mode || (vision && (mode === "--require-vision" || model === "verified")));
}

if (process.argv[1] && pathToFileURL(resolve(process.argv[1])).href === import.meta.url) {
  const { dir, build, mode } = argumentsFor(process.argv.slice(2));
  assert.ok(lstatSync(dir).isDirectory(), "Invalid diagnostic receipts directory");
  function read(file) {
    const path = join(dir, file);
    const info = lstatSync(path);
    assert.ok(info.isFile() && info.size < 16384, "Invalid or oversized receipt");
    return JSON.parse(readFileSync(path, "utf8"));
  }
  const reports = validate(readdirSync(dir), read, build);
  for (const { target, vision, model } of reports) {
    console.log("Probe build " + build + ", target " + target + ": self-test 9/9; model " + model +
                "; synthetic vision " + (vision ? "verified" : "NOT verified") + "; real input NOT tested");
  }
  if (!meetsRequirement(reports, mode)) process.exitCode = 1;
}
