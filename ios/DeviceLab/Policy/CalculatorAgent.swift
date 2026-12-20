import CellUse
import Foundation
import ImageIO
import PhoneProbeCore
import UniformTypeIdentifiers

/// The user can choose a number, not a gesture, screen location or executable
/// command. No leading zero: the intermediate display must change on each tap.
struct CalculatorPlan: Equatable, Sendable {
    let digits: String
    static let demo = CalculatorPlan("77")!
    // On the reference screen, Vision missed standalone 1 and 6; cropping
    // could even turn a 6 into a confident 9. Reject before either tap.
    static let allowedTens = ["2", "3", "4", "5", "7", "8", "9"]
    init?(_ text: String) {
        guard text.utf8.count == 2, Self.allowedTens.contains(String(text.prefix(1))),
              text.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
        digits = text
    }
    var first: String { String(digits.prefix(1)) }
    var second: String { String(digits.suffix(1)) }
    var readings: [String] { ["0", first, digits] }
    var progression: String { readings.joined(separator: " → ") }
}

/// Single-use visual policy for the Calculator lab. PhoneObservation carries
/// pixels, not trusted app identity. The caller must restrict the test target.
struct CalculatorAgent: PhoneAgent {
    enum Rejection: String, Error, Equatable, Sendable {
        case ended, sequence, stale, geometry, image, layout, labels, display
        case header, readoutGlyph, keyGlyph, vision, confidence, conflict, insufficient, clearKey, unknown
        case readoutCount, readoutPosition, readoutConflict
    }

    private let run: Run
    private let onFailure: @MainActor @Sendable (Rejection) -> Void
    init(plan: CalculatorPlan = .demo,
         onFailure: @escaping @MainActor @Sendable (Rejection) -> Void = { _ in }) {
        run = Run(plan: plan)
        self.onFailure = onFailure
    }

    static var limits: PhoneActionRunner.Configuration {
        var config = PhoneActionRunner.Configuration()
        config.maximumTaps = 2
        config.maximumInputs = 2
        config.maximumDecisions = 3
        config.initialDelay = 4
        config.maximumDecisionFrameAge = 3
        return config
    }

    static func verified(_ snapshot: PhoneActionRunner.Snapshot) -> Bool {
        snapshot.status == .completed && snapshot.acceptedTapCount == 2 &&
            snapshot.acceptedInputCount == 2 && snapshot.observations.map(\.actionKind) == ["tap", "tap", "finish"]
    }

    func nextAction(for observation: PhoneObservation) async throws -> PhoneDecision {
        do { return try await run.consume(observation) }
        catch {
            // The transport collapses all errors to agentFailed. Publish a
            // closed, run-scoped classification before the terminal callback.
            if !Task.isCancelled { await onFailure(error as? Rejection ?? .unknown) }
            throw error
        }
    }

