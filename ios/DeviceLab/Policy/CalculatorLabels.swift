import CoreML
import Foundation
import PhoneProbeCore
import Vision

/// The upstream numeric-grid recognizer ignores words and unrelated labels.
/// A second, local pass must independently match the readout and controls.
enum CalculatorLabels {
    #if !OPENPOCKET_OFFLINE_PROBE
    // Basic Calculator uses white-on-orange operators which Vision often
    // omits. Require all five measured button surrounds and their white
    // glyphs via VisualFrame, and all ten independently recognized digits.
    static func inspectBasic(_ image: CGImage, layout: VisualFrame) throws
        -> (CalculatorScreen, [String: ScreenText]) {
        let aspect = Double(image.width) / Double(image.height)
        guard let glyphs = DigitGlyphs(image),
              let display = glyphs.read(in: CGRect(x: 0, y: 0.20, width: 1, height: 0.19)),
              (0.63...0.97).contains(display.x), (0.27...0.37).contains(display.y),
              (0.035...0.075).contains(display.bounds.height)
        else { throw CalculatorAgent.Rejection.readoutGlyph }
        var readings = [ScreenText(display.text, x: display.x, y: display.y)]
        for row in 0...3 {
            for column in 0...2 where row != 3 || column == 1 {
                try Task.checkCancellation()
                let x = 0.148 + Double(column) * 0.235
                let y = 0.557 + Double(row) * 0.235 * aspect
                let window = CGRect(x: x - 0.09, y: y - 0.04, width: 0.18, height: 0.08)
                guard let hit = glyphs.read(in: window), hit.text.count == 1,
                      (0.019...0.058).contains(hit.bounds.height),
                      layout.permits(key: hit.text, x: hit.x, y: hit.y)
                else { throw CalculatorAgent.Rejection.keyGlyph }
                readings.append(ScreenText(hit.text, x: hit.x, y: hit.y))
            }
        }
        let local = try localOCRImage(image)
        let labels = try fullLabels(local)
        return try reconcile(labels, with: readings, aspect: aspect,
                             measuredOperators: true, supplementary: { try scaledLabels(local) })
    }

