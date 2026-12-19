import CellUse
import CellUseRuntime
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
    private var relay: Task<Void, Never>?
    private var received = 0
    private(set) var ended = 0
    private(set) var commands: [DeviceCommand] = []
    let runtime: CellUseRuntime

    init(rejectDelivery: Bool = false) {
        let receiver = Receiver(rejectDelivery: rejectDelivery)
        session = DeviceSession(
            id: DeviceSessionID(rawValue: UUID()),
            device: DeviceSummary(id: DeviceID(rawValue: "synthetic"), name: "Fixture", productType: "Fixture",
                                  operatingSystemVersion: nil, pairingState: .paired, reachability: .reachable),
            events: AsyncThrowingStream { $0.finish() }, frames: frames.stream,
            command: { try await receiver.send($0) }, disconnect: {}
        )
        runtime = CellUseRuntime(runID: UUID(), session: session,
                                 agent: CalculatorAgent(), configuration: CalculatorAgent.limits)
        receiver.onCommand = { [weak self] in self?.commands.append($0) }
        runtime.onEnded = { [weak self] in self?.ended += 1 }
        relay = Task { [weak self, session] in
            for await frame in session.frames {
                guard let self else { return }
                runtime.receive(frame, inputReady: true)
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

    /// A new timestamp per sample matters: the production runner requires
    /// two fresh frames at each of the three display states.
    func present(_ display: String) async throws {
        let data = CalculatorFixture(display: display).png()
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        for _ in 0..<CalculatorAgent.limits.requiredFrames {
            let next = received + 1
            let metadata = ScreenshotMetadata(
                generation: SessionGeneration(rawValue: session.id.rawValue), receivedAt: Date(),
                pixelSize: PixelSize(width: image.width, height: image.height), orientation: .portrait
            )
            frames.continuation.yield(RemoteDisplayFrame(metadata: .screenshot(metadata), image: image))
            try await waitFor { received == next }
        }
        try await waitFor { runtime.snapshot.status != .deciding && runtime.snapshot.status != .delivering }
    }

    func exercise(_ body: () async throws -> Void) async throws {
        runtime.start()
        do {
            try await Task.sleep(for: .seconds(CalculatorAgent.limits.initialDelay))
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

@Test @MainActor
func calculatorProducesTwoNativeTapsAndRequiresFinalFrame() async throws {
    let fixture = CalculatorSession()
    let runtime = fixture.runtime
    try await fixture.exercise {
        for (i, display) in ["0", "7"].enumerated() {
            try await fixture.present(display)
            try #require(fixture.commands.count == i + 1)
            guard case .tap(let point) = fixture.commands[i] else {
                Issue.record("Unexpected non-tap input")
                return
            }
            print("Synthetic \(CalculatorFixture.width)×\(CalculatorFixture.height) tap \(i + 1): \(point.x), \(point.y)")
            #expect(abs(point.x / Double(CalculatorFixture.width) - 0.148) < 0.02)
            #expect(abs(point.y / Double(CalculatorFixture.height) - 0.557) < 0.02)
            #expect(runtime.snapshot.acceptedTapCount == i + 1)
            #expect(!CalculatorAgent.verified(runtime.snapshot))
            #expect(fixture.ended == 0)
            try await Task.sleep(for: .seconds(CalculatorAgent.limits.afterTapDelay))
        }
        try await fixture.present("77")
        #expect(CalculatorAgent.verified(runtime.snapshot))
        #expect(runtime.snapshot.observations.allSatisfy { ($0.screenshotBytes ?? 0) > 0 })
        #expect(runtime.snapshot.status == .completed)
        try await fixture.present("0")
        #expect(fixture.ended == 1 && fixture.commands.count == 2)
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
