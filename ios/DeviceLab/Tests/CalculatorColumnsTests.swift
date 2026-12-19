import Foundation
import ImageIO
import PhoneProbeCore

enum CalculatorColumnsTests {
    static func run() throws {
        let numbers = ["7", "8", "9", "4", "5", "6", "1", "2", "3"].enumerated().map {
            ScreenText($0.element, x: 0.148 + Double($0.offset % 3) * 0.235,
                       y: 0.557 + Double($0.offset / 3) * 0.108)
        } + [ScreenText("0", x: 0.383, y: 0.881)]
        let grid = Dictionary(uniqueKeysWithValues: numbers.map { ($0.text, $0) })
        let controls = [ScreenText("AC", x: 0.383, y: 0.449), ScreenText("%", x: 0.618, y: 0.449)]
        let labels = numbers + controls + [ScreenText("0", x: 0.909, y: 0.345)]
        guard let screen = CalculatorScreen.detect(labels) else { preconditionFailure("Invalid test grid") }

        func check(_ hits: [ScreenText]) throws {
            try CalculatorColumns.check(hits, grid: grid, screen: screen, aspect: 0.46)
        }
        try check(numbers + controls)
        try check(controls + [numbers[2], numbers[6]])
        for hits in [
            [numbers[0], numbers[0]], [numbers[9], numbers[9]],
            [ScreenText("6", x: numbers[2].x, y: numbers[2].y)],
            [ScreenText("4", x: numbers[3].x + 0.025, y: numbers[3].y)],
            [ScreenText("1", x: .nan, y: 0.773)],
            [ScreenText("AC", x: 0.383, y: 0.557)],
            [ScreenText("Notes", x: 0.383, y: 0.449)],
            controls + [ScreenText("C", x: 0.148, y: 0.449)],
            controls + [controls[1]]
        ] {
            precondition((try? check(hits)) == nil, "Column disagreement was not rejected")
        }

        // Round-trip local boxes using the same top-left crop / bottom-left
        // Vision convention. The 6 and 9 swap must not survive reprojection.
        let frame = CGRect(x: 0, y: 0, width: 1080, height: 2340)
        let rect = CGRect(x: 0.52 * frame.width, y: 0.42 * frame.height, width: 0.26 * frame.width,
                          height: 0.56 * frame.height).integral
        func box(_ key: ScreenText) -> CGRect {
            CGRect(x: (key.x * frame.width - rect.minX) / rect.width - 0.1,
                   y: 1 - (key.y * frame.height - rect.minY) / rect.height - 0.02, width: 0.2, height: 0.04)
        }
        let glyphs = [box(numbers[2]), box(numbers[5])]
        func line(_ boxes: [CGRect]) throws {
            var iterator = boxes.makeIterator()
            let projected = try CalculatorColumns.project("9 6", box: glyphs[0].union(glyphs[1]),
                                                          crop: rect, frame: frame) { _ in iterator.next() }
            precondition(projected.count == 2)
            try check(projected)
        }
        try line(glyphs)
        precondition((try? line([glyphs[0]])) == nil)
        precondition((try? line([glyphs[1], glyphs[0]])) == nil)

        let bytes = CalculatorFixture(display: "0").png()
        let source = CGImageSourceCreateWithData(bytes as CFData, nil)!
        let image = CGImageSourceCreateImageAtIndex(source, 0, nil)!
        try CalculatorColumns.validate(image, grid: grid, screen: screen)
        print("PASS: same-frame column agreement, measured glyph boxes, controls, conflicts and omissions")
    }
}