    /// No suspension inside consume: concurrent requests (including through
    /// value copies of the agent) cannot both spend the same observation.
    private actor Run {
        private let plan: CalculatorPlan
        init(plan: CalculatorPlan) { self.plan = plan }
        private var ended = false
        private var seen: Set<UUID> = []
        private var firstFrame: PhoneFrame?
        private var lastDecision: Double?
        private var firstGrid: [String: ScreenText]?

        func consume(_ observation: PhoneObservation) throws -> PhoneDecision {
            guard !ended else { throw Rejection.ended }
            ended = true // Every error, including cancellation, is terminal.
            try Task.checkCancellation()
            let frame = observation.frame
            let index = seen.count
            guard index < 3, observation.decisionIndex == index,
                  observation.acceptedTapCount == index, observation.acceptedInputCount == index,
                  frame.id != frame.runID, seen.insert(frame.id).inserted else { throw Rejection.sequence }
            if let firstFrame {
                guard frame.runID == firstFrame.runID else { throw Rejection.sequence }
                guard frame.width == firstFrame.width, frame.height == firstFrame.height else {
                    throw Rejection.geometry
                }
            }
            guard frame.portrait, (320...2048).contains(frame.width), (568...4096).contains(frame.height),
                  (0.41...0.59).contains(Double(frame.width) / Double(frame.height)) else {
                throw Rejection.geometry
            }
            if let lastDecision, frame.capturedAt <= lastDecision { throw Rejection.stale }
            try checkAge(frame)
            let (screen, grid) = try CalculatorAgent.inspect(observation, plan: plan)
            guard screen.display == plan.readings[index] else { throw Rejection.display }
            try CalculatorAgent.validateGrid(grid, against: firstGrid, plan: plan, screen: screen)
            try Task.checkCancellation()
            let now = try checkAge(frame)
            if index == 2 { return PhoneDecision(observation: observation, action: .finish) }
            if index == 0 {
                firstFrame = frame
                firstGrid = grid
            }
            guard let key = grid[index == 0 ? plan.first : plan.second] else { throw Rejection.labels }
            lastDecision = now
            ended = false
            return PhoneDecision(observation: observation, action: .tap(x: key.x, y: key.y))
        }

        @discardableResult
        private func checkAge(_ frame: PhoneFrame) throws -> Double {
            let now = ProcessInfo.processInfo.systemUptime
            guard frame.capturedAt.isFinite, frame.capturedAt > 0,
                  (0...2).contains(now - frame.capturedAt) else { throw Rejection.stale }
            return now
        }
    }

    static func validateGrid(_ grid: [String: ScreenText], against first: [String: ScreenText]?,
                             plan: CalculatorPlan, screen: CalculatorScreen) throws {
        guard let seven = grid["7"], abs(seven.x - screen.sevenX) < 0.015,
              abs(seven.y - screen.sevenY) < 0.015 else { throw Rejection.geometry }
        for digit in ["7", plan.first, plan.second] {
            guard let key = grid[digit], key.text == digit else { throw Rejection.labels }
            if let first {
                guard let original = first[digit], abs(key.x - original.x) < 0.015,
                      abs(key.y - original.y) < 0.015 else { throw Rejection.geometry }
            }
        }
    }

    private static func inspect(_ observation: PhoneObservation, plan: CalculatorPlan) throws -> (CalculatorScreen, [String: ScreenText]) {
        let bytes = observation.screenshotPNG
        let frame = observation.frame
        guard (1...32_000_000).contains(bytes.count),
              let source = CGImageSourceCreateWithData(bytes as CFData, nil),
              CGImageSourceGetType(source) as String? == UTType.png.identifier,
              CGImageSourceGetCount(source) == 1,
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              info[kCGImagePropertyPixelWidth] as? Int == frame.width,
              info[kCGImagePropertyPixelHeight] as? Int == frame.height,
              (info[kCGImagePropertyOrientation] as? Int ?? 1) == 1,
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              image.width == frame.width, image.height == frame.height else { throw Rejection.image }
        try Task.checkCancellation()
        #if !OPENPOCKET_OFFLINE_PROBE
        if let layout = try? VisualFrame(png: bytes, width: frame.width, height: frame.height) {
            return try CalculatorLabels.inspectBasic(image, layout: layout)
        }
        #endif
        let read = try CalculatorOCR.read(image)
        let screen: CalculatorScreen
        if let recognized = read.screen {
            screen = recognized
        } else {
            let issue = read.diagnostics
            guard issue.reason == "incompleteOrAmbiguousGrid", !issue.missingDigits.isEmpty,
                  issue.ambiguousDigits.isEmpty else { throw Rejection.layout }
            try Task.checkCancellation()
            let (detected, recovered) = try CalculatorLabels.inspectRows(image, recover: true)
            if let recovered { return (detected, recovered) }
            screen = detected
        }
        try Task.checkCancellation()
        return (screen, try CalculatorLabels.validate(image, screen: screen, plan: plan))
    }
}
