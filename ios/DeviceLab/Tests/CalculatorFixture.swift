import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Synthetic glyphs only. No screen capture, user files, or persisted images.
struct CalculatorFixture {
    static let width = 1080
    static let height = 2340
    let display: String
    var extraLabel: String?
    var missingKey: String?
    var offset: Double = 0
    var operators = true
    var sevenSize: CGFloat = 94

    func png() -> Data {
        let width = Self.width, height = Self.height
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))

        func label(_ text: String, _ x: Double, _ y: Double, size: CGFloat = 94, face: String = "HelveticaNeue") {
            let font = CTFontCreateWithName(face as CFString, size, nil)
            let string = NSAttributedString(string: text, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1)
            ])
            let line = CTLineCreateWithAttributedString(string)
            let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            context.textPosition = CGPoint(x: (x + offset) * Double(width) - bounds.midX,
                                           y: (1 - y) * Double(height) - bounds.midY)
            CTLineDraw(line, context)
        }
        if display == "0" {
            label(display, 0.909, 0.345, size: 220, face: "Monaco")
        } else {
            label(display, 0.85, 0.335, size: display == "7" ? 126 : 98, face: "Menlo-Regular")
        }
        if let extraLabel { label(extraLabel, 0.41, 0.18, size: 66) }
        for (i, key) in ["7", "8", "9", "4", "5", "6", "1", "2", "3"].enumerated() where key != missingKey {
            label(key, 0.148 + Double(i % 3) * 0.235, 0.557 + Double(i / 3) * 0.108,
                  size: key == "7" ? sevenSize : 94)
        }
        if missingKey != "0" { label("0", 0.383, 0.881, size: 98, face: "Menlo-Regular") }
        if operators {
            label("AC", 0.383, 0.449, size: 86)
            label("%", 0.618, 0.449)
            for (index, symbol) in ["÷", "×", "−", "+", "="].enumerated() {
                label(symbol, 0.853, 0.449 + 0.108 * Double(index))
            }
        }
        let data = NSMutableData()
        let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, nil)
        precondition(CGImageDestinationFinalize(destination))
        return data as Data
    }
}
