import SwiftUI

struct SkillLibraryView: View {
    let instruction: String
    let onSelect: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var entries: [MobileSkill] = []
    @State private var ready = false
    @State private var name = ""
    @State private var importText = ""
    @State private var pending: MobileSkill?
    @State private var removal: MobileSkill?
    @State private var issue: String?

    private var directory: URL {
        #if DEBUG && targetEnvironment(simulator)
        if let id = UITestIsolation.id { return URL.cachesDirectory.appending(path: "OpenPocket-UI-" + id) }
        #endif
        return URL.applicationSupportDirectory
    }

    var body: some View {
        NavigationStack {
            Form {
                if !instruction.isEmpty {
                    Section("保存当前指令") {
                        Text(verbatim: instruction)
                        TextField("技能名称", text: $name)
                            .accessibilityIdentifier("skill.name")
                        Button("保存技能") {
                            perform {
                                let item = try MobileSkill(name: name, instruction: instruction)
                                try replace([item] + entries)
                                name = ""
                            }
                        }
                        .disabled(!ready || name.isEmpty)
                        .accessibilityIdentifier("skill.save")
                    }
                }
                Section {
                    if entries.isEmpty { Text("在助手页先输入一条指令，然后来这里保存。").foregroundStyle(.secondary) }
                    ForEach(entries) { item in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(verbatim: item.name).font(.headline)
                            Text(verbatim: item.instruction).font(.callout)
                            HStack {
                                Button(instruction.isEmpty ? "填入指令" : "替换当前输入") {
                                    onSelect(item.instruction)
                                    dismiss()
                                }
                                .accessibilityIdentifier("skill.use." + item.name)
                                Spacer()
                                if let encoded = try? item.encode() {
                                    ShareLink(item: encoded, preview: SharePreview("技能含完整指令原文")) {
                                        Label("导出", systemImage: "square.and.arrow.up")
                                    }
                                }
                                Button(role: .destructive) { removal = item } label: {
                                    Image(systemName: "trash").accessibilityLabel("删除技能")
                                }
                            }
                            .buttonStyle(.borderless)
                        }
                        .padding(.vertical, 4)
                    }
                } header: {
                    Text("已保存 · \(entries.count) / 30")
                } footer: {
                    Text("技能只保存在本机。填入后需自行点运行。导出包含完整指令，切勿保存或分享密码等敏感内容。")
                }
                Section("从 JSON 导入") {
                    TextField("粘贴单个 OpenPocket 技能", text: $importText, axis: .vertical)
                        .lineLimit(2...5)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    Button("预览导入内容") {
                        perform { pending = try MobileSkill(json: importText) }
                    }
                    .disabled(!ready || importText.isEmpty)
                }
            }
            .navigationTitle("我的技能")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("完成") { dismiss() } }
            .task {
                perform { entries = try MobileSkill.load(directory: directory); ready = true }
            }
            .alert("核对技能内容", isPresented: showing($pending), presenting: pending) { item in
                Button("保存") {
                    perform { try replace([item] + entries); importText = "" }
                }
                Button("取消", role: .cancel) {}
            } message: { item in
                Text(verbatim: item.name + "\n" + item.instruction + "\n仅保存文字，不会自动执行。")
            }
            .alert("删除技能？", isPresented: showing($removal), presenting: removal) { item in
                Button("删除", role: .destructive) { perform { try replace(entries.filter { $0 != item }) } }
                Button("取消", role: .cancel) {}
            } message: { item in Text(verbatim: item.name) }
            .alert("技能不可用", isPresented: showing($issue), presenting: issue) { _ in
                Button("好", role: .cancel) {}
            } message: { text in Text(verbatim: text) }
        }
        .overlay { if phase != .active { Color(uiColor: .systemBackground).ignoresSafeArea() } }
    }

    private func showing<T>(_ item: Binding<T?>) -> Binding<Bool> {
        Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } })
    }

    private func replace(_ updated: [MobileSkill]) throws {
        guard ready else { throw MobileSkill.Issue.unreadable }
        try MobileSkill.save(updated, directory: directory)
        entries = updated
    }

    private func perform(_ work: () throws -> Void) {
        do { try work() } catch { issue = error.localizedDescription }
    }
}
