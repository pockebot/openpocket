import Observation
import WebKit

@MainActor @Observable final class BrowserSession: NSObject, WKNavigationDelegate {
    enum State: Equatable {
        case loading, ready, running, done, stopped, failed
    }

    struct Approval: Identifiable {
        let id = UUID()
        let step: BrowserStep
    }

    let web: WKWebView
    let pageURL: URL?
    var readOnly: Bool { pageURL != nil }
    private(set) var state: State = .loading
    private(set) var ready = false
    private(set) var issue: String?
    private(set) var plan: [BrowserStep] = []
    private(set) var completed = 0
    private(set) var pending: Approval?
    @ObservationIgnored private var job: Task<Void, Never>?
    @ObservationIgnored private var reader: ReaderPage.Body?
    @ObservationIgnored private var navigation: WKNavigation?

    init(pageURL: URL? = nil) {
        self.pageURL = pageURL
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = pageURL == nil
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        web = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        web.navigationDelegate = self
        web.allowsLinkPreview = false
    }

    // A BrowserSession has a single immutable trust level and one document.
    func load() {
        guard navigation == nil, state == .loading, job == nil else { return }
        if let pageURL {
            job = Task {
                do {
                    let body = try await ReaderPage.fetch(pageURL)
                    try Task.checkCancellation()
                    loadReader(body)
                } catch { fail(error) }
            }
        } else {
            navigation = web.loadHTMLString(TransitPage.html, baseURL: nil)
        }
    }

    func loadReader(_ body: ReaderPage.Body) {
        guard readOnly, navigation == nil, state == .loading else { return }
        reader = body
        navigation = web.loadHTMLString(ReaderPage.shell, baseURL: nil)
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let allowed = state == .loading && action.request.url?.absoluteString == "about:blank"
            && action.targetFrame?.isMainFrame == true && action.navigationType == .other
        decisionHandler(allowed ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard navigation === self.navigation, state == .loading else { return }
        job = Task {
            do {
                if readOnly {
                    guard let reader else { throw BrowserStep.Failure.unavailable }
                    let ok = try await web.callAsyncJavaScript(ReaderPage.render,
                        arguments: ["source": reader.text, "html": reader.html], in: nil, contentWorld: .defaultClient)
                    self.reader = nil
                    guard ok as? Bool == true else { throw BrowserStep.Failure.unavailable }
                }
                try Task.checkCancellation()
                ready = true
                state = .ready
            } catch { fail(error) }
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if navigation === self.navigation, state == .loading { fail(BrowserStep.Failure.page) }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if navigation === self.navigation, state == .loading { fail(BrowserStep.Failure.page) }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        stop()
        ready = false
        fail(BrowserStep.Failure.page)
    }

    func start(_ input: String) {
        guard ready, state != .running else { return }
        clear()
        do {
            plan = try BrowserStep.parse(input, readOnly: readOnly)
            state = .running
            advance()
        } catch { fail(error) }
    }

    func clear() {
        guard ready, state != .running else { return }
        completed = 0
        plan = []
        issue = nil
        state = .ready
    }

    func approve(_ id: UUID) {
        guard state == .running, id == pending?.id else { return }
        pending = nil
        advance(approved: true)
    }

    func stop() {
        guard state == .loading || state == .running else { return }
        job?.cancel()
        job = nil
        pending = nil
        reader = nil
        state = .stopped
        issue = BrowserStep.Failure.stopped.localizedDescription
        web.stopLoading()
    }

    private func fail(_ error: Error) {
        guard !Task.isCancelled else { return }
        reader = nil
        pending = nil
        issue = (error as? BrowserStep.Failure ?? .page).localizedDescription
        state = .failed
    }

    private func advance(approved: Bool = false) {
        guard completed < plan.count else {
            state = .done
            return
        }
        let step = plan[completed]
        if readOnly && !approved {
            pending = Approval(step: step)
            return
        }
        job = Task {
            do {
                try Task.checkCancellation()
                guard web.window?.windowScene?.activationState == .foregroundActive else {
                    throw BrowserStep.Failure.stopped
                }
                try await execute(step)
                try Task.checkCancellation()
                completed += 1
                // Leave each result visible. The next action always observes the updated DOM.
                try await Task.sleep(for: .milliseconds(440))
                advance()
            } catch { fail(error) }
        }
    }

    private func execute(_ step: BrowserStep) async throws {
        switch step {
        case .find(let text), .verify(let text):
            let config = WKFindConfiguration()
            config.wraps = true
            config.caseSensitive = false
            let result = try await web.find(text, configuration: config)
            guard result.matchFound else { throw BrowserStep.Failure.missing(text) }
        case .type(let field, let text):
            try await interact(name: field, text: text)
        case .tapElement(let name):
            try await interact(name: name, text: nil)
        }
    }

    private func interact(name: String, text: String?) async throws {
        guard !readOnly else { throw BrowserStep.Failure.readOnly }
        // Only fixed selectors and scripts. User strings are structured arguments,
        // never selectors, executable source or instructions from a website.
        let success = try await web.callAsyncJavaScript(Self.action,
            arguments: ["typing": text != nil, "name": name, "value": text ?? ""],
            in: nil, contentWorld: .defaultClient)
        guard success as? Bool == true else { throw BrowserStep.Failure.missing(name) }
    }

    private static let action = #"""
    const selector = typing ? 'input[type=text]:not([readonly])' : 'button[type=button]';
    const targets = Array.from(document.querySelectorAll(selector)).filter(element => {
      const label = element.getAttribute("aria-label") || element.innerText;
      const style = getComputedStyle(element);
      return label.trim() === name && !element.matches(":disabled") && !element.closest("[inert],[hidden]") &&
        style.visibility === "visible" && Number(style.opacity) > 0 && element.getClientRects().length;
    });
    if (targets.length !== 1) return false;
    const item = targets[0];
    item.scrollIntoView({block: "nearest"});
    const rect = item.getBoundingClientRect();
    if (!item.contains(document.elementFromPoint(rect.x + rect.width / 2, rect.y + rect.height / 2))) return false;
    if (typing) {
      item.value = value;
      item.dispatchEvent(new Event("input", {bubbles: true}));
      item.dispatchEvent(new Event("change", {bubbles: true}));
      return item.value === value;
    }
    item.click();
    return true;
    """#
}
