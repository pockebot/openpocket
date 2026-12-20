// Filter a standalone Xcode 26 runner manifest; never install or launch from here.
import { execFileSync } from "node:child_process";
import assert from "node:assert/strict";
import { writeFileSync } from "node:fs";
import { dirname, resolve } from "node:path";
const [source, output] = process.argv.slice(2);
assert(source && output && dirname(resolve(source)) === dirname(resolve(output)));
const manifest = JSON.parse(execFileSync("plutil", ["-convert", "json", "-o", "-", source]));
assert.deepEqual(Object.keys(manifest).sort(), ["PocketCheck", "__xctestrun_metadata__"]);
assert.equal(manifest.__xctestrun_metadata__.FormatVersion, 1);
const test = manifest.PocketCheck;
assert.equal(test.IsUITestBundle, true);
assert.equal(test.TestHostBundleIdentifier, "ai.openpocket.mobile.uitests.xctrunner");
assert.equal(test.TestHostPath, "__TESTROOT__/Debug-iphoneos/PocketCheck-Runner.app");
assert.equal(test.TestBundlePath, "__TESTHOST__/PlugIns/PocketCheck.xctest");
assert.equal(test.UseUITargetAppProvidedByTests, true);
assert(!test.UITargetAppPath && !test.UITargetAppBundleIdentifier);
assert.deepEqual(test.DependentProductPaths.slice().sort(),
    [test.TestHostPath, test.TestHostPath + "/PlugIns/PocketCheck.xctest"]);
Object.assign(test, {
    PreferredScreenCaptureFormat: "screenshots",
    SystemAttachmentLifetime: "keepNever",
    UserAttachmentLifetime: "keepNever",
    GatherLocalizableStringsData: false,
    ParallelizationEnabled: false,
    UITargetAppPerformanceAntipatternCheckerEnabled: false
});
const xml = execFileSync("plutil", ["-convert", "xml1", "-o", "-", "-"], {input: JSON.stringify(manifest)});
writeFileSync(output, xml, {flag: "wx", mode: 0o600});
