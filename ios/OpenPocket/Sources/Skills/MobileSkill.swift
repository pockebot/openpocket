import Foundation

/// Intentionally portable data, not executable code or a stored authorization.
struct MobileSkill: Equatable, Identifiable {
    static let schema = "openpocket.mobile/v1"
    let name: String
    let instruction: String
    var id: String { name }

    enum Issue: LocalizedError {
        case invalid, duplicate, full, unreadable
        var errorDescription: String? {
            switch self {
            case .invalid: return "请用单行纯文本。名称 1–40、指令 1–240 个 UTF-16 单元，不含隐藏字符。"
            case .duplicate: return "同名技能已存在，请换一个名称。"
            case .full: return "已保存 30 个技能，请先移除不需要的。"
            case .unreadable: return "无法读取技能。请检查来源和格式，现有数据未被覆盖。"
            }
        }
    }

    init(name: String, instruction: String) throws {
        func clean(_ raw: String, limit: Int) throws -> String {
            let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard (1...limit).contains(text.utf16.count),
                  text.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil else { throw Issue.invalid }
            return text
        }
        self.name = try clean(name, limit: 40)
        self.instruction = try clean(instruction, limit: 240)
    }

    var record: [String:String] {
        ["schema": Self.schema, "name": name, "instruction": instruction]
    }

    func encode() throws -> String {
        String(decoding: try JSONSerialization.data(withJSONObject: record, options: [.sortedKeys, .withoutEscapingSlashes]), as: UTF8.self)
    }

    init(json: String) throws {
        guard json.utf8.count <= 4096,
              let data = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String:String]
        else { throw Issue.unreadable }
        try self.init(record: data)
    }

    private init(record: [String:String]) throws {
        guard record.count == 3, record["schema"] == Self.schema,
              let name = record["name"], let instruction = record["instruction"] else { throw Issue.unreadable }
        try self.init(name: name, instruction: instruction)
    }

    static func load(directory: URL = .applicationSupportDirectory) throws -> [Self] {
        do {
            let raw = try Data(contentsOf: directory.appending(path: "OpenPocket/skills.json"))
            let data = try JSONDecoder().decode([[String:String]].self, from: raw)
            let entries = try data.map(Self.init(record:))
            try validate(entries)
            return entries
        } catch CocoaError.fileReadNoSuchFile { return [] }
        catch { throw Issue.unreadable }
    }

    private static func validate(_ entries: [Self]) throws {
        guard entries.count <= 30 else { throw Issue.full }
        guard Set(entries.map { $0.name.lowercased() }).count == entries.count else { throw Issue.duplicate }
    }

    static func save(_ entries: [Self], directory: URL = .applicationSupportDirectory) throws {
        try validate(entries)
        var folder = directory.appending(path: "OpenPocket")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        let data = try JSONEncoder().encode(entries.map(\.record))
        try data.write(to: folder.appending(path: "skills.json"), options: [.atomic, .completeFileProtection])
    }
}
