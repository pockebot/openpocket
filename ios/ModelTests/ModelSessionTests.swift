#if targetEnvironment(simulator)
import SwiftUI

@main
struct ModelQA: App {
    var body: some Scene { WindowGroup { ModelChecks() } }
}

private struct ModelChecks: View {
    @Environment(\.scenePhase) private var phase
    @State private var status = "正在检查离线模型与确认流程…"
    @State private var started = false

    var body: some View {
        Text(status)
            .task(id: phase) {
                guard phase == .active, !started,
                      let token = UUID(uuidString: CommandLine.arguments.last ?? "") else { return }
                started = true
                let suite = ModelSuite()
                do {
                    try await suite.run()
                    status = "PASS: \(suite.report.checks.count)"
                } catch {
                    suite.report.failure = String(describing: error)
                    status = "FAIL: \(error)"
                }
                suite.report.intercepted = OfflineModel.trace
                let file = URL.cachesDirectory.appending(path: token.uuidString + ".json")
                do {
                    let data = try JSONEncoder().encode(suite.report)
                    try data.write(to: file, options: .atomic)
                } catch {
                    status = "无法写入测试结果。"
                }
            }
    }
}

@MainActor
private final class ModelSuite {
    struct Report: Codable {
        var checks: [String] = []
        var intercepted: [String] = []
        var failure: String?
    }

    struct Failure: Error {
        let label: String
    }

    var report = Report()
    private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    private lazy var workspace = LocalWorkspace(directory: folder)
    private lazy var session = TaskSession(workspace: workspace)
    private var baseline: [PocketEntry] = []

    private func check(_ ok: Bool, _ label: String) throws {
        guard ok else { throw Failure(label: label) }
        report.checks.append(label)
    }

    private func wait(_ label: String, until condition: () -> Bool) async throws {
        for _ in 0..<500 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw Failure(label: "timeout: \(label), phase: \(session.phase.rawValue)")
    }

    private func settle() async throws {
        try await wait("planner or execution") { !session.busy || session.phase == .waiting }
    }

    // A second instance reads the protected file, avoiding a false pass from
    // a view state update that never reached storage.
    private func unchanged(_ label: String) throws {
        let fresh = LocalWorkspace(directory: folder)
        try check(fresh.canWrite && fresh.entries == baseline && workspace.entries == baseline, label)
    }

    private func approval(_ expected: String) throws -> UUID {
        guard session.phase == .waiting, let approval = session.approval,
              approval.detail.contains(expected) else {
            throw Failure(label: "missing approval for \(expected): \(session.phase.rawValue)")
        }
        return approval.id
    }

    private func begin(_ scenario: String) async throws -> UUID {
        let before = OfflineModel.trace
        session.start(OfflineModel.prompt, model: OfflineModel.config(scenario))
        try await settle()
        let consent = try approval(OfflineModel.prompt)
        try check(session.approval?.detail.contains("\(scenario).invalid") == true &&
                  !session.usedModel && session.steps.isEmpty && OfflineModel.trace == before,
                  "\(scenario): no request before explicit consent")
        return consent
    }

    private func plan(_ scenario: String) async throws {
        let consent = try await begin(scenario)
        let before = OfflineModel.trace
        session.confirm(consent)
        session.confirm(consent)
        try await settle()
        try check(session.usedModel && OfflineModel.trace == before + [scenario],
                  "\(scenario): one validated POST, even after duplicate consent")
    }

