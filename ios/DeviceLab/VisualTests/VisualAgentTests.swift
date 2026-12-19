import CellUse
import Foundation

@main
enum VisualAgentTests {
    actor Model: VisualResponder {
        var closed = false
        var prompts = [String]()
        var images = Set<Data>()
        var replies: [String]
        let delay: Bool

        init(_ replies: [String], delay: Bool = false) {
            self.replies = replies
            self.delay = delay
        }

        func respond(jpeg: Data, prompt: String) async throws -> String {
            precondition(!closed && !replies.isEmpty && jpeg.prefix(2) == Data([0xff, 0xd8]))
            prompts.append(prompt)
            images.insert(jpeg)
            if delay { try await Task.sleep(for: .milliseconds(200)) }
            return replies.removeFirst()
        }

        func close() async { closed = true }
    }

    static func frame(_ image: Data, run: UUID, step: Int, accepted: Int? = nil,
                      id: UUID = UUID(), age: Double = 0) -> PhoneObservation {
        let frame = PhoneFrame(id: id, runID: run, width: 1080, height: 2340,
                               capturedAt: ProcessInfo.processInfo.systemUptime - age)
        return PhoneObservation(frame: frame, screenshotPNG: image, decisionIndex: step,
                                acceptedTapCount: accepted ?? step)
    }

    static func main() async throws {
        if CommandLine.arguments.count == 2 {
            // Explicit opt-in offline replay. No socket, OCR, image output or file logging.
            let data = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
            guard data.count >= 24 else { throw VisualFrame.Failure.input }
            let w = data[16..<20].reduce(0) { $0 * 256 + Int($1) }
            let h = data[20..<24].reduce(0) { $0 * 256 + Int($1) }
            do {
                let frame = try VisualFrame(png: data, width: w, height: h)
                var valid = 0
                for (r, keys) in ["   /", "789*", "456-", "123+", " 0 ="].enumerated() {
                    for (c, key) in keys.enumerated() where key != " " {
                        if frame.permits(key: String(key), x: 0.148 + 0.235 * Double(c), y: 0.448 + 0.108 * Double(r)) {
                            valid += 1
                        }
                    }
                }
                print("Offline input \(w)x\(h): admitted. Redacted JPEG: \(frame.jpeg.count) bytes in memory, \(valid)/15 candidate centers passed.")
                guard valid == 15 else { exit(1) }
            } catch {
                print("Offline frame rejected: \(error)")
                exit(1)
            }
            return
        }
        VisualGoalTests.run()
        try VisualFrameTests.run()
        try await RealtimeVisionTests.run()
        let goal = VisualGoal.parse("18+5")!
        let id = UUID()
        let replies = ["tap 1 148 773 0", "tap 8 383 557 1", "tap + 853 773 18",
                       "tap 5 383 665 18+", "tap = 853 881 18+5", "finish 23"].map { "{\"action\":\"\($0)\"}" }
        let channel = Model(replies)
        let agent = VisualAgent(runID: id, goal: goal, client: channel)
        let images = goal.readings.map { VisualFrameTests.png($0) }
        for i in images.indices {
            let observation = frame(images[i], run: id, step: i)
            let decision = try await agent.nextAction(for: observation)
            precondition(decision.runID == id && decision.observationID == observation.frame.id)
            precondition(decision.action.kind == (i == goal.keys.count ? "finish" : "tap"))
        }
        let prompts = await channel.prompts
        let count = await channel.images.count
        let closed = await channel.closed
        precondition(closed && count == images.count && prompts.count == images.count)
        precondition(prompts.dropLast().allSatisfy { $0.contains(goal.instruction) })
        precondition(!prompts.last!.contains("23") && !prompts.last!.contains("18+5"))
        let picture = try VisualFrame(png: images[0], width: 1080, height: 2340)
        for invalid in ["tap 1 148 773 4", "tap 2 383 773 0", "tap 1 800 112 0",
                        "tap 1 148 773 0;tap 1 148 773 0", "finish 23", "tap 1 -1 773 0",
                        "tap 1 148 773 0\",\"action\":\"tap 1 148 773 0", "tap 1 148 773 00",
                        "tap 1 148 773 0\",\"other\":\"true", "swipe", "tap 1 148 773 0\n"] {
            let raw = "{\"action\":\"\(invalid)\"}"
            precondition((try? VisualAgent.decode(raw, for: goal, index: 0, picture: picture)) == nil)
        }
        for raw in ["{\"action\":\"finish 22\"}", replies[0], "23"] {
            precondition((try? VisualAgent.decode(raw, for: goal, index: 5, picture: picture)) == nil)
        }
        for bad in 0..<5 {
            let probe = Model(replies)
            let guarded = VisualAgent(runID: id, goal: goal, client: probe)
            let invalid = frame(bad == 0 ? Data() : images[0], run: bad == 1 ? UUID() : id,
                                step: bad == 2 ? 1 : 0, accepted: bad == 3 ? 4 : 0, age: bad == 4 ? 3 : 0)
            if let _ = try? await guarded.nextAction(for: invalid) { preconditionFailure("Unsafe frame admitted") }
            let requests = await probe.prompts
            precondition(requests.isEmpty)
        }
        let late = Model(replies, delay: true)
        let delayed = VisualAgent(runID: id, goal: goal, client: late)
        let task = Task { try await delayed.nextAction(for: frame(images[0], run: id, step: 0)) }
        try await Task.sleep(for: .milliseconds(40))
        await delayed.stop()
        if let _ = try? await task.value { preconditionFailure("Late decision accepted") }
        let replay = Model(replies)
        let once = VisualAgent(runID: id, goal: goal, client: replay)
        let token = UUID()
        _ = try await once.nextAction(for: frame(images[0], run: id, step: 0, id: token))
        if let _ = try? await once.nextAction(for: frame(images[1], run: id, step: 1, id: token)) {
            preconditionFailure("Frame replay accepted")
        }
        let sends = await replay.prompts
        precondition(sends.count == 1)
        let unmoved = Model(replies)
        let noEffect = VisualAgent(runID: id, goal: goal, client: unmoved)
        _ = try await noEffect.nextAction(for: frame(images[0], run: id, step: 0))
        do {
            _ = try await noEffect.nextAction(for: frame(images[0], run: id, step: 1))
            preconditionFailure("ACK without visible effect must stop")
        } catch VisualAgent.Failure.changed {}
        let oldImageRequests = await unmoved.prompts
        precondition(oldImageRequests.count == 1)
        print("PASS: image-bound visual decisions, independent result readback, rejection before upload, late replies and replay")
    }
}
