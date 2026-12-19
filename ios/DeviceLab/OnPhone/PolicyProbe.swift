import CellUse
import Foundation
import ImageIO
import Vision
import PhoneProbeCore

/// QA only: synthetic images in, policy decisions out. No command delivery or device observation.
enum PolicyProbe {
    /// Inspect only the bundled, synthetic zero fixture. No arbitrary image
    /// parameter, screenshot source, or user-controlled text.
    static func compareVision() async -> String {
        guard let png = try? image("0", reference: true),
              let source = CGImageSourceCreateWithData(png as CFData, nil),
              let cg = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return "missing" }
        var checks = ["default:\(VNRecognizeTextRequest.defaultRevision)"]
        for version in VNRecognizeTextRequest.supportedRevisions {
            for fast in [false, true] {
                guard !Task.isCancelled else { return "cancelled" }
                let r = VNRecognizeTextRequest()
                r.revision = version
                r.recognitionLevel = fast ? .fast : .accurate
                r.usesLanguageCorrection = false
                r.recognitionLanguages = ["en-US"]
                r.automaticallyDetectsLanguage = false
                r.minimumTextHeight = 0.01
                do {
                    for (stage, devices) in try r.supportedComputeStageDevices {
                        if let cpu = devices.first(where: { if case .cpu = $0 { true } else { false } }) {
                            r.setComputeDevice(cpu, for: stage)
                        }
                    }
                    try VNImageRequestHandler(cgImage: cg).perform([r])
                    let values = (r.results ?? []).prefix(24).compactMap { result -> String? in
                        guard let token = result.topCandidates(1).first else { return nil }
                        return "\(token.string.prefix(8)):\(Int(token.confidence * 100))"
                    }
                    checks.append("\(version) \(fast ? "fast" : "accurate") " + values.joined(separator: ","))
                } catch { checks.append("unavailable") }
            }
        }
        for scale in [1.0, 0.75, 0.5, 1.5] {
            for invert in [false, true] {
                let w = Int(Double(cg.width) * scale), h = Int(Double(cg.height) * scale)
                guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                        bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
                let rect = CGRect(x: 0, y: 0, width: w, height: h)
                context.interpolationQuality = .high
                context.draw(cg, in: rect)
                if invert {
                    context.setBlendMode(.difference)
                    context.setFillColor(CGColor(gray: 1, alpha: 1))
                    context.fill(rect)
                }
                guard let image = context.makeImage(), let read = try? CalculatorOCR.read(image) else { continue }
                let d = read.diagnostics
                let row = rowStatus(image, expected: "0")
                checks.append("\(w) \(invert ? "light" : "dark") columns:\(d.reason):\(d.missingDigits.joined()) rows:\(row)")
            }
        }
        // Probe only generated pixels; never capture actual device content.
        for reference in [false, true] {
            guard !Task.isCancelled, let bytes = try? image("0", reference: reference),
                  let source = CGImageSourceCreateWithData(bytes as CFData, nil),
                  let cg = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return "missing" }
            for factor in [1.0, 0.75, 0.5, 1.5] {
                let w = Int(Double(cg.width) * factor), h = Int(Double(cg.height) * factor)
                guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                        bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
                context.interpolationQuality = .high
                context.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
                guard let scaled = context.makeImage() else { continue }
                let status = evidence(scaled, original: cg)
                checks.append("\(reference ? "bundled" : "device") \(w) \(status)")
            }
        }
        return checks.joined(separator: "\n")
    }

    private static func evidence(_ image: CGImage, original: CGImage) -> String {
        guard let labels = try? CalculatorLabels.fullLabels(image) else { return "rejected" }
        let tokens = labels.prefix(24).map { label -> String in
            guard (0...1).contains(label.x), (0...1).contains(label.y) else { return "invalid" }
            let safe = ["AC", "C", "%", "÷", "×", "+", "−", "-", "=", "x", "X"].contains(label.text)
                || label.text.wholeMatch(of: #/[0-9]{1,2}/#) != nil
            return "\(safe ? label.text : "?")@\(Int(label.x*100)),\(Int(label.y*100))"
        }
        let status: String
        do {
            _ = try CalculatorLabels.inspectGlyphs(original, full: labels)
            status = "consistent"
        } catch { status = "rejected" }
        return status + " " + tokens.joined(separator: " ")
    }

    static func run(target: String, reference: Bool = false) async -> String {
        guard !Task.isCancelled else { return "cancelled" }
        guard let plan = CalculatorPlan(target), plan.digits == target,
              plan.readings == ["0", String(target.prefix(1)), target] else { return "invalid plan" }

        let agent = CalculatorAgent(plan: plan)
        let runID = UUID()
        for (index, value) in plan.readings.enumerated() {
            do {
                let frame = try observation(value, index: index, runID: runID, reference: reference)
                let decision = try await agent.nextAction(for: frame)
                try Task.checkCancellation()
                guard decision.version == 1, decision.runID == runID,
                      decision.observationID == frame.frame.id else { return "step \(index): identity" }
                switch (index, decision.action) {
                case (0...1, let .tap(x, y)):
                    let digit = index == 0 ? String(target.prefix(1)) : String(target.suffix(1))
                    guard let point = center(of: digit),
                          abs(x - point.x) < 0.02, abs(y - point.y) < 0.02 else {
                        return "step \(index): tap geometry"
                    }
                case (2, .finish): break
                default: return "step \(index): unexpected action"
                }
            } catch is CancellationError {
                return "cancelled"
            } catch let reason as CalculatorAgent.Rejection {
                let detail = diagnose(value, reference: reference)
                return "step \(index): \(reason) \(detail)"
            } catch {
                return "step \(index): inspection"
            }
        }

        // Reuse a value that was readable in the positive sequence, but at the
        // wrong index. A spent agent or a malformed image is not a passing refusal.
        do {
            let wrong = try observation(plan.first, index: 0, runID: UUID(), reference: reference)
            _ = try await CalculatorAgent(plan: plan).nextAction(for: wrong)
            return "negative 0: unexpected action"
        } catch is CancellationError {
            return "cancelled"
        } catch let reason as CalculatorAgent.Rejection {
            guard reason == .display else { return "negative 0: \(reason)" }
            return Task.isCancelled ? "cancelled" : "verified"
        } catch {
            return "negative 0: inspection"
        }
    }

    private static func image(_ value: String, reference: Bool) throws -> Data {
        guard reference else { return CalculatorFixture(display: value).png() }
        guard let url = Bundle.main.url(forResource: "read-" + value, withExtension: "png",
                                        subdirectory: "Reference") else { throw CocoaError(.fileNoSuchFile) }
        return try Data(contentsOf: url)
    }

    private static func diagnose(_ value: String, reference: Bool) -> String {
        guard let png = try? image(value, reference: reference),
              let source = CGImageSourceCreateWithData(png as CFData, nil),
              let cg = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let read = try? CalculatorOCR.read(cg) else { return "no reading" }
        let d = read.diagnostics
        let glyphs = glyphStatus(cg, expected: value)
        let native = evidence(cg, original: cg)
        let scaled: String = autoreleasepool {
            let w = cg.width * 3 / 4, h = cg.height * 3 / 4
            guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                    bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return "missing" }
            context.interpolationQuality = .high
            context.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            guard let result = context.makeImage() else { return "missing" }
            return evidence(result, original: cg)
        }
        return "columns:\(d.reason) missing:\(d.missingDigits.joined()) ambiguous:\(d.ambiguousDigits.joined()) rows:\(rowStatus(cg, expected: value)) glyphs:\(glyphs) native:\(native) scaled:\(scaled)"
    }

    private static func glyphStatus(_ image: CGImage, expected: String) -> String {
        do {
            let (screen, grid) = try CalculatorLabels.inspectGlyphs(image)
            return screen.display == expected && grid.count == 10 ? "recognized" : "wrongReadout"
        } catch let error as CalculatorAgent.Rejection {
            return String(describing: error)
        } catch { return "inspection" }
    }

    // Diagnostic replay only. This never informs a decision or changes run()'s outcome.
    private static func rowStatus(_ image: CGImage, expected: String) -> String {
        do {
            let screen = try CalculatorLabels.inspectRows(image)
            guard screen.display == expected else { return "wrongReadout" }
            _ = try CalculatorLabels.validate(image, screen: screen)
            return "recognized"
        } catch let reason as CalculatorAgent.Rejection {
            return String(describing: reason)
        } catch { return "inspection" }
    }

    private static func observation(_ value: String, index: Int, runID: UUID, reference: Bool) throws -> PhoneObservation {
        try Task.checkCancellation()
        let png = try image(value, reference: reference)
        try Task.checkCancellation()
        // Timestamp the completed image, not the start of rendering.
        let frame = PhoneFrame(id: UUID(), runID: runID, width: CalculatorFixture.width,
                               height: CalculatorFixture.height,
                               capturedAt: ProcessInfo.processInfo.systemUptime, portrait: true)
        return PhoneObservation(frame: frame, screenshotPNG: png, decisionIndex: index,
                                acceptedTapCount: index, acceptedInputCount: index)
    }

    private static func center(of digit: String) -> (x: Double, y: Double)? {
        if digit == "0" { return (0.383, 0.881) }
        guard let i = ["7", "8", "9", "4", "5", "6", "1", "2", "3"].firstIndex(of: digit) else {
            return nil
        }
        return (0.148 + Double(i % 3) * 0.235, 0.557 + Double(i / 3) * 0.108)
    }
}
