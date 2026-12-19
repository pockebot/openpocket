import SwiftUI

/// Compiled only into the diagnostic build. No supplied prompt, input driver,
/// workspace records, keychain or network service participates in this check.
struct ProbeView: View {
    let id: UUID
    @Environment(\.scenePhase) private var phase
    @State private var status = "准备检查"
    @State private var started = false

    static var requestID: UUID? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "--openpocket-offline-probe"),
              args.indices.contains(i + 1) else { return nil }
        return UUID(uuidString: args[i + 1])
    }

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "viewfinder").font(.largeTitle)
            Text("OpenPocket · 设备诊断").font(.title2.bold())
            Text("仅检查合成图和本机模型，不会点按其他应用。").foregroundStyle(.secondary)
            if phase == .active { Text(status).monospacedDigit() }
        }
        .padding()
        .task(id: phase) {
            guard phase == .active, !started else { return }
            started = true
            await check()
        }
    }

    @MainActor
    private func check() async {
        let a = Int.random(in: 21...43), b = Int.random(in: 3...12)
        let target = String(a + b)
        let prompt = "Please use the calculate operation to add \(a) and \(b)."
        let availability = LocalIntelligence.explanation
        let ready = LocalIntelligence.available
        var model = "unavailable"
        if ready {
            status = "正在请求苹果本机模型：\(a) + \(b)"
            let scratch = URL.temporaryDirectory.appending(path: "probe-\(id.uuidString)")
            let session = TaskSession(workspace: LocalWorkspace(directory: scratch))
            defer { session.stop() }
            // The production parser must fall through to the system model.
            // No approvals are issued, even if a write is proposed.
            session.start(prompt, model: nil, systemModel: true)
            for _ in 0..<400 {
                guard session.busy, session.approval == nil, !Task.isCancelled else { break }
                try? await Task.sleep(for: .milliseconds(50))
            }
            let sums: [String] = ["\(a)+\(b)", "\(b)+\(a)"]
            model = "unexpected-plan"
            if !session.usedSystemModel || session.usedModel { model = "wrong-provider" }
            else if session.phase == .failed { model = "failed" }
            else if session.approval != nil { model = "unexpected-action" }
            else if session.busy { model = "timeout" }
            else if session.phase == .finished, session.steps.count == 1,
                    case let .calculate(expression) = session.steps[0],
                    sums.contains(expression.filter { !$0.isWhitespace }),
                    session.results == ["\(expression) = \(target)"] { model = "verified" }
        }
        guard !Task.isCancelled, phase == .active else { return }
        status = "正在核对合成图：0 → \(target.prefix(1)) → \(target)"
        let policy = await PolicyProbe.run(target: target)
        guard !Task.isCancelled, phase == .active else { return }
        let reference = await PolicyProbe.run(target: target, reference: true)
        guard !Task.isCancelled, phase == .active else { return }
        let diagnostics = await PolicyProbe.compareVision()
        guard !Task.isCancelled, phase == .active else { return }
        let data = [
            "vision": diagnostics,
            "reference": reference,
            "run": id.uuidString, "source": "synthetic", "target": target,
            "prompt": prompt, "model": model, "availability": availability,
            "policy": policy, "build": Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "",
            "version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        ]
        do {
            let file = URL.cachesDirectory.appending(path: "OpenPocket-Probe-\(id.uuidString).json")
            try JSONEncoder().encode(data).write(to: file, options: [.atomic, .completeFileProtection])
            status = availability + "\n本机模型：\(model)\n设备字体 \(target)：\(policy)\n参考图 \(target)：\(reference)"
        } catch { status = "本次诊断无法保存。" }
    }
}
