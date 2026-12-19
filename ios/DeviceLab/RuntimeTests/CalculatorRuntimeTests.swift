import CellUse
import CellUseRuntime
import CoreGraphics
import DeviceHubClient
import DeviceHubCore
import Foundation
import ImageIO
import Testing

/// Only the image source and the device's command receiver are synthetic.
/// The frame relay, PNG encoder, OCR policy, runner and input adapter are real.
@MainActor
private final class CalculatorSession {
    private enum Failure: Error { case noAcknowledgement }
    private let frames = AsyncStream<RemoteDisplayFrame>.makeStream()
    private let session: DeviceSession
    private let feed = CalculatorFeed()
    private var duringDecision: CGImage?
    private var relay: Task<Void, Never>?
    private var received = 0
    private var sequence: UInt64 = 0
    private let visual: Bool
    private let limits: PhoneActionRunner.Configuration
    private(set) var ended = 0
    private(set) var commands: [DeviceCommand] = []
    let runtime: CellUseRuntime

    init(agent: any PhoneAgent = CalculatorAgent(), rejectDelivery: Bool = false,
         runID: UUID = UUID(), visualGoal: VisualGoal? = nil) {
        visual = visualGoal != nil
        limits = visualGoal.map { VisualAgent.limits(for: $0) } ?? CalculatorAgent.limits
        let receiver = Receiver(rejectDelivery: rejectDelivery)
        session = DeviceSession(
            id: DeviceSessionID(rawValue: UUID()),
            device: DeviceSummary(id: DeviceID(rawValue: "synthetic"), name: "Fixture", productType: "Fixture",
                                  operatingSystemVersion: nil, pairingState: .paired, reachability: .reachable),
            events: AsyncThrowingStream { $0.finish() }, frames: frames.stream,
            command: { try await receiver.send($0) }, disconnect: {}
        )
        runtime = CellUseRuntime(runID: runID, session: session,
                                 agent: agent, configuration: limits)
        receiver.onCommand = { [weak self] in self?.commands.append($0) }
        runtime.onEnded = { [weak self] in self?.ended += 1 }
        relay = Task { [weak self, session] in
            var gate = LiveFrameGate()
            for await frame in session.frames {
                guard let self else { return }
                if visual && gate.admit(frame, session: session.id.rawValue) != .accept {
                    Issue.record("Expected a live frame")
                    return
                }
                feed.receive(frame, inputReady: true, into: runtime)
                if let image = duringDecision, runtime.snapshot.status == .deciding {
                    // Same MainActor turn, before the runtime's async agent can
                    // issue a command. Stamp this separately decoded sample now.
                    duringDecision = nil
                    feed.receive(sample(image), inputReady: true, into: runtime)
                }
                received += 1
            }
        }
    }

    @MainActor
    private final class Receiver {
        var onCommand: ((DeviceCommand) -> Void)?
        let rejectDelivery: Bool
        init(rejectDelivery: Bool) { self.rejectDelivery = rejectDelivery }
        func send(_ command: DeviceCommand) throws {
            onCommand?(command)
            if rejectDelivery, case .tap = command { throw Failure.noAcknowledgement }
        }
    }

    private func waitFor(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(6))
        while !condition(), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(condition(), "Timed out: \(runtime.snapshot.status), \(runtime.snapshot.stopReason ?? "-")")
    }

    private func image(_ display: String) throws -> CGImage {
        let data = visual ? VisualFrameTests.png(display) : CalculatorFixture(display: display).png()
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        return try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    }

    private func sample(_ image: CGImage) -> RemoteDisplayFrame {
        if visual {
            sequence += 1
            let value = FrameMetadata(generation: SessionGeneration(rawValue: session.id.rawValue),
                                      sequenceNumber: sequence, receivedAt: Date(),
                                      pixelSize: PixelSize(width: image.width, height: image.height),
                                      orientation: .portrait)
            return RemoteDisplayFrame(metadata: .videoFrame(value), image: image)
        }
        let metadata = ScreenshotMetadata(
            generation: SessionGeneration(rawValue: session.id.rawValue), receivedAt: Date(),
            pixelSize: PixelSize(width: image.width, height: image.height), orientation: .portrait
        )
        return RemoteDisplayFrame(metadata: .screenshot(metadata), image: image)
    }

    /// A new timestamp per sample matters: the production runner requires
    /// two fresh frames at each of the three display states.
    func present(_ display: String, duringDecision nextDisplay: String? = nil) async throws {
        let base = try image(display)
        if let nextDisplay { duringDecision = try image(nextDisplay) }
        for _ in 0..<limits.requiredFrames {
            let next = received + 1
            frames.continuation.yield(sample(base))
            try await waitFor { received == next }
        }
        try #require(duringDecision == nil, "Never reached the decision window")
        try await waitFor { runtime.snapshot.status != .deciding && runtime.snapshot.status != .delivering }
    }

    func exercise(_ body: () async throws -> Void) async throws {
        runtime.start()
        do {
            try await Task.sleep(for: .seconds(limits.initialDelay))
            try await body()
        } catch {
            await close()
            throw error
        }
        await close()
    }

    private func close() async {
        frames.continuation.finish()
        runtime.cancel("fixtureFinished", notify: false)
        relay?.cancel()
        await session.disconnect()
        await relay?.value
    }
}