    // Only used after the dark calculator, all digits and operator surrounds
    // have been measured. Inspect the header before excluding the two
    // toolbar icons that Vision can misinterpret as low-confidence text.
    static func localOCRImage(_ image: CGImage) throws -> CGImage {
        let w = image.width, h = image.height
        guard (320...2048).contains(w), (640...4096).contains(h),
              let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                  bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue),
              let rgb = context.data?.assumingMemoryBound(to: UInt8.self)
        else { throw CalculatorAgent.Rejection.image }
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: w, height: h))
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        // Clock, indicators and the two ends of the compact island. No
        // exemption for an expanded banner, title or alert in the center.
        let bar = h * 63 / 1000
        var left = [Int](repeating: 0, count: 4), right = left
        var hasChrome = false
        for y in 0..<(h / 5) {
            let fy = Double(y) / Double(h)
            for x in 0..<w {
                let p = (y * w + x) * 4
                guard rgb[p + 3] == 255 else { throw CalculatorAgent.Rejection.image }
                let peak = max(rgb[p], rgb[p + 1], rgb[p + 2])
                if peak <= 24 { continue }
                hasChrome = true
                let fx = Double(x) / Double(w)
                if y < bar {
                    let indicator = (0.018...0.055).contains(fy) && (fx < 0.23 || fx > 0.745)
                    let island = (0.012...0.062).contains(fy) && (0.25...0.75).contains(fx)
                    let end = fx < 0.36 || fx > 0.64
                    if indicator || (island && (end || peak < 64)) { continue }
                } else {
                    // Only the two round toolbar footprints may interrupt the
                    // black band above the readout. Require compact white
                    // ink in each quadrant, not a bar or a filled circle.
                    let dx = min(fx, 1 - fx) - 0.094
                    let dy = (fy - 0.096) * Double(h) / Double(w)
                    if dx * dx + dy * dy < 0.062 * 0.062 {
                        if peak < 130 { continue }
                        guard abs(dx) < 0.030, abs(dy) < 0.032,
                              peak - min(rgb[p], rgb[p + 1], rgb[p + 2]) < 45
                        else { throw CalculatorAgent.Rejection.header }
                        let index = (dx < 0 ? 0 : 1) + (dy < 0 ? 0 : 2)
                        if fx < 0.5 { left[index] += 1 } else { right[index] += 1 }
                        continue
                    }
                }
                throw CalculatorAgent.Rejection.header
            }
        }
        if hasChrome {
            guard (left + right).allSatisfy({ (0.000045...0.00052).contains(Double($0) / Double(w * w)) })
            else { throw CalculatorAgent.Rejection.header }
        }
        let hidden = h * 13 / 100
        context.fill(CGRect(x: 0, y: h - hidden, width: w, height: hidden))
        guard let local = context.makeImage() else { throw CalculatorAgent.Rejection.image }
        return local
    }
    #endif

    static func recognize(_ image: CGImage) throws -> [VNRecognizedTextObservation] {
        try Task.checkCancellation()
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]
        request.automaticallyDetectsLanguage = false
        request.usesLanguageCorrection = false
        request.minimumTextHeight = 0.01
        let stages: [VNComputeStage: [MLComputeDevice]]
        do { stages = try request.supportedComputeStageDevices }
        catch { throw CalculatorAgent.Rejection.vision }
        guard !stages.isEmpty else { throw CalculatorAgent.Rejection.vision }
        for (stage, devices) in stages {
            guard let cpu = devices.first(where: { if case .cpu = $0 { true } else { false } }) else {
                throw CalculatorAgent.Rejection.vision
            }
            request.setComputeDevice(cpu, for: stage)
        }
        do { try VNImageRequestHandler(cgImage: image).perform([request]) }
        catch { throw CalculatorAgent.Rejection.vision }
        try Task.checkCancellation()
        return request.results ?? []
    }

    static func fullLabels(_ image: CGImage) throws -> [ScreenText] {
        var labels: [ScreenText] = []
        for observation in try recognize(image) {
            let box = observation.boundingBox
            guard let token = observation.topCandidates(1).first, token.confidence >= 0.7 else {
                throw box.midY > 0.8 ? CalculatorAgent.Rejection.header : CalculatorAgent.Rejection.confidence
            }
            labels += try expand(token.string, in: box) { range in
                try? token.boundingBox(for: range)?.boundingBox
            }
        }
        return labels
    }

    // A column crop occasionally loses a whole row on iPhone. Use a
    // different segmentation of this very frame, never a second input or
    // fused observations from different times. Require all ten actual keys.
    static func inspectRows(_ image: CGImage) throws -> CalculatorScreen {
        try inspectRows(image, recover: false).0
    }

    static func inspectRows(_ image: CGImage, recover: Bool) throws -> (CalculatorScreen, [String: ScreenText]?) {
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let full = try fullLabels(image)
        // Replace just the three rows of 1–9. AC and % are above them;
        // a crop containing only the bottom 0 can lose its single glyph.
        // Require that 0 to be present in the full pass, never infer it.
        var labels = full.filter { $0.y < 0.49 || $0.y >= 0.825 || $0.x >= 0.78 }
        for (top, bottom) in [(0.49, 0.61), (0.61, 0.72), (0.72, 0.825)] {
            let band = CGRect(x: 0, y: top * bounds.height, width: 0.78 * bounds.width,
                              height: (bottom - top) * bounds.height).integral
            guard let crop = image.cropping(to: band) else { throw CalculatorAgent.Rejection.image }
            func convert(_ box: CGRect) -> CGRect {
                CGRect(x: box.minX * band.width / bounds.width,
                       y: 1 - (band.maxY - box.minY * band.height) / bounds.height,
                       width: box.width * band.width / bounds.width,
                       height: box.height * band.height / bounds.height)
            }
            for observation in try recognize(crop) {
                guard let token = observation.topCandidates(1).first, token.confidence >= 0.7 else {
                    throw CalculatorAgent.Rejection.labels
                }
                let parts = try expand(token.string, in: convert(observation.boundingBox)) { range in
                    guard let box = try? token.boundingBox(for: range)?.boundingBox else { return nil }
                    return convert(box)
                }
                labels += parts
            }
        }
        let aspect = bounds.width / bounds.height
        let inspection = CalculatorScreen.inspect(labels)
        if recover, inspection.reason == "incompleteOrAmbiguousGrid",
           !inspection.missingDigits.isEmpty, inspection.ambiguousDigits.isEmpty {
            let (detected, grid) = try inspectGlyphs(image, full: full, allowSupplement: true)
            // Row detections must agree independently, including every
            // partial row. A crop cannot hide or replace a conflicting key.
            let rowHits = labels.filter { $0.y >= 0.49 && $0.y < 0.825 && $0.x < 0.78 }
            var seen = Set<String>()
            for hit in rowHits {
                guard let key = grid[hit.text], seen.insert(hit.text).inserted,
                      abs(key.x - hit.x) < 0.02, abs(key.y - hit.y) < 0.015
                else { throw CalculatorAgent.Rejection.labels }
            }
            try CalculatorColumns.validate(image, grid: grid, screen: detected)
            return (detected, grid)
        }
        let screen = try completeRows(labels, aspect: aspect)
        // A different segmentation must not hide a foreign label or a
        // contradictory key from the whole-screen inspection.
        try check(full, screen: screen, aspect: aspect)
        if recover {
            let grid = try check(labels, screen: screen, aspect: aspect)
            try CalculatorColumns.validate(image, grid: grid, screen: screen)
        }
        return (screen, nil)
    }

    // Third segmentation of the same frame, only after *omissions* in both
    // the upstream grid and the row scan. This never recovers an explicit
    // conflict, an ambiguous digit or a failed label/geometry check.
    static func inspectGlyphs(_ image: CGImage, full: [ScreenText]? = nil,
                              allowSupplement: Bool = false) throws -> (CalculatorScreen, [String: ScreenText]) {
        let vision = try full ?? fullLabels(image)
        try Task.checkCancellation()
        guard let raster = DigitGlyphs(image) else { throw CalculatorAgent.Rejection.image }
        let aspect = Double(image.width) / Double(image.height)
        guard let display = raster.read(in: CGRect(x: 0.35, y: 0.1, width: 0.65, height: 0.32)) else {
            throw CalculatorAgent.Rejection.display
        }
        var readings = [ScreenText(display.text, x: display.x, y: display.y)]
        // These are search windows. No expected key, number, or tap position
        // is passed to the glyph reader. Missing ink is always a rejection.
        for row in 0...3 {
            for col in 0...2 where row != 3 || col == 1 {
                try Task.checkCancellation()
                let x = 0.15 + Double(col) * 0.235
                let y = 0.557 + Double(row) * 0.235 * aspect
                let area = CGRect(x: x - 0.09, y: y - 0.04, width: 0.18, height: 0.08)
                guard let hit = raster.read(in: area), hit.text.count == 1,
                      (0.019...0.058).contains(hit.bounds.height) else { throw CalculatorAgent.Rejection.layout }
                readings.append(ScreenText(hit.text, x: hit.x, y: hit.y))
            }
        }
        return try reconcile(vision, with: readings, aspect: aspect, supplementary: allowSupplement ? {
            try scaledLabels(image)
        } : nil)
    }

    private static func scaledLabels(_ image: CGImage) throws -> [ScreenText] {
        try Task.checkCancellation()
        let width = image.width * 3 / 4, height = image.height * 3 / 4
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw CalculatorAgent.Rejection.image }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let scaled = context.makeImage() else { throw CalculatorAgent.Rejection.image }
        return try fullLabels(scaled)
    }

    static func reconcile(_ vision: [ScreenText], with readings: [ScreenText], aspect: Double,
                          measuredOperators: Bool = false,
                          supplementary: (() throws -> [ScreenText])? = nil)
        throws -> (CalculatorScreen, [String: ScreenText]) {
        guard readings.count == 11, let readout = readings.first, let screen = CalculatorScreen.detect(readings)
        else { throw CalculatorAgent.Rejection.layout }
        var observed = Set<String>(), anchors = [ScreenText]()
        var seenDisplay = false
        for label in vision {
            let text = label.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if (0.08..<0.42).contains(label.y) {
                guard !seenDisplay else { throw CalculatorAgent.Rejection.readoutCount }
                guard abs(label.x - readout.x) < 0.025, abs(label.y - readout.y) < 0.02 else {
                    throw CalculatorAgent.Rejection.readoutPosition
                }
                guard text == readout.text else { throw CalculatorAgent.Rejection.readoutConflict }
                seenDisplay = true
            } else if label.y >= 0.42, text.count == 1, text.first?.isNumber == true {
                guard observed.insert(text).inserted, let other = readings.dropFirst().first(where: { $0.text == text }),
                      abs(label.x - other.x) < 0.02, abs(label.y - other.y) < 0.015
                else { throw CalculatorAgent.Rejection.conflict }
            } else {
                anchors.append(label)
            }
        }
        // Even if the readout was missed, independent whole-frame OCR must
        // corroborate the grid, a clear button and at least one operation.
        let keys = try check(anchors + readings, screen: screen, aspect: aspect, measuredOperators: measuredOperators)
        guard keys.count == 10 else { throw CalculatorAgent.Rejection.labels }
        // One independent pass on the very same frame. The original already
        // had to pass every other check; never pool counts or change tap centers.
        if observed.count < 4 {
            guard let supplementary, !observed.isEmpty else { throw CalculatorAgent.Rejection.insufficient }
            _ = try reconcile(supplementary(), with: readings, aspect: aspect, measuredOperators: measuredOperators)
        }
        return (screen, keys)
    }

    static func completeRows(_ labels: [ScreenText], aspect: Double) throws -> CalculatorScreen {
        guard let screen = CalculatorScreen.detect(labels) else { throw CalculatorAgent.Rejection.layout }
        let grid = try check(labels, screen: screen, aspect: aspect)
        guard grid.count == 10 else { throw CalculatorAgent.Rejection.labels }
        return screen
    }

    static func validate(_ image: CGImage, screen: CalculatorScreen,
                         plan: CalculatorPlan = .demo) throws -> [String: ScreenText] {
        var labels = try fullLabels(image)
        let aspect = Double(image.width) / Double(image.height)
        let grid = try check(labels, screen: screen, aspect: aspect)
        let missing = Set([plan.first, plan.second]).subtracting(grid.keys)
        guard !missing.isEmpty else { return grid }
        // A whole-screen pass can miss a key. Never repair a rejected screen,
        // or infer a center from spacing. Only use an observed single glyph,
        // and repeat the full collision and geometry checks after merging.
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        for (index, digits) in ["741", "8520", "963"].enumerated() {
            guard missing.contains(where: { digits.contains($0) }) else { continue }
            let region = CGRect(x: CGFloat(index) * 0.26 * bounds.width, y: 0.42 * bounds.height,
                                width: 0.26 * bounds.width, height: 0.56 * bounds.height)
                .integral.intersection(bounds)
            guard let crop = image.cropping(to: region) else { throw CalculatorAgent.Rejection.image }
            for observation in try recognize(crop) {
                guard let token = observation.topCandidates(1).first else { continue }
                let digit = token.string.trimmingCharacters(in: .whitespacesAndNewlines)
                guard missing.contains(digit) else { continue }
                let box = observation.boundingBox
                guard token.confidence >= 0.7, digits.contains(digit),
                      box.width > 0, box.height > 0,
                      box.width * region.width <= 0.145 * bounds.width,
                      box.height * region.height <= 0.065 * bounds.height else {
                    throw CalculatorAgent.Rejection.labels
                }
                labels.append(ScreenText(digit, x: (region.minX + box.midX * region.width) / bounds.width,
                                         y: (region.minY + (1 - box.midY) * region.height) / bounds.height))
            }
        }
        return try check(labels, screen: screen, aspect: aspect)
    }

    /// Vision can group neighboring keys in a single line. Never infer their
    /// centers from the line width; each key must have its own measured box.
    /// Boxes arrive in Vision's bottom-left coordinates. The display (including
    /// "77") and status bar stay intact for the independent checks below.
    static func expand(_ text: String, in line: CGRect,
                       characterBox: (Range<String.Index>) -> CGRect?) throws -> [ScreenText] {
        let y = 1 - line.midY
        let digits = text.filter { $0 != " " }
        guard y > 0.42, digits.count > 1, digits.allSatisfy({ $0.isASCII && $0.isNumber }) else {
            return [ScreenText(text, x: line.midX, y: y)]
        }
        guard ["789", "456", "123"].contains(where: { $0.contains(digits) }),
              line.width > 0, line.height > 0, line.minX >= 0, line.maxX <= 0.78,
              line.minY >= 0.06, line.maxY <= 0.58 else { throw CalculatorAgent.Rejection.labels }
        var result: [ScreenText] = []
        var previousRight: CGFloat = -1
        for index in text.indices where text[index] != " " {
            guard let box = characterBox(index..<text.index(after: index)),
                  box.width > 0, box.width <= 0.145, box.height > 0, box.height <= 0.065,
                  box.minX > previousRight, abs(box.midY - line.midY) <= 0.02,
                  line.insetBy(dx: -0.005, dy: -0.005).contains(box) else {
                throw CalculatorAgent.Rejection.geometry
            }
            result.append(ScreenText(String(text[index]), x: box.midX, y: 1 - box.midY))
            previousRight = box.maxX
        }
        // check(_:screen:aspect:) still validates each digit's expected cell
        // and rejects repeats across all observations, grouped or otherwise.
        return result
    }

    @discardableResult
    static func check(_ labels: [ScreenText], screen: CalculatorScreen, aspect: Double,
                      measuredOperators: Bool = false) throws -> [String: ScreenText] {
        guard (0.41...0.59).contains(aspect), (0.105...0.195).contains(screen.sevenX),
              (0.50...0.62).contains(screen.sevenY) else {
            throw CalculatorAgent.Rejection.geometry
        }
        let dx = 0.235, dy = dx * aspect
        var display = false, clear = false, operation = false
        var occupied = Set<Int>()
        var digits: [String: ScreenText] = [:]
        for label in labels {
            let text = label.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard (0...1).contains(label.x), (0...1).contains(label.y), !text.isEmpty else {
                throw CalculatorAgent.Rejection.labels
            }
            if label.y < 0.08 {
                // Don't exempt arbitrary text at the top of another app.
                let clock = label.x < 0.35 && text.wholeMatch(of: #/[0-9]{1,2}:[0-5][0-9]/#) != nil
                let indicator = label.x > 0.65 && text.wholeMatch(of: #/(100|[0-9]{1,2})%?|5G|4G|LTE/#) != nil
                guard clock || indicator else { throw CalculatorAgent.Rejection.header }
                continue
            }
            if label.y < 0.42 {
                guard !display, text == screen.display,
                      (0.63...0.97).contains(label.x), label.y >= 0.20 else {
                    throw CalculatorAgent.Rejection.display
                }
                display = true
                continue
            }
            let column = (label.x - screen.sevenX) / dx
            let row = (label.y - screen.sevenY) / dy
            guard abs(row - row.rounded()) < 0.31, abs(column - column.rounded()) < 0.31,
                  (-1...3).contains(Int(row.rounded())), (0...3).contains(Int(column.rounded())) else {
                throw CalculatorAgent.Rejection.geometry
            }
            let cell = Int(row.rounded() + 1) * 4 + Int(column.rounded())
            guard occupied.insert(cell).inserted else { throw CalculatorAgent.Rejection.labels }
            switch (cell, text) {
            case (0...1, "AC"), (0...1, "C"):
                guard !clear else { throw CalculatorAgent.Rejection.labels }
                clear = true
            case (2, "%"), (3, "÷"), (7, "×"), (7, "x"), (7, "X"),
                 (11, "−"), (11, "-"), (15, "+"), (19, "="):
                operation = true
            case (0, "⌫"), (1, "±"), (16, "±"), (16, "+/-"), (18, "."), (18, ","):
                break
            case (4, "7"), (5, "8"), (6, "9"), (8, "4"), (9, "5"), (10, "6"),
                 (12, "1"), (13, "2"), (14, "3"), (17, "0"):
                // Geometry only validates an observed key. A missing key must
                // never be filled in from the position of its neighbors.
                digits[text] = label
            default: throw CalculatorAgent.Rejection.labels
            }
        }
        guard clear else { throw CalculatorAgent.Rejection.clearKey }
        guard display, operation || measuredOperators, occupied.contains(17) else { throw CalculatorAgent.Rejection.labels }
        return digits
    }
}
