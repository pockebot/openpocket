import CellUse
import Foundation
import ImageIO
import PhoneProbeCore

@main
enum CalculatorAgentTests {
    private static let zero = CalculatorFixture(display: "0").png()
    private static let seven = CalculatorFixture(display: "7").png()
    private static let final = CalculatorFixture(display: "77").png()

    static func observation(_ png: Data, index: Int = 0, run: UUID = UUID(), id: UUID = UUID(),
                            width: Int = CalculatorFixture.width, height: Int = CalculatorFixture.height,
                            portrait: Bool = true, age: Double = 0, taps: Int? = nil, inputs: Int? = nil) -> PhoneObservation {
        let frame = PhoneFrame(id: id, runID: run, width: width, height: height,
                               capturedAt: ProcessInfo.processInfo.systemUptime - age, portrait: portrait)
        return PhoneObservation(frame: frame, screenshotPNG: png, decisionIndex: index,
                                acceptedTapCount: taps ?? index, acceptedInputCount: inputs ?? index)
    }

    static func reject(_ observation: PhoneObservation, agent: CalculatorAgent = CalculatorAgent(),
                       expected: CalculatorAgent.Rejection? = nil, line: UInt = #line) async throws {
        do {
            _ = try await agent.nextAction(for: observation)
            preconditionFailure("Unexpected action at test line \(line)")
        } catch let result as CalculatorAgent.Rejection {
            if let expected { precondition(result == expected, "Wrong refusal at test line \(line)") }
        }
    }

    static func successfulRun() async throws {
        let agent = CalculatorAgent()
        let run = UUID()
        var runner = PhoneActionRunner(runID: run, configuration: CalculatorAgent.limits)
        let started = ProcessInfo.processInfo.systemUptime
        runner.start(at: started)
        precondition(!runner.offer(observation(zero, run: run).frame, inputReady: true, now: started + 1))
        // Exercise the real ramp-up and post-tap delays, not just the OCR policy.
        try await Task.sleep(for: .seconds(runner.configuration.initialDelay))
        for (index, png) in [zero, seven, final].enumerated() {
            let first = observation(png, run: run).frame
            precondition(!runner.offer(first, inputReady: true, now: first.capturedAt))
            try await Task.sleep(for: .milliseconds(5))
            let frame = observation(png, run: run).frame
            precondition(runner.offer(frame, inputReady: true, now: frame.capturedAt))
            let state = runner.snapshot
            let obs = PhoneObservation(frame: frame, screenshotPNG: png,
                                       decisionIndex: state.observations.count - 1,
                                       acceptedTapCount: state.acceptedTapCount,
                                       acceptedInputCount: state.acceptedInputCount)
            let decision = try await agent.nextAction(for: obs)
            precondition(decision.version == 1 && decision.runID == run && decision.observationID == obs.frame.id)
            let now = ProcessInfo.processInfo.systemUptime
            let command = runner.resolve(decision, now: now)
            precondition(runner.resolve(decision, now: now) == nil)
            switch (index, decision.action) {
            case (0...1, let .tap(x, y)):
                precondition(abs(x - 0.148) < 0.02 && abs(y - 0.557) < 0.02)
                guard let command, command.action == decision.action else { preconditionFailure("Missing tap") }
                // Fork the state before acknowledgement. An uncertain delivery
                // must be terminal even if a late success arrives.
                var failed = runner
                failed.acknowledge(command: command.id, accepted: false, now: now)
                failed.acknowledge(command: command.id, accepted: true, now: now)
                precondition(failed.snapshot.status == .stopped && failed.snapshot.acceptedTapCount == index)
                precondition(!CalculatorAgent.verified(failed.snapshot))
                var timedOut = runner
                timedOut.tick(at: now + runner.configuration.deliveryTimeout + 1)
                precondition(timedOut.snapshot.stopReason == "deliveryUncertainNoRetry")
                runner.acknowledge(command: command.id, accepted: true, now: now)
                precondition(!CalculatorAgent.verified(runner.snapshot))
                try await Task.sleep(for: .seconds(runner.configuration.afterTapDelay))
            case (2, .finish): precondition(command == nil && CalculatorAgent.verified(runner.snapshot))
            default: preconditionFailure("Expected exactly two taps followed by finish")
            }
        }
        try await reject(observation(zero, index: 3, run: run), agent: agent, expected: .ended)
        try await reject(observation(zero), agent: agent, expected: .ended)
    }

