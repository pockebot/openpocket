// macOS, a selected Xcode toolchain, JDK 17+ and a built CLI. No devices.
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

const root = fileURLToPath(new URL("../", import.meta.url));
const java = "android/standalone/src/main/java/ai/openpocket/standalone";
const swift = "ios/OpenPocket/Sources";
const cases = [
  ["四步演练", "记笔记 周五开会；添加待办 准备演示；计算 (12+3)*4；搜索 开会",
    ["NOTE 周五开会", "TODO 准备演示", "CALCULATE 60", "SEARCH 开会"]],
  ["🧭 English", 'note "Park A" / B; task Meet at 9; calc 0.1+0.2; search Park',
    ['NOTE "Park A" / B', "TODO Meet at 9", "CALCULATE 0.3", "SEARCH Park"]],
  ["全角", "计算 （１２加３）×４；计算 ８除以２", ["CALCULATE 60", "CALCULATE 4"]],
  ["正文中的提醒", "记笔记 5分钟后提醒我 喝水；添加待办 晚饭后提醒我散步；搜索 后提醒我",
    ["NOTE 5分钟后提醒我 喝水", "TODO 晚饭后提醒我散步", "SEARCH 后提醒我"]],
  ["八步", "笔记 a；".repeat(8), Array(8).fill("NOTE a")],
  ["过多步骤", "笔记 a；".repeat(9), ["REJECT"]],
  ["除零", "笔记 不应部分写入；计算 4/0", ["REJECT"]],
  ["数字间空格", "添加待办 不应部分写入；计算 1 2", ["REJECT"]],
  ["非支持动作", "记笔记 一；shell echo", ["REJECT"]],
  ["不支持指数", "笔记 二；计算 2²", ["REJECT"]],
];
const work = mkdtempSync(join(tmpdir(), "openpocket-plan-test-"));
function run(program, args) {
  return execFileSync(program, args, {
    cwd: root, encoding: "utf8", timeout: 60000,
    env: { ...process.env, OPENPOCKET_HOME: join(work, "profile") },
  }).trimEnd();
}
try {
  const probe = join(work, "ios");
  run("xcrun", ["swiftc", "-swift-version", "5", "-o", probe,
    ...["Core/Arithmetic", "Core/ModelPlanner", "Core/PocketPlanner",
      "Integrations/DeviceIntegration", "Skills/MobileSkill"].map(file => join(swift, file + ".swift")),
    "test/mobile/PlanProbe.swift"]);
  run("javac", ["--release", "11", "-encoding", "UTF-8", "-d", work,
    ...["Arithmetic", "Commands", "Safety", "SkillBook", "WorkspacePlan"].map(file => join(java, file + ".java")),
    "test/mobile/PlanProbe.java"]);
  for (const [name, instruction, steps] of cases) {
    const json = run(process.execPath, ["dist/cli.js", "skills", "mobile", name, instruction]);
    const record = JSON.parse(json);
    assert.deepEqual(record, { schema: "openpocket.mobile/v1", name, instruction });
    const fields = [record.schema, record.name, record.instruction];
    const expected = [...fields, ...steps].join("\n");
    assert.equal(run(probe, [json]), expected, "iOS: " + name);
    assert.equal(run("java", ["-cp", work, "ai.openpocket.standalone.PlanProbe", ...fields]),
      expected, "Android: " + name);
    console.log("PASS:", name);
  }
} finally {
  rmSync(work, { recursive: true, force: true });
}
