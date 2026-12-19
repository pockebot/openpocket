#if targetEnvironment(simulator)
import SwiftUI
import WebKit

@main struct BrowserQATests: App {
    var body: some Scene {
        WindowGroup { Verification() }
    }
}

private struct Surface: UIViewRepresentable {
    let web: WKWebView
    func makeUIView(context: Context) -> WKWebView { web }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

private struct Verification: View {
    @State private var session = BrowserSession()
    @State private var status = "WebKit · OpenPocket"
    @Environment(\.scenePhase) private var phase
    var body: some View {
        VStack {
            Text(status)
            Surface(web: session.web).id(ObjectIdentifier(session.web)).frame(height: 290)
        }
        .task(id: phase) {
            guard phase == .active else { return }
            await run()
        }
    }

    struct Failure: Error { let label: String }

    @MainActor private func run() async {
        var count = 0
        func check(_ condition: Bool, _ label: String) throws {
            guard condition else { throw Failure(label: "\(label) · \(session.completed) · \(session.issue ?? "-")") }
            count += 1
        }
        func wait(for condition: () -> Bool) async throws {
            for _ in 0..<200 {
                if condition() { return }
                try await Task.sleep(for: .milliseconds(40))
            }
            throw Failure(label: "Timeout: \(session.state) · \(session.issue ?? "-")")
        }
        do {
            session.load()
            try await wait { session.state != .loading }
            try check(session.ready, "demo loaded")
            session.start(TransitPage.sample)
            try await wait { session.state != .running }
            try check(session.state == .done && session.completed == 4, "demo plan")
            let first = try await session.web.evaluateJavaScript("document.getElementById('detail').innerText")
            try check((first as? String)?.contains("08:45") == true, "DOM confirmed")
            session.start("输入 目的地 博物馆；点击 查询；点击 普通车；检查 09:35")
            try await wait { session.state != .running }
            try check(session.state == .done, "alternate route")
            session.start("点击 不存在；点击 直达车")
            try await wait { session.state != .running }
            try check(session.state == .failed && session.completed == 0, "unknown target stops plan")
            session.start("检查 08:45")
            try await wait { session.state != .running }
            try check(session.state == .failed && session.completed == 0, "previous route gone")
            session.start("输入 目的地 \"湖/<test>；点击 查询；检查 未找到班次")
            try await wait { session.state != .running }
            try check(session.state == .done && session.completed == 3, "structured JS arguments")
            session.start(TransitPage.sample)
            try await wait { session.completed == 1 }
            session.stop()
            try await Task.sleep(for: .milliseconds(650))
            try check(session.state == .stopped && session.completed == 1, "cancellation")

            // This is a synthetic response; no URLSession or live website.
            session = BrowserSession(pageURL: URL(string: "https://example.invalid/"))
            session.loadReader(.init(text: """
            <html><body><h1>路线信息</h1><p>末班车 22:10</p>
            <script>document.title='not allowed'</script><button>发送</button>
            <form><input type='password' value='test'></form></body></html>
            """, html: true))
            try await wait { session.state != .loading }
            try check(session.ready && session.readOnly, "reader loaded")
            let text = try await session.web.evaluateJavaScript("document.body.innerText", in: nil, contentWorld: .defaultClient)
            try check((text as? String) == "路线信息\n末班车 22:10", "inert reader text")
            session.start("查找 末班车；点击 发送")
            try check(session.state == .failed && session.completed == 0, "atomic read-only rejection")
            session.start("查找 末班车；检查 22:10")
            guard let firstApproval = session.pending else { throw Failure(label: "missing approval") }
            session.approve(firstApproval.id)
            try await wait { session.pending != nil || session.state != .running }
            session.approve(firstApproval.id)
            try check(session.pending?.id != nil && session.completed == 1, "per-step approval")
            guard let secondApproval = session.pending else { throw Failure(label: "missing second approval") }
            session.approve(secondApproval.id)
            try await wait { session.state != .running }
            try check(session.state == .done && session.completed == 2, "read-only search")
            status = "PASS: \(count) WebKit checks"
        } catch { status = "FAIL: \(error)" }
        guard let run = UUID(uuidString: CommandLine.arguments.last ?? "") else { return }
        try? (status + "\n").write(to: URL.cachesDirectory.appending(path: run.uuidString + ".txt"),
                                   atomically: true, encoding: .utf8)
    }
}
#endif
