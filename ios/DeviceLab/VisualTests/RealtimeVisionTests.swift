import Foundation

/// No credentials or network: fake replies are built only after capturing
/// the randomly assigned client turn. Fixtures contain no actual pixels.
enum RealtimeVisionTests {
    private typealias Object = [String: Any]
    private static let jpeg = Data([0xff, 0xd8, 0xff, 0xaa, 0xff, 0xd9])
    private static let output = #"{"action":"finish 42"}"#
    private enum Fault: CaseIterable {
        case none, stall, handshake, protocolError, wrongTurn, wrongResponse, wrongItem, secondItem, audio
        case duplicateEvent, reusedResponse, tool, incomplete, changedText, missingTerminal, extraContent
        case nonObject, empty, duplicateKey, escapedDuplicate, trailing, extraJSON, oversized, deep, hugeMessage
        case wrongIndex, wrongRole, badMetadata, wrongModality, tooManyEvents, alteredPart, staleTurn
    }

    private final class Fake: RealtimeVision.Channel, @unchecked Sendable {
        private let lock = NSLock()
        private var pending: [String] = []
        private var starts = 0, cancelled = false
        private var turns: [String] = []
        private let fault: Fault
        init(_ fault: Fault = .none) { self.fault = fault }

        var sent: Int { lock.withLock { turns.count } }
        var closed: Bool { lock.withLock { cancelled } }
        var started: Int { lock.withLock { starts } }
        func start() {
            lock.withLock {
                starts += 1
                let model = fault == .handshake ? "unexpected" : RealtimeVision.model
                pending.append(#"{"type":"session.created","session":{"type":"realtime","model":"\#(model)"}}"#)
                pending.append(#"{"type":"conversation.created","event_id":"setup","conversation":{"id":"conv"}}"#)
            }
        }
        func cancel() { lock.withLock { cancelled = true } }
        func receive() async throws -> String {
            while true {
                if let next = try lock.withLock({ () throws -> String? in
                    if cancelled { throw URLError(.cancelled) }
                    if pending.isEmpty && fault == .stall { return nil }
                    guard !pending.isEmpty else { throw URLError(.networkConnectionLost) }
                    return pending.removeFirst()
                }) { return next }
                try await Task.sleep(for: .milliseconds(2))
            }
        }
        func send(_ text: String) async throws {
            try lock.withLock {
                let event = try JSONSerialization.jsonObject(with: Data(text.utf8)) as! Object
                let request = event["response"] as! Object
                let metadata = request["metadata"] as! [String: String]
                let turn = metadata["turn"]!
                precondition(UUID(uuidString: turn) != nil && !turns.contains(turn) && !cancelled)
                precondition(event["type"] as? String == "response.create" && event["event_id"] as? String == turn)
                precondition(request["conversation"] as? String == "none")
                precondition(request["output_modalities"] as? [String] == ["text"])
                precondition(request["tool_choice"] as? String == "none" && (request["tools"] as! [Object]).isEmpty)
                let input = request["input"] as! [Object]
                precondition(input.count == 1 && input[0]["role"] as? String == "user")
                let parts = input[0]["content"] as! [[String: String]]
                precondition(parts == [["type":"input_text", "text":"frame \(turns.count)"],
                                       ["type":"input_image", "image_url":"data:image/jpeg;base64," + jpeg.base64EncodedString()]])
                turns.append(turn)
                if fault == .stall { return }
                pending.append(contentsOf: try reply(turn: turn))
            }
        }

        private func reply(turn: String) throws -> [String] {
            var answer = output
            switch fault {
            case .nonObject: answer = "[]"
            case .empty: answer = "{}"
            case .duplicateKey: answer = #"{"a":1,"a":2}"#
            case .escapedDuplicate: answer = #"{"a":1,"\u0061":2}"#
            case .trailing: answer = #"{"action":"tap",}"#
            case .extraJSON: answer += "{}"
            case .oversized: answer += String(repeating: " ", count: 4096)
            case .deep: answer = String(repeating: "{\"a\":", count: 21) + "1" + String(repeating: "}", count: 21)
            case .hugeMessage: return [String(repeating: " ", count: 65_537)]
            case .protocolError: return [#"{"type":"error","event_id":"e1","error":{"message":"sensitive"}}"#]
            default: break
            }
            let id = fault == .reusedResponse ? "old" : "r\(turns.count)"
            var events = [Object]()
            func add(_ type: String, _ values: Object) {
                var event = values
                event["type"] = type
                event["event_id"] = fault == .duplicateEvent ? "same" : "e\(events.count)"
                events.append(event)
            }
            for _ in 0..<(fault == .tooManyEvents ? 605 : 1) {
                add("rate_limits.updated", ["rate_limits":[]])
            }
            let channel = fault == .staleTurn ? turns[0] : turn
            var response: Object = [
                "id":id, "metadata":["turn":channel], "conversation_id": NSNull(), "status":"in_progress",
                "output_modalities":[fault == .wrongModality ? "audio" : "text"], "output":[]
            ]
            add("response.created", ["response":response])
            var item: Object = ["id":"msg", "status":"in_progress", "type":fault == .tool ? "function_call" : "message",
                                "role":fault == .wrongRole ? "user" : "assistant", "content":[]]
            add("response.output_item.added", ["response_id":id, "output_index":0, "item":item])
            let base: Object = ["response_id":id, "item_id":"msg", "content_index":0, "output_index":0]
            var piece = base
            piece["part"] = ["type":"text", "text":""]
            add("response.content_part.added", piece)
            for delta in [String(answer.prefix(1)), String(answer.dropFirst())] {
                var value = base
                value["delta"] = delta
                if fault == .wrongResponse { value["response_id"] = "other" }
                if fault == .wrongItem { value["item_id"] = "other" }
                if fault == .wrongIndex { value["content_index"] = false }
                add(fault == .audio ? "response.output_audio.delta" : "response.output_text.delta", value)
            }

            var done = base
            done["text"] = fault == .changedText ? answer + " " : answer
            add("response.output_text.done", done)
            piece["part"] = ["type":"output_text", "text":fault == .alteredPart ? "different" : answer]
            add("response.content_part.done", piece)
            let part = ["type":"output_text", "text":answer]
            item["content"] = fault == .extraContent ? [part, part] : [part]
            item["status"] = "completed"
            add("response.output_item.done", ["response_id":id, "output_index":0, "item":item])
            response["status"] = fault == .incomplete ? "incomplete" : "completed"
            response["output"] = fault == .secondItem ? [item, item] : [item]
            if fault == .wrongTurn { response["metadata"] = ["turn":"old"] }
            if fault == .badMetadata { response["metadata"] = nil }
            if fault != .missingTerminal { add("response.done", ["response":response]) }
            return try events.map {
                String(decoding: try JSONSerialization.data(withJSONObject: $0), as: UTF8.self)
            }
        }
    }

    private static func refused(_ vision: RealtimeVision, _ fake: Fake, _ expected: RealtimeVision.Failure,
                                jpeg: Data = jpeg, prompt: String? = nil) async {
        do {
            _ = try await vision.respond(jpeg: jpeg, prompt: prompt ?? "frame \(fake.sent)")
            preconditionFailure("Accepted invalid request or response")
        } catch let error as RealtimeVision.Failure {
            precondition(error == expected, "Unexpected refusal: \(error) instead of \(expected)")
        } catch { preconditionFailure("Raw error escaped") }
    }

    static func run() async throws {
        for invalid in ["", "not-a-secret-value", "sk-too-short", "sk-synthetic\r\ninvalid",
                        "sk-中文无效测试", "sk-" + String(repeating: "a", count: 510)] {
            do { _ = try RealtimeVision(apiKey: invalid); preconditionFailure("Unexpected key") }
            catch RealtimeVision.Failure.invalidKey {}
        }
        let invalidInputs: [(Data, String)] = [
            (Data(), "frame 0"), (Data([0xff,0xd8,0xff,1,2]), "frame 0"),
            (jpeg + Data(repeating: 0, count: 1_572_864), "frame 0"), (jpeg, "  "),
            (jpeg, String(repeating: "a", count: 8193))
        ]
        for (bytes, prompt) in invalidInputs {
            let fake = Fake()
            await refused(RealtimeVision(channel: fake), fake, .invalidInput, jpeg: bytes, prompt: prompt)
            precondition(fake.closed && fake.sent == 0 && fake.started == 0)
        }
        for fault in Fault.allCases {
            let fake = Fake(fault)
            let vision = RealtimeVision(channel: fake, timeout: fault == .stall ? .milliseconds(60) : .seconds(3))
            if fault == .none || fault == .staleTurn || fault == .reusedResponse {
                for i in 0..<(fault == .none ? 8 : 1) {
                    let reply = try await vision.respond(jpeg: jpeg, prompt: "frame \(i)")
                    precondition(reply == output)
                }
            }
            let expected: RealtimeVision.Failure
            switch fault {
            case .none: expected = .closed
            case .stall: expected = .timeout
            case .missingTerminal: expected = .transport
            default: expected = .protocolViolation
            }
            await refused(vision, fake, expected)
            precondition(fake.closed && fake.started == 1)
            let before = fake.sent
            await refused(vision, fake, .closed)
            precondition(before == fake.sent && (fault != .none || before == 8))
        }

        for cancel in [true, false] {
            let fake = Fake(.stall)
            let vision = RealtimeVision(channel: fake)
            let job = Task { try await vision.respond(jpeg: jpeg, prompt: "frame 0") }
            for _ in 0..<200 where fake.sent == 0 { try await Task.sleep(for: .milliseconds(2)) }
            precondition(fake.sent == 1)
            await refused(vision, fake, .busy)
            if cancel { job.cancel() } else { await vision.close() }
            do { _ = try await job.value; preconditionFailure("Late response") }
            catch is CancellationError { precondition(cancel) }
            catch RealtimeVision.Failure.closed { precondition(!cancel) }
            precondition(fake.closed && fake.sent == 1)
            await vision.close()
        }
        print("PASS: \(Fault.allCases.count) offline Realtime protocol scenarios, key/frame limits, cancellation and explicit close")
    }
}

#if OPENPOCKET_STANDALONE_REALTIME_CHECK
@main
private enum RunRealtimeVision {
    static func main() async throws { try await RealtimeVisionTests.run() }
}
#endif