    static func invalidFrames() async throws {
        for age in [3.0, -3.0, Double.nan, Double.infinity] {
            try await reject(observation(zero, age: age), expected: .stale)
        }
        try await reject(observation(zero, portrait: false), expected: .geometry)
        try await reject(observation(zero, width: 2340, height: 1080), expected: .geometry)
        try await reject(observation(zero, width: 1081), expected: .image)
        try await reject(observation(Data([1, 2, 3])), expected: .image)
        try await reject(observation(zero, index: 1), expected: .sequence)
        try await reject(observation(zero, taps: 1), expected: .sequence)
        try await reject(observation(zero, inputs: 1), expected: .sequence)
        let id = UUID()
        try await reject(observation(zero, run: id, id: id), expected: .sequence)
    }

    static func invalidScreens() async throws {
        try await reject(observation(seven), expected: .display)
        for fixture in [
            CalculatorFixture(display: "0", missingKey: "7"),
            CalculatorFixture(display: "0", missingKey: "0"),
            CalculatorFixture(display: "0", operators: false),
            CalculatorFixture(display: "0", extraLabel: "Notes")
        ] {
            try await reject(observation(fixture.png()))
        }
    }

    static func rowSafety() async throws {
        func image(_ bytes: Data) -> CGImage {
            let source = CGImageSourceCreateWithData(bytes as CFData, nil)!
            return CGImageSourceCreateImageAtIndex(source, 0, nil)!
        }
        // Exercise the row recognizer on actual glyphs, not prebuilt labels.
        // The smaller 7 yields pure column omissions on macOS 26.6.1. If an
        // OS update changes that outcome, do not claim an automatic recovery.
        let plan = CalculatorPlan.demo
        let run = UUID(), agent = CalculatorAgent(plan: plan)
        let frames = plan.readings.map { CalculatorFixture(display: $0, sevenSize: 80).png() }
        var recovered = 0
        for (index, bytes) in frames.enumerated() {
            let cg = image(bytes)
            let original = try CalculatorOCR.read(cg)
            let rows = try CalculatorLabels.inspectRows(cg)
            precondition(rows.display == plan.readings[index])
            let decision = try await agent.nextAction(for: observation(bytes, index: index, run: run))
            switch (index, decision.action) {
            case (0...1, .tap(let x, let y)):
                precondition(abs(x - 0.148) < 0.02 && abs(y - 0.557) < 0.02)
            case (2, .finish): break
            default: preconditionFailure("Incorrect decision for synthetic row fixture")
            }
            if original.screen == nil {
                precondition(original.diagnostics.reason == "incompleteOrAmbiguousGrid")
                precondition(!original.diagnostics.missingDigits.isEmpty && original.diagnostics.ambiguousDigits.isEmpty)
                recovered += 1
            }
        }
        print("Synthetic rows: 3/3 complete; actual column omissions recovered: \(recovered)/3")
        try await reject(observation(frames[1]), expected: .display)
        for wrong in 1...2 {
            let agent = CalculatorAgent()
            let id = UUID()
            for i in 0..<wrong {
                _ = try await agent.nextAction(for: observation(frames[i], index: i, run: id))
            }
            try await reject(observation(frames[wrong - 1], index: wrong, run: id), agent: agent, expected: .display)
            try await reject(observation(frames[wrong], index: wrong, run: id), agent: agent, expected: .ended)
        }
        let invalid = (0...9).map { CalculatorFixture(display: "0", missingKey: String($0)) } + [
            CalculatorFixture(display: "0", operators: false),
            CalculatorFixture(display: "0", extraLabel: "Notes")
        ]
        for fixture in invalid {
            do {
                _ = try CalculatorLabels.inspectRows(image(fixture.png()))
                preconditionFailure("Recovered an incomplete or foreign keyboard")
            } catch is CalculatorAgent.Rejection {}
        }
    }

