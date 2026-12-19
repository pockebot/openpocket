import Foundation

@main enum SkillTests {
    static func main() throws {
        let dir = URL.temporaryDirectory.appending(path: "skills-\(UUID())")
        defer { try? FileManager.default.removeItem(at: dir) }
        let item = try MobileSkill(name: "  演练 ", instruction: "计算 (12+3)*4")
        let json = try item.encode()
        let imported = try MobileSkill(json: json)
        precondition(imported == item && item.name == "演练")
        try MobileSkill.save([item], directory: dir)
        let read = try MobileSkill.load(directory: dir)
        precondition(read == [item])
        for bad in ["{}", json + "appended", json.replacingOccurrences(of: "v1", with: "v2"),
                    json.replacingOccurrences(of: "{", with: "{\"approved\":\"1\",")] {
            precondition((try? MobileSkill(json: bad)) == nil)
        }
        for value in ["", " ", "x\ny", "x\u{202e}y", "a\u{0}b", "a\u{200b}b", String(repeating: "🧭", count: 121)] {
            precondition((try? MobileSkill(name: "task", instruction: value)) == nil)
        }
        do {
            try MobileSkill.save([item, item], directory: dir)
            preconditionFailure("Duplicate skill accepted")
        } catch MobileSkill.Issue.duplicate {}
        let last = try MobileSkill.load(directory: dir)
        precondition(last == [item])
        print("PASS: JSON roundtrip, corruption, versions, unsafe fields, uniqueness and protected save")
    }
}
