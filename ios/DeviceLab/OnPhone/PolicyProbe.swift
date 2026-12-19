import CellUse
import Foundation
import ImageIO
import PhoneProbeCore

/// QA only: synthetic images in, policy decisions out. No command delivery or device observation.
enum PolicyProbe {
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
        return "\(d.reason) missing:\(d.missingDigits.joined()) ambiguous:\(d.ambiguousDigits.joined())"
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