@Test func onlyDecodedVideoAfterHandshake() throws {
    let data = VisualFrameTests.png("0")
    let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
    let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    let id = UUID(), generation = SessionGeneration(rawValue: id), now = Date()
    let size = PixelSize(width: image.width, height: image.height)
    let photo = ScreenshotMetadata(generation: generation, receivedAt: now, pixelSize: size, orientation: .portrait)
    let still = RemoteDisplayFrame(metadata: .screenshot(photo), image: image)
    func frame(_ seq: UInt64, _ seconds: Double = 0) -> RemoteDisplayFrame {
        let video = FrameMetadata(generation: generation, sequenceNumber: seq, receivedAt: now.addingTimeInterval(seconds),
                                  pixelSize: size, orientation: .portrait)
        return RemoteDisplayFrame(metadata: .videoFrame(video), image: image)
    }
    var gate = LiveFrameGate()
    #expect(gate.admit(still, session: id, now: now) == .skip)
    #expect(gate.admit(frame(1), session: UUID(), now: now) == .reject)
    #expect(gate.admit(frame(1, -1.51), session: id, now: now) == .reject)
    #expect(gate.admit(frame(0, -1.5), session: id, now: now) == .accept)
    #expect(gate.admit(frame(1), session: id, now: now) == .accept)
    #expect(gate.admit(frame(1), session: id, now: now) == .reject)
    #expect(gate.admit(frame(2, -0.1), session: id, now: now) == .reject)
    #expect(gate.admit(frame(4), session: id, now: now) == .accept)
    #expect(gate.admit(still, session: id, now: now) == .reject)
}

