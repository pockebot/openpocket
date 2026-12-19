import Foundation
import PhoneProbeCore
import Vision

/// The upstream incomplete-grid result only lists missing and ambiguous digits.
/// Re-read its three crops from the same frame to veto a contradictory partial
/// observation. No coordinate or value from this check ever becomes an action.
enum CalculatorColumns {
    static func validate(_ image: CGImage, grid: [String: ScreenText], screen: CalculatorScreen) throws {
        let frame = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        var hits = [ScreenText]()
        for column in 0..<3 {
            try Task.checkCancellation()
            let rect = CGRect(x: frame.width * Double(column) * 0.26, y: frame.height * 0.42,
                              width: frame.width * 0.26, height: frame.height * 0.56)
                .integral.intersection(frame)
            guard let crop = image.cropping(to: rect) else { throw CalculatorAgent.Rejection.image }
            for observation in try CalculatorLabels.recognize(crop) {
                guard let token = observation.topCandidates(1).first, token.confidence >= 0.7
                else { throw CalculatorAgent.Rejection.labels }
                let parts = try project(token.string, box: observation.boundingBox, crop: rect, frame: frame) {
                    try? token.boundingBox(for: $0)?.boundingBox
                }
                hits += parts
            }
        }
        try check(hits, grid: grid, screen: screen, aspect: frame.width / frame.height)
    }

    static func project(_ text: String, box: CGRect, crop: CGRect, frame: CGRect,
                        characterBox: (Range<String.Index>) -> CGRect?) throws -> [ScreenText] {
        func convert(_ label: String, _ b: CGRect) throws -> ScreenText {
            guard b.width > 0, b.height > 0, b.minX >= 0, b.maxX <= 1, b.minY >= 0, b.maxY <= 1
            else { throw CalculatorAgent.Rejection.geometry }
            return ScreenText(label, x: (crop.minX + b.midX * crop.width) / frame.width,
                              y: (crop.minY + (1 - b.midY) * crop.height) / frame.height)
        }
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let indices = text.indices.filter { !text[$0].isWhitespace }
        guard indices.count > 1, indices.allSatisfy({ text[$0].isASCII && text[$0].isNumber })
        else { return [try convert(value, box)] }
        guard indices.count <= 4 else { throw CalculatorAgent.Rejection.labels }
        // Never split a line into uniformly spaced, inferred centers.
        return try indices.map { i in
            guard let glyph = characterBox(i..<text.index(after: i)),
                  box.insetBy(dx: -0.005, dy: -0.005).contains(glyph)
            else { throw CalculatorAgent.Rejection.geometry }
            return try convert(String(text[i]), glyph)
        }
    }

    static func check(_ hits: [ScreenText], grid: [String: ScreenText], screen: CalculatorScreen,
                      aspect: Double) throws {
        guard grid.count == 10, (0.41...0.59).contains(aspect) else { throw CalculatorAgent.Rejection.layout }
        var seen = Set<String>()
        var occupied = Set<Int>()
        var clear = false
        for hit in hits {
            if let key = grid[hit.text] {
                guard key.text == hit.text, seen.insert(hit.text).inserted,
                      abs(key.x - hit.x) < 0.02, abs(key.y - hit.y) < 0.015
                else { throw CalculatorAgent.Rejection.labels }
                continue
            }
            // The top and bottom of these crops can include non-digit controls.
            // Check their cells too, but do not count them as full-frame anchors.
            let col = (hit.x - screen.sevenX) / 0.235
            let row = (hit.y - screen.sevenY) / (0.235 * aspect)
            guard abs(col - col.rounded()) < 0.31, abs(row - row.rounded()) < 0.31,
                  (0...2).contains(col.rounded()), (-1...3).contains(row.rounded())
            else { throw CalculatorAgent.Rejection.geometry }
            let cell = Int(row.rounded() + 1) * 4 + Int(col.rounded())
            guard occupied.insert(cell).inserted else { throw CalculatorAgent.Rejection.labels }
            switch (cell, hit.text) {
            case (0...1, "AC"), (0...1, "C"):
                guard !clear else { throw CalculatorAgent.Rejection.labels }
                clear = true
            case (0, "⌫"), (1, "±"), (2, "%"), (16, "±"), (16, "+/-"), (18, "."), (18, ","):
                break
            default: throw CalculatorAgent.Rejection.labels
            }
        }
    }
}
