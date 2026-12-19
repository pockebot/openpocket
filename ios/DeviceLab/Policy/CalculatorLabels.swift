import CoreML
import Foundation
import PhoneProbeCore
import Vision

/// The upstream numeric-grid recognizer ignores words and unrelated labels.
/// A second, local pass must independently match the readout and controls.
enum CalculatorLabels {
    private static func recognize(_ image: CGImage) throws -> [VNRecognizedTextObservation] {
        try Task.checkCancellation()
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]
        request.automaticallyDetectsLanguage = false
        request.usesLanguageCorrection = false
        request.minimumTextHeight = 0.01
        let stages = try request.supportedComputeStageDevices
        guard !stages.isEmpty else { throw CalculatorAgent.Rejection.labels }
        for (stage, devices) in stages {
            guard let cpu = devices.first(where: { if case .cpu = $0 { true } else { false } }) else {
                throw CalculatorAgent.Rejection.labels
            }
            request.setComputeDevice(cpu, for: stage)
        }
        try VNImageRequestHandler(cgImage: image).perform([request])
        try Task.checkCancellation()
        return request.results ?? []
    }

    private static func fullLabels(_ image: CGImage) throws -> [ScreenText] {
        var labels: [ScreenText] = []
        for observation in try recognize(image) {
            let box = observation.boundingBox
            guard let token = observation.topCandidates(1).first, token.confidence >= 0.7 else {
                throw CalculatorAgent.Rejection.labels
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
        let screen = try completeRows(labels, aspect: aspect)
        // A different segmentation must not hide a foreign label or a
        // contradictory key from the whole-screen inspection.
        try check(full, screen: screen, aspect: aspect)
        return screen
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
    static func check(_ labels: [ScreenText], screen: CalculatorScreen, aspect: Double) throws -> [String: ScreenText] {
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
                guard clock || indicator else { throw CalculatorAgent.Rejection.labels }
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
        guard display, clear, operation, occupied.contains(17) else { throw CalculatorAgent.Rejection.labels }
        return digits
    }
}
