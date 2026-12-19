import SwiftUI

/// Runs the production session against synthetic records, never the user's store.
/// Optional correlation UUID only: arguments cannot supply commands, URLs or paths.
struct AcceptanceView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var running = true
    @State private var results: [Check] = []
    @State private var round = 0

    struct Check: Codable, Identifiable {
        let name: String
        let passed: Bool
        var id: String { name }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Label(running ? "检查中…" : "通过 \(results.filter(\.passed).count) / \(results.count)",
                          systemImage: "checklist")
                        .font(.title2.bold())
                    Text("仅使用临时测试记录，不读取口袋内容，不联网，不操作其他应用。")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                ForEach(results) { check in
                    Label(check.name, systemImage: check.passed ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .foregroundStyle(check.passed ? .green : .red)
                }
                if !running {
                    Button("重新检查") { round += 1 }
                }
            }
            .navigationTitle("本机自检")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    if !ProcessInfo.processInfo.arguments.contains("--openpocket-acceptance") {
                        Button("完成") { dismiss() }
                    }
                }
            }
        }
        .overlay {
            if phase != .active { Color(uiColor: .systemBackground).ignoresSafeArea() }
        }
        .task(id: "\(round)-\(phase)") {
            if phase == .active && !Task.isCancelled { await run() }
        }
    }

    @MainActor
    private func run() async {
        running = true
        results.removeAll()
        defer { running = false }
        let scratch = URL.temporaryDirectory.appending(path: "selftest-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: scratch) }
        let db = LocalWorkspace(directory: scratch)
        let session = TaskSession(workspace: db)
        defer { session.stop() }

        func check(_ name: String, _ passed: Bool) { results.append(Check(name: name, passed: passed)) }
        func settle() async {
            for _ in 0..<150 {
                guard session.busy && session.approval == nil && !Task.isCancelled else { return }
                try? await Task.sleep(for: .milliseconds(20))
            }
        }

        session.start("记笔记 测试行程；添加待办 测试地图；计算 (12+3)*4；搜索 测试", model: nil)
        await settle()
        let first = session.approval?.id
        check("多步规划和写入前确认", first != nil && session.steps.count == 4 && db.entries.isEmpty)
        if let first { session.confirm(first) }
        await settle()
        if let first { session.confirm(first) }
        check("旧确认无法批准下一步", db.entries.count == 1 && session.phase == .waiting && session.approval?.id != first)
        if let second = session.approval { session.confirm(second.id) }
        await settle()
        check("计算和搜索", session.phase == .finished && session.results.count == 4 &&
              session.results[2].hasSuffix("= 60") && session.results[3].contains("2 条"))
        check("受保护的测试文件重读", db.entries.count == 2 && LocalWorkspace(directory: scratch).entries == db.entries)
        session.start("添加待办 不保存", model: nil)
        await settle()
        let pending = session.approval
        session.backgrounded()
        if let pending { session.confirm(pending.id) }
        check("退到后台取消待确认任务", pending != nil && session.phase == .stopped && db.entries.count == 2)
        session.start("记笔记 不应保存；计算 1/0", model: nil)
        await settle()
        check("无效步骤不会写入", session.phase == .failed && db.entries.count == 2)
        session.start("地图搜索 上海；记笔记 不应保存", model: nil)
        await settle()
        check("阻止跨应用后继续执行", session.phase == .failed && session.approval == nil)
        let model = PocketModelConfig(endpoint: URL(string: "https://example.invalid")!, model: "test", apiKey: "test")
        session.start("请解释一个成语", model: model)
        await settle()
        check("联网前单次确认", session.phase == .waiting && !session.usedModel && session.steps.isEmpty)
        session.stop()
        session.start("打开 file:///private", model: model)
        await settle()
        check("拒绝不安全链接且不请求模型", session.phase == .failed && !session.usedModel)
        // A new test invocation can never read a passing result left by an
        // earlier build. Manual self-checks retain the legacy, fixed receipt.
        let arguments = ProcessInfo.processInfo.arguments
        let filename: String
        if arguments.contains("--openpocket-acceptance"),
           let flag = arguments.firstIndex(of: "--openpocket-check-id") {
            guard arguments.indices.contains(flag + 1), let id = UUID(uuidString: arguments[flag + 1]) else { return }
            filename = "OpenPocket-SelfTest-" + id.uuidString + ".json"
        } else {
            filename = "OpenPocket-SelfTest.json"
        }
        let report = URL.cachesDirectory.appending(path: filename)
        if !Task.isCancelled {
            try? JSONEncoder().encode(results).write(to: report, options: [.atomic, .completeFileProtection])
        }
    }
}
