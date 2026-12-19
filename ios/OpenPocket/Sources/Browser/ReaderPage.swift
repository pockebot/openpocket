import Foundation

/// An external address is a one-time GET, never WebKit navigation. No cookies,
/// HTTP credentials, redirects, resources, persistent cache or model calls.
enum ReaderPage {
    struct Body {
        let text: String
        let html: Bool
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }

        func urlSession(_ session: URLSession, task: URLSessionTask,
                        didReceive challenge: URLAuthenticationChallenge,
                        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
            completionHandler(challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust
                              ? .performDefaultHandling : .cancelAuthenticationChallenge, nil)
        }
    }

    static func fetch(_ url: URL) async throws -> Body {
        guard try BrowserStep.address(url.absoluteString) == url else { throw BrowserStep.Failure.address }
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForResource = 20
        let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("text/html, text/plain", forHTTPHeaderField: "Accept")
        do {
            let (bytes, response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse, http.url == url, http.statusCode == 200,
                  ["text/html", "text/plain"].contains(http.mimeType) else { throw BrowserStep.Failure.unavailable }
            let limit = 1024 * 1024
            guard http.expectedContentLength <= limit else { throw BrowserStep.Failure.size }
            var data = Data()
            for try await byte in bytes {
                guard data.count < limit else { throw BrowserStep.Failure.size }
                data.append(byte)
            }
            try Task.checkCancellation()
            guard let text = String(data: data, encoding: .utf8), !text.isEmpty else { throw BrowserStep.Failure.unavailable }
            return Body(text: text, html: http.mimeType == "text/html")
        } catch let failure as BrowserStep.Failure { throw failure }
        catch { throw BrowserStep.Failure.unavailable }
    }

    // The external response never goes into the live DOM. Parse in an inert
    // template, then render plain text only, without forms or active content.
    static let shell = #"""
    <!doctype html><html lang="zh"><head><meta charset="utf-8">
    <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; form-action 'none'; base-uri 'none'">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <style>:root{color-scheme:light dark}body{font:17px/1.65 -apple-system,sans-serif;
    padding:8px;white-space:pre-wrap;overflow-wrap:anywhere}</style>
    </head><body><main></main></body></html>
    """#

    static let render = #"""
    let content = source;
    if (html) {
      const inert = document.createElement("template");
      inert.innerHTML = source;
      inert.content.querySelectorAll(
        "script,style,template,noscript,iframe,frame,object,embed,svg,canvas,form,input,textarea,button,title,head,[hidden],[aria-hidden='true']"
      ).forEach(n => n.remove());
      const walker = document.createTreeWalker(inert.content, NodeFilter.SHOW_TEXT);
      const parts = [];
      while (walker.nextNode()) {
        const text = walker.currentNode.nodeValue.trim();
        if (text) parts.push(text);
      }
      content = parts.join("\n");
    }
    const view = document.querySelector("main");
    if (!content.trim().length || !view) return false;
    view.textContent = content;
    return true;
    """#
}