    // The upstream grid can still match when another app's words are present.
    // Exercise the independent label guard without relying on OCR misreads.
    static func labelPolicy() throws {
        let digits = ["7", "8", "9", "4", "5", "6", "1", "2", "3"].enumerated().map {
            ScreenText($0.element, x: 0.148 + Double($0.offset % 3) * 0.235,
                       y: 0.557 + Double($0.offset / 3) * 0.108)
        }
        let labels = digits + [ScreenText("0", x: 0.383, y: 0.881), ScreenText("0", x: 0.909, y: 0.345),
                              ScreenText("AC", x: 0.383, y: 0.449), ScreenText("%", x: 0.618, y: 0.449),
                              ScreenText("9:41", x: 0.15, y: 0.045)]
        guard let screen = CalculatorScreen.detect(labels) else { preconditionFailure("Invalid grid fixture") }
        let grid = try CalculatorLabels.check(labels, screen: screen, aspect: 0.46)
        precondition(grid.count == 10)
        let recovered = try CalculatorLabels.completeRows(labels, aspect: 0.46)
        precondition(recovered.display == "0")
        let readings = [labels[10]] + Array(labels.prefix(10))
        let minimal = Array(digits.prefix(4)) + [labels[11], labels[12]]
        let missingOperator = Array(minimal.dropLast())
        // A measured five-button rail accounts for missing OCR operator
        // tokens only. It must not stand in for a clear key, digit or value.
        let dark = try CalculatorLabels.reconcile(missingOperator, with: readings, aspect: 0.46, measuredOperators: true)
        precondition(dark.1.count == 10 && dark.0.display == "0")
        let problems: [([ScreenText], CalculatorAgent.Rejection)] = [
            ([labels[10], labels[10]], .readoutCount),
            ([ScreenText("0", x: 0.42, y: 0.345)], .readoutPosition),
            ([ScreenText("O", x: 0.909, y: 0.345)], .readoutConflict),
            ([ScreenText("8", x: 0.909, y: 0.345)], .readoutConflict)
        ]
        for (extra, expected) in problems {
            do {
                _ = try CalculatorLabels.reconcile(missingOperator + extra, with: readings,
                                                   aspect: 0.46, measuredOperators: true)
                preconditionFailure("Accepted conflicting readout evidence")
            } catch let issue as CalculatorAgent.Rejection { precondition(issue == expected) }
        }
        for invalid in [Array(missingOperator.dropFirst()), Array(missingOperator.dropLast()),
                        missingOperator + [ScreenText("8", x: 0.91, y: 0.345)],
                        missingOperator + [ScreenText("1", x: 0.148, y: 0.557)],
                        missingOperator + [ScreenText("Notes", x: 0.5, y: 0.13)],
                        missingOperator + [ScreenText("+", x: 0.853, y: 0.449)]] {
            precondition((try? CalculatorLabels.reconcile(invalid, with: readings,
                                                          aspect: 0.46, measuredOperators: true)) == nil)
        }
        let partial = try CalculatorLabels.reconcile(minimal, with: readings, aspect: 0.46)
        precondition(partial.0.display == "0" && partial.1.count == 10)
        let sparse = Array(minimal.dropFirst())
        let scaled = try CalculatorLabels.reconcile(sparse, with: readings, aspect: 0.46) { minimal }
        precondition(scaled.1.count == 10 && scaled.1["7"]?.x == digits[0].x)
        let complementary = Array(digits.suffix(3)) + [labels[11], labels[12]]
        for invalid in [complementary, Array(minimal.dropLast()), minimal + [digits[1]],
                        minimal + [ScreenText("6", x: 0.148, y: 0.773)]] {
            precondition((try? CalculatorLabels.reconcile(sparse, with: readings, aspect: 0.46) { invalid }) == nil)
        }
        for conflict in [Array(sparse.dropLast()), sparse + [ScreenText("Pin", x: 0.31, y: 0.33)],
                         sparse + [ScreenText("0", x: 0.148, y: 0.773)], sparse + [digits[1]]] {
            precondition((try? CalculatorLabels.reconcile(conflict, with: readings, aspect: 0.46) {
                preconditionFailure("Retried after a contradiction")
            }) == nil)
        }
        for invalid in [Array(minimal.dropFirst()), Array(minimal.dropLast()), minimal + [digits[0]],
                        minimal + [ScreenText("6", x: 0.148, y: 0.773)],
                        minimal + [ScreenText("9", x: 0.91, y: 0.345)],
                        minimal + [ScreenText("Notes", x: 0.5, y: 0.13)],
                        minimal + [labels[10], labels[10]]] {
            precondition((try? CalculatorLabels.reconcile(invalid, with: readings, aspect: 0.46)) == nil)
        }
        for key in 0..<10 {
            var missing = labels
            let duplicate = missing.remove(at: key)
            var ink = readings
            ink.remove(at: key + 1)
            precondition((try? CalculatorLabels.reconcile(labels, with: ink, aspect: 0.46)) == nil)
            precondition((try? CalculatorLabels.completeRows(missing, aspect: 0.46)) == nil)
            precondition((try? CalculatorLabels.completeRows(labels + [duplicate], aspect: 0.46)) == nil)
        }
        for number in 10...99 {
            if [1, 6].contains(number / 10) {
                precondition(CalculatorPlan(String(number)) == nil)
                continue
            }
            guard let plan = CalculatorPlan(String(number)) else { preconditionFailure("Valid target refused") }
            precondition(plan.readings == ["0", String(number / 10), String(number)])
            precondition(plan.second == String(number % 10))
            try CalculatorAgent.validateGrid(grid, against: grid, plan: plan, screen: screen)
            for key in [plan.first, plan.second] {
                var changed = grid
                guard let point = changed.removeValue(forKey: key) else { preconditionFailure("Missing key") }
                do {
                    try CalculatorAgent.validateGrid(changed, against: grid, plan: plan, screen: screen)
                    preconditionFailure("Missing key accepted")
                } catch is CalculatorAgent.Rejection {}
                changed[key] = ScreenText(key, x: point.x + 0.02, y: point.y)
                do {
                    try CalculatorAgent.validateGrid(changed, against: grid, plan: plan, screen: screen)
                    preconditionFailure("Moved key accepted")
                } catch is CalculatorAgent.Rejection {}
            }
        }
        for text in ["", "0", "00", "01", "7", "007", "777", "7.", "-7", "7 ", " 7", "7\n", "７７", "٧٧", "7+7"] {
            precondition(CalculatorPlan(text) == nil)
        }
        try groupedKeys(labels, screen: screen)
        for extra in [ScreenText("Contacts", x: 0.5, y: 0.04), ScreenText("Save", x: 0.853, y: 0.773),
                      ScreenText("AC", x: 0.148, y: 0.449), ScreenText("0", x: 0.383, y: 0.881),
                      ScreenText("=", x: 0.85, y: 0.54), ScreenText("7", x: .nan, y: 0.55)] {
            do {
                try CalculatorLabels.check(labels + [extra], screen: screen, aspect: 0.46)
                preconditionFailure("Unexpected or misplaced label accepted")
            } catch is CalculatorAgent.Rejection {}
        }
    }

