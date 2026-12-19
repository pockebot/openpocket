import SwiftUI

struct DeviceLabView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var model = DeviceLabModel()
    @State private var consent = false
    @State private var confirming = false

    var body: some View {
        NavigationStack {
            List {
                Section {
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
                } header: {
                    Text("iOS 27 实验版 · 仅限本机")
                }

                Section {
                    controls
                }

                Section("验证范围") {
                    Label("系统计算器 · 0 → 7 → 77", systemImage: "number.square")
                        .font(.headline)
                    Text("只验证两次点击数字 7。仅按画面匹配，不能可靠核验前台应用身份，可能误识别。不要切到其他应用或接收敏感通知。")
                    Text("画面只在本机处理，不上传、不存图。验证时 OpenPocket 会短暂进入后台，切回即停止验证。停止连接只关闭本应用的隧道。")
                }
                .font(.subheadline)
            }
            .navigationTitle("开发者验证")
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
            .alert("仅授权本次计算器验证？", isPresented: $confirming) {
                Button("取消", role: .cancel) { resetConsent() }
                Button("授权并开始") {
                    guard consent, scenePhase == .active, model.phase == .ready else {
                        return resetConsent()
                    }
                    resetConsent()
                    model.controller.arm()
                }
            } message: {
                Text("现在只切到已清零、无敏感内容的系统计算器。OpenPocket 将在后台短暂读取画面并尝试点两次 7，无法核验应用身份。画面不上传、不存图。切回即停。")
            }
        }
        .overlay {
            if scenePhase != .active {
                Color(uiColor: .systemBackground).ignoresSafeArea()
                    .overlay(Text("OpenPocket").font(.headline))
            }
        }
        .onChange(of: model.phase) { _, _ in resetConsent() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { resetConsent() }
            model.controller.sceneChanged(phase)
        }
        .onDisappear {
            resetConsent()
            if scenePhase == .active, model.phase.canStop { model.controller.stop() }
        }
    }

    @ViewBuilder private var controls: some View {
        switch model.phase {
        case .idle, .stopped, .failed, .verified:
            if model.phase != .idle {
                Text("如需再次验证，请先把系统计算器清零并确认画面无敏感内容，然后返回此页重新连接、重新授权。")
            }
            Text("仅连接刚配对的这台 iPhone。请本人确认系统 VPN 许可，可能影响已有 VPN 连接。此步不会读取画面。")
            Button(model.phase == .idle ? "启用本机隧道" : "重新启用本机隧道") {
                model.controller.enableTunnel()
            }
            .accessibilityIdentifier("lab.tunnel")
        case .connecting:
            Text("等待系统授权和本机隧道连接。请留在此页。")
        case .unpaired:
            Text("只在本机系统设置中输入配对码。若同意通知，切到设置后可能临时显示配对码，请留意锁屏隐私。不要转发或告诉他人。")
            Button("与本机配对") { model.controller.pair() }
                .accessibilityIdentifier("lab.pair")
        case .pairing:
            Text("请按提示在系统设置中完成配对，然后返回 OpenPocket。")
            if scenePhase == .active, let code = model.pairingCode, !code.isEmpty {
                Text(verbatim: code)
                    .font(.title.monospacedDigit().bold())
                    .privacySensitive()
                    .textSelection(.disabled)
            }
        case .paired:
            Text("连接后将立即在本机采集当前 OpenPocket 画面以确认连接，暂不识别按键。请先移除敏感内容。未开始验证时，切到后台即停止。")
            Button("允许读取本应用画面并连接") { model.controller.connect() }
                .accessibilityIdentifier("lab.connect")
        case .starting:
            Text("正在接收本应用画面，尚未识别按键。请保持前台。")
        case .ready:
            Text("当前正在接收本应用画面。只在系统计算器已清零、无敏感内容且可直接切换时开始。")
            Toggle("我确认已准备好，只授权本次在后台识别计算器画面并点击两次 7。", isOn: $consent)
                .accessibilityIdentifier("lab.consent")
            Button("开始验证 0 → 7 → 77") { confirming = true }
                .disabled(!consent || scenePhase != .active)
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
    var isWaiting: Bool {
        switch self {
        case .connecting, .pairing, .starting, .armed, .running, .stopping: return true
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
        case .verified: return "验证通过 · 0 → 7 → 77"
        case .failed: return "验证未完成"
        }
    }
}
