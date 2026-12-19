import Observation
import UIKit

extension PocketAction {
    var title: String {
        switch self {
        case .addNote: return "保存笔记"
        case .addTask: return "添加待办"
        case .search: return "搜索口袋"
        case .calculate: return "本机计算"
        case .open: return "打开链接"
        case .answer: return "模型回复"
        case .device(let instruction):
            switch DeviceIntegration.parse(instruction) {
            case .map: return "打开地图"
            case .shortcut: return "运行快捷指令"
            case .event: return "新建日程草稿"
            case .calculate(_, true): return "复制算式"
            case .calculate(_, false): return "本机计算"
            case .reminder: return "设置通知"
            case nil: return "系统操作"
            }
        }
    }

    var isHandoff: Bool {
        switch self {
        case .open: return true
        case .device(let instruction): return DeviceIntegration.isHandoff(instruction)
        default: return false
        }
    }

    var confirmation: String? {
        switch self {
        case .addNote(let text), .addTask(let text): return "将以下内容写入口袋：\n" + text
        case .device(let instruction): return DeviceIntegration.preview(instruction) ?? instruction
        case .open(let link):
            return "目标主机：\(link.host(percentEncoded: true) ?? "")\n将打开以下链接，请确认地址可信：\n\(link.absoluteString)"
        case .search, .calculate, .answer: return nil
        }
    }
}

/// Only the current approval can advance the plan. Suspended work checks
/// cancellation before publishing results or starting another action.
@MainActor
@Observable
final class TaskSession {
    struct Approval: Identifiable {
        let id = UUID()
        let title: String
        let detail: String
        let button: String
    }

    enum Phase: String {
        case idle = "准备就绪", planning = "正在规划", waiting = "等待确认"
        case working = "执行中", finished = "已完成", handedOff = "已转交"
        case replied = "仅回复 · 未执行操作"
        case failed = "未完成", stopped = "已停止"
    }

    private let workspace: LocalWorkspace
    private(set) var phase: Phase = .idle
    private(set) var instruction = ""
    private(set) var steps: [PocketAction] = []
    private(set) var results: [String] = []
    private(set) var issue: String?
    private(set) var approval: Approval?
    private(set) var usedModel = false
    private(set) var usedSystemModel = false
    @ObservationIgnored private var request: PocketModelConfig?
    @ObservationIgnored private var job: Task<Void, Never>?

    init(workspace: LocalWorkspace) { self.workspace = workspace }

    var busy: Bool { phase == .planning || phase == .working || phase == .waiting }

    func clear() {
        guard !busy else { return }
        instruction = ""
        steps = []
        results = []
        issue = nil
        usedModel = false
        usedSystemModel = false
        phase = .idle
    }

    func start(_ text: String, model: PocketModelConfig?, systemModel: Bool = false) {
        guard !busy else { return }
        clear()
        instruction = PocketPlanner.trim(text)
        phase = .planning
        job = Task {
            do {
                do {
                    steps = try await makePlan()
                } catch PlanError.unrecognized {
                    // Never forward mixed or multi-line requests, even in part.
                    guard instruction.rangeOfCharacter(from: PocketPlanner.separators) == nil else {
                        throw PlanError.unrecognized
                    }
                    try Task.checkCancellation()
                    if systemModel {
                        usedSystemModel = true
                        let plan = try await LocalIntelligence.plan(instruction)
                        try Task.checkCancellation()
                        steps = plan
                        try await advance()
                        return
                    }
                    guard let model else { throw PlanError.unrecognized }
                    request = model
                    approval = Approval(
                        title: "允许本次模型请求？",
                        detail: """
                        本机无法识别。仅将下面的指令发给 \(model.endpoint.absoluteString)（\(model.model)），不附带口袋记录。服务可能收费。

                        \(instruction)
                        """,
                        button: "同意并发送"
                    )
                    phase = .waiting
                    return
                }
                try await advance()
            } catch { fail(error) }
        }
    }