private actor MemoryVision: VisualResponder {
    private(set) var frames = Set<Data>()
    private(set) var closed = false
    var answers = ["tap 9 618 557 0", "tap - 853 665 9", "tap 4 148 665 9-", "tap = 853 881 9-4", "finish 5"]

    func respond(jpeg: Data, prompt: String) async throws -> String {
        try #require(!closed && !answers.isEmpty && jpeg.starts(with: [0xff, 0xd8]))
        #expect(frames.insert(jpeg).inserted)
        if answers.count == 1 { #expect(!prompt.contains("9-4")) }
        return "{\"action\":\"\(answers.removeFirst())\"}"
    }
    func close() async { closed = true }
}

@Test(arguments: [false, true]) @MainActor
func visualModelFeedsNativeRuntimeAndStopsOnChange(changed: Bool) async throws {
    let goal = try #require(VisualGoal.parse("9-4"))
    let id = UUID(), client = MemoryVision()
    let agent = VisualAgent(runID: id, goal: goal, client: client)
    let fixture = CalculatorSession(agent: agent, runID: id, visualGoal: goal)
    try await fixture.exercise {
        if changed {
            try await fixture.present("0", duringDecision: "9")
            #expect(fixture.runtime.snapshot.stopReason == "screenChangedDuringDecision")
            #expect(fixture.commands.isEmpty && fixture.ended == 1)
            return
        }
        let coordinates = [(618,557), (853,665), (148,665), (853,881)]
        for (i, reading) in goal.readings.enumerated() {
            try await fixture.present(reading)
            guard i < coordinates.count else { break }
            try #require(fixture.commands.count == i + 1)
            guard case .tap(let point) = fixture.commands[i] else {
                Issue.record("Only a validated model tap can reach the receiver")
                return
            }
            #expect(abs(point.x - Double(coordinates[i].0) * 1.08) < 0.01)
            #expect(abs(point.y - Double(coordinates[i].1) * 2.34) < 0.01)
            #expect(!VisualAgent.verified(fixture.runtime.snapshot, goal: goal))
            try await Task.sleep(for: .seconds(VisualAgent.limits(for: goal).afterTapDelay))
        }
        #expect(VisualAgent.verified(fixture.runtime.snapshot, goal: goal))
        #expect(fixture.commands.count == 4 && fixture.ended == 1)
        #expect(await client.frames.count == 5)
        #expect(await client.closed)
    }
}

@Test(arguments: ["7", "0"]) @MainActor
func calculatorRechecksSameSizeFramesDuringDecision(newDisplay: String) async throws {
    let fixture = CalculatorSession()
    try await fixture.exercise {
        try await fixture.present("0", duringDecision: newDisplay)
        let result = fixture.runtime.snapshot
        #expect(result.observations.count == 1)
        if newDisplay == "7" {
            #expect(result.status == .stopped)
            #expect(result.stopReason == "screenChangedDuringDecision")
            #expect(result.inputs.isEmpty)
            try await fixture.present("0")
            #expect(fixture.commands.isEmpty && fixture.ended == 1)
        } else {
            #expect(result.status == .observing)
            #expect(result.stopReason == nil)
            #expect(result.acceptedTapCount == 1)
            #expect(fixture.commands.count == 1 && fixture.ended == 0)
            for display in ["7", "77"] {
                try await Task.sleep(for: .seconds(CalculatorAgent.limits.afterTapDelay))
                try await fixture.present(display, duringDecision: display)
            }
            #expect(CalculatorAgent.verified(fixture.runtime.snapshot))
            #expect(fixture.commands.count == 2 && fixture.ended == 1)
        }
    }
}

@Test(arguments: ["77", "78", "80", "70", "42"]) @MainActor
func calculatorProducesTwoNativeTapsAndRequiresFinalFrame(target: String) async throws {
    // Expected normalized key centers come from the synthetic keyboard, not the agent.
    let keys: [Character: (x: Double, y: Double)] = [
        "7": (0.148, 0.557), "8": (0.383, 0.557), "4": (0.148, 0.665),
        "2": (0.383, 0.773), "0": (0.383, 0.881)
    ]
    let plan = try #require(CalculatorPlan(target))
    let fixture = target == "77" ? CalculatorSession() : CalculatorSession(agent: CalculatorAgent(plan: plan))
    let runtime = fixture.runtime
    try await fixture.exercise {
        for (i, digit) in target.enumerated() {
            let expected = try #require(keys[digit])
            try await fixture.present(i == 0 ? "0" : String(target.prefix(i)))
            try #require(fixture.commands.count == i + 1)
            guard case .tap(let point) = fixture.commands[i] else {
                Issue.record("Unexpected non-tap input")
                return
            }
            print("Synthetic \(CalculatorFixture.width)×\(CalculatorFixture.height) tap \(i + 1): \(point.x), \(point.y)")
            #expect(abs(point.x / Double(CalculatorFixture.width) - expected.x) < 0.02)
            #expect(abs(point.y / Double(CalculatorFixture.height) - expected.y) < 0.02)
            #expect(runtime.snapshot.acceptedTapCount == i + 1)
            #expect(!CalculatorAgent.verified(runtime.snapshot))
            #expect(fixture.ended == 0)
            try await Task.sleep(for: .seconds(CalculatorAgent.limits.afterTapDelay))
        }
        if target != "77" { #expect(fixture.commands[0] != fixture.commands[1]) }
        try await fixture.present(target)
        #expect(CalculatorAgent.verified(runtime.snapshot))
        #expect(runtime.snapshot.observations.allSatisfy { ($0.screenshotBytes ?? 0) > 0 })
        #expect(runtime.snapshot.status == .completed)
        try await fixture.present("0")
        #expect(fixture.ended == 1 && fixture.commands.count == 2)
    }
}

@Test(arguments: ["0", "77"]) @MainActor
func calculatorStopsAfterWrongIntermediateOrFinalReadout(wrongDisplay: String) async throws {
    let plan = try #require(CalculatorPlan("70"))
    let fixture = CalculatorSession(agent: CalculatorAgent(plan: plan))
    try await fixture.exercise {
        // An unchanged 0 must prevent the second tap. The old fixed target 77
        // must not count as success after a plan that requested 70.
        let validPrefix = wrongDisplay == "0" ? ["0"] : ["0", "7"]
        for (i, display) in validPrefix.enumerated() {
            try await fixture.present(display)
            try #require(fixture.runtime.snapshot.acceptedTapCount == i + 1)
            try await Task.sleep(for: .seconds(CalculatorAgent.limits.afterTapDelay))
        }
        try await fixture.present(wrongDisplay)
        let result = fixture.runtime.snapshot
        #expect(result.status == .stopped)
        #expect(result.stopReason == "agentFailed")
        #expect(!CalculatorAgent.verified(result))
        #expect(result.observations.count == validPrefix.count + 1)
        #expect(result.acceptedTapCount == validPrefix.count)
        try await fixture.present(wrongDisplay == "0" ? "7" : "70")
        #expect(fixture.ended == 1 && fixture.commands.count == validPrefix.count)
        #expect(fixture.runtime.snapshot.status == .stopped)
    }
}

@Test @MainActor
func calculatorRejectsWrongFirstReadoutBeforeAnyCommand() async throws {
    let fixture = CalculatorSession()
    try await fixture.exercise {
        try await fixture.present("7")
        #expect(fixture.runtime.snapshot.stopReason == "agentFailed")
        try await fixture.present("0")
        #expect(fixture.runtime.snapshot.status == .stopped)
        #expect(fixture.ended == 1 && fixture.commands.isEmpty)
    }
}

@Test @MainActor
func calculatorRejectsUncertainDeliveryWithoutRetry() async throws {
    let fixture = CalculatorSession(rejectDelivery: true)
    try await fixture.exercise {
        try await fixture.present("0")
        #expect(fixture.runtime.snapshot.stopReason == "deliveryUncertainNoRetry")
        try await fixture.present("7")
        #expect(fixture.runtime.snapshot.acceptedInputCount == 0)
        #expect(!CalculatorAgent.verified(fixture.runtime.snapshot))
        // On uncertain delivery, the adapter must release input, never tap again.
        #expect(fixture.ended == 1)
        try #require(fixture.commands.count == 2)
        guard case .tap = fixture.commands[0] else {
            Issue.record("Expected one attempted tap")
            return
        }
        #expect(fixture.commands[1] == .releaseAllInput)
    }
}