    static func groupedKeys(_ labels: [ScreenText], screen: CalculatorScreen) throws {
        let boxes = labels.prefix(9).map {
            CGRect(x: $0.x - 0.03, y: 1 - $0.y - 0.02, width: 0.06, height: 0.04)
        }
        func split(_ text: String, _ line: CGRect, _ glyphs: [CGRect]) throws -> [ScreenText] {
            var iterator = glyphs.makeIterator()
            return try CalculatorLabels.expand(text, in: line) { range in
                precondition(text[range].count == 1 && text[range] != " ")
                return iterator.next()
            }
        }
        var expanded = Array(labels.dropFirst(9))
        for (row, text) in ["7 8 9", "456", "1  2 3"].enumerated() {
            let glyphs = Array(boxes[(row * 3)...(row * 3 + 2)])
            expanded += try split(text, glyphs[0].union(glyphs[2]), glyphs)
        }
        precondition(expanded.count == labels.count)
        try CalculatorLabels.check(expanded, screen: screen, aspect: 0.46)
        let pair = try split("89", boxes[1].union(boxes[2]), [boxes[1], boxes[2]])
        try CalculatorLabels.check([labels[0]] + pair + labels.dropFirst(3), screen: screen, aspect: 0.46)
        let display = try split("77", CGRect(x: 0.74, y: 0.61, width: 0.2, height: 0.1), [])
        precondition(display.count == 1 && display[0].text == "77")

        let row = Array(boxes.prefix(3)), line = boxes[0].union(boxes[2])
        let invalid: [(String, [CGRect])] = [
            ("789", [boxes[0], boxes[1]]), // missing character box
            ("789", [boxes[0], boxes[0], boxes[2]]),
            ("789", [boxes[1], boxes[0], boxes[2]]),
            ("789", [boxes[0], boxes[1], boxes[5]]),
            ("789", [boxes[0], boxes[1], .zero]),
            ("789", [line, line, line]),
            ("789", [boxes[0], boxes[0].offsetBy(dx: 0.03, dy: 0), boxes[2]]),
            ("789", [boxes[0], boxes[1].offsetBy(dx: 0.08, dy: 0), boxes[2]]),
            ("798", row), ("456", row), ("7 9", row), ("7 8+", row), ("７８９", row)
        ]
        for (text, glyphs) in invalid {
            do {
                let parts = try split(text, line, glyphs)
                try CalculatorLabels.check(parts + labels.dropFirst(3), screen: screen, aspect: 0.46)
                preconditionFailure("Ambiguous or misplaced grouped keys accepted")
            } catch is CalculatorAgent.Rejection {}
        }
        do {
            try CalculatorLabels.check(labels + pair, screen: screen, aspect: 0.46)
            preconditionFailure("Duplicate OCR cell accepted")
        } catch is CalculatorAgent.Rejection {}
    }