    func confirm(_ id: UUID) {
        guard phase == .waiting, approval?.id == id else { return }
        approval = nil
        let config = request
        request = nil
        phase = config == nil ? .working : .planning
        job = Task {
            do {
                try Task.checkCancellation()
                if let config {
                    usedModel = true
                    steps = try await makePlan(using: config)
                }
                try await advance(approvedIndex: config == nil ? results.count : nil)
            } catch { fail(error) }
        }
    }

    func stop() {
        guard busy else { return }
        job?.cancel()
        job = nil
        approval = nil
        request = nil
        phase = .stopped
    }

    func backgrounded() {
        // An already approved final handoff can itself cause backgrounding.
        // Nothing else should continue running after leaving this app.
        if phase == .working, results.count < steps.count, steps[results.count].isHandoff { return }
        stop()
    }

    private func makePlan(using config: PocketModelConfig? = nil) async throws -> [PocketAction] {
        let plan = try await PocketPlanner.plan(instruction, model: config)
        try Task.checkCancellation()
        guard !plan.dropLast().contains(where: \.isHandoff) else { throw Failure.order }
        return plan
    }

    private func advance(approvedIndex: Int? = nil) async throws {
        while results.count < steps.count {
            try Task.checkCancellation()
            let index = results.count
            let action = steps[index]
            if index != approvedIndex, let detail = action.confirmation {
                approval = Approval(
                    title: "第 \(index + 1) 步 · \(action.title)",
                    detail: detail,
                    button: "确认" + action.title
                )
                phase = .waiting
                return
            }
            phase = .working
            let output = try await execute(action)
            try Task.checkCancellation()
            results.append(output)
        }
        if steps.count == 1, case .answer = steps.first {
            phase = .replied
        } else {
            phase = steps.last?.isHandoff == true ? .handedOff : .finished
        }
    }

    private func execute(_ action: PocketAction) async throws -> String {
        switch action {
        case .addTask(let text), .addNote(let text):
            guard UIApplication.shared.applicationState == .active else {
                throw DeviceIntegration.Failure.notActive
            }
            let kind: PocketEntry.Kind
            if case .addTask = action { kind = .task } else { kind = .note }
            try workspace.save(PocketEntry(kind: kind, text: text))
            return "已保存至口袋：\(text)"
        case .search(let text):
            guard workspace.canWrite else { throw LocalWorkspace.Failure.unreadable }
            let hits = workspace.search(text)
            guard !hits.isEmpty else { return "未找到包含「\(text)」的记录。" }
            let summary = hits.prefix(5).map { entry in
                let prefix = entry.kind == .note ? "笔记" : (entry.completed ? "已完成" : "待办")
                return "· \(prefix)：\(entry.text.prefix(100))" + (entry.text.count > 100 ? "…" : "")
            }
            let more = hits.count > 5 ? "，更多内容可在口袋中查看" : ""
            return "找到 \(hits.count) 条\(more)\n" + summary.joined(separator: "\n")
        case .calculate(let expression):
            return "\(expression) = \(try PocketPlanner.calculate(expression))"
        case .open(let link):
            guard UIApplication.shared.applicationState == .active else {
                throw DeviceIntegration.Failure.notActive
            }
            guard await UIApplication.shared.open(link) else { throw DeviceIntegration.Failure.unavailable }
            return "已将链接交给系统，请在目标应用中核实结果。"
        case .answer(let text):
            return text
        case .device(let instruction):
            return try await PocketPlanner.executeDevice(instruction)
        }
    }

    private func fail(_ error: Error) {
        guard !Task.isCancelled else { return }
        issue = error.localizedDescription
        phase = .failed
    }

    private enum Failure: LocalizedError {
        case order
        var errorDescription: String? {
            "请将打开应用、快捷指令或日历编辑器放在最后一步。尚未执行任何操作。"
        }
    }
}
