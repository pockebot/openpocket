// Offline OpenPocket development-pair preflight, not authorization or installation.
import { spawnSync } from "node:child_process";
import { X509Certificate } from "node:crypto";
import { lstatSync, readFileSync, readdirSync } from "node:fs";
import { basename, join, resolve } from "node:path";
import { pathToFileURL } from "node:url";

const ids = ["ai.openpocket.mobile", "ai.openpocket.mobile.tunnel"];
const ne = "com.apple.developer.networking.networkextension";
const packet = "packet-tunnel-provider";
const token = x => typeof x === "string" && /^[A-Z0-9]{10}$/.test(x);
const udid = x => typeof x === "string" && /^(?:[0-9a-f]{40}|[0-9a-f]{8}-[0-9a-f]{16})$/i.test(x);
const single = a => Array.isArray(a) && a.length === 1 && token(a[0]);
const timestamp = s => {
    if (typeof s !== "string" || !/^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$/.test(s)) return NaN;
    const ms = Date.parse(s);
    return Number.isFinite(ms) && new Date(ms).toISOString() === s.slice(0, -1) + ".000Z" ? ms : NaN;
};

// Pure checks shared with synthetic fixtures. Never return input or human-readable profile fields.
export function policy(pair, device, now = Date.now()) {
    if (device !== undefined && !udid(device)) return "device-format";
    if (!Array.isArray(pair) || pair.length !== 2) return "bundle";
    const members = [];
    for (const [i, item] of pair.entries()) {
        const { id, signed, profile: p } = item ?? {};
        if (id !== ids[i]) return "bundle";
        if (!p || !Array.isArray(p.Platform) || !p.Platform.includes("iOS")) return "profile";
        if (!(timestamp(p.CreationDate) <= now && now < timestamp(p.ExpirationDate))) return "validity";
        if (!single(p.TeamIdentifier)) return "team";
        if (!single(p.ApplicationIdentifierPrefix)) return "prefix";
        const [team] = p.TeamIdentifier, [prefix] = p.ApplicationIdentifierPrefix;
        if (team !== pair[0].profile.TeamIdentifier[0]) return "team";
        if (prefix !== pair[0].profile.ApplicationIdentifierPrefix[0]) return "prefix";
        for (const e of [p.Entitlements, signed]) {
            if (e?.["com.apple.developer.team-identifier"] !== team) return "team";
            if (e["application-identifier"] !== prefix + "." + id) return "identifier";
            if (e["get-task-allow"] !== true) return "development";
            if (!Array.isArray(e[ne]) || !e[ne].includes(packet)) return "packet-tunnel";
        }
        if (signed[ne].length !== 1) return "extra-network-extension";
        if (p.ProvisionsAllDevices !== undefined && p.ProvisionsAllDevices !== false) return "development";
        if (!Array.isArray(p.ProvisionedDevices) || !p.ProvisionedDevices.length ||
            !p.ProvisionedDevices.every(udid)) return "devices";
        members.push(new Set(p.ProvisionedDevices.map(x => x.toUpperCase())));
    }
    if (device !== undefined) return members.every(s => s.has(device.toUpperCase())) ? "ok" : "device";
    return [...members[0]].some(id => members[1].has(id)) ? "ok" : "devices";
}

const maxBytes = 8 * 1024 * 1024;
function tool(name, args, input) {
    const result = spawnSync("/usr/bin/" + name, args, {
        input, timeout: 15000, maxBuffer: maxBytes,
        env: { PATH: "/usr/bin:/bin", LC_ALL: "C", OPENSSL_CONF: "/dev/null" }
    });
    if (result.status !== 0 || result.error) throw new Error();
    return result.stdout;
}

function checkTree(dir, depth = 0) {
    if (depth > 16 || !lstatSync(dir).isDirectory()) throw new Error();
    for (const entry of readdirSync(dir, { withFileTypes: true })) {
        if (entry.isDirectory()) checkTree(join(dir, entry.name), depth + 1);
        else if (!entry.isFile()) throw new Error();
    }
}

function read(path) {
    const stat = lstatSync(path);
    if (!stat.isFile() || !stat.size || stat.size > maxBytes) throw new Error();
    return readFileSync(path);
}

function plist(data, key, format = "json") {
    const options = key ? ["-extract", key, format] : ["-convert", format];
    const raw = tool("plutil", [...options, "-o", "-", "-"], data).toString().trim();
    return format === "json" ? JSON.parse(raw) : raw;
}

