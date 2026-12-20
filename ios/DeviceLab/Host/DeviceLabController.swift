import CellUse
import CellUseRuntime
import CellUseTunnel
import DeviceHubClient
import DeviceHubCore
import DeviceHubDiagnostics
import DeviceHubLive
import DeviceHubMedia
import DeviceHubPersistence
import DeviceHubTransport
import NetworkExtension
import PhoneProbeCore
import SwiftUI
import UserNotifications

/// Development build only. There is no network command server, arbitrary
/// target selector, imported pairing record or script at this boundary.
@MainActor
final class DeviceLabController {
    private weak var view: DeviceLabModel?
    private let tunnel = CellUseTunnelController(providerBundleIdentifier: "ai.openpocket.mobile.tunnel")
    private var notice: String?
    private var canNotify = false
    private var pairingRecorder: DiagnosticRecorder?
    private var advertisedName = ""
    private var pairingEndpoint: PairingEndpoint?
    private var resolution: PairingResolution?
    private var persistence: PairingPersistenceClient?
    private static let comparisonUsed = "OpenPocket.deviceLab.comparisonStarted"
    private var client: DeviceHubClient?
    private var target: DeviceID?
    private var session: DeviceSession?
    private var runtime: CellUseRuntime?
    private var rejection: OfflineReceipt.FailureStage?
    private var visual: VisualAgent?
    private var generation = UUID()
    private var operation: Task<Void, Never>?
    private var events: Task<Void, Never>?
    private var frames: Task<Void, Never>?
    private var timeout: Task<Void, Never>?
    private var lease: UIBackgroundTaskIdentifier = .invalid
    private var inputReady = false
    private var lastFrame: Date?
    private var background = false
    private var armDeadline: ContinuousClock.Instant?

    init(model: DeviceLabModel) { view = model }

    private func set(_ phase: DeviceLabModel.Phase, _ message: String) {
        view?.phase = phase
        view?.status = message
    }

    private var mayStart: Bool {
        guard let phase = view?.phase else { return false }
        return [.idle, .failed, .verified, .stopped].contains(phase) &&
            UIApplication.shared.applicationState == .active
    }

