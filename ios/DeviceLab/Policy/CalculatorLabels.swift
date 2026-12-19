import CoreML
import Foundation
import PhoneProbeCore
import Vision

/// The upstream numeric-grid recognizer ignores words and unrelated labels.
/// A second, local pass must independently match the readout and controls.
enum CalculatorLabels {
    static func validate(_ image: CGImage, screen: CalculatorScreen) throws {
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
        var labels: [ScreenText] = []
        for observation in request.results ?? [] {
            let box = observation.boundingBox
            guard let token = observation.topCandidates(1).first, token.confidence >= 0.7 else {
                throw CalculatorAgent.Rejection.labels
            }
            labels.append(ScreenText(token.string, x: box.midX, y: 1 - box.midY))
        }
        try check(labels, screen: screen, aspect: Double(image.width) / Double(image.height))
    }

    static func check(_ labels: [ScreenText], screen: CalculatorScreen, aspect: Double) throws {
        guard (0.41...0.59).contains(aspect), (0.105...0.195).contains(screen.sevenX),
              (0.50...0.62).contains(screen.sevenY) else {
            throw CalculatorAgent.Rejection.geometry
        }
        let dx = 0.235, dy = dx * aspect
        var display = false, clear = false, operation = false
        var occupied = Set<Int>()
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
            case (0, "⌫"), (1, "±"), (16, "±"), (16, "+/-"), (18, "."), (18, ","),
                 (4, "7"), (5, "8"), (6, "9"), (8, "4"), (9, "5"), (10, "6"),
                 (12, "1"), (13, "2"), (14, "3"), (17, "0"):
                break
            default: throw CalculatorAgent.Rejection.labels
            }
        }
        guard display, clear, operation, occupied.contains(17) else { throw CalculatorAgent.Rejection.labels }
    }
}
