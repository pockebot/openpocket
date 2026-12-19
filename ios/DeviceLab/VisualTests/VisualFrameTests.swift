import Foundation
import CoreGraphics
import CoreText
import ImageIO
import UniformTypeIdentifiers

enum VisualFrameTests {
    static func png(_ display: String) -> Data { sample(display) }

    // Synthetic only. An intentionally bright header makes a reversed mask
    // evident when the encoded result is decoded independently.
    private static func sample(_ display: String, missingKey: String? = nil,
                               noOrange: Bool = false, cover: Bool = false) -> Data {
        let w = 1080, h = 2340
        let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: w, height: h))
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 2050, width: 1080, height: 290))
        func text(_ label: String, _ center: CGPoint, _ size: CGFloat) {
            let attrs: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("HelveticaNeue" as CFString, size, nil),
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1)
            ]
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: label, attributes: attrs))
            let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            context.textPosition = CGPoint(x: center.x - bounds.midX, y: center.y - bounds.midY)
            CTLineDraw(line, context)
        }
        if !display.isEmpty { text(display, CGPoint(x: 832, y: 1590), 130) }
        let keys = [["⌫", "AC", "%", "÷"], ["7", "8", "9", "×"], ["4", "5", "6", "−"],
                    ["1", "2", "3", "+"], ["±", "0", ".", "="]]
        for (i, row) in keys.enumerated() {
            for (j, key) in row.enumerated() where key != missingKey {
                let x = (0.148 + 0.235 * Double(j)) * Double(w)
                let y = (1 - 0.449 - 0.108 * Double(i)) * Double(h)
                if j == 3 && !noOrange {
                    context.setFillColor(red: 1, green: 0.58, blue: 0, alpha: 1)
                } else {
                    context.setFillColor(CGColor(gray: i == 0 ? 0.52 : 0.22, alpha: 1))
                }
                context.fillEllipse(in: CGRect(x: x - 110, y: y - 110, width: 220, height: 220))
                text(key, CGPoint(x: x, y: y), 98)
            }
        }
        if cover {
            context.setFillColor(red: 0.1, green: 0.4, blue: 0.9, alpha: 1)
            context.fill(CGRect(x: 50, y: 1410, width: 960, height: 120))
        }
        let bytes = NSMutableData()
        let encoder = CGImageDestinationCreateWithData(bytes, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(encoder, context.makeImage()!, nil)
        precondition(CGImageDestinationFinalize(encoder))
        return bytes as Data
    }

    static func run() throws {
        let bytes = png("0")
        let frame = try VisualFrame(png: bytes, width: 1080, height: 2340)
        for (index, line) in ["___/", "789*", "456-", "123+", "_0_="].enumerated() {
            for (column, symbol) in line.enumerated() where symbol != "_" {
                let x = 0.148 + 0.235 * Double(column), y = 0.449 + 0.108 * Double(index)
                precondition(frame.permits(key: String(symbol), x: x, y: y))
                precondition(!frame.permits(key: String(symbol), x: x + 0.06, y: y))
                precondition(!frame.permits(key: String(symbol), x: x, y: y - 0.03))
            }
        }
        for invalid in ["", "AC", "7 ", "７", "4", "−", "÷", "00"] {
            precondition(!frame.permits(key: invalid, x: 0.148, y: 0.557))
        }
        for n in [Double.nan, .infinity, -.infinity, -0.1, 1, 1.5] {
            precondition(!frame.permits(key: "7", x: n, y: 0.557))
            precondition(!frame.permits(key: "7", x: 0.148, y: n))
        }
        let source = CGImageSourceCreateWithData(frame.jpeg as CFData, nil)!
        precondition(CGImageSourceGetType(source) as String? == UTType.jpeg.identifier)
        let image = CGImageSourceCreateImageAtIndex(source, 0, nil)!
        precondition(image.height == 1280 && image.width == 591)
        let bitmap = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                               bytesPerRow: image.width, space: CGColorSpaceCreateDeviceGray(),
                               bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        bitmap.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let pixels = bitmap.data!.assumingMemoryBound(to: UInt8.self)
        precondition(pixels[100 * image.width + 80] < 5)
        precondition(pixels[1130 * image.width + 480] > 50)
        var corrupt = bytes
        corrupt[corrupt.count - 14] ^= 1 // last IDAT checksum
        for invalid in [Data(), Data(bytes.dropLast()), bytes + Data([0]), frame.jpeg, corrupt,
                        sample("0", missingKey: "5"), sample("0", noOrange: true),
                        sample("0", cover: true), sample("")] {
            precondition((try? VisualFrame(png: invalid, width: 1080, height: 2340)) == nil)
        }
        for size in [(0,0), (1081,2340), (2340,1080), (Int.max,Int.max)] {
            precondition((try? VisualFrame(png: bytes, width: size.0, height: size.1)) == nil)
        }
        print("PASS: synthetic calculator structure, key vetoes, opaque header mask and bounded JPEG")
    }
}
