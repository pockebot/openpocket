import AppKit

@main enum ScreenTests {
    @MainActor static func main() async throws {
        let image = NSImage(size: NSSize(width: 680, height: 360))
        image.lockFocus()
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: 680, height: 360).fill()
        for (y, line) in [(230, "OpenPocket 2026"), (65, "Search Notes")] {
            (line as NSString).draw(at: NSPoint(x: 50, y: y), withAttributes: [
                .font: NSFont.systemFont(ofSize: 48), .foregroundColor: NSColor.black
            ])
        }
        image.unlockFocus()
        let content = try await ScreenReader.read(image.tiffRepresentation!)
        let hits = content.matching(" search ")
        precondition(hits.count == 1 && hits[0].rect.midY > 0.5)
        precondition(content.matching("OpenPocket").first!.rect.midY < 0.5)
        precondition(content.matching("no match").isEmpty)
        precondition(content.matching("  ").count == content.lines.count)
        for data in [Data("invalid".utf8), Data(count: 20_000_001)] {
            do {
                _ = try await ScreenReader.read(data)
                preconditionFailure("Invalid image was accepted")
            } catch is ScreenReader.Issue {}
        }
        print("PASS: Vision synthetic image, orientation, search, malformed and oversized data")
    }
}
