import Foundation

@main
enum WorkspaceTests {
    @MainActor
    static func main() throws {
        let root = URL.temporaryDirectory.appending(path: "openpocket-workspace-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let items = root.appending(path: "OpenPocket/items.json")
        let store = LocalWorkspace(directory: root)
        precondition(store.canWrite && store.entries.isEmpty && !FileManager.default.fileExists(atPath: items.path))
        let note = PocketEntry(kind: .note, text: "周五开会")
        var todo = PocketEntry(kind: .task, text: "Prepare Slides")
        try store.save(note)
        try store.save(todo)
        todo.completed = true
        try store.save(todo)
        let loaded = LocalWorkspace(directory: root)
        precondition(loaded.entries == [todo, note])
        precondition(loaded.search("  slides ") == [todo] && loaded.search("开会") == [note])
        for bad in ["  ", String(repeating: "a", count: 2001)] {
            do {
                try loaded.save(PocketEntry(kind: .note, text: bad))
                preconditionFailure("Invalid entry persisted")
            } catch LocalWorkspace.Failure.invalidText {}
        }
        precondition(LocalWorkspace(directory: root).entries == [todo, note])
        try loaded.delete(note)
        precondition(LocalWorkspace(directory: root).entries == [todo])

        // An unreadable store must not look like a blank first run.
        for bad in [Data("truncated".utf8), try JSONEncoder().encode([todo, todo])] {
            try bad.write(to: items)
            let corrupt = LocalWorkspace(directory: root)
            precondition(!corrupt.canWrite)
            do {
                try corrupt.save(note)
                preconditionFailure("Overwrote a damaged store")
            } catch LocalWorkspace.Failure.unreadable {}
            do {
                try corrupt.delete(todo)
                preconditionFailure("Deleted from a damaged store")
            } catch LocalWorkspace.Failure.unreadable {}
            let unchanged = try Data(contentsOf: items)
            precondition(unchanged == bad)
        }
        // Replacing the directory with a file makes the next save fail, even
        // in elevated test environments. Only this synthetic directory is used.
        let folder = items.deletingLastPathComponent()
        try FileManager.default.removeItem(at: folder)
        try Data([0]).write(to: folder)
        do {
            try loaded.save(note)
            preconditionFailure("Unexpected write")
        } catch LocalWorkspace.Failure.save {}
        precondition(loaded.entries == [todo])
        print("PASS: workspace reload, update, delete, failed write, corrupt and duplicate record protection")
    }
}
