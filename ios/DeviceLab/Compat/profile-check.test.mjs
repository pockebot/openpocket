import { test } from "node:test";
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";
import { policy } from "./profile-check.mjs";

const on = Date.parse("2026-06-01T00:00:00Z");
const modern = "00000000-11223344556677AA";
const old = "a".repeat(40);
const foreign = "b".repeat(40);
const teamKey = "com.apple.developer.team-identifier";
const capability = "com.apple.developer.networking.networkextension";

function record(id, team = "ABCDE12345", prefix = "PREFIX0001") {
    const signed = {
        [teamKey]: team,
        "application-identifier": prefix + "." + id,
        "get-task-allow": true,
        [capability]: ["packet-tunnel-provider"]
    };
    return {
        id, signed,
        profile: {
            Platform: ["iOS"],
            TeamIdentifier: [team],
            ApplicationIdentifierPrefix: [prefix],
            Entitlements: structuredClone(signed),
            CreationDate: "2026-01-01T00:00:00Z",
            ExpirationDate: "2027-01-01T00:00:00Z",
            ProvisionedDevices: [modern, old]
        }
    };
}
const sample = () => [record("ai.openpocket.mobile"), record("ai.openpocket.mobile.tunnel")];

test("one shared device suffices; manual selection must be in both", () => {
    const pair = sample();
    pair[1].profile.ProvisionedDevices = [foreign, modern.toLowerCase()];
    assert.equal(policy(pair, undefined, on), "ok");
    assert.equal(policy(pair, modern, on), "ok");
    for (const id of [old, foreign]) assert.equal(policy(pair, id, on), "device");
    for (const id of ["", modern.slice(0, -1), " " + modern, "0".repeat(24), "x".repeat(40)])
        assert.equal(policy(pair, id, on), "device-format");
    pair[1].profile.ProvisionedDevices = [foreign];
    assert.equal(policy(pair, undefined, on), "devices");
});

for (const i of [0, 1]) {
    const name = i === 0 ? "application" : "extension";
    test(name + " identity and development profile", () => {
        const cases = [
            ["bundle", x => { x.id += ".other"; }],
            ["team", x => { x.profile.TeamIdentifier = ["OTHER12345"]; }],
            ["prefix", x => { x.profile.ApplicationIdentifierPrefix = ["PREFIX0001", "PREFIX0002"]; }],
            ["profile", x => { x.profile.Platform = ["OSX"]; }],
            ["validity", x => { x.profile.CreationDate = "2026-06-01T00:00:01Z"; }],
            ["validity", x => { x.profile.ExpirationDate = "2026-06-01T00:00:00Z"; }],
            ["validity", x => { x.profile.ExpirationDate = "2027-02-30T00:00:00Z"; }],
            ["validity", x => { delete x.profile.ExpirationDate; }],
            ["development", x => { x.profile.ProvisionsAllDevices = true; }],
            ["devices", x => { x.profile.ProvisionedDevices = []; }],
            ["devices", x => { x.profile.ProvisionedDevices = [modern, "*"]; }],
            ["extra-network-extension", x => { x.signed[capability].push("other"); }]
        ];
        for (const [expected, change] of cases) {
            const pair = sample();
            change(pair[i]);
            assert.equal(policy(pair, undefined, on), expected);
        }
    });
    for (const source of ["signed", "profile"]) {
        test(name + " " + source + " entitlement mismatch", () => {
            for (const [key, value, reason] of [
                [teamKey, "OTHER12345", "team"],
                ["application-identifier", "PREFIX0001.*", "identifier"],
                ["application-identifier", "PREFIX0002.ai.openpocket.mobile", "identifier"],
                ["get-task-allow", false, "development"],
                ["get-task-allow", "true", "development"],
                [capability, undefined, "packet-tunnel"],
                [capability, ["app-proxy-provider"], "packet-tunnel"]
            ]) {
                const pair = sample();
                const item = pair[i];
                (source === "signed" ? item.signed : item.profile.Entitlements)[key] = value;
                assert.equal(policy(pair, undefined, on), reason);
            }
        });
    }
}

test("individually valid bundles must agree on team and App ID prefix", () => {
    const pair = sample();
    pair[1] = record(pair[1].id, "OTHER12345");
    assert.equal(policy(pair, undefined, on), "team");
    pair[1] = record(pair[1].id, "ABCDE12345", "PREFIX0002");
    assert.equal(policy(pair, undefined, on), "prefix");
    assert.equal(policy(pair.slice(0, 1), undefined, on), "bundle");
    const good = sample();
    assert.equal(policy(good, old, on), "ok");
    assert.equal(policy(good, old, Date.parse(good[0].profile.CreationDate)), "ok");
});

test("CLI never echoes invalid paths, identifiers or tool errors", { skip: process.platform !== "darwin" }, () => {
    const script = fileURLToPath(new URL("profile-check.sh", import.meta.url));
    for (const [args, device, reason] of [
        [[], modern, "usage"],
        [["/not-a-bundle"], "sensitive-invalid-id", "device-format"],
        [["/not-a-bundle"], "", "device-format"],
        [["/synthetic/EXAMPLE123"], modern, "bundle"]
    ]) {
        const result = spawnSync("/bin/bash", [script, ...args], {
            encoding: "utf8", env: { PATH: process.env.PATH, OPENPOCKET_PROFILE_DEVICE_UDID: device }
        });
        assert.equal(result.stdout, "FAIL: " + reason + "\n");
        assert.equal(result.stderr, "");
        assert.notEqual(result.status, 0);
    }
});
