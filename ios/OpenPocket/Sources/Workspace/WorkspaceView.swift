import SwiftUI

struct WorkspaceView: View {
    @Environment(LocalWorkspace.self) private var workspace
    @State private var draft: PocketEntry?
    @State private var deleting: PocketEntry?
    @State private var storageError: String?
    @State private var query = ""
    @State private var filter: PocketEntry.Kind?

    private var results: [PocketEntry] {
        workspace.search(query).filter { filter == nil || $0.kind == filter }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("类型", selection: $filter) {
                        Text("全部").tag(PocketEntry.Kind?.none)
                        ForEach(PocketEntry.Kind.allCases, id: \.self) { kind in
                            Text(kind.label).tag(Optional(kind))
                        }
                    }
                    .pickerStyle(.segmented)
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)

                if !workspace.canWrite {
                    Text(LocalWorkspace.Failure.unreadable.localizedDescription)
                        .foregroundStyle(.red)
                } else if results.isEmpty {
                    ContentUnavailableView(
                        query.isEmpty ? "还没有记录" : "没有匹配的记录",
                        systemImage: query.isEmpty ? "tray" : "magnifyingglass",
                        description: Text(query.isEmpty ? "点右上角的加号，创建本机笔记或待办。" : "试试更短的关键词。")
                    )
                    .listRowBackground(Color.clear)
                } else {
                    Section {
                        ForEach(results) { item in
                            entryRow(item)
                        }
                    } footer: {
                        Text("仅保存在这台 iPhone 上，卸载应用将移除记录。")
                    }
                }
            }
            .navigationTitle("口袋")
            .searchable(text: $query, prompt: "搜索本机笔记与待办")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("新建笔记", systemImage: "square.and.pencil") {
                            draft = PocketEntry(kind: .note)
                        }
                        Button("新建待办", systemImage: "checklist") {
                            draft = PocketEntry(kind: .task)
                        }
                    } label: {
                        Label("新建", systemImage: "plus")
                    }
                    .disabled(!workspace.canWrite)
                }
            }
            .sheet(item: $draft) { EntryEditor(item: $0) }
            .alert("从口袋中删除？", isPresented: Binding(
                get: { deleting != nil }, set: { if !$0 { deleting = nil } }
            ), presenting: deleting) { item in
                Button("删除", role: .destructive) {
                    do { try workspace.delete(item) } catch { storageError = error.localizedDescription }
                }
                Button("取消", role: .cancel) {}
            } message: { item in
                Text(item.text.prefix(120))
            }
            .alert("无法保存", isPresented: Binding(
                get: { storageError != nil }, set: { if !$0 { storageError = nil } }
            )) {
                Button("好", role: .cancel) {}
            } message: {
                Text(storageError ?? "")
            }
        }
    }

    private func entryRow(_ item: PocketEntry) -> some View {
        HStack(spacing: 12) {
            if item.kind == .task {
                Button {
                    var changed = item
                    changed.completed.toggle()
                    do { try workspace.save(changed) } catch { storageError = error.localizedDescription }
                } label: {
                    Image(systemName: item.completed ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(item.completed ? "标记为未完成" : "标记为已完成")
                .accessibilityHint(item.text)
            } else {
                Image(systemName: "note.text").font(.title3).foregroundStyle(.secondary)
            }
            Button {
                draft = item
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    Text(item.text)
                        .strikethrough(item.completed)
                        .foregroundStyle(item.completed ? .secondary : .primary)
                        .lineLimit(4)
                    HStack(spacing: 5) {
                        Text(item.kind.label)
                        Text("·")
                        Text(item.createdAt, format: .dateTime.month().day().hour().minute())
                    }
                    .font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 4)
        .swipeActions {
            Button("删除", systemImage: "trash", role: .destructive) { deleting = item }
        }
    }
}

private struct EntryEditor: View {
    @Environment(LocalWorkspace.self) private var workspace
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State var item: PocketEntry
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("输入" + item.kind.label + "内容", text: $item.text, axis: .vertical)
                        .lineLimit(4...)
                } footer: {
                    Text("\(item.text.count) / 2,000")
                        .foregroundStyle(item.text.count > 2000 ? Color.red : Color.secondary)
                }
                if item.kind == .task {
                    Toggle("已完成", isOn: $item.completed)
                }
                if let errorMessage {
                    Text(errorMessage).foregroundStyle(.red)
                }
            }
            .overlay {
                if scenePhase != .active { Color(uiColor: .systemBackground).ignoresSafeArea() }
            }
            .navigationTitle(item.kind.label)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        do {
                            try workspace.save(item)
                            dismiss()
                        } catch { errorMessage = error.localizedDescription }
                    }
                    .disabled(item.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || item.text.count > 2000)
                }
            }
        }
    }
}
