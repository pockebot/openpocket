import CoreGraphics
import Foundation
import ImageIO

enum CalculatorHeaderTests {
    /// Independent top-left pixel check: masking must erase the toolbar, but
    /// must not translate, resize or erase any of the readout and keypad.
    static func run() throws {
        let w = CalculatorFixture.width, h = CalculatorFixture.height
        let bounds = CGRect(x: 0, y: 0, width: w, height: h)
        func image(_ extra: String? = nil) -> CGImage {
            let bytes = CalculatorFixture(display: "0", extraLabel: extra).png()
            let source = CGImageSourceCreateWithData(bytes as CFData, nil)!
            return CGImageSourceCreateImageAtIndex(source, 0, nil)!
        }
        let plain = image()
        func toolbar(_ base: CGImage, both: Bool = true, status: Bool = true,
                     overlay: CGRect? = nil) -> CGImage {
            let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                    bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(base, in: bounds)
            context.translateBy(x: 0, y: CGFloat(h))
            context.scaleBy(x: 1, y: -1)
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.setStrokeColor(CGColor(gray: 1, alpha: 1))
            context.setLineWidth(5)
            for x in both ? [102, 978] : [102] {
                context.strokeEllipse(in: CGRect(x: x - 20, y: 205, width: 40, height: 40))
            }
            if status {
                context.fill(CGRect(x: 84, y: 72, width: 105, height: 25))
                context.fill(CGRect(x: 915, y: 72, width: 86, height: 25))
            }
            if let overlay { context.fill(overlay) }
            return context.makeImage()!
        }
        func pixels(_ image: CGImage) -> Data {
            precondition(image.width == w && image.height == h)
            let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                    bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                                    bitmapInfo: CGImageAlphaInfo.none.rawValue)!
            context.draw(image, in: bounds)
            return Data(bytes: context.data!, count: w * h)
        }
        let expected = pixels(plain)
        for source in [plain, toolbar(plain), toolbar(plain, status: false)] {
            let masked = try CalculatorLabels.localOCRImage(source)
            precondition(pixels(masked) == expected)
        }
        for invalid in [
            toolbar(plain, both: false),
            toolbar(image("Notes")),
            toolbar(plain, overlay: CGRect(x: 510, y: 70, width: 60, height: 25)),
            toolbar(plain, overlay: CGRect(x: 170, y: 160, width: 740, height: 112)),
            toolbar(plain, overlay: CGRect(x: 525, y: 390, width: 10, height: 10))
        ] {
            do {
                _ = try CalculatorLabels.localOCRImage(invalid)
                preconditionFailure("Unexpected content hidden by the toolbar mask")
            } catch CalculatorAgent.Rejection.header {}
        }
        print("PASS: validated toolbar mask, intact readout and keypad, rejected overlays and missing icon")
    }
}
