import { test } from "node:test";
import assert from "node:assert/strict";
import { argumentsFor, meetsRequirement, validate } from "./verify.mjs";

const uuid = "00000000-0000-4000-8000-000000000001";
const filename = "probe-" + uuid + ".json";
const self = "self-test-8.json";
const variants = [540, 810, 1080, 1620].flatMap(n =>
  ["light", "dark"].map(mode => n + " " + mode + " columns:ok: rows:recognized"));
function fixture() {
  return {
    [self]: [
      "多步规划和写入前确认", "旧确认无法批准下一步", "计算和搜索", "受保护的测试文件重读",
      "退到后台取消待确认任务", "无效步骤不会写入", "阻止跨应用后继续执行", "联网前单次确认",
      "拒绝不安全链接且不请求模型"
    ].map(name => ({ name, passed: true })),
    [filename]: {
      run: uuid, version: "0.2.4", build: "8", source: "synthetic",
      prompt: "Please use the calculate operation to add 33 and 9.", target: "42",
      model: "verified", availability: "可使用系统的本机模型，不需要 API 密钥。",
      policy: "verified", reference: "verified", vision: variants.join("\n")
    }
  };
}
const check = (data, build = "8") => validate(Object.keys(data), name => data[name], build);
const ready = "--require-ready";
const vision = "--require-vision";

test("archive path pins build with explicit override only for neutral directories", () => {
  assert.equal(argumentsFor(["ios-probe/Acceptance", ready]).build, "6");
  assert.equal(argumentsFor(["ios-probe/Build7/Acceptance/"]).build, "7");
  assert.equal(argumentsFor(["some/isolated", "--build", "8", vision]).build, "8");
  assert.throws(() => argumentsFor(["ios-probe/Build8/Acceptance", "--build", "7"]));
  assert.throws(() => argumentsFor(["ios-probe/Acceptance", "--build", "8"]));
  assert.equal(argumentsFor(["ios-probe/Build10/Acceptance"]).build, "10");
  assert.throws(() => argumentsFor(["ios-probe/Build10/Acceptance", "--build", "9"]));
  assert.throws(() => argumentsFor(["ios-probe/Build11/Acceptance"]));
  assert.throws(() => argumentsFor(["some/isolated", ready, vision]));
});

test("both synthetic sources and every report must pass; model is independent", () => {
  const complete = check(fixture());
  assert.ok(meetsRequirement(complete, ready));
  assert.equal(meetsRequirement([], ready), false);
  for (const key of ["policy", "reference"]) {
    const data = fixture();
    data[filename][key] = "step 0: layout";
    const partial = check(data);
    assert.ok(meetsRequirement(partial));
    assert.equal(meetsRequirement(partial, vision), false);
    assert.equal(meetsRequirement([...complete, ...partial], ready), false);
  }
  const data = fixture();
  data[filename].model = "unavailable";
  data[filename].availability = "此设备不支持本机系统模型。";
  assert.ok(meetsRequirement(check(data), vision));
  assert.equal(meetsRequirement(check(data), ready), false);
  data[filename].model = "verified";
  assert.throws(() => check(data));
});

test("missing self-test, partial records and cross-build evidence fail closed", () => {
  for (const mutate of [
    data => { delete data[filename]; },
    data => { delete data[self]; },
    data => { data[self][0].passed = false; },
    data => { data[self][1].name = data[self][0].name; },
    data => { data[filename].build = "7"; },
    data => { data[filename].run += "0"; },
    data => { data[filename].target = "41"; },
    data => { data[filename].vision = variants.slice(1).join("\n"); },
    data => { data[filename].vision = variants.join("\n").replace(" rows:recognized", ""); },
    data => { data[filename].vision += "\n" + variants[0]; },
    data => { delete data[filename].reference; },
    data => { data["probe-invalid.json"] = data[filename]; }
  ]) {
    const data = fixture();
    mutate(data);
    assert.throws(() => check(data));
  }
});

function scaleFixture(build) {
  const data = fixture();
  data["self-test-" + build + ".json"] = data[self];
  delete data[self];
  const run = data[filename];
  run.build = build;
  assert.throws(() => check(data, build));
  for (const width of [540,810,1080,1620]) {
    for (const set of ["device","bundled"]) run.vision += "\n" + set + " " + width + " consistent 7@15,55";
  }
  return data;
}

test("build 9 requires separate scale diagnostics; a diagnostic match is not a passed run", () => {
  const data = scaleFixture("9");
  const run = data[filename];
  run.policy = "step 0: labels";
  assert.equal(meetsRequirement(check(data, "9"), vision), false);
  run.vision = run.vision.replace("device 540", "bundled 540");
  assert.throws(() => check(data, "9"));
});

test("build 10 distinguishes failed-frame replay from a full receipt and from progress", () => {
  const data = scaleFixture("10");
  const run = data[filename];
  assert.ok(meetsRequirement(check(data, "10"), ready));
  const rejection = "step 1: labels columns:incomplete missing:5 ambiguous: rows:layout glyphs:labels";
  run.reference = rejection;
  assert.throws(() => check(data, "10"));
  run.reference += " native:rejected 7@15,55 scaled:consistent 7@15,55";
  assert.equal(meetsRequirement(check(data, "10"), vision), false);
  run.reference = rejection + " native:rejected scaled:missing";
  assert.equal(meetsRequirement(check(data, "10"), ready), false);
  run.reference = "verified";
  run.kind = "progress";
  assert.throws(() => check(data, "10"));
  data[filename] = { kind: "progress", run: uuid, build: "10", source: "synthetic", stage: "save", state: "saved" };
  assert.throws(() => check(data, "10"));
});

test("archived earlier probes never substitute for the build-6 run", () => {
  const data = fixture();
  data["self-test-6.json"] = data[self];
  delete data[self];
  data[filename].build = "5";
  delete data[filename].vision;
  assert.throws(() => check(data, "6"));
  const run = uuid.slice(0, -1) + "2";
  data["probe-" + run + ".json"] = { ...fixture()[filename], run, build: "6" };
  assert.equal(check(data, "6").length, 1);
  data[filename].build = "7";
  assert.throws(() => check(data, "6"));
});
