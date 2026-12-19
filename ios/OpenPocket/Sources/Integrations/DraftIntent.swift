#if os(iOS)
import AppIntents
import Observation

/// Never persist inbound text, replace a user's current edit, or run it in
/// the background. The composer explicitly asks the user before importing.
@MainActor @Observable
final class IntentInbox {
    static let shared = IntentInbox()
    var draft: String?
}

struct DraftIntent: AppIntent {
    static var title: LocalizedStringResource = "在 OpenPocket 准备任务"
    static var description = IntentDescription("打开助手，核对任务草稿后由你点运行。")
    static var openAppWhenRun: Bool { true }
    static var authenticationPolicy: IntentAuthenticationPolicy { .requiresLocalDeviceAuthentication }

    @Parameter(title: "任务", requestValueDialog: "想让 OpenPocket 做什么？")
    var instruction: String

    static var parameterSummary: some ParameterSummary {
        Summary("准备任务 \(\.$instruction)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text = PocketPlanner.trim(instruction)
        guard (1...2_000).contains(text.count) else { throw PlanError.invalid }
        try Task.checkCancellation()
        IntentInbox.shared.draft = text
        return .result(dialog: "草稿已准备，请在 OpenPocket 的助手页核对。")
    }
}
#endif
