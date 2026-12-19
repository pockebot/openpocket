import Foundation
import Observation

struct PocketEntry: Identifiable, Codable, Equatable {
    enum Kind: String, CaseIterable, Codable {
        case task, note
        var label: String { self == .task ? "待办" : "笔记" }
    }

    let id: UUID
    let kind: Kind
    var text: String
    var completed: Bool
    let createdAt: Date

    init(kind: Kind, text: String = "") {
        self.id = UUID()
        self.kind = kind
        self.text = text
        self.completed = false
        self.createdAt = .now
    }
}

@MainActor
@Observable
final class LocalWorkspace {
    enum Failure: LocalizedError {
        case invalidText, unreadable, save

        var errorDescription: String? {
            switch self {
            case .invalidText: return "请输入 1 至 2,000 个字符。"
            case .unreadable: return "无法读取本机记录。为保护原文件，本次不会覆盖。请解锁后重新打开应用。"
            case .save: return "没有保存。请检查设备的可用空间或解锁状态。"
            }
        }
    }

    private let file: URL
    private(set) var entries: [PocketEntry] = []
    private(set) var canWrite = true

    init(directory: URL = URL.applicationSupportDirectory) {
        file = directory.appending(path: "OpenPocket/items.json")
        do {
            entries = try JSONDecoder().decode([PocketEntry].self, from: Data(contentsOf: file))
            if Set(entries.map(\.id)).count != entries.count { throw Failure.unreadable }
        } catch CocoaError.fileReadNoSuchFile {
            // First run: defer creating the file until someone saves a record.
        } catch {
            canWrite = false
        }
    }

    func search(_ query: String) -> [PocketEntry] {
        let phrase = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return phrase.isEmpty ? entries : entries.filter { $0.text.localizedStandardContains(phrase) }
    }

    func save(_ draft: PocketEntry) throws {
        var item = draft
        item.text = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...2_000).contains(item.text.count) else { throw Failure.invalidText }
        var next = entries
        if let i = next.firstIndex(where: { $0.id == item.id }) {
            next[i] = item
        } else {
            next.insert(item, at: 0)
        }
        try persist(next)
    }

    func delete(_ item: PocketEntry) throws {
        try persist(entries.filter { $0.id != item.id })
    }

    private func persist(_ updated: [PocketEntry]) throws {
        guard canWrite else { throw Failure.unreadable }
        do {
            var directory = file.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var attributes = URLResourceValues()
            attributes.isExcludedFromBackup = true
            try directory.setResourceValues(attributes)
            let data = try JSONEncoder().encode(updated)
            try data.write(to: file, options: [.atomic, .completeFileProtection])
            entries = updated
        } catch {
            throw Failure.save
        }
    }
}
