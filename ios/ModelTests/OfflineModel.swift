#if targetEnvironment(simulator)
import Foundation

// Only the standalone QA binary sees this nested name. The production
// ModelPlanner still builds the request, reads bytes, and validates the plan.
// Its session has no HTTP handler other than this in-process fixture.
extension ModelPlanner {
    enum URLSessionConfiguration {
        static var ephemeral: Foundation.URLSessionConfiguration {
            let settings = Foundation.URLSessionConfiguration.ephemeral
            settings.protocolClasses = [OfflineModel.self]
            return settings
        }
    }
}

final class OfflineModel: URLProtocol, @unchecked Sendable {
    static let prompt = "请记录彩排安排并创建待办，然后查找彩排记录"
    static let marker = "only-in-workspace"
    static let note = "周四彩排"
    static let todo = "准备彩排道具"
    static let responseActions = [
        ["type": "add_note", "text": note],
        ["type": "add_task", "text": todo],
        ["type": "search", "text": "彩排"],
        ["type": "calculate", "expression": "(4+2)*7"]
    ]

    private static let lock = NSLock()
    private static var events: [String] = []
    static var trace: [String] { lock.withLock { events } }

    static func config(_ scenario: String) -> PocketModelConfig {
        PocketModelConfig(endpoint: URL(string: "https://\(scenario).invalid/v1")!,
                          model: "fixture-only", apiKey: "synthetic")
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func stopLoading() {
        if request.url?.host == "pending.invalid" {
            Self.lock.withLock { Self.events.append("transport-cancelled") }
        }
    }

    override func startLoading() {
        guard let url = request.url, let client, let host = url.host,
              host.hasSuffix(".invalid"), url.scheme == "https", url.path == "/v1/chat/completions",
              request.httpMethod == "POST", request.value(forHTTPHeaderField: "Authorization") == "Bearer synthetic",
              Self.isExpectedBody(request) else {
            Self.lock.withLock { Self.events.append("rejected-request") }
            self.client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }

        let scenario = String(host.dropLast(".invalid".count))
        Self.lock.withLock { Self.events.append(scenario) }
        var actions = Self.responseActions
        var status = 200
        switch scenario {
        case "pending": return // No callback until production cancellation reaches stopLoading.
        case "write", "reject", "partial", "background": break
        case "reply": actions = [["type": "finish", "summary": "仅供参考"]]
        case "denied": status = 401
        case "bad-json": break
        case "untrusted": actions.append(["type": "device", "text": "打开地图"])
        case "bad-math": actions.append(["type": "calculate", "expression": "1/0"])
        case "offline":
            client.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        default:
            client.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        do {
            let content = try JSONSerialization.data(withJSONObject: ["actions": actions])
            let message = ["content": String(decoding: content, as: UTF8.self)]
            let choice: [String: Any] = ["message": message, "finish_reason": "stop"]
            var payload = try JSONSerialization.data(withJSONObject: ["choices": [choice]])
            if scenario == "bad-json" { payload = Data("{".utf8) }
            let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil,
                                           headerFields: ["Content-Type": "application/json"])!
            client.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client.urlProtocol(self, didLoad: payload)
            client.urlProtocolDidFinishLoading(self)
        } catch {
            client.urlProtocol(self, didFailWithError: error)
        }
    }

    private static func isExpectedBody(_ request: URLRequest) -> Bool {
        var bytes = request.httpBody ?? Data()
        if bytes.isEmpty, let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 4096)
            while bytes.count < 16_384 {
                let size = stream.read(&buffer, maxLength: buffer.count)
                guard size > 0 else { break }
                bytes.append(contentsOf: buffer.prefix(size))
            }
        }
        guard let body = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
              body["model"] as? String == "fixture-only", body["stream"] as? Bool == false,
              let messages = body["messages"] as? [[String: String]], messages.count == 2,
              messages[0]["role"] == "system",
              messages[1] == ["role": "user", "content": prompt],
              !String(decoding: bytes, as: UTF8.self).contains(marker) else { return false }
        return true
    }
}
#endif