function decode(data) {
    // Check the signed CMS payload without consulting a trust store or doing online lookup.
    // This does NOT establish Apple's trust in the profile issuer.
    const payload = tool("openssl", ["cms", "-verify", "-inform", "DER", "-binary", "-noverify"], data);
    const xml = tool("plutil", ["-convert", "xml1", "-o", "-", "-"], payload);
    const profile = {};
    for (const key of ["Platform", "TeamIdentifier", "ApplicationIdentifierPrefix",
                       "Entitlements", "ProvisionedDevices"]) profile[key] = plist(xml, key);
    for (const key of ["CreationDate", "ExpirationDate"]) {
        if (tool("plutil", ["-type", key, "-"], xml).toString().trim() !== "date") throw new Error();
        profile[key] = plist(xml, key, "raw");
    }

    // Some development profiles omit this distribution-only field.
    if (xml.includes("<key>ProvisionsAllDevices</key>"))
        profile.ProvisionsAllDevices = plist(xml, "ProvisionsAllDevices", "raw") !== "false";
    const count = Number(plist(xml, "DeveloperCertificates", "raw"));
    if (!Number.isInteger(count) || count < 1 || count > 64) throw new Error();
    const leaves = [];
    for (let index = 0; index < count; index++) {
        const der = Buffer.from(plist(xml, "DeveloperCertificates." + index, "raw"), "base64");
        const cert = new X509Certificate(der);
        // codesign's certificate leaf requirement uses the SHA-1 fingerprint.
        if (Date.parse(cert.validFrom) <= Date.now() && Date.now() < Date.parse(cert.validTo))
            leaves.push('certificate leaf = H"' + cert.fingerprint.replaceAll(":", "") + '"');
    }
    return { profile, leaves };
}

function checkApp(app, device) {
    let failure = "bundle";
    try {
        if (device !== undefined && !udid(device)) return "device-format";
        if (!app || basename(app) !== "OpenPocket.app") return "bundle";
        const root = resolve(app);
        if (!lstatSync(root).isDirectory()) return "bundle";
        failure = "tunnel";
        const plugins = join(root, "PlugIns");
        if (!lstatSync(plugins).isDirectory() || readdirSync(plugins).join() !== "PocketTunnel.appex")
            return failure;
        const tunnel = join(plugins, "PocketTunnel.appex");
        if (!lstatSync(tunnel).isDirectory()) return failure;
        failure = "bundle";
        checkTree(root);
        const pair = [root, tunnel].map((dir, i) => {
            failure = "bundle";
            const info = read(join(dir, "Info.plist"));
            const id = plist(info, "CFBundleIdentifier", "raw");
            if (id !== ids[i] || plist(info, "DTPlatformName", "raw") !== "iphoneos" ||
                plist(info, "CFBundleExecutable", "raw") !== ["OpenPocket", "PocketTunnel"][i]) throw new Error();
            if (i) {
                failure = "tunnel";
                const ext = plist(info, "NSExtension");
                if (ext.NSExtensionPointIdentifier !== "com.apple.networkextension.packet-tunnel" ||
                    ext.NSExtensionPrincipalClass !== "PocketTunnel.PacketTunnelProvider") throw new Error();
            }
            failure = "profile";
            const decoded = decode(read(join(dir, "embedded.mobileprovision")));
            failure = "signature";
            const signed = plist(tool("codesign", ["-d", "--entitlements", "-", "--xml", dir]));
            return { dir, id, signed, ...decoded };
        });

        failure = "profile";
        const result = policy(pair, device);
        if (result !== "ok") return result;
        failure = "signature";
        for (const { dir, id, profile, leaves } of pair) {
            if (!leaves.length) return "signer";
            // Keep identifiers and certificate fingerprints off the command line.
            const requirement = 'anchor apple generic and identifier "' + id +
                '" and certificate leaf[subject.OU] = "' + profile.TeamIdentifier[0] +
                '" and (' + leaves.join(" or ") + ')';
            tool("codesign", ["--verify", "--strict", "-R-", dir], requirement);
        }
        tool("codesign", ["--verify", "--deep", "--strict", root]);
        return "ok";
    } catch {
        return failure;
    }
}

if (process.argv[1] && pathToFileURL(process.argv[1]).href === import.meta.url) {
    let result = "usage";
    if (process.argv.length === 3 && process.env.OP_PROFILE_SANDBOX === "offline") {
        const device = readFileSync(0, "utf8") || undefined;
        result = checkApp(process.argv[2], device);
        if (result === "ok") result = device ? "matched-device" : "shared-device";
    }
    process.stdout.write(result);
}
