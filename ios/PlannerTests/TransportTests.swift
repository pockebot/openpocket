import Foundation

// Host-only test executable. Shadow the configuration factory only inside
// ModelPlanner, leaving the production session, redirect delegate and byte
// reader intact. Never register a process-wide protocol or contact a server.
extension ModelPlanner {
    enum URLSessionConfiguration {
        static var ephemeral: Foundation.URLSessionConfiguration {
            let config = Foundation.URLSessionConfiguration.ephemeral
            config.protocolClasses = [OfflineProtocol.self]
            return config
        }
    }
}

private final class OfflineProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    private static var events: [String] = []
    static var history: [String] { lock.withLock { events } }

    // Catch even unexpected requests (including any attempted redirect).
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func stopLoading() {
        if request.url?.host == "cancel.invalid" {
            Self.lock.withLock { Self.events.append("cancelled") }
        }
    }

    override func startLoading() {
        guard let url = request.url, let host = url.host, let client else {
            preconditionFailure("Expected an intercepted request")
        }
        Self.lock.withLock { Self.events.append(host) }
        precondition(host != "redirect-target.invalid", "Redirect was followed")
        precondition(url.scheme == "https" && url.path == "/v1/chat/completions")
        precondition(request.httpMethod == "POST")
        if host.hasPrefix("control") {
            precondition(request.value(forHTTPHeaderField: "Authorization") == nil)
        } else {
            precondition(request.value(forHTTPHeaderField: "Authorization") == "Bearer synthetic-key")
        }
        if host == "cancel.invalid" { return } // Leave the request in flight until cancelled.
        if host == "redirect.invalid" || host == "control.invalid" {
            var next = request
            let target = host == "control.invalid" ? "control-target" : "redirect-target"
            next.url = URL(string: "https://\(target).invalid/v1/chat/completions")!
            let redirect = HTTPURLResponse(url: url, statusCode: 307, httpVersion: nil,
                                           headerFields: ["Location": next.url!.absoluteString])!
            client.urlProtocol(self, wasRedirectedTo: next, redirectResponse: redirect)
            // If the delegate declines, deliver the original 307 as its response.
            client.urlProtocol(self, didReceive: redirect, cacheStoragePolicy: .notAllowed)
            client.urlProtocolDidFinishLoading(self)
            return
        }

        let status = host == "denied.invalid" ? 401 : 200
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil,
                                       headerFields: ["Content-Type": "application/json"])!
        client.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        var data = Data(#"{"choices":[{"finish_reason":"stop","message":{"content":"{\"actions\":[{\"type\":\"finish\",\"summary\":\"ok\"}]}"}}]}"#.utf8)
        switch host {
        case "success.invalid", "denied.invalid", "control-target.invalid": break
        case "schema.invalid": data = Data(#"{"choices":[{"message":{"content":42}}]}"#.utf8)
        case "limit.invalid", "oversize.invalid":
            // Whitespace keeps the JSON valid, so only the streaming cap can reject it.
            data.append(Data(repeating: 0x20, count: 128 * 1024 - data.count))
        default: preconditionFailure("Unexpected destination")
        }
        client.urlProtocol(self, didLoad: data)
        if host == "oversize.invalid" { client.urlProtocol(self, didLoad: Data([0x20])) }
        client.urlProtocolDidFinishLoading(self)
    }
}

@main
enum TransportTests {
    static func plan(_ scenario: String) async throws -> [PocketAction] {
        let config = PocketModelConfig(endpoint: URL(string: "https://\(scenario).invalid/v1")!,
                                       model: "test-model", apiKey: "synthetic-key")
        return try await ModelPlanner.plan("Synthetic prompt", using: config)
    }

    static func waitFor(_ event: String) async throws {
        for _ in 0..<300 {
            if OfflineProtocol.history.contains(event) { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        preconditionFailure("Timed out waiting for \(event)")
    }

    static func main() async throws {
        for host in ["success", "limit"] {
            let actions = try await plan(host)
            precondition(actions == [.answer("ok")])
        }
        for host in ["schema", "oversize"] {
            do {
                _ = try await plan(host)
                preconditionFailure("Accepted \(host) response")
            } catch PlanError.badPlan {}
        }
        do {
            _ = try await plan("denied")
            preconditionFailure("Accepted unauthorized response")
        } catch PlanError.http(401) {}
        // Demonstrate that the mock really redirects a normal URLSession.
        // The control request has no credentials, even synthetic ones.
        let control = URLSession(configuration: ModelPlanner.URLSessionConfiguration.ephemeral)
        defer { control.invalidateAndCancel() }
        var request = URLRequest(url: URL(string: "https://control.invalid/v1/chat/completions")!)
        request.httpMethod = "POST"
        let (_, response) = try await control.data(for: request)
        precondition(response.url?.host == "control-target.invalid")
        do {
            _ = try await plan("redirect")
            preconditionFailure("Accepted redirect")
        } catch PlanError.http(307) {}

        let pending = Task { try await plan("cancel") }
        try await waitFor("cancel.invalid")
        pending.cancel()
        try await waitFor("cancelled")
        do {
            _ = try await pending.value
            preconditionFailure("Cancelled request returned a plan")
        } catch is CancellationError {}
        precondition(OfflineProtocol.history == [
            "success.invalid", "limit.invalid", "schema.invalid", "oversize.invalid",
            "denied.invalid", "control.invalid", "control-target.invalid", "redirect.invalid",
            "cancel.invalid", "cancelled"
        ])
        print("PASS: offline model transport, schema, byte cap, HTTP errors, redirect refusal, cancellation")
    }
}
