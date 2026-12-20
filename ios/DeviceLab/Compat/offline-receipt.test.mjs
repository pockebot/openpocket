import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { test } from "node:test";
import { fileURLToPath } from "node:url";
import { verify } from "./offline-receipt.mjs";

const now = 1800000000000;
const runID = "00000000-0000-4000-8000-000000000001";
const opts = { version: "0.3.1", build: "5", since: now - 1000 };
const report = changes => JSON.stringify({
    acceptedTaps: 2, build: "5", observations: 3, reason: "verified",
    runID, timestampMs: now, verified: true, version: "0.3.1", ...changes
});

test("accept only the requested build, authorization window and optional run", () => {
    assert.equal(verify(report(), opts, now), "verified");
    assert.equal(verify(report(), { ...opts, run: runID }, now), "verified");
    for (const [error, changes] of [
        ["version", { build: "4" }], ["version", { version: "0.3.0" }],
        ["run", { runID: "invalid" }], ["run", { runID: runID.slice(0, -1) + "2" }],
        ["stale", { timestampMs: now + 1 }], ["stale", { timestampMs: opts.since - 1 }]
    ]) assert.equal(verify(report(changes), { ...opts, run: runID }, now), error);
    assert.equal(verify(report(), opts, now + 300001), "stale");
    assert.equal(verify(report(), { ...opts, since: undefined }, now), "arguments");
});

test("an interrupted or failed run cannot count as verified", () => {
    for (const reason of ["armed", "failed", "stopped"]) {
        const body = report({ reason, verified: false, observations: 0, acceptedTaps: 0 });
        assert.equal(verify(body, opts, now), reason);
    }
    for (const changes of [
        { reason: "failed" }, { verified: "true" }, { acceptedTaps: 1 },
        { observations: 2 }, { observations: "3" }, { reason: "armed", verified: false }
    ]) assert.equal(verify(report(changes), opts, now), "inconsistent");
});

test("reject extra content, duplicates and malformed bodies", () => {
    for (const raw of ["", "null", "{}", report({ unrelated: true }),
        report().replace('"verified":true', '"verified":false,"verified":true'),
        report() + report(), "x".repeat(1025)])
        assert.equal(verify(raw, opts, now), "format");
});

test("CLI rejects missing file and never echoes paths", () => {
    const tool = fileURLToPath(new URL("offline-receipt.mjs", import.meta.url));
    const result = spawnSync(process.execPath, [tool, "/invalid-private-path", "--version",
        opts.version, "--build", opts.build, "--since", String(opts.since)], { encoding: "utf8" });
    assert.equal(result.status, 1);
    assert.equal(result.stdout, "");
    assert.equal(result.stderr, "FAIL: offline app report: file\n");
});