    func run() async throws {
        defer { session.stop() }
        try workspace.save(PocketEntry(kind: .note, text: OfflineModel.marker))
        baseline = workspace.entries
        try unchanged("seed persisted and readable")

        let unusedModel = OfflineModel.config("should-not-request")
        session.start("搜索 " + OfflineModel.marker, model: unusedModel)
        try await settle()
        try check(session.phase == .finished && session.results.first?.contains(OfflineModel.marker) == true &&
                  !session.usedModel && OfflineModel.trace.isEmpty, "known commands stay local with a model configured")
        session.start("记笔记 " + OfflineModel.marker + "\u{2028}" + OfflineModel.prompt, model: unusedModel)
        try await settle()
        try check(session.phase == .failed && session.approval == nil &&
                  !session.usedModel && OfflineModel.trace.isEmpty, "no mixed prompt or partial plan leaves the app")
        try unchanged("mixed instructions did not execute the known prefix")

        let denied = try await begin("declined")
        session.stop()
        session.confirm(denied)
        try check(session.phase == .stopped && session.approval == nil && OfflineModel.trace.isEmpty,
                  "declining prevents transport and revokes approval")
        try unchanged("declining leaves no writes")

        let pending = try await begin("pending")
        session.confirm(pending)
        try await wait("in-flight request") { !OfflineModel.trace.isEmpty }
        try check(session.phase == .planning && OfflineModel.trace == ["pending"], "request is in flight")
        session.stop()
        try await wait("transport cancellation") { OfflineModel.trace.contains("transport-cancelled") }
        try check(session.phase == .stopped && session.steps.isEmpty, "transport stopped")
        try unchanged("transport cancellation leaves no writes")

        for scenario in ["reject", "background"] {
            try await plan(scenario)
            let write = try approval(OfflineModel.note)
            try unchanged("\(scenario): receiving a plan is not write permission")
            if scenario == "background" { session.backgrounded() } else { session.stop() }
            session.confirm(write)
            try check(session.phase == .stopped && session.results.isEmpty &&
                      session.approval == nil, "\(scenario): revoked write approval")
            try unchanged("\(scenario): rejected model plan leaves no writes")
        }

        let errors: [(String, String?)] = [
            ("denied", "401"), ("offline", PlanError.network.localizedDescription),
            ("bad-json", PlanError.badPlan.localizedDescription),
            ("untrusted", PlanError.badPlan.localizedDescription), ("bad-math", nil)
        ]
        for (scenario, expected) in errors {
            try await plan(scenario)
            try check(session.phase == .failed && session.approval == nil &&
                      session.steps.isEmpty && session.results.isEmpty &&
                      session.issue?.isEmpty == false && (expected.map { session.issue?.contains($0) == true } ?? true),
                      "\(scenario): reject entire response without exposing a step")
            try unchanged("\(scenario): no partial writes")
        }

        try await plan("reply")
        try check(session.phase == .replied && session.results == ["仅供参考"], "reply is not execution")
        try unchanged("reply leaves no writes")

        try await plan("partial")
        let first = try approval(OfflineModel.note)
        session.confirm(first)
        try await settle()
        let second = try approval(OfflineModel.todo)
        session.stop()
        session.confirm(second)
        try check(session.phase == .stopped && session.results.count == 1 &&
                  workspace.entries.map(\.text) == [OfflineModel.note, OfflineModel.marker],
                  "stop preserves first approved write only")
        baseline = workspace.entries
        try unchanged("partial result persisted and replay blocked")
        try workspace.delete(baseline[0])
        baseline = workspace.entries

        try await plan("write")
        let note = try approval(OfflineModel.note)
        try check(session.steps == [
            .addNote(OfflineModel.note), .addTask(OfflineModel.todo), .search("彩排"), .calculate("(4+2)*7")
        ], "model proposal decoded in order")
        session.confirm(first)
        try check(session.approval?.id == note, "previous run cannot approve a new note")
        try unchanged("no writes before first approval")
        session.confirm(note)
        try await settle()
        let todo = try approval(OfflineModel.todo)
        session.confirm(note)
        try check(session.approval?.id == todo && workspace.entries.count == 2 &&
                  workspace.entries.first?.kind == .note && workspace.entries.first?.text == OfflineModel.note,
                  "one write per distinct approval")
        try check(LocalWorkspace(directory: folder).search("彩排").map(\.text) == [OfflineModel.note],
                  "first persisted before second approval")
        session.confirm(todo)
        try await settle()
        try check(session.phase == .finished && session.results.count == 4, "approved plan completed")
        try check(session.results[2].contains("找到 2 条") && session.results[2].contains(OfflineModel.note) &&
                  session.results[2].contains(OfflineModel.todo) && session.results[3].hasSuffix("= 42"),
                  "search and calculation see approved writes")
        let records = LocalWorkspace(directory: folder).search("彩排")
        try check(records.map(\.kind) == [.task, .note] && records.map(\.text) == [OfflineModel.todo, OfflineModel.note],
                  "both approved writes survived reload")
        try check(OfflineModel.trace == [
            "pending", "transport-cancelled", "reject", "background", "denied", "offline",
            "bad-json", "untrusted", "bad-math", "reply", "partial", "write"
        ], "all transport attempts accounted for")
    }
}
#endif
