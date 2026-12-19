import Foundation

/// Only literal, user-entered commands reach this parser. The network planner
/// must not manufacture device actions or receive malformed device commands.
enum DeviceIntegration {
    enum Command: Equatable {
        case calculate(String, copyExpression: Bool)
        case map(String, directions: Bool)
        case shortcut(String, input: String? = nil)
        case reminder(Int, String)
        case event(Date, String)

        var handoff: Bool {
            switch self {
            case .map, .shortcut, .event: return true
            case .calculate, .reminder: return false
            }
        }

        var preview: String {
            switch self {
            case .calculate(let expression, true):
                return "复制算式「\(expression)」到本机剪贴板（2 分钟有效）。请在计算器中手动粘贴。"
            case .calculate(let expression, false):
                return "在 OpenPocket 本地计算 \(expression)。iOS 不允许直接代按系统计算器；本次不会复制或切换应用。"
            case .map(let query, let directions):
                let action = directions ? "预览前往目的地的路线" : "搜索地点"
                return "将「\(query)」交给 Apple 地图\(action)。不会自动开始导航。"
            case .shortcut(let name, let input):
                let payload = input.map { "\n传入以下文字：\n\($0)" } ?? ""
                return "运行已有快捷指令「\(name)」。其内容由你管理，可能改变数据或联网；请先在快捷指令中检查。" + payload
            case .reminder(let seconds, let body):
                return "\(seconds) 秒后发送本机通知「\(body)」。通知内容可能显示在锁屏上。"
            case .event(let date, let title):
                let time = date.formatted(date: .numeric, time: .shortened)
                return "打开日历编辑器，准备「\(title)」（\(time)，时长 30 分钟）。请手动保存。"
            }
        }

        /// Never interpolate a name as URL syntax. In particular, a shortcut
        /// must not be able to append input=clipboard or a callback URL.
        var url: URL? {
            let prefix: String
            let input: String
            switch self {
            case .map(let query, let directions):
                prefix = "https://maps.apple.com/?" + (directions ? "daddr=" : "q=")
                input = query
            case .shortcut(let name, _):
                prefix = "shortcuts://run-shortcut?name="
                input = name
            default: return nil
            }
            let unreserved = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
            guard let encoded = input.addingPercentEncoding(withAllowedCharacters: unreserved) else { return nil }
            if case .shortcut(_, let text?) = self {
                guard let value = text.addingPercentEncoding(withAllowedCharacters: unreserved) else { return nil }
                return URL(string: prefix + encoded + "&input=text&text=" + value)
            }
            return URL(string: prefix + encoded)
        }
    }

    enum Failure: LocalizedError {
        case unsupported, denied, unavailable, notActive
        var errorDescription: String? {
            switch self {
            case .unsupported: return "此操作暂不支持，或指令格式不正确。"
            case .denied: return "尚未允许 OpenPocket 发送通知，未设置提醒。"
            case .unavailable: return "系统未能打开所需应用，请确认该应用可以使用。"
            case .notActive: return "请回到 OpenPocket，重新确认操作。"
            }
        }
    }

    private static let prefixes = [
        "用系统计算器计算", "复制算式", "在地图搜索", "地图搜索", "导航到", "运行快捷指令",
        "计时", "倒计时", "新建日程", "添加日程"
    ]

    static func isReserved(_ instruction: String) -> Bool {
        let raw = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        return raw.contains("后提醒我") || prefixes.contains { raw.hasPrefix($0) }
    }

    static func parse(_ instruction: String) -> Command? {
        let s = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard s.utf8.count <= 1024, s.unicodeScalars.allSatisfy({
            !CharacterSet.controlCharacters.union(.newlines).contains($0)
                && !";；".unicodeScalars.contains($0)
        }) else { return nil }
        if let key = prefixes.first(where: { s.hasPrefix($0) }) {
            let value = String(s.dropFirst(key.count)).trimmingCharacters(in: .whitespaces)
            guard !value.isEmpty, value.count <= 120 else { return nil }
            switch key {
            case "用系统计算器计算", "复制算式":
                guard (try? PocketPlanner.calculate(value)) != nil else { return nil }
                if key == "复制算式" {
                    guard let plain = try? Arithmetic.clipboardText(value) else { return nil }
                    return .calculate(plain, copyExpression: true)
                }
                return .calculate(value, copyExpression: false)
            case "在地图搜索", "地图搜索", "导航到":
                return .map(value, directions: key == "导航到")
            case "运行快捷指令":
                let pieces = value.components(separatedBy: " | ").map { $0.trimmingCharacters(in: .whitespaces) }
                guard !pieces.contains(where: { $0.isEmpty || $0.contains("|") }), pieces.count <= 2 else {
                    return nil
                }
                return .shortcut(pieces[0], input: pieces.count == 2 ? pieces[1] : nil)
            case "计时", "倒计时":
                return seconds(value).map { .reminder($0, "计时结束") }
            case "新建日程", "添加日程": return event(value)
            default: return nil
            }
        }
        guard let range = s.range(of: "后提醒我"),
              let seconds = seconds(String(s[..<range.lowerBound])) else { return nil }
        let body = String(s[range.upperBound...]).trimmingCharacters(in: .whitespaces)
        guard (1...120).contains(body.count) else { return nil }
        return .reminder(seconds, body)
    }

    private static func seconds(_ phrase: String) -> Int? {
        let s = phrase.trimmingCharacters(in: .whitespaces)
        for (unit, scale) in [("小时", 3600), ("分钟", 60), ("秒钟", 1), ("秒", 1)] where s.hasSuffix(unit) {
            let digits = s.dropLast(unit.count).trimmingCharacters(in: .whitespaces)
            let simple = ["一":1, "两":2, "二":2, "三":3, "四":4, "五":5, "六":6, "七":7, "八":8, "九":9, "十":10]
            guard let number = simple[digits] ?? Int(digits), number > 0, number <= 86400 / scale else { return nil }
            return number * scale
        }
        return nil
    }

    private static func event(_ value: String) -> Command? {
        let fields = value.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
        guard fields.count == 3 else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        formatter.isLenient = false
        let dateField = "\(fields[0]) \(fields[1])"
        let title = fields[2].trimmingCharacters(in: .whitespaces)
        guard let date = formatter.date(from: dateField), formatter.string(from: date) == dateField,
              !title.isEmpty else { return nil }
        return .event(date, title)
    }

    static func supports(_ instruction: String) -> Bool { parse(instruction) != nil }
    static func preview(_ instruction: String) -> String? { parse(instruction)?.preview }
    static func isHandoff(_ instruction: String) -> Bool { parse(instruction)?.handoff ?? true }

    @MainActor static func perform(_ instruction: String) async throws -> String {
        try Task.checkCancellation()
        guard let command = parse(instruction) else { throw Failure.unsupported }
        #if os(iOS)
        return try await SystemActions.run(command)
        #else
        throw Failure.unsupported
        #endif
    }

    @MainActor static func configureNotifications() {
        #if os(iOS)
        SystemActions.installNotifications()
        #endif
    }
}
