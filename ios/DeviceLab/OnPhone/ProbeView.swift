import SwiftUI

/// Compiled only into the diagnostic build. No supplied prompt, input driver,
/// workspace records, keychain or network service participates in this check.
struct ProbeView: View {
    let id: UUID
    @Environment(\.scenePhase) private var phase
    @State private var status = "准备检查"
    @State private var started = false
    @State private var stage: Stage?

    private enum Stage: String { case model, device, reference, variants, save }
    private enum StateOfRun: String { case running, interrupted, saveFailed, saved }
    private var progress: URL { URL.cachesDirectory.appending(path: "OpenPocket-ProbeProgress-\(id.uuidString).json") }
    private var receipt: URL { URL.cachesDirectory.appending(path: "OpenPocket-Probe-\(id.uuidString).json") }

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
            guard phase == .active, !started, !Task.isCancelled else { return }
            started = true
            guard !FileManager.default.fileExists(atPath: progress.path),
                  !FileManager.default.fileExists(atPath: receipt.path) else {
                status = "该诊断编号已使用，请用新编号启动。"
                return
            }
            enter(.model)
            defer { interrupt() }
            await check()
        }
        .onChange(of: phase) { _, next in
            if next != .active { interrupt() }
        }
        .onDisappear { interrupt() }
    }

    // Write before each expensive operation. If iOS terminates the process,
    // the last running stage is evidence of entry only, never of success.
    // A separate name and schema keep this out of the receipt validator.
    @MainActor
    private func record(_ stage: Stage, _ state: StateOfRun) {
        let data = [
            "kind": "progress", "run": id.uuidString, "source": "synthetic",
            "build": Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "",
            "stage": stage.rawValue, "state": state.rawValue
        ]
        // If protected storage is unavailable, don't suppress a later
        // independent receipt or attempt to write to a less protected path.
        try? JSONEncoder().encode(data).write(to: progress, options: [.atomic, .completeFileProtection])
    }

    @MainActor
    private func enter(_ next: Stage) {
        stage = next
        record(next, .running)
    }

    @MainActor
    private func interrupt() {
        guard let current = stage else { return }
        stage = nil
        record(current, .interrupted)
        status = "诊断已中断，未生成完整回执。"
    }

    @MainActor
    private var running: Bool {
        stage != nil && !Task.isCancelled && phase == .active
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
                guard session.busy, session.approval == nil, running else { break }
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
        guard running else { return }
        enter(.device)
        status = "正在核对设备字体：0 → \(target.prefix(1)) → \(target)"
        let policy = await PolicyProbe.run(target: target)
        guard running else { return }
        enter(.reference)
        status = "正在核对随包参考图：0 → \(target.prefix(1)) → \(target)"
        let reference = await PolicyProbe.run(target: target, reference: true)
        guard running else { return }
        enter(.variants)
        status = "正在比较不同尺寸的合成图"
        let diagnostics = await PolicyProbe.compareVision()
        guard running else { return }
        enter(.save)
        let data = [
            "vision": diagnostics,
            "reference": reference,
            "run": id.uuidString, "source": "synthetic", "target": target,
            "prompt": prompt, "model": model, "availability": availability,
            "policy": policy, "build": Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "",
            "version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        ]
        do {
            try JSONEncoder().encode(data).write(to: receipt, options: [.atomic, .completeFileProtection])
            stage = nil
            record(.save, .saved)
            status = availability + "\n本机模型：\(model)\n设备字体 \(target)：\(policy)\n参考图 \(target)：\(reference)"
        } catch {
            stage = nil
            record(.save, .saveFailed)
            status = "本次诊断无法保存。"
        }
    }
}
