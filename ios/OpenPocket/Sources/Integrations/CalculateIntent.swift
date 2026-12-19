#if os(iOS)
import AppIntents

/// Pure computation only. A shortcut cannot use this entry point to run a
/// general plan, read notes, send data to a model or start other shortcuts.
struct OpenPocketCalculateIntent: AppIntent {
    static var title: LocalizedStringResource = "使用 OpenPocket 计算"
    static var description = IntentDescription("在本机计算加减乘除与括号表达式，返回结果文本。")

    @Parameter(title: "算式", requestValueDialog: "需要计算什么算式？")
    var expression: String

    static var parameterSummary: some ParameterSummary {
        Summary("计算 \(\.$expression)")
    }

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        try Task.checkCancellation()
        let value = try PocketPlanner.calculate(expression)
        return .result(value: value, dialog: "结果是 \(value)")
    }
}

struct OpenPocketShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: DraftIntent(),
            phrases: ["让 \(.applicationName) 准备任务", "Plan a task with \(.applicationName)"],
            shortTitle: "准备任务",
            systemImageName: "list.bullet.clipboard"
        )
        AppShortcut(
            intent: OpenPocketCalculateIntent(),
            phrases: ["用 \(.applicationName) 计算", "Calculate with \(.applicationName)"],
            shortTitle: "本地计算",
            systemImageName: "plus.forwardslash.minus"
        )
    }
}
#endif
