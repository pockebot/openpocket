import CoreGraphics
import CoreText
import Foundation
import ImageIO

enum DigitGlyphsTests {
    private static let unit = CGRect(x: 0, y: 0, width: 1, height: 1)

    private static func sample(_ text: String, size: CGFloat = 96, face: String? = nil,
                               light: Bool = false, x: CGFloat = 180, y: CGFloat = 110,
                               contrast: CGFloat = 1, damage: ((CGContext) -> Void)? = nil) -> CGImage {
        let context = CGContext(data: nil, width: 360, height: 220, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(gray: light ? 1 : 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 360, height: 220))
        let font = face.map { CTFontCreateWithName($0 as CFString, size, nil) }
                   ?? CTFontCreateUIFontForLanguage(.system, size, nil)!
        let attributed = NSAttributedString(string: text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String):
                CGColor(gray: light ? 1 - contrast : contrast, alpha: 1)
        ])
        let line = CTLineCreateWithAttributedString(attributed)
        let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        context.textPosition = CGPoint(x: x - bounds.midX, y: 220 - y - bounds.midY)
        CTLineDraw(line, context)
        damage?(context)
        return context.makeImage()!
    }

    static func run() {
        let display = CGRect(x: 0.35, y: 0.10, width: 0.65, height: 0.32)
        func fixture(_ input: CalculatorFixture) -> DigitGlyphs {
            let source = CGImageSourceCreateWithData(input.png() as CFData, nil)!
            return DigitGlyphs(CGImageSourceCreateImageAtIndex(source, 0, nil)!)!
        }
        // Actual synthetic pixels, not OCR tokens or target-dependent reads.
        let grid = fixture(CalculatorFixture(display: "0"))
        for (index, symbol) in "7894561230".enumerated() {
            let x = symbol == "0" ? 0.383 : 0.148 + Double(index % 3) * 0.235
            let y = 0.557 + Double(index / 3) * 0.108
            let region = CGRect(x: x - 0.09, y: y - 0.04, width: 0.18, height: 0.08)
            guard let hit = grid.read(in: region) else { preconditionFailure("Missing synthetic key") }
            precondition(hit.text == String(symbol) && region.contains(hit.bounds))
            precondition(abs(hit.x - x) < 0.004 && abs(hit.y - y) < 0.004)
        }
        let removed = fixture(CalculatorFixture(display: "0", missingKey: "7"))
        precondition(removed.read(in: CGRect(x: 0.058, y: 0.517, width: 0.18, height: 0.08)) == nil)
        precondition(grid.read(in: display)?.text == "0")
        for value in ["1", "3", "6", "7", "9", "30", "42", "69", "77", "96"] {
            let raster = fixture(CalculatorFixture(display: value))
            precondition(raster.read(in: display)?.text == value)
        }

        // The same unchanging search region must return the actual measured
        // position, even if moved well away from any nominal key center.
        for size: CGFloat in [48, 64, 96, 128] {
            for light in [true, false] {
                for value in ["6", "9", "69", "96"] {
                    let x: CGFloat = light ? 122 : 238, y: CGFloat = size < 90 ? 61 : 147
                    let image = sample(value, size: size, face: "Menlo-Regular", light: light, x: x, y: y)
                    guard let hit = DigitGlyphs(image)?.read(in: unit) else {
                        preconditionFailure("Missing translated readout \(value), \(size)")
                    }
                    precondition(hit.text == value && abs(hit.x * 360 - x) < 2 && abs(hit.y * 220 - y) < 2)
                }
            }
        }

        for value in [" ", "AC", "O", "o", "I", "S", "B", "Z", "+", "/", "=", "%", "123",
                      "0.7", "9 6", "O9", "7!", "-7", "6."] {
            for face in ["HelveticaNeue", "Monaco", "Menlo-Regular"] {
                let image = sample(value, face: face)
                precondition(DigitGlyphs(image)?.read(in: unit) == nil, "Accepted \(value) as a number")
            }
        }
        let broken = sample("9") { context in
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            context.fill(CGRect(x: 0, y: 119, width: 360, height: 2))
        }
        let speck = sample("0", face: "HelveticaNeue") { context in
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(CGRect(x: 179, y: 109, width: 3, height: 3))
        }
        for damaged in [broken, speck, sample("7", x: 3), sample("6", size: 20),
                        sample("9", contrast: 0.1)] {
            precondition(DigitGlyphs(damaged)?.read(in: unit) == nil)
        }
        for invalid in [CGRect.zero, .null, .infinite, CGRect(x: 0.4, y: 0, width: -0.3, height: 1),
                        CGRect(x: -0.1, y: 0.2, width: 0.9, height: 0.5),
                        CGRect(x: 0.99, y: 0, width: 0.1, height: 1),
                        CGRect(x: CGFloat.nan, y: 0, width: 1, height: 1)] {
            precondition(grid.read(in: invalid) == nil)
        }
        print("PASS: synthetic digit pixels, measured geometry, 6/9 orientation and rejection of damaged labels")
    }
}