    static func invalidTransitions() async throws {
        let run = UUID(), firstID = UUID()
        func rejectSecond(_ expected: CalculatorAgent.Rejection?, _ next: () -> PhoneObservation) async throws {
            let agent = CalculatorAgent()
            _ = try await agent.nextAction(for: observation(zero, run: run, id: firstID))
            try await reject(next(), agent: agent, expected: expected)
            // Refusal is terminal, even if a valid replacement frame arrives.
            try await reject(observation(seven, index: 1, run: run), agent: agent, expected: .ended)
        }
        let previous = observation(seven, index: 1, run: run)
        try await rejectSecond(.stale) { previous }
        try await rejectSecond(.sequence) { observation(seven, index: 1, run: run, id: firstID) }
        try await rejectSecond(.sequence) { observation(seven, index: 1, run: UUID()) }
        try await rejectSecond(.sequence) { observation(seven, index: 1, run: run, taps: 0) }
        try await rejectSecond(.geometry) { observation(seven, index: 1, run: run, width: 1079) }
        try await rejectSecond(.display) { observation(zero, index: 1, run: run) }
        let shifted = CalculatorFixture(display: "7", offset: 0.025).png()
        try await rejectSecond(nil) { observation(shifted, index: 1, run: run) }

        for repeatID in [true, false] {
            let agent = CalculatorAgent()
            _ = try await agent.nextAction(for: observation(zero, run: run, id: firstID))
            _ = try await agent.nextAction(for: observation(seven, index: 1, run: run))
            let last = observation(repeatID ? final : seven, index: 2, run: run, id: repeatID ? firstID : UUID())
            try await reject(last, agent: agent, expected: repeatID ? .sequence : .display)
        }
    }