    private func limit(_ seconds: Int, _ message: String) {
        timeout?.cancel()
        let id = generation
        timeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            guard let self, self.generation == id, !Task.isCancelled else { return }
            self.end(.failed, message)
        }
    }

    private func localClient(liveVideo: Bool, persistence: PairingPersistenceClient) throws -> DeviceHubClient {
        let route = try ConnectionRoute(mode: .localVPN, peer: TunnelConfiguration.standard.deviceAddress)
        // Pairing uses a device-initiated Bonjour listener, not the control
        // route. RoutedNativeClient still requires the tunnel for all sessions.
        let native = RoutedNativeClient.wrap(try NativeSessionClient.deviceHubLive(probeScreenshots: !liveVideo),
                                             route: route, diagnostics: RouteDiagnostics(mode: .localVPN))
        // Diagnostics stay in a bounded volatile buffer, with no disk or upload clients.
        let recorder = try DiagnosticRecorder(
            context: DiagnosticWireContext(installationID: UUID(), sessionID: UUID(),
                                           appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0",
                                           buildNumber: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"),
            policy: DiagnosticRetentionPolicy(maximumEventCount: 24, maximumEncodedByteCount: 65_536),
            persistence: .init(load: { nil }, save: { _ in }, clear: {}),
            uploader: .init(upload: { _ in }), now: { Date() })
        // Public, short-lived Bonjour display label; unrelated to the PIN,
        // device identifier, or the identity stored in the pairing vault.
        advertisedName = "OpenPocket-" + String(UUID().uuidString.prefix(4))
        pairingRecorder = recorder
        let endpoint = PairingEndpoint()
        pairingEndpoint = endpoint
        // Match the upstream Pairable Host protocol profile, but not its
        // generic display name. Settings must identify this exact app/run.
        let profile = try DeviceHubProductionComposition.makeTransportConfiguration(controllerDeviceName: advertisedName)
        let config = try DeviceHubTransportConfiguration(controllerDisplayName: advertisedName,
            controllerModel: profile.controllerModel, remoteTargetPolicy: .authenticatedDevices,
            requestedPairingPort: endpoint.port)
        return DeviceHubClient.live(nativeSessions: native, configuration: config,
                                    diagnostics: recorder, pairingPersistence: persistence)
    }

    /// Only use typed, public errors here. Underlying errors can contain
    /// addresses, device names or other private transport information.
    private static func connectionMessage(_ error: Error, fallback: String) -> String {
        if let failure = error as? TunnelError {
            switch failure {
            case .invalidAddresses, .invalidConfiguration: return "本机 VPN 配置不兼容或有重复，请检查 OpenPocket 的 VPN 配置。"
            case .operationInProgress, .configurationInUse: return "本机 VPN 仍在切换，请等状态稳定后再试。"
            case .connectionTimedOut: return "启动本机 VPN 超时，请检查系统中的 OpenPocket VPN 状态。"
            case .connectionStopped, .packetWriteFailed: return "本机 VPN 启动时中断，请检查系统中的 OpenPocket VPN 状态。"
            @unknown default: return fallback
            }
        }
        guard let failure = error as? DeviceHubError else { return fallback }
        switch failure {
        case .localNetworkDenied: return "没有本地网络权限。请在「设置 → 隐私与安全性 → 本地网络」查看 OpenPocket 的权限。"
        case .pairingTimedOut: return "配对超时。请等显示「已可发现」后再切到本机设置。"
        case .pairingRejected: return "系统未接受本次配对。请确认只选择本机的 OpenPocket。"
        case .incorrectPairingCode: return "本次配对码不匹配。请重新配对，只在本机设置中输入新码。"
        case .needsPairing: return "本机尚未完成配对，请先配对。"
        case .developerModeDisabled: return "本机开发者模式不可用，请检查系统设置。"
        case .deviceLocked: return "设备已锁定，请解锁后重试。"
        case .deviceBusy: return "设备服务正忙，请先结束其他控制会话。"
        case .developerImageUnavailable:
            return "未找到已准备好的开发者镜像。请用兼容的 Xcode 准备此设备，无需重配。"
        case .developerImageIncompatible:
            return "开发者镜像缺少必需服务或不兼容。请用 Xcode 27 的 Device Hub 准备此 iPhone，保留当前配对。"
        case .corruptPairingRecord: return "本机配对记录无法读取或保存，未自动删除任何记录。"
        case .peerAuthenticationFailed: return "本机配对身份验证失败，未建立连接。"
        case .malformedDeviceAnnouncement, .unsupportedProtocolVersion: return "本机服务信息或协议版本不兼容。"
        case .deviceOffline, .connectionLost: return "本机服务不可达或连接中断，请检查 Wi-Fi 和本机隧道。"
        case .secureConnectionFailed: return "无法建立安全连接，请检查本地网络授权和本机开发者服务。"
        case .mediaStalled, .decoderFailed: return "画面传输或解码失败，未继续操作。"
        @unknown default: return fallback
        }
    }

    func preparePairing() {
        guard mayStart, let view, !view.visualMode || view.visualGoal != nil else { return }
        checkVaults(view, comparison: false)
    }

    func comparePairing() {
        guard let view, view.phase == .unpaired, !view.visualMode, view.canCompare,
              UIApplication.shared.applicationState == .active,
              !UserDefaults.standard.bool(forKey: Self.comparisonUsed) else { return }
        checkVaults(view, comparison: true)
    }

    private func checkVaults(_ view: DeviceLabModel, comparison: Bool) {
        let liveVideo = view.visualMode
        let id = UUID()
        generation = id
        view.pairingCheck = nil
        view.canCompare = false
        set(.checking, "正在检查此应用的本机配对记录，不会读取画面。")
        limit(15, "本机配对检查超时。")
        operation = Task { [weak self] in
            guard let self else { return }
            do {
                // Fresh stores force fresh Keychain reads. pairingRecords
                // includes pending records and never generates an identity.
                let original = PairingPersistenceClient.live(descriptor: .pairingVault(service: "ai.openpocket.mobile.lab"))
                let alternate = PairingPersistenceClient.live(descriptor: .pairingVault(service: "ai.openpocket.mobile.lab.comparison-v1"))
                let a = try await original.pairingRecords().count
                let b = try await alternate.pairingRecords().count
                guard generation == id, !Task.isCancelled else { return }
                let vault: PairingPersistenceClient
                switch PairingChoice.select(original: a, comparison: b, requestComparison: comparison) {
                case .blocked:
                    end(.failed, "已有配对或记录冲突，未创建测试身份，未更改任何记录。")
                    return
                case .original: vault = original
                case .comparison: vault = alternate
                }
                persistence = vault
                let local = try localClient(liveVideo: liveVideo, persistence: vault)
                let devices = try await local.pairedDevices()
                guard generation == id, !Task.isCancelled else { return }
                client = local
                timeout?.cancel()
                if devices.isEmpty {
                    set(.unpaired, "请先配对本机。此步骤不会开启 VPN。")
                    if comparison {
                        guard UIApplication.shared.applicationState == .active else {
                            end(.stopped, "已切到后台，未启动对照配对。")
                            return
                        }
                        UserDefaults.standard.set(true, forKey: Self.comparisonUsed)
                        pair()
                    } else {
                        view.canCompare = !liveVideo && !UserDefaults.standard.bool(forKey: Self.comparisonUsed)
                    }
                } else if devices.count == 1, let device = devices.first, device.pairingState == .paired {
                    target = device.id
                    set(.needsTunnel, "已有本机配对，请启用内置隧道。")
                } else {
                    end(.failed, "配对不唯一，未选择任何设备。")
                }
            } catch {
                if generation == id { end(.failed, Self.connectionMessage(error, fallback: "无法检查本机配对。")) }
            }
        }
    }

    func enableTunnel() {
        guard view?.phase == .needsTunnel, UIApplication.shared.applicationState == .active,
              let client, let target else { return }
        let id = generation
        set(.connecting, "请在系统弹窗中核对并允许 OpenPocket 本机隧道。")
        limit(90, "连接超时，已停止。")
        operation = Task { [weak self] in
            guard let self else { return }
            var stage = "启用 VPN"
            var fallback = "系统未完成本机 VPN 配置或授权，请检查 OpenPocket 的 VPN 状态。"
            do {
                try await tunnel.connect(displayName: "OpenPocket 本机验证")
                guard generation == id, !Task.isCancelled else { return }
                // NEVPNStatus.connected can precede the route becoming visible.
                // Wait only for this destination; never fall back to direct Wi-Fi.
                stage = "检查本机路由"
                fallback = "本机 VPN 已启动，但开发者服务路由未就绪。"
                set(.connecting, "VPN 已启动，正在检查本机路由。")
                let route = try ConnectionRoute(mode: .localVPN, peer: TunnelConfiguration.standard.deviceAddress)
                let deadline = ContinuousClock.now.advanced(by: .seconds(3))
                while VPNRouteCheck.status(for: route) != .tunnel {
                    guard tunnel.status == .connected, ContinuousClock.now < deadline else {
                        end(.failed, fallback)
                        return
                    }
                    try await Task.sleep(for: .milliseconds(150))
                    guard generation == id, !Task.isCancelled else { return }
                }
                stage = "读取配对记录"
                fallback = "无法读取本机配对记录。"
                let paired = try await client.pairedDevices()
                guard generation == id, !Task.isCancelled else { return }
                guard tunnel.status == .connected else {
                    end(.failed, "读取配对记录时本机隧道已断开。")
                    return
                }
                timeout?.cancel()
                releaseLease()
                if paired.count == 1, paired.first?.id == target, paired.first?.pairingState == .paired {
                    set(.paired, "配对和隧道就绪。连接前请清空系统计算器，保持竖屏。")
                } else {
                    end(.failed, "配对已经改变，未连接画面。")
                }
            } catch {
                if generation == id { end(.failed, stage + "：" + Self.connectionMessage(error, fallback: fallback)) }
            }
        }
    }


    func pair() {
        guard view?.phase == .unpaired, UIApplication.shared.applicationState == .active else { return }
        guard let client, let endpoint = pairingEndpoint, let persistence else { return }
        let id = generation
        set(.pairing, "请留在本页，核对通知和本地网络权限，等待显示「已可发现」。")
        limit(90, "未能发布配对服务，请检查本地网络授权和 Wi-Fi。")
        operation = Task { [weak self] in
            guard let self else { return }
            let notifications = UNUserNotificationCenter.current()
            let allowed = (try? await notifications.requestAuthorization(options: [.alert])) ?? false
            let settings = await notifications.notificationSettings()
            guard generation == id, !Task.isCancelled else { return }
            canNotify = allowed && settings.authorizationStatus == .authorized && settings.alertSetting == .enabled
            var published = false
            do {
                for try await event in client.pair(PairingRequest()) {
                    guard generation == id, !Task.isCancelled else { return }
                    switch event {
                    case .advertising:
                        endpoint.published()
                        published = true
                        acquireLease()
                        guard generation == id, lease != .invalid else { return }
                        let instance = try await persistence.loadOrCreateControllerIdentity().identifier.rawValue
                        guard generation == id, !Task.isCancelled else { return }
                        let probe = PairingResolution(instance: instance, port: endpoint.port, label: advertisedName)
                        resolution = probe
                        view?.pairingCheck = .pending
                        probe.start { [weak self] result in
                            guard let self, self.generation == id, self.view?.phase == .pairing else { return }
                            self.view?.pairingCheck = result
                        }
                        let hint = "先区分设备密码与配对码。系统明确要求配对码时，才回本页看码。"
                        set(.pairing, "已可发现。现在前往本机「设置 → 隐私与安全性 → 开发者模式」，只选择「\(advertisedName)」。" + hint)
                        limit(90, "未在时限内完成配对。请等显示「已可发现」后再切到本机设置。")
                    case .waitingForCodeEntry(let code):
                        stopResolution()
                        clearNotice()
                        view?.pairingCode = code.displayValue
                        set(.pairing, "已收到本机配对码，请立即返回系统设置输入。")
                        showCodeIfNeeded()
                    case .saving:
                        stopResolution()
                        clearNotice()
                        set(.pairing, "已收到配对确认，正在保存至本机钥匙串。")
                    case .paired(let device):
                        stopResolution()
                        clearNotice()
                        target = device.id
                        timeout?.cancel()
                        releaseLease()
                        set(.needsTunnel, "配对已保存至本机钥匙串。请返回后启用内置隧道。")
                        return
                    }
                }
            } catch {
                if generation == id {
                    if !published { endpoint.failedBeforePublication() }
                    end(.failed, "配对：" + Self.connectionMessage(error, fallback: "未完成配对，请检查本地网络权限和开发者模式。"))
                }
                return
            }
            if generation == id { end(.failed, "未完成配对。请检查开发者模式、Wi-Fi 和本地网络授权。") }
        }
    }

    func connect() {
        guard view?.phase == .paired, UIApplication.shared.applicationState == .active else { return }
        guard let client, let target, tunnel.status == .connected else {
            end(.failed, "本机隧道或配对不可用，未连接画面。请重新启用隧道。")
            return
        }
        let id = generation
        set(.starting, "等待本机画面和输入服务。此时不存图，也不向模型发送画面。")
        if view?.visualMode == false { Task.detached(priority: .userInitiated) { DigitGlyphs.prepare() } }
        limit(35, "未收到本机画面或输入未就绪。请检查开发者服务、Wi-Fi 与系统版本。")
        operation = Task { [weak self] in
            guard let self else { return }
            do {
                for await devices in client.availability() {
                    guard generation == id, !Task.isCancelled else { return }
                    guard devices.contains(where: { $0.id == target && $0.reachability == .reachable }) else { continue }
                    guard tunnel.status == .connected else { break }
                    let opened = try await client.connect(target)
                    guard generation == id, !Task.isCancelled, opened.device.id == target else {
                        await opened.disconnect()
                        return
                    }
                    session = opened
                    observe(opened, id)
                    return
                }
            } catch {
                if generation == id {
                    end(.failed, "连接画面：" + Self.connectionMessage(error, fallback: "连接失败，请确认开发者服务已就绪。"))
                }
                return
            }
            if generation == id { end(.failed, "无法连接本机。请确认已在此设备准备好开发者服务。") }
        }
    }

    private func observe(_ opened: DeviceSession, _ id: UUID) {
        events = Task { [weak self] in
            var stage = "建立会话"
            do {
                for try await update in opened.events {
                    guard let self, generation == id, !Task.isCancelled else { return }
                    guard update.generation.rawValue == opened.id.rawValue else {
                        end(.failed, "画面和输入状态不属于同一会话。")
                        return
                    }
                    switch update.event {
                    case .phaseChanged(let phase):
                        switch phase {
                        case .locating: stage = "定位本机"
                        case .verifyingPairing: stage = "验证配对记录"
                        case .openingTunnel: stage = "建立开发者连接"
                        case .discoveringServices: stage = "发现开发者服务"
                        case .preparingDeveloperServices: stage = "检查开发者模式和镜像"
                        case .startingDisplay: stage = "启动显示或输入服务"
                        case .capturingScreenshot: stage = "接收本机画面"
                        case .ready: stage = "会话运行"
                        @unknown default: stage = "设备会话"
                        }
                        if view?.phase == .starting { set(.starting, stage + "…") }
                    case .hidReadinessChanged(let ready):
                        inputReady = ready == .ready
                        runtime?.updateInputReadiness(inputReady)
                        if !inputReady && view?.phase != .starting {
                            end(.failed, "输入服务已断开，已停止。"); return
                        }
                    case .ended(let error):
                        let reason = error.map { Self.connectionMessage($0, fallback: "连接中断，未验证结果。") }
                            ?? "设备已结束会话，未验证结果。"
                        end(.failed, stage + "：" + reason)
                        return
                    default: break
                    }
                }
            } catch {
                guard let self, generation == id, !Task.isCancelled else { return }
                end(.failed, stage + "：" + Self.connectionMessage(error, fallback: "开发者服务中断，未验证结果。"))
                return
            }
            if let self, generation == id { end(.failed, stage + "：开发者服务已结束。") }
        }


        frames = Task { [weak self] in
            let feed = CalculatorFeed()
            var video = LiveFrameGate()
            for await frame in opened.frames {
                guard let self, generation == id, !Task.isCancelled else { return }
                if view?.visualMode == true {
                    switch video.admit(frame, session: opened.id.rawValue) {
                    case .skip: continue
                    case .reject: end(.failed, "实时视频中断、错序或画面已过期。"); return
                    case .accept: break
                    }
                }
                guard frame.metadata.generation.rawValue == opened.id.rawValue,
                      frame.metadata.orientation == .portrait,
                      tunnel.status == .connected, UIApplication.shared.isProtectedDataAvailable else {
                    end(.failed, "连接、朝向或锁屏状态改变。"); return
                }
                lastFrame = frame.metadata.receivedAt
                if view?.phase == .starting && inputReady && fresh {
                    set(.ready, "本机画面与输入服务已就绪。只允许一次计算器验证。")
                    limit(60, "未在时限内确认，已断开。")
                }
                if view?.phase == .running && background, let runtime {
                    feed.receive(frame, inputReady: inputReady, into: runtime)
                }
            }
            guard let self, generation == id, !Task.isCancelled else { return }
            // The transport queues .ended(error) before closing its frame
            // stream, but these two main-actor consumers may resume in either
            // order. Never keep a live task armed to wait for diagnostics.
            if view?.phase == .starting {
                lastFrame = nil
                inputReady = false
                do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
                guard generation == id, !Task.isCancelled else { return }
            }
            end(.failed, "画面流已停止，未确认结果。")
        }
    }

    private var fresh: Bool {
        guard let lastFrame else { return false }
        let maxAge = view?.visualMode == true ? LiveFrameGate.maximumAge : 2
        return (0...maxAge).contains(Date().timeIntervalSince(lastFrame))
    }

    func arm(visualKey: String? = nil) {
        guard let view, view.phase == .ready else { return }
        guard !background, UIApplication.shared.applicationState == .active,
              inputReady, fresh, tunnel.status == .connected, let session else {
            end(.failed, "连接未就绪或画面过期，未执行。"); return
        }
        let id = generation
        // Snapshot the disclosed goal. No API credentials or remote
        // requests are used by the local mode, even when Keychain is populated.
        let plan = view.plan
        let goal = view.visualGoal
        let run: CellUseRuntime
        if view.visualMode {
            guard let goal, let visualKey, let channel = try? RealtimeVision(apiKey: visualKey) else {
                end(.failed, "视觉任务或本次 API 密钥无效，未发送画面。"); return
            }
            let agent = VisualAgent(runID: id, goal: goal, client: channel)
            visual = agent
            run = CellUseRuntime(runID: id, session: session, agent: agent,
                                 configuration: VisualAgent.limits(for: goal))
        } else {
            guard visualKey == nil else { end(.failed, "执行模式不一致。"); return }
            guard OfflineReceipt.write(runID: id, reason: .armed) else {
                end(.failed, "无法保存离线验收标记，未执行。"); return
            }
            let agent = CalculatorAgent(plan: plan) { [weak self] issue in
                guard let self, self.generation == id else { return }
                self.rejection = OfflineReceipt.FailureStage(rawValue: issue.rawValue) ?? .unknown
            }
            run = CellUseRuntime(runID: id, session: session, agent: agent,
                                 configuration: CalculatorAgent.limits)
        }
        runtime = run
        run.onEnded = { [weak self, weak run] in
            guard let self, let run, self.generation == id else { return }
            let snapshot = run.snapshot
            if let goal, self.fresh, self.inputReady, self.background,
               self.tunnel.status == .connected, UIApplication.shared.isProtectedDataAvailable,
               VisualAgent.verified(snapshot, goal: goal) {
                self.end(.verified, "模型已读回 \(goal.result)，与本机核算相符。\(snapshot.acceptedTapCount) 次点按，\(snapshot.observations.count) 帧。请在系统计算器核实。")
            } else if goal == nil, self.background, self.fresh, self.inputReady,
                      self.tunnel.status == .connected, UIApplication.shared.isProtectedDataAvailable,
                      CalculatorAgent.verified(snapshot) {
                self.end(.verified, "画面已核对 \(plan.progression)。请在系统计算器再次核实。")
            } else {
                let reason: String
                switch snapshot.stopReason {
                case "deliveryUncertainNoRetry": reason = "点按送达状态不明，请在计算器核对。"
                case "agentFailed": reason = goal == nil ? (self.rejection ?? .unknown).message : "画面、模型响应或实际读数未通过验证，未切换到其他模式。"
                case "screenChangedDuringDecision": reason = "识别期间画面发生变化或无法复核，已停止。"
                case "freshFrameTimedOut", "staleDecision", "decisionTimedOut", "runTimedOut":
                    reason = "没能在限时内用新画面核对结果。"
                case "inputContextChanged", "screenDimensionsChanged": reason = "输入状态或画面尺寸变化，已停止。"
                default: reason = "未完成读数核验。"
                }
                self.end(.failed, "\(reason)已接收 \(snapshot.acceptedTapCount) 次点按请求，不会自动重试。")
            }
        }
        armDeadline = .now.advanced(by: .seconds(15))
        set(.armed, "请立即通过应用切换器切到已清零的计算器。4 秒后开始识别。")
        limit(15, "未及时切换到计算器。")
    }

    func sceneChanged(_ phase: ScenePhase) {
        switch phase {
        case .inactive:
            if background && view?.phase == .running {
                background = false
                end(.stopped, "切回应用时已停止验证。")
            }
        case .active:
            background = false
            clearNotice(keepCode: true)
            if view?.phase == .pairing { refreshPairingStage() }
            // Cancelling the app switcher must not arm a later unrelated exit.
            if view?.phase == .armed || view?.phase == .running {
                end(.stopped, "已返回 OpenPocket，停止本次验证。请重新确认后再试。")
            }
            releaseLease()
        case .background:
            background = true
            if view?.phase == .connecting {
                // iOS can put us in the background to confirm the VPN
                // configuration. This phase cannot collect frames or input.
                acquireLease()
            } else if view?.phase == .pairing {
                acquireLease()
                showCodeIfNeeded()
            } else if view?.phase == .armed, let runtime, inputReady, fresh, tunnel.status == .connected {
                // Task.sleep may be resumed late while the main actor is busy.
                guard let deadline = armDeadline, ContinuousClock.now < deadline else {
                    end(.failed, "授权已过期，未启动。请重新确认。")
                    return
                }
                armDeadline = nil
                acquireLease()
                guard lease != .invalid else { return }
                set(.running, "正在本机核对计算器。")
                limit(24, "本次验证超时，未确认结果。")
                runtime.start()
            } else if let phase = view?.phase, [.starting, .ready, .armed].contains(phase) {
                end(.stopped, "未授权执行，切换应用时已断开。")
            }
        default: break
        }
    }


    func stop() {
        guard let phase = view?.phase, ![.idle, .failed, .verified, .stopped, .stopping].contains(phase) else { return }
        end(.stopped, "已请求停止本次任务和 OpenPocket 隧道。")
    }

    private func acquireLease() {
        guard lease == .invalid else { return }
        let id = generation
        lease = UIApplication.shared.beginBackgroundTask(withName: "OpenPocket Calculator QA") { [weak self] in
            guard let self, self.generation == id else { return }
            self.releaseLease()
            self.end(.failed, "系统结束了本次后台时间。")
        }
        if lease == .invalid { end(.failed, "系统未授予后台时间。") }
    }

    private func releaseLease() {
        guard lease != .invalid else { return }
        UIApplication.shared.endBackgroundTask(lease)
        lease = .invalid
    }

    // The system can present the input sheet before the native handshake
    // reaches us. Distinguish these states without recording any raw events.
    private func refreshPairingStage() {
        guard let pairingRecorder else { return }
        let id = generation
        Task { [weak self] in
            let events = await pairingRecorder.snapshot().events
            guard let self, self.generation == id, self.view?.phase == .pairing,
                  self.view?.pairingCode == nil, !self.background else { return }
            guard let last = events.last(where: { $0.category == .pairing }),
                  last.kind != .operationFailed else { return }
            switch last.stage {
            case .advertisingPairing where last.kind == .operationSucceeded:
                self.set(.pairing, "已可发现 · 尚未收到系统请求。只选「\(self.advertisedName)」。若系统还在验证设备身份，配对码可能尚未生成。")
            case .pairing:
                self.set(.pairing, "已收到连接请求 · 正在等待配对码，暂时不要输入。")
            default: break
            }
        }
    }

    private func showCodeIfNeeded() {
        guard canNotify, background, notice == nil, view?.phase == .pairing,
              let code = view?.pairingCode else { return }
        let token = "OpenPocket.DeviceLab.pair.\(UUID())"
        notice = token
        Task { [weak self] in
            guard self?.notice == token, self?.background == true,
                  UIApplication.shared.isProtectedDataAvailable else { return }
            let content = UNMutableNotificationContent()
            content.title = "OpenPocket 本机配对"
            content.body = code
            let center = UNUserNotificationCenter.current()
            do {
                try await center.add(.init(identifier: token, content: content, trigger: nil))
            } catch {
                if self?.notice == token {
                    self?.canNotify = false
                    self?.clearNotice(keepCode: true)
                }
            }
            if self?.notice != token {
                center.removePendingNotificationRequests(withIdentifiers: [token])
                center.removeDeliveredNotifications(withIdentifiers: [token])
            }
        }
    }

    private func stopResolution() {
        resolution?.stop()
        resolution = nil
        view?.pairingCheck = nil
    }

    private func clearNotice(keepCode: Bool = false) {
        if !keepCode { view?.pairingCode = nil }
        guard let notice else { return }
        self.notice = nil
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [notice])
        center.removeDeliveredNotifications(withIdentifiers: [notice])
    }

    private func end(_ final: DeviceLabModel.Phase, _ message: String) {
        var reported = true
        if visual == nil, let snapshot = runtime?.snapshot {
            let reason: OfflineReceipt.Reason = final == .verified && CalculatorAgent.verified(snapshot)
                ? .verified : final == .stopped ? .stopped : .failed
            reported = OfflineReceipt.write(runID: generation, observations: snapshot.observations.count,
                                            acceptedTaps: snapshot.acceptedTapCount, reason: reason,
                                            failureStage: reason == .failed && snapshot.stopReason == "agentFailed" ? rejection : nil)
        }
        rejection = nil
        armDeadline = nil
        generation = UUID()
        let opened = session
        set(.stopping, "正在断开本机连接…")
        timeout?.cancel()
        operation?.cancel()
        events?.cancel()
        frames?.cancel()
        runtime?.cancel("closed", notify: false)
        runtime = nil
        if let visual {
            self.visual = nil
            Task { await visual.stop() }
        }
        session = nil
        inputReady = false
        lastFrame = nil
        client = nil
        persistence = nil
        stopResolution()
        pairingRecorder = nil
        advertisedName = ""
        pairingEndpoint = nil
        target = nil
        canNotify = false
        clearNotice()
        tunnel.disconnect()
        // Publish before iOS can suspend us, even if teardown is delayed.
        set(reported ? final : .failed, reported ? message : "回执写入失败，请直接核对计算器，不要重复操作。")
        operation = nil
        events = nil
        frames = nil
        timeout = nil
        Task { await opened?.disconnect() }
        releaseLease()
    }
}
