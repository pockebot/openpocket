import CoreGraphics
import CoreText
import Foundation

/// A restricted second opinion for isolated calculator numerals, not an
/// app identifier or permission to tap. The caller must reject other labels,
/// conflicting OCR, missing keys and inconsistent geometry independently.
struct DigitGlyphs {
    struct Reading: Equatable {
        let text: String
        /// Measured ink bounds in normalized, top-left image coordinates.
        let bounds: CGRect
        var x: Double { bounds.midX }
        var y: Double { bounds.midY }
    }

    private let width: Int
    private let height: Int
    private let gray: [UInt8]

    /// Build the local font bank before taking a time-limited observation.
    static func prepare() { _ = templates }

    init?(_ image: CGImage) {
        let w = image.width, h = image.height
        guard !Task.isCancelled, (24...2048).contains(w), (24...4096).contains(h) else { return nil }
        var pixels = [UInt8](repeating: 0, count: w * h)
        let ok = pixels.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: w, height: h,
                                          bitsPerComponent: 8, bytesPerRow: w,
                                          space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.interpolationQuality = .none
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return nil }
        width = w
        height = h
        gray = pixels
    }

    /// A search region only. No expected digit, nominal center or preselected
    /// number of digits is supplied. All foreground ink must be accounted for.
    func read(in region: CGRect) -> Reading? {
        guard !Task.isCancelled, region.size.width > 0, region.size.height > 0,
              region.minX.isFinite, region.minY.isFinite, region.maxX.isFinite, region.maxY.isFinite,
              CGRect(x: 0, y: 0, width: 1, height: 1).contains(region) else { return nil }
        let crop = region.applying(CGAffineTransform(scaleX: CGFloat(width), y: CGFloat(height))).integral
        let w = Int(crop.width), h = Int(crop.height)
        guard w >= 16, h >= 28, w * h <= 2_000_000,
              crop.minX >= 0, crop.maxX <= CGFloat(width),
              crop.minY >= 0, crop.maxY <= CGFloat(height) else { return nil }
        var pixels = [UInt8]()
        pixels.reserveCapacity(w * h)
        for y in Int(crop.minY)..<Int(crop.maxY) {
            let start = y * width + Int(crop.minX)
            pixels.append(contentsOf: gray[start..<(start + w)])
        }
        guard let dark = pixels.min(), let light = pixels.max(),
              Int(light) - Int(dark) >= 112 else { return nil }
        let mid = (Int(light) + Int(dark)) / 2
        let onDark = Int(pixels[0]) < mid
        let ink = pixels.map { (Int($0) > mid) == onDark }
        guard let boxes = Self.boxes(ink, width: w, height: h) else { return nil }
        var text = ""
        var bounds = CGRect.null
        for box in boxes {
            guard !Task.isCancelled, let digit = Self.match(Mask(ink, width: w, box: box)),
                  Self.topology(ink, width: w, box: box, digit: digit) else { return nil }
            text += digit
            bounds = bounds.union(box)
        }
        let absolute = bounds.offsetBy(dx: crop.minX, dy: crop.minY)
        return Reading(text: text, bounds: absolute.applying(CGAffineTransform(
            scaleX: 1 / CGFloat(width), y: 1 / CGFloat(height))))
    }

    /// Separate by empty columns. A fraction, crop edge, decimal, extra mark
    /// or more than two isolated islands must not turn into a shorter number.
    private static func boxes(_ ink: [Bool], width w: Int, height h: Int) -> [CGRect]? {
        var result = [CGRect]()
        var x0 = 0, top = h, bottom = -1
        for x in 0..<w {
            var low = h, high = -1
            for y in 0..<h where ink[y * w + x] {
                low = min(low, y)
                high = y
            }
            if high != -1 {
                guard x >= 2, x < w - 2, low >= 2, high < h - 2 else { return nil }
                if bottom == -1 { x0 = x }
                top = min(low, top)
                bottom = max(high, bottom)
            } else if bottom != -1 {
                let box = CGRect(x: x0, y: top, width: x - x0, height: bottom + 1 - top)
                guard result.count < 2, box.height >= 24, box.width >= 8,
                      (0.21...0.91).contains(box.width / box.height) else { return nil }
                if let first = result.first {
                    let gap = box.minX - first.maxX
                    guard gap >= 2, gap <= first.height * 0.38,
                          abs(box.minY - first.minY) <= first.height * 0.08,
                          abs(box.maxY - first.maxY) <= first.height * 0.08 else { return nil }
                }
                result.append(box)
                top = h
                bottom = -1
            }
        }
        return result.isEmpty ? nil : result
    }

    /// Label connected components in the original pixels, before resampling.
    /// A detached speck in the same column as a digit must not be ignored.
    /// Check the loop and its orientation separately for 6 and 9.
    private static func topology(_ ink: [Bool], width: Int, box: CGRect, digit: String) -> Bool {
        let w = Int(box.width), h = Int(box.height)
        guard w * h <= 256_000 else { return false }
        let stride = w + 2
        var cells = [UInt8](repeating: 0, count: stride * (h + 2))
        for y in 0..<h {
            let base = (Int(box.minY) + y) * width + Int(box.minX)
            for x in 0..<w where ink[base + x] {
                cells[(y + 1) * stride + x + 1] = 1
            }
        }
        // Foreground is four-connected. Its complement must be eight-connected:
        // diagonal corners in a curved stroke (e.g. the 5 key) are not holes.
        let edges = [-1, 1, -stride, stride]
        let background = edges + [-stride - 1, -stride + 1, stride - 1, stride + 1]
        var count = 0, holes = [Double]()
        for seed in cells.indices where cells[seed] != 2 {
            let kind = cells[seed]
            cells[seed] = 2
            var stack = [seed], area = 0, sumY = 0
            while let index = stack.popLast() {
                area += 1
                sumY += index / stride
                for offset in kind == 1 ? edges : background {
                    let next = index + offset
                    guard cells.indices.contains(next), cells[next] == kind else { continue }
                    cells[next] = 2
                    stack.append(next)
                }
            }
            if kind == 1 {
                guard count == 0, area >= 64 else { return false }
                count += 1
            } else if seed != 0 { // exterior background always starts at 0
                guard holes.count < 2, area >= 4 else { return false }
                holes.append((Double(sumY) / Double(area) - 0.5) / Double(h))
            }
        }
        guard count == 1 else { return false }
        switch digit {
        case "6": return holes.count == 1 && (0.58...0.80).contains(holes[0])
        case "9": return holes.count == 1 && (0.20...0.42).contains(holes[0])
        case "8": return holes.count == 2
        case "0": return !holes.isEmpty // Includes a diagonally slashed zero.
        case "4": return holes.count <= 1
        default: return holes.isEmpty
        }
    }

    private struct Mask {
        let aspect: Double
        let bits: [UInt64]

        init(_ ink: [Bool], width: Int, box: CGRect) {
            aspect = box.width / box.height
            var rows = [UInt64]()
            for y in 0..<48 {
                var row: UInt64 = 0
                let py = Int(box.minY + (Double(y) + 0.5) * box.height / 48)
                for x in 0..<32 {
                    let px = Int(box.minX + (Double(x) + 0.5) * box.width / 32)
                    if ink[py * width + px] { row |= 1 << x }
                }
                rows.append(row)
            }
            bits = rows
        }

        func similarity(to other: Mask) -> Double {
            let ratio = min(aspect, other.aspect) / max(aspect, other.aspect)
            guard ratio >= 0.85 else { return 0 }
            var common = 0, total = 0
            for index in bits.indices {
                common += (bits[index] & other.bits[index]).nonzeroBitCount
                total += (bits[index] | other.bits[index]).nonzeroBitCount
            }
            guard total > 0 else { return 0 }
            return Double(common) / Double(total) * ratio
        }
    }

    private static func match(_ shape: Mask) -> String? {
        var scores = [String: Double]()
        for (text, template) in templates {
            let score = shape.similarity(to: template)
            if score > scores[text, default: 0] { scores[text] = score }
        }
        guard let best = scores.max(by: { $0.value < $1.value }),
              best.key.first?.isNumber == true, best.value >= 0.84,
              !scores.contains(where: { $0.key != best.key && $0.value > best.value - 0.08 }) else {
            return nil
        }
        return best.key
    }

    /// Compare like-for-like upright masks. Never rotate or mirror a match.
    /// Confusable letters only veto readings, never stand in for a number.
    private static let templates: [(String, Mask)] = {
        var bank = [(String, Mask)]()
        for size: CGFloat in [48, 64, 96, 108, 111, 112, 128, 160, 196, 198] {
            var faces = ["HelveticaNeue", "Menlo-Regular", "Monaco", "Helvetica"].map {
                CTFontCreateWithName($0 as CFString, size, nil)
            }
            if let system = CTFontCreateUIFontForLanguage(.system, size, nil) { faces.append(system) }
            for face in faces {
                for symbol in "0123456789OoIlBSZbGgq" {
                    if let mask = render(String(symbol), font: face) {
                        bank.append((String(symbol), mask))
                    }
                }
            }
        }
        return bank
    }()

    private static func render(_ text: String, font: CTFont) -> Mask? {
        let attributed = NSAttributedString(string: text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1)
        ])
        let line = CTLineCreateWithAttributedString(attributed)
        let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        let width = Int(ceil(bounds.width)) + 8, height = Int(ceil(bounds.height)) + 8
        var pixels = [UInt8](repeating: 0, count: width * height)
        let ok = pixels.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width,
                                          space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.textPosition = CGPoint(x: 4 - bounds.minX, y: 4 - bounds.minY)
            CTLineDraw(line, context)
            return true
        }
        let ink = pixels.map { $0 > 127 }
        guard ok, let boxes = boxes(ink, width: width, height: height), boxes.count == 1 else { return nil }
        return Mask(ink, width: width, box: boxes[0])
    }
}
