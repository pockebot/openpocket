import PhotosUI
import SwiftUI

struct ScreenAssistantView: View {
    @Environment(LocalWorkspace.self) private var workspace
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var selection: PhotosPickerItem?
    @State private var reading: ScreenReader.Reading?
    @State private var query = ""
    @State private var scanning = false
    @State private var status: String?
    @State private var draft = ""
    @State private var review = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    PhotosPicker(selection: $selection, matching: .images) {
                        Label(reading == nil ? "选择一张截图" : "换一张截图", systemImage: "photo.on.rectangle")
                    }
                    .disabled(review || scanning)
                    #if DEBUG && targetEnvironment(simulator)
                    if UITestIsolation.id != nil, reading == nil, selection == nil, !scanning {
                        Button("识别测试图") { Task { await recognizeFixture() } }
                            .accessibilityIdentifier("screen.fixture")
                    }
                    #endif
                    if scanning { ProgressView("正在本机识别…") }
                    if let status { Text(status).font(.callout) }
                } header: {
                    Text("找文字 · 记笔记")
                } footer: {
                    Text("只在本机处理所选图片，不会发送给模型。可定位文字，不会代点其他应用；识别结果请自行核对。")
                }
                if let reading, !review {
                    let matches = reading.matching(query)
                    Section {
                        TextField("查找按钮或文字", text: $query)
                            .autocorrectionDisabled()
                            .accessibilityIdentifier("screen-search")
                        preview(reading, matches: matches)
                        Text("找到 \(matches.count) 行 · 点击下方文字整理为笔记")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    if !matches.isEmpty {
                        Section("识别结果 · 最多 200 行") {
                            Button("整理全部匹配行") { edit(matches.map(\.text).joined(separator: "\n")) }
                            ForEach(matches) { line in
                                Button { edit(line.text) } label: {
                                    Label(line.text, systemImage: "text.badge.plus").foregroundStyle(.primary)
                                }
                            }
                        }
                    }
                }
                if review {
                    Section("核对内容后保存到口袋") {
                        TextEditor(text: $draft).frame(minHeight: 130)
                        Text("\(draft.count) / 2,000").font(.caption)
                        Button("保存笔记") {
                            do {
                                try workspace.save(PocketEntry(kind: .note, text: draft))
                                review = false
                                draft = ""
                                status = "笔记已保存。"
                            } catch { status = error.localizedDescription }
                        }.disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || draft.count > 2000)
                        Button("取消编辑", role: .cancel) { review = false; draft = "" }
                    }
                }
            }
            .interactiveDismissDisabled(review)
            .navigationTitle("画面助手")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("完成") { dismiss() }.disabled(review) }
            .scrollDismissesKeyboard(.interactively)
        }
        .overlay {
            if phase != .active { Color(uiColor: .systemBackground).ignoresSafeArea() }
        }
        .task(id: selection) {
            guard let selection else { return }
            review = false
            draft = ""
            status = nil
            reading = nil
            query = ""
            scanning = true
            defer { if !Task.isCancelled { scanning = false } }
            do {
                guard let data = try await selection.loadTransferable(type: Data.self) else {
                    throw ScreenReader.Issue.unreadable
                }
                let content = try await ScreenReader.read(data)
                try Task.checkCancellation()
                reading = content
                if content.lines.isEmpty { status = "未找到清晰文字，请换一张截图。" }
            } catch {
                if !Task.isCancelled { status = (error as? ScreenReader.Issue ?? .unreadable).localizedDescription }
            }
        }
    }

    #if DEBUG && targetEnvironment(simulator)
    /// Exercise the real Vision pipeline without granting photo access or
    /// relying on any user-provided content in the UI test environment.
    private func recognizeFixture() async {
        guard !scanning, UITestIsolation.id != nil else { return }
        scanning = true
        defer { scanning = false }
        let size = CGSize(width: 600, height: 180)
        let fixture = UIGraphicsImageRenderer(size: size).pngData { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let style: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 42, weight: .medium),
                .foregroundColor: UIColor.black
            ]
            ("OpenPocket Demo" as NSString).draw(at: CGPoint(x: 30, y: 28), withAttributes: style)
            ("Boarding Gate 24" as NSString).draw(at: CGPoint(x: 30, y: 100), withAttributes: style)
        }
        do { reading = try await ScreenReader.read(fixture) }
        catch { status = error.localizedDescription }
    }
    #endif

    private func edit(_ text: String) {
        draft = text
        status = nil
        review = true
    }

    private func preview(_ reading: ScreenReader.Reading, matches: [ScreenReader.Line]) -> some View {
        Image(decorative: reading.preview, scale: 1)
            .resizable()
            .scaledToFit()
            .overlay {
                if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    GeometryReader { proxy in
                        ForEach(matches) { item in
                            let rect = item.rect
                            RoundedRectangle(cornerRadius: 3)
                                .stroke(.orange, lineWidth: 2)
                                .frame(width: rect.width * proxy.size.width, height: rect.height * proxy.size.height)
                                .position(x: rect.midX * proxy.size.width, y: rect.midY * proxy.size.height)
                        }
                    }
                }
            }
            .frame(maxHeight: 360)
            .frame(maxWidth: .infinity)
    }
}