    static func cancellationAndReplay() async throws {
        let cancelled = CalculatorAgent()
        let pending = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await cancelled.nextAction(for: observation(zero))
        }
        do {
            _ = try await pending.value
            preconditionFailure("Cancelled task returned a decision")
        } catch is CancellationError {}
        try await reject(observation(zero), agent: cancelled, expected: .ended)

        let agent = CalculatorAgent(), copy = agent
        let frame = observation(zero)
        let first = Task { try await agent.nextAction(for: frame) }
        let duplicate = Task { try await copy.nextAction(for: frame) }
        var taps = 0
        for pending in [first, duplicate] {
            do {
                let decision = try await pending.value
                if case .tap = decision.action { taps += 1 }
            } catch CalculatorAgent.Rejection.sequence {}
        }
        precondition(taps == 1)
        try await reject(observation(seven, index: 1, run: frame.frame.runID), agent: agent, expected: .ended)
    }

    /// Optional coverage sweep. Never call a transport or retry an input.
    /// Distinguish an OCR refusal from an incorrect or missing decision.
    static func sweep() async throws {
        var stopped = [String]()
        var excluded = 0
        for number in 10...99 {
            guard let plan = CalculatorPlan(String(number)) else {
                precondition([1, 6].contains(number / 10))
                excluded += 1
                continue
            }
            let agent = CalculatorAgent(plan: plan)
            let id = UUID()
            for (step, value) in plan.readings.enumerated() {
                let png = value == "0" ? zero : CalculatorFixture(display: value).png()
                let frame = observation(png, index: step, run: id)
                do {
                    let decision = try await agent.nextAction(for: frame)
                    switch (step, decision.action) {
                    case (0...1, .tap(let x, let y)):
                        let digit = step == 0 ? number / 10 : number % 10
                        let column = digit == 0 ? 1 : (digit - 1) % 3
                        let row = digit == 0 ? 3 : 2 - (digit - 1) / 3
                        precondition(abs(x - (0.148 + 0.235 * Double(column))) < 0.02)
                        precondition(abs(y - (0.557 + 0.108 * Double(row))) < 0.02)
                    case (2, .finish): break
                    default: preconditionFailure("Unexpected action for synthetic target \(number)")
                    }
                } catch let rejection as CalculatorAgent.Rejection {
                    stopped.append("\(number)@\(step):\(rejection)")
                    try await reject(frame, agent: agent, expected: .ended)
                    break
                }
            }
        }
        precondition(excluded == 20)
        print("Synthetic Vision plans: \(70 - stopped.count)/70 completed, \(excluded) blocked before input. Refusals: \(stopped)")
        if !stopped.isEmpty { exit(1) }
    }

    static func main() async throws {
        if CommandLine.arguments.count == 3, ["--first-step", "--live-step"].contains(CommandLine.arguments[1]) {
            await CalculatorReplay.run(target: CommandLine.arguments[2], masked: CommandLine.arguments[1] == "--first-step")
            return
        }
        CalculatorGoalTests.run()
        DigitGlyphsTests.run()
        try CalculatorColumnsTests.run()
        try CalculatorHeaderTests.run()
        if CommandLine.arguments.dropFirst().elementsEqual(["--sweep"]) {
            try await sweep()
            return
        }
        try await successfulRun()
        try await invalidFrames()
        try await invalidScreens()
        for value in ["0", "4", "42", "77"] {
            let bytes = CalculatorFixture(display: value).png()
            let source = CGImageSourceCreateWithData(bytes as CFData, nil)!
            let cg = CGImageSourceCreateImageAtIndex(source, 0, nil)!
            let (screen, keys) = try CalculatorLabels.inspectGlyphs(cg)
            precondition(screen.display == value && keys.count == 10)
        }
        try await rowSafety()
        try labelPolicy()
        try await invalidTransitions()
        try await cancellationAndReplay()
        print("PASS: offline calculator OCR + real runner, verified finish, no retry, geometry, freshness, cancellation and replay")
    }
}
