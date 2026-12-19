import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import zlib

/// A narrow visual admission filter, not a foreground identity check. A
/// look-alike can pass. The caller still needs a trusted test environment,
/// informed permission for image transfer, and a current, unchanged frame.
struct VisualFrame: Sendable {
    enum Failure: Error { case input, layout, encode }

    let jpeg: Data
    // Coarse block luminance of the readout only. Key highlights, the
    // status bar and new frame timestamps are not evidence of progress.
    struct Readout: Sendable {
        private let blocks: [UInt8]

        init(_ bytes: UnsafePointer<UInt8>, _ w: Int, _ h: Int) {
            var values: [UInt8] = []
            for row in 0..<32 {
                for col in 0..<96 {
                    let left = w * col / 96, right = w * (col + 1) / 96
                    let top = h * (128 + 2 * row) / 512
                    let bottom = h * (130 + 2 * row) / 512
                    var sum = 0
                    for y in top..<bottom {
                        for x in left..<right { sum += Int(bytes[(y * w + x) * 4 + 1]) }
                    }
                    values.append(UInt8(sum / ((bottom - top) * (right - left))))
                }
            }
            blocks = values
        }

        func changed(from other: Readout) -> Bool {
            var changes = 0
            for (a,b) in zip(blocks, other.blocks) where abs(Int(a) - Int(b)) >= 45 {
                changes += 1
                if changes >= 4 { return true }
            }
            return false
        }
    }
    let readout: Readout
    private let rows: [Double]
    private static let keys = [
        ["", "", "", "/"], ["7", "8", "9", "*"], ["4", "5", "6", "-"],
        ["1", "2", "3", "+"], ["", "0", "", "="]
    ]
    private static let columns = [0.148, 0.383, 0.618, 0.853]

    init(png: Data, width: Int, height: Int) throws {
        try Task.checkCancellation()
        guard (320...2048).contains(width), (640...4096).contains(height),
              (0.435...0.49).contains(Double(width) / Double(height)),
              (57...16_777_216).contains(png.count),
              png.starts(with: [137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82]),
              png.suffix(12).elementsEqual([0, 0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130])
        else { throw Failure.input }
        // Reject an oversized or higher-depth header before image decoding.
        let header = [UInt8](png.prefix(29))
        func size(_ start: Int) -> Int {
            header[start..<(start + 4)].reduce(0) { $0 * 256 + Int($1) }
        }
        guard size(16) == width, size(20) == height, header[24] == 8,
              [2, 6].contains(header[25]), header[28] == 0, Self.validChunks(png),
              let source = CGImageSourceCreateWithData(png as CFData, nil),
              CGImageSourceGetType(source) as String? == UTType.png.identifier,
              CGImageSourceGetCount(source) == 1,
              CGImageSourceGetStatus(source) == .statusComplete,
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              (info[kCGImagePropertyOrientation] as? Int ?? 1) == 1,
              let image = CGImageSourceCreateImageAtIndex(source, 0,
                    [kCGImageSourceShouldCacheImmediately: true] as CFDictionary),
              CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete,
              image.width == width, image.height == height else { throw Failure.input }

        let h = min(1280, height), w = Int((Double(h * width) / Double(height)).rounded())
        guard let rgb = CGColorSpace(name: CGColorSpace.sRGB),
              let buffer = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                        bytesPerRow: w * 4, space: rgb,
                        bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue),
              let bytes = buffer.data?.assumingMemoryBound(to: UInt8.self)
        else { throw Failure.encode }
        buffer.interpolationQuality = .high
        buffer.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        // Mask after resampling. The buffer uses bottom-left drawing coordinates,
        // but the sampled memory and the model both use a top-left origin.
        buffer.setFillColor(CGColor(gray: 0, alpha: 1))
        let hidden = (h + 4) / 5
        buffer.fill(CGRect(x: 0, y: h - hidden, width: w, height: hidden))
        rows = try Self.inspect(bytes, width: w, height: h)
        readout = Readout(bytes, w, h)
        try Task.checkCancellation()

