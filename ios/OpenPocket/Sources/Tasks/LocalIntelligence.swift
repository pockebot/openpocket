import Foundation
import FoundationModels

/// Optional, explicitly selected planner. An unavailable system model never
/// authorizes a fallback to a cloud provider or a less restricted action.
enum LocalIntelligence {
    static var available: Bool {
        if #available(iOS 26.0, macOS 26.0, *) { return SystemLanguageModel.default.isAvailable }
        return false
    }

    static var explanation: String {
        guard #available(iOS 26.0, macOS 26.0, *) else { return "需要 iOS 26 或更高版本。" }
        switch SystemLanguageModel.default.availability {
        case .available: return "可使用系统的本机模型，不需要 API 密钥。"
        case .unavailable(.appleIntelligenceNotEnabled): return "设备未启用 Apple 智能。"
        case .unavailable(.deviceNotEligible): return "此设备不支持本机系统模型。"
        case .unavailable(.modelNotReady): return "系统模型尚未就绪。"
        default: return "系统模型当前不可用。"
        }
    }

    enum Failure: LocalizedError {
        case notReady, generation
        var errorDescription: String? {
            switch self {
            case .notReady: return LocalIntelligence.explanation + " 这次没有联网。"
            case .generation: return "本机模型没有生成可用的计划，请精简指令或改用示例格式。没有联网。"
            }
        }
    }

    static func plan(_ prompt: String) async throws -> [PocketAction] {
        guard #available(iOS 26.0, macOS 26.0, *), available else { throw Failure.notReady }
        let session = LanguageModelSession(instructions: """
        Plan the user's request in their language. Only propose operations they explicitly asked for.
        Use add_note for a note, add_task for a to-do, search for a literal keyword,
        calculate for a basic numeric expression using +-*/ and parentheses.
        For answers or unsupported requests use finish and explain briefly. Never claim to have
        acted, infer personal facts, ask for secrets or pretend to operate other apps.
        """)
        do {
            try Task.checkCancellation()
            let plan = try await session.respond(to: prompt, generating: ProposedPlan.self,
                                                 options: .init(temperature: 0, maximumResponseTokens: 640))
            try Task.checkCancellation()
            return try ModelPlanner.validate(plan.content.steps.map { step in
                let field = step.kind == "calculate" ? "expression" : (step.kind == "finish" ? "summary" : "text")
                return ["type": step.kind, field: step.value]
            })
        } catch {
            try Task.checkCancellation()
            throw Failure.generation
        }
    }
}

@available(iOS 26.0, macOS 26.0, *)
@Generable
private struct ProposedStep {
    @Guide(description: "The requested operation", .anyOf(["add_note", "add_task", "search", "calculate", "finish"]))
    var kind: String
    @Guide(description: "Note, task, keyword, arithmetic expression, or short reply to the user")
    var value: String
}

@available(iOS 26.0, macOS 26.0, *)
@Generable
private struct ProposedPlan {
    @Guide(description: "Proposed steps in order", .count(1...6))
    var steps: [ProposedStep]
}
