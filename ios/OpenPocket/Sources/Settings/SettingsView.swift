import SwiftUI

struct SettingsView: View {
    @Environment(ModelSettings.self) private var settings
    @Environment(\.scenePhase) private var scenePhase
    private var model: PocketModelConfig? { settings.model }
    @State private var endpoint = ""
    @State private var modelName = ""
    @State private var key = ""
    @State private var errorMessage: String?
    @State private var needsClearConfirmation = false
    @State private var saved = false
    @State private var showAcceptance = false
    @AppStorage("systemPlanner") private var systemPlanner = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Label("默认在本机运行", systemImage: "lock.shield")
                        .font(.headline)
                    Text("不用注册就能记笔记、添加待办、搜索和计算。切换到其他应用前，需要你逐步确认。")
                    Text("本机笔记与待办不进入系统备份。任务记录仅在本次会话中显示，开始新任务即清除。")
                    Text("iOS 不允许这个应用直接读取或点击其他应用的界面。打开链接或调用快捷指令后，请在目标应用中确认结果。")
                }
                .font(.subheadline)

                Section {
                    Button {
                        showAcceptance = true
                    } label: {
                        Label("本机自检", systemImage: "checkmark.shield")
                    }
                    .accessibilityIdentifier("settings.acceptance")
                }

                Section {
                    Toggle("本机智能规划", isOn: $systemPlanner)
                        .disabled(!systemPlanner && !LocalIntelligence.available)
                    Text(LocalIntelligence.explanation).font(.subheadline)
                } footer: {
                    Text("开启后，常规指令仍走本地规则，其余单句只交给系统本机模型，不再请求下面的在线服务。笔记和待办仍需逐步确认。")
                }

                if let warning = settings.readFailure {
                    Section {
                        Text(warning).foregroundStyle(.red)
                        Button("重试") {
                            settings.reload()
                            if let model {
                                endpoint = model.endpoint.absoluteString
                                modelName = model.model
                                key = ""
                            }
                        }
                    }
                }

                Section {
                    TextField("HTTPS 服务地址", text: $endpoint)
                        .keyboardType(.URL)
                        .accessibilityIdentifier("model.endpoint")
                    TextField("模型名称", text: $modelName)
                        .accessibilityIdentifier("model.name")
                    SecureField(keyPlaceholder, text: $key)
                        .accessibilityIdentifier("model.key")
                } header: {
                    Text("可选模型 · OpenAI 兼容接口")
                } footer: {
                    Text("地址可填 https://api.openai.com/v1 或完整的 /chat/completions 地址。密钥保存在本机钥匙串；更改地址须重新输入。仅使用你信任的服务。")
                }
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

                Section {
                    Button("保存模型配置") {
                        do {
                            settings.model = try ModelVault.save(endpoint: endpoint, model: modelName, newKey: key)
                            key = ""
                            errorMessage = nil
                            saved = true
                        } catch { errorMessage = error.localizedDescription }
                    }
                    .accessibilityIdentifier("model.save")
                    .disabled(settings.readFailure != nil)
                    if model != nil {
                        Button("移除配置和密钥", role: .destructive) { needsClearConfirmation = true }
                            .accessibilityIdentifier("model.clear")
                    }
                    if let errorMessage {
                        Text(errorMessage).foregroundStyle(.red)
                    }
                } footer: {
                    Text("保存不会发送请求。只有本机无法处理单个指令且你再次同意，才会把该句文字交给模型。模型服务可能收费，请勿发送个人敏感信息。")
                }
            }
            .sheet(isPresented: $showAcceptance) { AcceptanceView() }
            .navigationTitle("设置与隐私")
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .alert("已保存模型配置", isPresented: $saved) {
                Button("好") { dismiss() }
            } message: {
                Text("尚未连接服务。使用时会先请求你的同意。")
            }
            .alert("移除模型配置和密钥？", isPresented: $needsClearConfirmation) {
                Button("移除", role: .destructive) {
                    do {
                        try ModelVault.clear()
                        settings.model = nil
                        key = ""
                        dismiss()
                    } catch { errorMessage = error.localizedDescription }
                }
                Button("取消", role: .cancel) {}
            }
            .overlay {
                if scenePhase != .active {
                    Color(uiColor: .systemBackground).ignoresSafeArea()
                }
            }
            .onAppear {
                endpoint = model?.endpoint.absoluteString ?? "https://api.openai.com/v1"
                modelName = model?.model ?? ""
            }
        }
    }

    private var keyPlaceholder: String {
        if let model, endpoint == model.endpoint.absoluteString { return "已保存密钥，留空可保留" }
        return "API 密钥"
    }
}
