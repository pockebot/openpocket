// Query only the mounted image. Never mount, update, pair, or emit device data.
import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmdirSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { pathToFileURL } from "node:url";

export function classify(report) {
    const metadata = report?.result?.ddiMetadata;
    if (metadata?.platform !== "iOS" || typeof metadata.buildUpdate !== "string" ||
        !/^[0-9]{2}[A-Z][0-9]{1,5}[a-z]?$/.test(metadata.buildUpdate)) return "unknown";
    if (metadata.isUsable !== true || metadata.contentIsCompatible !== true) return "unavailable";
    // Confirmed failed live on this build. Do not extrapolate a complete
    // allowlist from build numbers or the generic CoreDevice health flags.
    return metadata.buildUpdate === "17F113" ? "known-missing-services" : "needs-live-check";
}

function inspect(id) {
    if (!/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(id ?? "")) throw Error();
    const dir = mkdtempSync(join(tmpdir(), "openpocket-ddi-"));
    const path = join(dir, "services.json");
    try {
        execFileSync("xcrun", ["devicectl", "device", "info", "ddiServices", "--device", id,
            "--no-auto-mount-ddis", "--timeout", "12", "--quiet", "--json-output", path],
            { timeout: 18000, stdio: "ignore" });
        const report = JSON.parse(readFileSync(path, "utf8"));
        const status = classify(report);
        if (status === "unknown") throw Error();
        console.log("Mounted iOS DDI:", report.result.ddiMetadata.buildUpdate, status);
        return status === "needs-live-check" ? 0 : 1;
    } finally {
        rmSync(path, {force: true});
        rmdirSync(dir);
    }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
    try {
        if (process.argv.length !== 4 || process.argv[2] !== "--device") throw Error();
        process.exitCode = inspect(process.argv[3]);
    } catch {
        console.error("Cannot confirm iOS DDI. Use --device <explicit CoreDevice UUID> on a paired development Mac.");
        process.exitCode = 2;
    }
}
