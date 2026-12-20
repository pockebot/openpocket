// Check only the explicitly copied, compact JSON from OfflineReceipt.swift.
// Record --since (epoch milliseconds) immediately before manual authorization.
// This is a consistency check of the app's report, not device attestation.
import { lstatSync, readFileSync } from "node:fs";
import { pathToFileURL } from "node:url";

const fields = ["acceptedTaps", "build", "observations", "reason", "runID",
    "timestampMs", "verified", "version"];
const uuid = /^[0-9A-F]{8}-(?:[0-9A-F]{4}-)4[0-9A-F]{3}-[89AB][0-9A-F]{3}-[0-9A-F]{12}$/;

export function verify(raw, { version, build, since, run }, now = Date.now()) {
    if (!Number.isSafeInteger(since) || since <= 0 || since > now ||
        typeof version !== "string" || !/^\d+\.\d+\.\d+$/.test(version) ||
        typeof build !== "string" || !/^[1-9]\d*$/.test(build) ||
        (run !== undefined && (typeof run !== "string" || !uuid.test(run)))) return "arguments";
    if (typeof raw !== "string" || raw.length > 1024) return "format";
    let record;
    try { record = JSON.parse(raw); } catch { return "format"; }
    // Only the writer's sorted serialization is allowed. Reject duplicate
    // keys, unexpected fields, escaped aliases and trailing content.
    if (!record || Object.keys(record).join() !== fields.join() ||
        JSON.stringify(record) !== raw) return "format";
    if (record.version !== version || record.build !== build) return "version";
    if (typeof record.runID !== "string" || !uuid.test(record.runID) ||
        (run !== undefined && run !== record.runID)) return "run";
    const { timestampMs, observations, acceptedTaps, verified, reason } = record;
    if (!Number.isSafeInteger(timestampMs) || timestampMs < since ||
        timestampMs > now || now - timestampMs > 300_000) return "stale";
    if (!Number.isInteger(observations) || observations < 0 || observations > 3 ||
        !Number.isInteger(acceptedTaps) || acceptedTaps < 0 || acceptedTaps > 2 ||
        acceptedTaps > observations || !["verified", "failed", "stopped", "armed"].includes(reason) ||
        verified !== (reason === "verified") || (reason === "armed" && observations !== 0) ||
        (verified && (observations !== 3 || acceptedTaps !== 2))) return "inconsistent";
    return reason;
}

function check(args) {
    const [file, v, version, b, build, s, since, r, run] = args;
    if ((args.length !== 7 && !(args.length === 9 && r === "--run")) ||
        v !== "--version" || b !== "--build" || s !== "--since" ||
        !/^\d{13}$/.test(since)) return "arguments";
    try {
        const stat = lstatSync(file);
        if (!stat.isFile() || stat.size > 1024) return "file";
        return verify(readFileSync(file, "utf8"), { version, build, since: Number(since), run });
    } catch { return "file"; }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
    const status = check(process.argv.slice(2));
    if (status === "verified") {
        console.log("PASS: offline app report, 3 observations and 2 accepted taps; confirm the actual display separately");
    } else {
        console.error("FAIL: offline app report: " + status);
        process.exitCode = 1;
    }
}
