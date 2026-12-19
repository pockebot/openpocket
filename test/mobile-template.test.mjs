import assert from "node:assert/strict";
import test from "node:test";
import { execFileSync } from "node:child_process";
import { fileURLToPath } from "node:url";
import { mkdirSync, mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { mobileTemplate, templateFromSkill } from "../dist/skills/mobile-template.js";

const exported = { schema: "openpocket.mobile/v1", name: "Demo", instruction: "计算 (12+3)*4" };
const cli = fileURLToPath(new URL("../dist/cli.js", import.meta.url));

test("CLI emits one inert JSON record suitable for both phone editors", () => {
  const output = execFileSync(process.execPath, [cli,"skills","mobile","Demo",exported.instruction], { encoding: "utf8" });
  assert.deepEqual(JSON.parse(output), exported);
});

test("skills mobile --from exports only the loaded skill's explicit mobile metadata", () => {
  const dir = mkdtempSync(join(tmpdir(), "openpocket-mobile-cli-"));
  const skill = join(dir, "skills", "mobile-check");
  mkdirSync(skill, { recursive: true });
  writeFileSync(join(skill, "SKILL.md"), [
    "---", "name: mobile-check", "description: An isolated test",
    "metadata: " + JSON.stringify({ mobile: { instruction: exported.instruction } }),
    "---", "Do not export the desktop body."
  ].join("\n"));
  const output = execFileSync(process.execPath, [cli, "skills", "mobile", "--from", "mobile-check"], {
    env: { ...process.env, OPENPOCKET_HOME: dir }, encoding: "utf8"
  });
  assert.deepEqual(JSON.parse(output), { ...exported, name: "mobile-check" });
});

test("only explicitly portable instructions cross the desktop/phone boundary", () => {
  const skill = {
    name: "Demo", content: "desktop workflow", path: "private", metadata: {
      openclaw: { requires: { env: ["SERVICE_KEY"] } }, mobile: { instruction: exported.instruction }
    },
  };
  assert.deepEqual(templateFromSkill(skill), exported);
  for (const mobile of [null, "", {}, { instruction: "a", approved: true }, { script: "other" }]) {
    assert.throws(() => templateFromSkill({ name: "Demo", metadata: { mobile } }));
  }
});

test("same limits and single-line characters as both phone editors", () => {
  mobileTemplate("📱".repeat(20), "x".repeat(240));
  for (const s of [null, 10, "", " ", "a\nb", "a\u202eb", "a\u200bb", "a\u2028b", "📱".repeat(121)]) {
    assert.throws(() => mobileTemplate("Demo", s));
    assert.throws(() => mobileTemplate(s, "task"));
  }
});
