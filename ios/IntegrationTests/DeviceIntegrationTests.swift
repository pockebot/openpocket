import Foundation

/// Host-only tests. Run from the repository root:
/// swiftc -parse-as-library ios/OpenPocket/Sources/{Core,Integrations}/*.swift \
///   ios/IntegrationTests/DeviceIntegrationTests.swift -o <temporary-output>
@main
enum DeviceIntegrationTests {
    static func checkLink(_ instruction: String, _ scheme: String, _ host: String,
                          _ key: String, _ value: String) {
        guard let url = DeviceIntegration.parse(instruction)?.url,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            preconditionFailure("Invalid link")
        }
        precondition(components.scheme == scheme && components.host == host)
        precondition(components.fragment == nil && components.user == nil && components.password == nil)
        precondition(components.queryItems == [URLQueryItem(name: key, value: value)])
        precondition(!url.absoluteString.contains("+") && !url.absoluteString.contains("&"))
        precondition(DeviceIntegration.isHandoff(instruction))
        precondition(DeviceIntegration.preview(instruction)?.contains(value) == true)
    }

    static func main() async throws {
        let task = "运行快捷指令 生成卡片 | 你好 &input=clipboard#x+y"
        let link = DeviceIntegration.parse(task)?.url
        let query = link.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems
        precondition(query == [
            URLQueryItem(name: "name", value: "生成卡片"), URLQueryItem(name: "input", value: "text"),
            URLQueryItem(name: "text", value: "你好 &input=clipboard#x+y")
        ])
        precondition(DeviceIntegration.preview(task)?.contains("你好 &input=clipboard#x+y") == true)
        precondition(!DeviceIntegration.supports("运行快捷指令 名称 | "))
        precondition(!DeviceIntegration.supports("运行快捷指令 名称 | a | b"))
        for place in ["上海博物馆", "B+C / #4", "A&B?input=clipboard", "%26x-success%3Dfoo"] {
            checkLink("在地图搜索 " + place, "https", "maps.apple.com", "q", place)
            checkLink("导航到 " + place, "https", "maps.apple.com", "daddr", place)
            checkLink("运行快捷指令 " + place, "shortcuts", "run-shortcut", "name", place)
        }
        precondition(DeviceIntegration.parse("计时 30秒") == .reminder(30, "计时结束"))
        precondition(DeviceIntegration.parse("倒计时 24小时") == .reminder(86400, "计时结束"))
        precondition(DeviceIntegration.parse("5分钟后提醒我 喝水") == .reminder(300, "喝水"))
        precondition(DeviceIntegration.parse("两 分钟 后提醒我 走走") == .reminder(120, "走走"))
        precondition(!DeviceIntegration.isHandoff("计时 20秒"))
        precondition(DeviceIntegration.parse("复制算式 12+34") == .calculate("12+34", copyExpression: true))
        precondition(DeviceIntegration.parse("复制算式 7 乘以 8 等于多少") == .calculate("7*8", copyExpression: true))
        precondition(DeviceIntegration.parse("复制算式 3²") == nil)
        precondition(DeviceIntegration.parse("用系统计算器计算 12+34") == .calculate("12+34", copyExpression: false))
        precondition(DeviceIntegration.preview("复制算式 2+3")?.contains("剪贴板") == true)
        precondition(DeviceIntegration.preview("用系统计算器计算 2+3")?.contains("不会复制") == true)
        let event = "新建日程 2028-02-29 15:45 讨论 方案"
        guard case .event(_, "讨论 方案") = DeviceIntegration.parse(event) else { fatalError("Calendar") }
        precondition(DeviceIntegration.isHandoff(event))
        let config = PocketModelConfig(endpoint: URL(string: "http://invalid.local")!, model: "", apiKey: "")
        // Go through the production planner, not just the device parser:
        // a reminder phrase inside local text is content, not a scheduling request.
        let localText = try await PocketPlanner.plan(
            "记笔记 5分钟后提醒我 喝水；添加待办 晚饭后提醒我散步；搜索 后提醒我；5分钟后提醒我 喝水",
            model: config
        )
        precondition(localText == [
            .addNote("5分钟后提醒我 喝水"), .addTask("晚饭后提醒我散步"),
            .search("后提醒我"), .device("5分钟后提醒我 喝水")
        ])
        let quotedInvalid = try await PocketPlanner.plan("查找笔记 25小时后提醒我", model: config)
        precondition(quotedInvalid == [.search("25小时后提醒我")])
        for invalid in ["计时 25小时", "计时 0分钟", "倒计时 99999999999999999999999秒",
                        "25小时后提醒我 散步", "0分钟后提醒我 喝水", "晚饭后提醒我 散步",
                        "计时 -1秒", "5分钟后提醒我", "复制算式 4/0", "在地图搜索",
                        "运行快捷指令 ", "运行快捷指令 A\u{202E}B", "新建日程 2027-02-29 15:45 讨论",
                        "新建日程 2027-02-28 25:45 讨论", "运行快捷指令 " + String(repeating: "A", count: 121)] {
            precondition(DeviceIntegration.isReserved(invalid))
            precondition(!DeviceIntegration.supports(invalid))
            do {
                _ = try await PocketPlanner.plan(invalid, model: config)
                preconditionFailure("Invalid private command accepted")
            } catch PlanError.invalid {}
        }
        precondition(!DeviceIntegration.supports("运行快捷指令 A；计时3秒"))
        let plan = try await PocketPlanner.plan("记笔记 测试；计时 30秒；在地图搜索 上海博物馆")
        precondition(plan == [.addNote("测试"), .device("计时 30秒"), .device("在地图搜索 上海博物馆")])
        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await DeviceIntegration.perform("计时 1秒")
        }
        do {
            _ = try await cancelled.value
            preconditionFailure("Cancelled task reached the executor")
        } catch is CancellationError {}
        print("DeviceIntegration tests passed: links, timer, calendar, privacy, planner, cancellation.")
    }
}
