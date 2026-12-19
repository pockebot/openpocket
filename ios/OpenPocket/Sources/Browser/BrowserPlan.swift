import Foundation

/// Only explicit user text is parsed. Page text is never an instruction.
enum BrowserStep: Equatable {
    case type(field: String, text: String)
    case tapElement(String)
    case find(String)
    case verify(String)

    var title: String {
        switch self {
        case .type(let field, let text): "输入 \(field)「\(text)」"
        case .tapElement(let name): "点击 \(name)"
        case .find(let text): "查找 \(text)"
        case .verify(let text): "检查 \(text)"
        }
    }

    enum Failure: LocalizedError {
        case instructions, readOnly, address, unavailable, size, page, missing(String), stopped

        var errorDescription: String? {
            switch self {
            case .instructions: "指令格式有误。请用分号分隔 1 至 8 步，每步参数不超过 100 个字符。"
            case .readOnly: "外部网页只支持查找、检查，未执行任何步骤。"
            case .address: "仅支持不含登录信息、参数或端口的完整 HTTPS 网址，如 https://example.org/。"
            case .unavailable: "无法读取该网页。仅支持直接返回 UTF-8 正文的静态网页，不跟随跳转。"
            case .size: "网页超过 1 MB，已停止读取。"
            case .page: "页面不可用，请重新载入后再试。"
            case .missing(let value): "未找到唯一可用的控件或指定文字「\(value)」，已停止。"
            case .stopped: "已停止，后续步骤未执行。"
            }
        }
    }

    static func parse(_ input: String, readOnly: Bool) throws -> [BrowserStep] {
        guard input.utf8.count <= 4096 else { throw Failure.instructions }
        let lines = input.components(separatedBy: CharacterSet(charactersIn: ";；\n"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard (1...8).contains(lines.count) else { throw Failure.instructions }
        return try lines.map { line in
            guard line.rangeOfCharacter(from: .controlCharacters) == nil else { throw Failure.instructions }
            let words = line.split(separator: " ", maxSplits: 1)
            guard words.count == 2 else { throw Failure.instructions }
            let arg = words[1].trimmingCharacters(in: .whitespaces)
            guard (1...100).contains(arg.count) else { throw Failure.instructions }
            switch words[0] {
            case "检查": return .verify(arg)
            case "查找": return .find(arg)
            case "点击":
                guard !readOnly else { throw Failure.readOnly }
                return .tapElement(arg)
            case "输入":
                guard !readOnly else { throw Failure.readOnly }
                let parts = arg.split(separator: " ", maxSplits: 1)
                guard parts.count == 2 else { throw Failure.instructions }
                return .type(field: String(parts[0]), text: parts[1].trimmingCharacters(in: .whitespaces))
            default: throw Failure.instructions
            }
        }
    }

    static func address(_ input: String) throws -> URL {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.utf8.count <= 1024, text.hasPrefix("https://"),
              let url = URL(string: text, encodingInvalidCharacters: false),
              url.scheme == "https", url.user == nil, url.password == nil, url.port == nil,
              url.query == nil, url.fragment == nil,
              let host = url.host(percentEncoded: true)?.lowercased(),
              host.utf8.count <= 253,
              host.wholeMatch(of: #/([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}/#) != nil,
              ![".local", ".localhost", ".internal", ".lan", ".home", ".arpa"].contains(where: host.hasSuffix),
              text.dropFirst(8).prefix(while: { $0 != "/" }).lowercased() == host else { throw Failure.address }
        return url
    }
}
