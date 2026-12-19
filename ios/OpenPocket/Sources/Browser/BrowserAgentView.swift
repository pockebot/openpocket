import SwiftUI
import WebKit

struct BrowserAgentView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var session = BrowserSession()
    @State private var instruction = TransitPage.sample
    @State private var address = ""
    @State private var requested: URL?
    @State private var invalidAddress = false
    @State private var showingReader = false
    @FocusState private var editing: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Picker("网页来源", selection: $showingReader) {
                        Text("离线示例").tag(false)
                        Text("只读网页").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .disabled(session.state == .running)
                    .onChange(of: showingReader) { _, reader in
                        editing = false
                        session.stop()
                        session = BrowserSession()
                        instruction = reader ? "" : TransitPage.sample
                        if !reader { session.load() }
                    }
                    if showingReader { readerControls }
                    if showingReader == session.readOnly {
                        page
                        if session.ready { composer }
                        if let issue = session.issue {
                            Text(issue).font(.subheadline).foregroundStyle(.secondary)
                                .accessibilityIdentifier("browser.issue")
                        }
                    }
                }
                .padding(18)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("网页助手")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        session.stop()
                        dismiss()
                    }
                }
            }
        }
        .task { if !showingReader { session.load() } }
        .onDisappear { session.stop() }
        .onChange(of: phase) { _, state in
            if state != .active {
                requested = nil
                session.stop()
            }
        }
        .overlay {
            if phase != .active { Color(uiColor: .systemBackground).ignoresSafeArea() }
        }
        .alert("读取此地址？", isPresented: Binding(
            get: { requested != nil },
            set: { if !$0 { requested = nil } }
        ), presenting: requested) { url in
            Button("取消", role: .cancel) {}
            Button("同意读取") {
                guard phase == .active else { return }
                session.stop()
                session = BrowserSession(pageURL: url)
                session.load()
            }
        } message: { url in
            Text("\(url.absoluteString)\n\n将直接访问该站点。网站能看到你的 IP 地址和请求路径。仅获取网页正文，不发送任务或口袋内容。")
        }
        .alert("请检查网址", isPresented: $invalidAddress) {
            Button("知道了", role: .cancel) {}
        } message: { Text(BrowserStep.Failure.address.localizedDescription) }
    }

    private var readerControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("https://example.org/", text: $address)
                    .keyboardType(.URL).textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled().focused($editing)
                    .textFieldStyle(.roundedBorder)
                Button("读取") {
                    editing = false
                    do { requested = try BrowserStep.address(address) }
                    catch { invalidAddress = true }
                }
                .buttonStyle(.bordered)
            }
            .disabled(session.state == .running)
            Text("仅限可信的 HTTPS 静态网页。不支持登录、跳转和提交表单。提取的纯文本可能与原页面不同，请勿填写敏感信息。")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var page: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(session.pageURL?.absoluteString ?? "本机示例 · 不会产生预订", systemImage: "globe")
                    .font(.footnote.bold())
                Spacer()
                if !showingReader {
                    Button("重置") {
                        session.stop()
                        session = BrowserSession()
                        session.load()
                        instruction = TransitPage.sample
                    }
                    .disabled(session.state == .running)
                }
            }
            BrowserSurface(web: session.web)
                .id(ObjectIdentifier(session.web))
                .frame(height: 290)
                .background(Color(uiColor: .secondarySystemGroupedBackground))
                .clipShape(.rect(cornerRadius: 18))
                .allowsHitTesting(session.state != .running)
                .overlay { if session.state == .loading { ProgressView() } }
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 12) {
            if session.state != .running {
                TextField(showingReader ? "查找 关键词；检查 结果" : "输入 目的地 西湖；点击 查询",
                          text: $instruction, axis: .vertical)
                    .focused($editing)
                    .lineLimit(2...5)
                    .padding(12)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 14))
                    .onChange(of: instruction) { _, _ in session.clear() }
                    .accessibilityIdentifier("browser.input")
                Text(showingReader ? "每次查找或检查都需要确认，只在已读取的正文中搜索。" :
                    "分号分步。可输入目的地、点击查询、点击直达车或普通车，再检查时间。只操作上方示例，不控制 Safari 或其他应用。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            HStack {
                if session.state == .running {
                    if let pending = session.pending {
                        Button("确认" + pending.step.title) { session.approve(pending.id) }
                            .buttonStyle(.borderedProminent)
                    } else {
                        ProgressView()
                    }
                    Spacer()
                    Button("停止", role: .destructive) { session.stop() }
                        .buttonStyle(.bordered)
                } else {
                    Button {
                        editing = false
                        session.start(instruction)
                    } label: {
                        Label("运行网页任务", systemImage: "play.fill")
                            .frame(maxWidth: .infinity).padding(.vertical, 5)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("browser.run")
                }
            }
            if session.state == .done {
                Text("已完成 \(session.completed) 步").font(.headline)
                    .accessibilityIdentifier("browser.done")
            }
            ForEach(Array(session.plan.enumerated()), id: \.offset) { i, step in
                Label(step.title, systemImage: i < session.completed ? "checkmark.circle.fill" : "circle")
                    .font(.subheadline).foregroundStyle(i < session.completed ? Color.accentColor : .secondary)
            }
        }
    }
}

private struct BrowserSurface: UIViewRepresentable {
    let web: WKWebView
    func makeUIView(context: Context) -> WKWebView { web }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
