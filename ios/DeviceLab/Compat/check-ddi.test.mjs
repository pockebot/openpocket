import assert from "node:assert/strict";
import test from "node:test";
import { classify } from "./check-ddi.mjs";

function report(overrides = {}) {
    return {result: {ddiMetadata: {platform: "iOS", isUsable: true, contentIsCompatible: true,
        buildUpdate: "17F113", ...overrides}}};
}
test("CoreDevice usability does not prove the control services exist", () => {
    assert.equal(classify(report()), "known-missing-services");
    assert.equal(classify(report({buildUpdate: "27B52"})), "needs-live-check");
});
test("missing, unusable or ambiguous metadata cannot pass the preflight", () => {
    for (const bad of [{isUsable: false}, {contentIsCompatible: false}, {isUsable: 1}]) {
        assert.equal(classify(report(bad)), "unavailable");
    }
    for (const bad of [null, {}, report({platform: "tvOS"}), report({buildUpdate: "not a build"})]) {
        assert.equal(classify(bad), "unknown");
    }
});
