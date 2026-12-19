import Foundation

// Host test only. Intercept every request in this reader's ephemeral session;
// keep the actual fetch, URL validation, redirect delegate and streaming loop.
extension ReaderPage {
    enum URLSessionConfiguration {
        static var ephemeral: Foundation.URLSessionConfiguration {
            let config = Foundation.URLSessionConfiguration.ephemeral
            config.protocolClasses = [ReaderProtocol.self]
            return config
        }
    }
}

private let byteLimit = 1024 * 1024

private final class ReaderProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let client, let url = request.url, url.host == "reader.invalid", url.query == nil else {
            preconditionFailure("Unapproved request or redirect reached the transport")
        }
        precondition(request.httpMethod == "GET" && request.httpBody == nil)
        precondition(request.value(forHTTPHeaderField: "Cookie") == nil)
        precondition(request.value(forHTTPHeaderField: "Authorization") == nil)
        var headers = ["Content-Type": "text/plain; charset=UTF-8"]
        var data = Data("本机测试".utf8)
        switch url.path {
        case "/html":
            headers["Content-Type"] = "text/html; charset=UTF-8"
            data = Data("<p>本机测试</p>".utf8)
        case "/text", "/not-found": break
        case "/mime": headers["Content-Type"] = "application/octet-stream"
        case "/encoding": data = Data([0xFF])
        case "/declared": headers["Content-Length"] = String(byteLimit + 1) // Tiny body; only the header exceeds.
        case "/limit", "/stream": data = Data(repeating: 0x41, count: byteLimit) // No length header.
        case "/redirect": headers["Location"] = "https://other.invalid/page"
        default: preconditionFailure("Unexpected request path")
        }
        let status = url.path == "/redirect" ? 302 : (url.path == "/not-found" ? 404 : 200)
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers)!
        if let location = headers["Location"] {
            let next = URLRequest(url: URL(string: location)!)
            client.urlProtocol(self, wasRedirectedTo: next, redirectResponse: response)
        }
        client.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client.urlProtocol(self, didLoad: data)
        if url.path == "/stream" { client.urlProtocol(self, didLoad: Data([0x41])) }
        client.urlProtocolDidFinishLoading(self)
    }
}

@main enum ReaderTransportTests {
    static func fetch(_ path: String) async throws -> ReaderPage.Body {
        try await ReaderPage.fetch(URL(string: "https://reader.invalid/" + path)!)
    }

    static func main() async throws {
        let html = try await fetch("html")
        precondition(html.html && html.text == "<p>本机测试</p>")
        let text = try await fetch("text")
        precondition(!text.html && text.text == "本机测试")
        let limit = try await fetch("limit")
        precondition(limit.text.utf8.count == byteLimit)
        for path in ["declared", "stream"] {
            do {
                _ = try await fetch(path)
                preconditionFailure("Accepted oversized \(path) response")
            } catch BrowserStep.Failure.size {}
        }
        for path in ["redirect", "mime", "encoding", "not-found"] {
            do {
                _ = try await fetch(path)
                preconditionFailure("Accepted \(path) response")
            } catch BrowserStep.Failure.unavailable {}
        }
        do {
            _ = try await fetch("text?unapproved=1")
            preconditionFailure("Failed to revalidate address before transport")
        } catch BrowserStep.Failure.address {}
        print("PASS: offline reader GET, HTML/text, redirects, byte limits, MIME, UTF-8, status and URL checks")
    }
}
