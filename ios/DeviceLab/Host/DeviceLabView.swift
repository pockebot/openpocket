import SwiftUI

struct DeviceLabView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var model = DeviceLabModel()
    @State private var consent = false
    @State private var confirming = false
    @State private var dictation = Dictation()
    @State private var visualKey = ""

    var body: some View {
        NavigationStack {
            List {
                if model.canSelectPlan {
                    Picker("执行方式", selection: Binding(get: { model.visualMode }, set: {
                        dictation.cancel()
                        visualKey = ""
                        resetConsent()
                        model.selectVisual($0)
                    })) {
                        Text("视觉模型").tag(true)
                        Text("离线诊断").tag(false)
                    }.pickerStyle(.segmented)
                }
                if model.visualMode {
                    visualEditor
                } else if let draft = model.goalDraft, model.canSelectPlan {
                    goalEditor(draft)
                } else {
                    selectedGoal
                }
                Section("操作范围与隐私") {
                    Text("仅按画面匹配，不能可靠核验前台应用身份，可能误识别。验证期间不要切到其他应用或接收敏感通知。")
                    if model.visualMode { Text(visualDisclosure) }
                    else { Text("离线模式：画面只在本机处理，不上传、不存图。仅在本机缓存最近一次测试的编号、版本、时间、观察与点按次数及状态。") }
                    Text("验证时 OpenPocket 会短暂进入后台，切回即停止。停止连接只关闭本应用的隧道。")
                }
                .font(.subheadline)
            }
            .navigationTitle("手机控制")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if model.phase.canStop {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("停止", role: .destructive) {
                            resetConsent()
                            model.controller.stop()
                        }
                        .accessibilityIdentifier("lab.stop")
                    }
                }
            }
            .alert(model.visualMode ? "授权本次发送画面并操作计算器？" : "仅授权本次输入 \(model.plan.digits)？", isPresented: $confirming) {
                Button("取消", role: .cancel) { resetConsent() }
                Button("授权并开始") {
                    guard consent, scenePhase == .active, model.phase == .ready, model.goalDraft == nil else {
                        return resetConsent()
                    }
                    resetConsent()
                    model.controller.arm(visualKey: model.visualMode ? visualKey : nil)
                    visualKey = ""
                }
            } message: {
                if let goal = model.visualGoal {
                    Text("\(goal.instruction)\n\(visualDisclosure)\n只切到已清零的系统计算器。切回即停。")
                } else {
                    Text("只切到已清零、无敏感内容的系统计算器。先点 \(model.tens)，再点 \(model.ones)，最多两次。无法核验应用身份。画面不上传、不存图。切回即停。")
                }
            }
        }
        .overlay {
            if scenePhase != .active {
                Color(uiColor: .systemBackground).ignoresSafeArea()
                    .overlay(Text("OpenPocket").font(.headline))
            } else if model.phase == .pairing, let code = model.pairingCode {
                // A List may retain a stale scroll position while Settings
                // is frontmost. Keep the one-time code outside the list.
                ZStack {
                    Color(uiColor: .systemBackground).ignoresSafeArea()
                    VStack(spacing: 22) {
                        Label("本机配对码", systemImage: "iphone.gen3").font(.headline)
                        Text(verbatim: code)
                            .font(.system(size: 48, weight: .bold, design: .monospaced))
                            .minimumScaleFactor(0.5).lineLimit(1)
                            .privacySensitive().textSelection(.disabled)
                        Text("只在本机系统设置明确要求「配对码」时输入以上六位数。不要转发。")
                            .multilineTextAlignment(.center)
                        Button("停止配对", role: .cancel) { model.controller.stop() }
                    }
                    .padding()
                }
            }
        }
        .onChange(of: model.phase) { _, _ in
            if model.canSelectPlan { visualKey = "" }
            resetConsent()
        }
        .onChange(of: model.plan.digits) { _, _ in resetConsent() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                if dictation.phase != .requesting { dictation.cancel() }
                visualKey = ""
                resetConsent()
            }
            model.controller.sceneChanged(phase)
        }
        .onDisappear {
            dictation.cancel()
            visualKey = ""
            resetConsent()
            if scenePhase == .active, model.phase.canStop { model.controller.stop() }
        }
    }

    private var visualDisclosure: String {
        let count = model.visualGoal?.readings.count ?? 8
        return "本次最多发送 \(count) 张遮挡顶部的屏幕关键帧和指令文字给 OpenAI（\(RealtimeVision.model)），按 API 计费。不是 ChatGPT 订阅。无法核验前台应用身份，通知或其他内容仍可能入图。仅用于没有个人内容的测试环境。"
    }

    @ViewBuilder private var visualEditor: some View {
        Section {
            if model.canSelectPlan {
                TextField("例如：用系统计算器算一下 27 加 12", text: Binding(
                    get: { model.visualText }, set: { model.editVisual($0) }
                ), axis: .vertical)
                    .lineLimit(1...3)
                    .autocorrectionDisabled()
                    .disabled(dictation.active)
                Button {
                    if dictation.active { dictation.finish() }
                    else { dictation.begin { model.editVisual($0) } }
                } label: {
                    Label(dictation.active ? "结束听写" : "说一句话", systemImage: dictation.active ? "stop.circle" : "mic")
                }
                if let text = dictation.feedback { Text(text).font(.caption) }
            } else {
                Text(verbatim: model.visualText)
            }
            if let goal = model.visualGoal {
                Text("最多 \(goal.keys.count) 次点按，逐帧核对，最后一帧只读结果。")
            } else {
                Text("支持两个 1–99 的整数做一次四则运算，结果必须是 0–999 的整数；也可要求输入并核对两位数。")
            }
            Text(verbatim: model.status).font(.callout)
        } header: { Text("视觉模型 · 系统计算器 · 实验功能") }
        Section { controls } header: { Text(model.phase.step) }
    }

    @ViewBuilder private var selectedGoal: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                Label("仅限系统计算器", systemImage: "number.square.fill")
                    .font(.headline)
                    .foregroundStyle(.tint)
                Text(verbatim: model.plan.progression)
                    .font(.largeTitle.monospacedDigit().bold())
                    .accessibilityLabel("目标读数：零、\(model.tens)、\(model.plan.digits)")
                    .accessibilityIdentifier("lab.progression")
                Text("先点 \(model.tens)，再点 \(model.ones)。每次点按后核对读数，不支持其他应用或任务。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
            if model.canSelectPlan {
                Button {
                    resetConsent()
                    model.editGoal("")
                } label: {
                    Label("用一句话设置目标", systemImage: "text.bubble")
                }
                .accessibilityIdentifier("lab.goal.new")
                Picker("十位 · 第一次点按", selection: Binding(
                    get: { model.tens }, set: { model.select(tens: $0, ones: model.ones) }
                )) {
                    ForEach(CalculatorPlan.allowedTens, id: \.self) { Text($0).tag($0) }
                }
                .accessibilityIdentifier("lab.tens")
                Picker("个位 · 第二次点按", selection: Binding(
                    get: { model.ones }, set: { model.select(tens: model.tens, ones: $0) }
                )) {
                    ForEach(0...9, id: \.self) { Text(String($0)).tag(String($0)) }
                }
                .accessibilityIdentifier("lab.ones")
                Text("首位 1 和 6 在画面复核中不稳定，暂不支持。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 12) {
                if model.phase.isWaiting { ProgressView() }
                Text(model.phase.title)
                    .font(.headline)
                    .accessibilityIdentifier("lab.phase")
                Spacer()
            }
            Text(verbatim: model.status)
                .font(.callout)
                .accessibilityIdentifier("lab.status")
            if model.phase == .pairing, let check = model.pairingCheck {
                Text(verbatim: check.rawValue).font(.callout).accessibilityIdentifier("lab.pairingCheck")
            }
        } header: {
            Text("iOS 27 实验版 · 仅限本机")
        }

        Section {
            controls
        } header: {
            Text(model.phase.step)
                .accessibilityIdentifier("lab.progress")
        }
    }

    @ViewBuilder private func goalEditor(_ draft: String) -> some View {
        Section {
            TextField("在系统计算器输入 42 并核对", text: Binding(
                get: { model.goalDraft ?? "" },
                set: { if model.goalDraft != nil { model.editGoal($0) } }
            ), axis: .vertical)
            .lineLimit(1...3)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .accessibilityIdentifier("lab.goal.text")
            Text("例如：Enter 42 in the system calculator and verify.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            if let candidate = CalculatorGoal.parse(draft) {
                Text(verbatim: candidate.progression)
                    .font(.title2.monospacedDigit().bold())
                    .accessibilityIdentifier("lab.goal.preview")
                Button("使用目标 \(candidate.digits)") {
                    guard scenePhase == .active else { return }
                    resetConsent()
                    model.applyGoal(candidate)
                }
                .accessibilityIdentifier("lab.goal.apply")
            } else {
                Text("请明确要求在系统计算器输入两位数并核对。首位不能是 0、1 或 6，不支持算式或其他操作。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Button("放弃草稿，返回手动选择", role: .cancel) {
                resetConsent()
                model.discardGoal()
            }
            .accessibilityIdentifier("lab.goal.discard")
        } header: {
            Text("用一句话设置目标")
        } footer: {
            Text("只在本机解析，不会启动连接或点按。设置目标后仍需你单独授权。")
        }
    }

    @ViewBuilder private var controls: some View {
        switch model.phase {
        case .idle, .stopped, .failed, .verified:
            if model.phase != .idle {
                Text("如需再次验证，请先把系统计算器清零并确认画面无敏感内容，然后返回此页重新连接、重新授权。")
            }
            Text("请先确认本机已启用开发者模式、开发者服务就绪并已连接 Wi-Fi。按系统提示允许本地网络访问。")
            Text("先检查本机配对。未配对时不会启动隧道，也不会采集画面。")
            Button("检查本机配对") {
                guard scenePhase == .active, model.goalDraft == nil, model.canSelectPlan else { return }
                model.controller.preparePairing()
            }
            .disabled(model.visualMode && (model.visualGoal == nil || dictation.active))
            .accessibilityIdentifier("lab.prepare")
            Label("完成本机配对后再启用内置隧道。", systemImage: "2.circle")
            Label("将计算器清零并保持竖屏，再回来授权画面连接。", systemImage: "3.circle")
            Label(model.visualMode ? "授权一次，立即切到计算器，等待模型核对最后的读数。" : "单独确认本次点按，立即切到计算器，等待显示 \(model.plan.digits)。", systemImage: "4.circle")
        case .checking:
            Text("请留在本页，正在检查已有配对。")
        case .needsTunnel:
            Text("请本人在系统弹窗中核对 OpenPocket 的 VPN 配置。此步不读取画面，可能中断原有 VPN。")
            Button("启用本机隧道") { model.controller.enableTunnel() }
                .accessibilityIdentifier("lab.tunnel")
        case .connecting:
            Text("等待系统授权和本机隧道连接。请留在此页。")
        case .unpaired:
            Text("本机 OpenPocket 使用 DeviceHub 的电脑配对协议，设置中可能显示电脑图标。只选本次的 OpenPocket 短名称，不用连接电脑。")
            Text("点按后先留在本页，核对本地网络权限。等「已可发现」且本机广播一致，再切到本机设置。")
            Text("只在本机系统设置中输入配对码。若同意通知，切到设置后可能临时显示配对码，请留意锁屏隐私。不要转发或告诉他人。")
            Button("与本机配对") { model.controller.pair() }
                .accessibilityIdentifier("lab.pair")
            if model.canCompare {
                Text("仅用于排查重复配对无响应。独立测试身份只试一次，保留原身份。若有已配对或待确认的记录则不启动。")
                    .font(.footnote)
                Button("用新身份对照配对一次") { model.controller.comparePairing() }
                    .accessibilityIdentifier("lab.compare")
            }
        case .pairing:
            if model.visualMode, let check = model.pairingCheck {
                Text(verbatim: check.rawValue).font(.callout)
            }
            Text("先看清系统页标题").font(.headline)
            Text("① 若苹果「设置」要求 iPhone 密码：这是设备身份验证，此时可能还没有配对码。仅由本人在确认可信的系统页面完成。")
            Text("② 若系统要求配对码：才使用本次通知或本页显示的码。绝不能在配对码框中使用解锁密码。")
            Text("OpenPocket 不会索要解锁密码。提示不明确就取消，不要猜码或分享任何数字。").font(.footnote)
        case .paired:
            Text("现在打开系统计算器，保持竖屏并清零至 0。确认无敏感内容，直接切回这里，再点下方按钮。")
            Text("连接后会在本机采集 OpenPocket 画面，授权运行前不会发送给模型。请先移除敏感内容。未开始验证时，切到后台即停止。")
            Button("允许读取本应用画面并连接") { model.controller.connect() }
                .accessibilityIdentifier("lab.connect")
        case .starting:
            Text("正在接收本应用画面，尚未识别按键。请保持前台。")
        case .ready:
            Text("当前正在接收本应用画面。只在系统计算器已清零、无敏感内容且可直接切换时开始。")
            Text("授权后立即切到系统计算器。进入后台 4 秒后开始识别，请保持竖屏，不要手动点按。")
            if model.visualMode {
                SecureField("本次使用的 OpenAI API Key", text: $visualKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onChange(of: visualKey) { _, _ in resetConsent() }
                Text(visualDisclosure).font(.footnote)
            }
            Toggle(model.visualMode ? "只授权上面的任务、画面发送和自动点按。" : "我已准备好，只授权本次在后台识别计算器画面，先点 \(model.tens)，再点 \(model.ones)。", isOn: $consent)
                .accessibilityIdentifier("lab.consent")
            Button(model.visualMode ? "开始视觉任务" : "开始验证 \(model.plan.progression)") { confirming = true }
                .disabled(!consent || scenePhase != .active || (model.visualMode && (visualKey.isEmpty || model.visualGoal == nil)))
                .accessibilityIdentifier("lab.arm")
        case .armed, .running:
            Text("请直接切到显示 0 的系统计算器，保持画面不动。不要切到其他应用。切回 OpenPocket 即停止。")
                .font(.headline)
        case .stopping:
            Text("正在结束本次连接，请稍候。")
        }
    }

    private func resetConsent() {
        consent = false
        confirming = false
    }
}

private extension DeviceLabModel.Phase {
    var step: String {
        switch self {
        case .idle, .checking, .unpaired, .pairing: return "1 / 4 · 配对这台 iPhone"
        case .connecting, .needsTunnel: return "2 / 4 · 启用本机 VPN 隧道"
        case .paired, .starting: return "3 / 4 · 准备计算器并连接画面"
        case .ready, .armed, .running: return "4 / 4 · 单次授权与验证"
        case .stopping: return "结束本次连接"
        case .stopped, .failed, .verified: return "重新开始 · 1 / 4 检查本机配对"
        }
    }

    var isWaiting: Bool {
        switch self {
        case .checking, .connecting, .pairing, .starting, .armed, .running, .stopping: return true
        default: return false
        }
    }

    var canStop: Bool {
        switch self {
        case .idle, .stopped, .stopping, .verified, .failed: return false
        default: return true
        }
    }

    var title: String {
        switch self {
        case .idle: return "尚未连接"
        case .checking: return "检查配对"
        case .needsTunnel: return "已配对 · 待启用隧道"
        case .connecting: return "正在连接本机"
        case .unpaired: return "等待配对"
        case .pairing: return "正在配对"
        case .paired: return "已配对"
        case .starting: return "正在确认画面连接"
        case .ready: return "等待本次授权"
        case .armed: return "等待切换至计算器"
        case .running: return "正在验证"
        case .stopping: return "正在停止"
        case .stopped: return "已停止"
        case .verified: return "验证通过"
        case .failed: return "验证未完成"
        }
    }
}
