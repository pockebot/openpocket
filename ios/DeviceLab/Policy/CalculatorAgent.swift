import CellUse
import Foundation
import ImageIO
import PhoneProbeCore
import UniformTypeIdentifiers

/// Single-use visual policy for the Calculator lab. PhoneObservation carries
/// pixels, not trusted app identity. The caller must restrict the test target.
struct CalculatorAgent: PhoneAgent {
    enum Rejection: Error, Equatable {
        case ended, sequence, stale, geometry, image, layout, labels, display
    }

    private let run = Run()
    init() {}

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
        try await run.consume(observation)
    }

    /// No suspension inside consume: concurrent requests (including through
    /// value copies of the agent) cannot both spend the same observation.
    private actor Run {
        private var ended = false
        private var seen: Set<UUID> = []
        private var firstFrame: PhoneFrame?
        private var lastDecision: Double?
        private var firstSeven: (x: Double, y: Double)?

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
            let screen = try CalculatorAgent.inspect(observation)
            guard screen.display == ["0", "7", "77"][index] else { throw Rejection.display }
            if let firstSeven {
                guard abs(screen.sevenX - firstSeven.x) < 0.015,
                      abs(screen.sevenY - firstSeven.y) < 0.015 else { throw Rejection.geometry }
            }
            try Task.checkCancellation()
            let now = try checkAge(frame)
            if index == 2 { return PhoneDecision(observation: observation, action: .finish) }
            if index == 0 {
                firstFrame = frame
                firstSeven = (screen.sevenX, screen.sevenY)
            }
            lastDecision = now
            ended = false
            return PhoneDecision(observation: observation, action: .tap(x: screen.sevenX, y: screen.sevenY))
        }

        @discardableResult
        private func checkAge(_ frame: PhoneFrame) throws -> Double {
            let now = ProcessInfo.processInfo.systemUptime
            guard frame.capturedAt.isFinite, frame.capturedAt > 0,
                  (0...2).contains(now - frame.capturedAt) else { throw Rejection.stale }
            return now
        }
    }

    private static func inspect(_ observation: PhoneObservation) throws -> CalculatorScreen {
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
        guard let screen = try CalculatorOCR.read(image).screen else { throw Rejection.layout }
        try Task.checkCancellation()
        try CalculatorLabels.validate(image, screen: screen)
        return screen
    }
}
