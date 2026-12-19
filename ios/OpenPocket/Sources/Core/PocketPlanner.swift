import Foundation

public enum PocketAction: Equatable, Sendable {
    case addNote(String), addTask(String), search(String), calculate(String)
    case open(URL), answer(String), device(String)
}

public struct PocketModelConfig: Sendable {
    public let endpoint: URL
    public let model: String
    public let apiKey: String

    public init(endpoint: URL, model: String, apiKey: String) {
        self.endpoint = endpoint
        self.model = model
        self.apiKey = apiKey
    }
}

enum PlanError: LocalizedError {
    case invalid, unrecognized, invalidLink, invalidEndpoint, badPlan, network, http(Int)
    var errorDescription: String? {
        switch self {
        case .invalid: return "每次请输入 1 到 2,000 个字符，最多 8 步，每步之间用分号分隔。"
        case .unrecognized: return "未找到可执行的本地指令。试试“记笔记 周五开会；计算 (12+3)*4”，或在设置中配置模型。"
        case .invalidLink: return "仅支持打开已知地图或不含登录信息的完整 HTTPS 网址。"
        case .invalidEndpoint: return "请检查 HTTPS 模型服务地址、模型名称和密钥。"
        case .badPlan: return "模型返回了无法验证的计划，未执行任何操作。"
        case .network: return "无法访问模型服务，请检查网络或切换到本地模式。"
        case .http(let code): return "模型请求失败（HTTP \(code)），未执行任务。"
        }
    }
}

public enum PocketPlanner {
    static let separators = CharacterSet.newlines.union(CharacterSet(charactersIn: ";；"))
    public static func calculate(_ expression: String) throws -> String {
        try Arithmetic.result(expression)
    }

    public static func executeDevice(_ instruction: String) async throws -> String {
        try Task.checkCancellation()
        return try await DeviceIntegration.perform(instruction)
    }

    public static func plan(_ instruction: String, model: PocketModelConfig? = nil) async throws -> [PocketAction] {
        try Task.checkCancellation()
        let prompt = trim(instruction)
        guard !prompt.isEmpty, prompt.count <= 2000 else { throw PlanError.invalid }
        let steps = prompt.components(separatedBy: separators)
            .map(trim).filter { !$0.isEmpty }
        guard (1...8).contains(steps.count) else { throw PlanError.invalid }
        let local = try steps.compactMap(localAction)
        if local.count == steps.count { return local }
        // Never send fragments of local instructions, shortcuts or notes to a model as a fallback.
        guard prompt.rangeOfCharacter(from: separators) == nil, local.isEmpty, let model else {
            throw PlanError.unrecognized
        }
        return try await ModelPlanner.plan(prompt, using: model)
    }

    static func trim(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func argument(_ s: String, _ prefixes: [String]) throws -> String? {
        for key in prefixes where s.lowercased().hasPrefix(key) {
            let text = String(s.dropFirst(key.count))
                .trimmingCharacters(in: CharacterSet(charactersIn: " \t:：，,"))
            guard !text.isEmpty else { throw PlanError.invalid }
            return text
        }
        return nil
    }

    private static func localAction(_ s: String) throws -> PocketAction? {
        // Explicit workspace prefixes make the remainder literal text, including “后提醒我”.
        if let text = try argument(s, ["记个笔记", "添加笔记", "新建笔记", "记笔记", "笔记", "记下", "note "]) {
            return .addNote(text)
        }
        if let text = try argument(s, ["新建待办", "添加待办", "新增待办", "待办", "todo ", "task "]) {
            return .addTask(text)
        }
        if let text = try argument(s, ["搜索笔记", "查找笔记", "搜索", "查找", "search "]) {
            return .search(text)
        }
        if DeviceIntegration.supports(s) { return .device(s) }
        if DeviceIntegration.isReserved(s) { throw PlanError.invalid }
        if let expr = try argument(s, ["计算一下", "帮我计算", "计算", "算一下", "算算", "calculate ", "calc "]) {
            _ = try calculate(expr)
            return .calculate(expr)
        }
        if (try? calculate(s)) != nil { return .calculate(s) }
        if let text = try argument(s, ["打开", "open "]) {
            let links = ["地图": "https://maps.apple.com/", "maps": "https://maps.apple.com/",
                         "苹果地图": "https://maps.apple.com/", "苹果官网": "https://www.apple.com/"]
            guard let url = URL(string: links[text.lowercased()] ?? text),
                  url.scheme?.lowercased() == "https", url.host?.isEmpty == false,
                  url.user == nil, url.password == nil else { throw PlanError.invalidLink }
            return .open(url)
        }
        return nil
    }
}