        // Only the newly drawn bitmap is encoded, never source PNG metadata.
        let output = NSMutableData()
        guard let clean = buffer.makeImage(),
              let encoder = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw Failure.encode }
        CGImageDestinationAddImage(encoder, clean, [kCGImageDestinationLossyCompressionQuality: 0.78] as CFDictionary)
        guard CGImageDestinationFinalize(encoder), (4...1_572_864).contains(output.length)
        else { throw Failure.encode }
        jpeg = output as Data
    }

    // ImageIO may still decode a truncated or corrupt trailing data chunk.
    // Stay within the bounded, static PNG stream emitted by the frame relay.
    private static func validChunks(_ png: Data) -> Bool {
        png.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            let bytes = raw.bindMemory(to: UInt8.self)
            guard let base = bytes.baseAddress else { return false }
            func integer(_ index: Int) -> Int {
                bytes[index..<(index + 4)].reduce(0) { $0 * 256 + Int($1) }
            }
            var index = 8, gotData = false, chunks = 0
            while bytes.count - index >= 12 {
                let size = integer(index)
                guard size <= bytes.count - index - 12, chunks < 4096,
                      crc32(0, base + index + 4, uInt(size + 4)) == integer(index + 8 + size)
                else { return false }
                let kind = integer(index + 4)
                switch kind {
                case 0x49484452: guard index == 8 else { return false } // IHDR
                case 0x49444154: gotData = true // IDAT
                case 0x49454e44: return gotData && size == 0 && index + 12 == bytes.count // IEND
                case 0x6163544c, 0x6663544c, 0x66644154: return false // APNG
                default: guard !gotData else { return false }
                }
                index += size + 12
                chunks += 1
            }
            return false
        }
    }

    /// Only a veto on caller-supplied coordinates. Do not move a proposed
    /// point, choose a key, or derive one from the requested task.
    func permits(key: String, x: Double, y: Double) -> Bool {
        guard !key.isEmpty, (0..<1).contains(x), (0..<1).contains(y) else { return false }
        for (i, row) in Self.keys.enumerated() where abs(y - rows[i]) < 0.024 {
            if let column = row.firstIndex(of: key) { return abs(x - Self.columns[column]) < 0.050 }
        }
        return false
    }

    private static func inspect(_ pixels: UnsafePointer<UInt8>, width w: Int, height h: Int) throws -> [Double] {
        enum Color { case black, dark, gray, white, orange, other }
        func color(_ x: Int, _ y: Int) -> Color {
            guard x >= 0, x < w, y >= 0, y < h else { return .other }
            let i = (y * w + x) * 4
            guard pixels[i + 3] == 255 else { return .other }
            let r = Int(pixels[i]), g = Int(pixels[i + 1]), b = Int(pixels[i + 2])
            if r >= 195, (85...195).contains(g), b <= 85, r - g >= 48, g - b > 40 { return .orange }
            let hi = max(r, g, b)
            guard hi - min(r, g, b) <= 19 else { return .other }
            if hi <= 21 { return .black }
            if hi <= 102 { return .dark }
            return hi >= 185 ? .white : .gray
        }
        // Sample both sides of the operator glyphs. Measure the five
        // separated orange keys; a stripe or a broken column is not enough.
        let left = Int(Double(w) * 0.79), right = Int(Double(w) * 0.916)
        var measured = [Double]()
        var top: Int?
        for y in (h * 39 / 100)..<h {
            if color(left, y) == .orange && color(right, y) == .orange {
                if top == nil { top = y }
            } else if let start = top {
                top = nil
                guard (0.09...0.21).contains(Double(y - start) / Double(w)) else { throw Failure.layout }
                let center = Double(start + y) / (2 * Double(h))
                guard abs(center - (0.449 + 0.108 * Double(measured.count))) <= 0.025 else { throw Failure.layout }
                if let previous = measured.last {
                    let spacing = (center - previous) * Double(h) / Double(w)
                    guard (0.205...0.26).contains(spacing) else { throw Failure.layout }
                }
                measured.append(center)
            }
        }
        guard top == nil, measured.count == 5 else { throw Failure.layout }

        // Every usable key needs both a white glyph and a matching surround.
        // Samples are deliberately outside the glyph but inside a round button.
        let unit = Double(w)
        for (r, y) in measured.enumerated() {
            let cy = Int(y * Double(h))
            for (c, x) in columns.enumerated() {
                let cx = Int(x * unit)
                var surround = 0
                for (dx, dy) in [(-0.064, -0.04), (-0.064, 0.04), (0.064, -0.04), (0.064, 0.04),
                                 (0.0, -0.074), (0.0, 0.074), (0.074, 0.0), (-0.074, 0.0)] {
                    let tone = color(cx + Int(dx * unit), cy + Int(dy * unit))
                    if c == 3 ? tone == .orange : (tone == .dark || (r == 0 && tone == .gray)) {
                        surround += 1
                    }
                }
                guard surround >= 6 else { throw Failure.layout }
                // Reject a solid block of tiles without dark separation.
                if c < 3, color(cx + Int(0.1175 * unit), cy) != .black { throw Failure.layout }
                guard !keys[r][c].isEmpty else { continue }
                let half = Int(unit * 0.048)
                var ink = 0
                for py in (cy - half)..<(cy + half) {
                    for px in (cx - half)..<(cx + half) where color(px, py) == .white { ink += 1 }
                }
                guard (0.012...0.48).contains(Double(ink) / Double(4 * half * half)) else { throw Failure.layout }
            }
        }
        let end = Int(measured[0] * Double(h) - 0.112 * unit)
        var dark = 0, bright = 0, total = 0
        for y in stride(from: (h + 4) / 5, to: end, by: 2) {
            for x in stride(from: 0, to: w, by: 2) {
                total += 1
                switch color(x, y) {
                case .black: dark += 1
                case .white where x > w * 2 / 3: bright += 1
                case .orange, .other: throw Failure.layout
                default: break
                }
            }
        }
        guard dark * 100 >= total * 82, bright >= total / 600 else { throw Failure.layout }
        return measured
    }
}
