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
    private var client: DeviceHubClient?
    private var target: DeviceID?
    private var session: DeviceSession?
    private var runtime: CellUseRuntime?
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

    private static func localClient(liveVideo: Bool) throws -> DeviceHubClient {
        let route = try ConnectionRoute(mode: .localVPN, peer: TunnelConfiguration.standard.deviceAddress)
        guard VPNRouteCheck.status(for: route) == .tunnel else { throw TunnelError.connectionStopped }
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
        let config = try DeviceHubTransportConfiguration(controllerDisplayName: "OpenPocket",
            controllerModel: "iPhone", remoteTargetPolicy: .authenticatedDevices)
        let persistence = PairingPersistenceClient.live(descriptor: .pairingVault(service: "ai.openpocket.mobile.lab"))
        return DeviceHubClient.live(nativeSessions: native, configuration: config,
                                    diagnostics: recorder, pairingPersistence: persistence)
    }

    func enableTunnel() {
        guard mayStart, let view, !view.visualMode || view.visualGoal != nil else { return }
        let liveVideo = view.visualMode
        let id = UUID()
        generation = id
        set(.connecting, "请在系统弹窗中核对并允许 OpenPocket 本机隧道。")
        limit(90, "连接超时，已停止。")
        operation = Task { [weak self] in
            guard let self else { return }
            do {
                try await tunnel.connect(displayName: "OpenPocket 本机验证")
                guard generation == id, !Task.isCancelled else { return }
                let local = try Self.localClient(liveVideo: liveVideo)
                let paired = try await local.pairedDevices()
                guard generation == id, !Task.isCancelled else { return }
                client = local
                timeout?.cancel()
                if paired.isEmpty {
                    set(.unpaired, "隧道就绪。请只配对这台 iPhone。")
                } else if paired.count == 1, let device = paired.first, device.pairingState == .paired {
                    target = device.id
                    set(.paired, "已有一条本机配对。连接前请清空系统计算器，保持竖屏。")
                } else {
                    end(.failed, "配对不唯一，未选择任何设备。")
                }
            } catch {
                if generation == id { end(.failed, "无法连接本机隧道。请检查网络扩展签名与系统授权。") }
            }
        }
    }


    func pair() {
        guard view?.phase == .unpaired, UIApplication.shared.applicationState == .active else { return }
        guard let client, tunnel.status == .connected else {
            end(.failed, "本机隧道已断开，未开始配对。请重新启用隧道。")
            return
        }
        let id = generation
        set(.pairing, "请在这台手机的“设置 → 隐私与安全性 → 开发者模式”中选择 OpenPocket。")
        limit(90, "配对未完成，请回到应用重试。")
        operation = Task { [weak self] in
            guard let self else { return }
            let notifications = UNUserNotificationCenter.current()
            let allowed = (try? await notifications.requestAuthorization(options: [.alert])) ?? false
            guard generation == id, !Task.isCancelled else { return }
            canNotify = allowed
            do {
                for try await event in client.pair(PairingRequest()) {
                    guard generation == id, !Task.isCancelled else { return }
                    switch event {
                    case .advertising: break
                    case .waitingForCodeEntry(let code):
                        clearNotice()
                        view?.pairingCode = code.displayValue
                        showCodeIfNeeded()
                    case .saving:
                        clearNotice()
                    case .paired(let device):
                        clearNotice()
                        target = device.id
                        timeout?.cancel()
                        releaseLease()
                        set(.paired, "配对已保存至本机钥匙串。请返回并连接。")
                        return
                    }
                }
            } catch { /* Report only a generic status, never pairing data. */ }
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
            } catch { /* Do not echo transport information or device names. */ }
            if generation == id { end(.failed, "无法连接本机。请确认已在此设备准备好开发者服务。") }
        }
    }

    private func observe(_ opened: DeviceSession, _ id: UUID) {
        events = Task { [weak self] in
            do {
                for try await update in opened.events {
                    guard let self, generation == id, !Task.isCancelled else { return }
                    guard update.generation.rawValue == opened.id.rawValue else {
                        end(.failed, "画面和输入状态不属于同一会话。")
                        return
                    }
                    switch update.event {
                    case .hidReadinessChanged(let ready):
                        inputReady = ready == .ready
                        runtime?.updateInputReadiness(inputReady)
                        if !inputReady && view?.phase != .starting {
                            end(.failed, "输入服务已断开，已停止。"); return
                        }
                    case .ended:
                        end(.failed, "连接中断，未验证结果。"); return
                    default: break
                    }
                }
            } catch {}
            if let self, generation == id { end(.failed, "开发者服务已结束。") }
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
            if let self, generation == id { end(.failed, "画面流已停止，未确认结果。") }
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
            run = CellUseRuntime(runID: id, session: session, agent: CalculatorAgent(plan: plan),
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
            } else if goal == nil, CalculatorAgent.verified(snapshot) {
                self.end(.verified, "画面已核对 \(plan.progression)。请在系统计算器再次核实。")
            } else {
                let reason: String
                switch snapshot.stopReason {
                case "deliveryUncertainNoRetry": reason = "点按送达状态不明，请在计算器核对。"
                case "agentFailed": reason = goal == nil ? "计算器画面、键盘布局或读数未通过校验。" : "画面、模型响应或实际读数未通过验证，未切换到其他模式。"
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
            // Cancelling the app switcher must not arm a later unrelated exit.
            if view?.phase == .armed || view?.phase == .running {
                end(.stopped, "已返回 OpenPocket，停止本次验证。请重新确认后再试。")
            }
            releaseLease()
        case .background:
            background = true
            if view?.phase == .pairing {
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
            } else if let phase = view?.phase, [.starting, .ready, .armed, .connecting].contains(phase) {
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

    private func showCodeIfNeeded() {
        guard canNotify, background, notice == nil, view?.phase == .pairing,
              let code = view?.pairingCode else { return }
        let token = "OpenPocket.DeviceLab.pair.\(UUID())"
        notice = token
        Task { [weak self] in
            guard self?.notice == token else { return }
            let content = UNMutableNotificationContent()
            content.title = "OpenPocket 本机配对"
            content.body = code
            let center = UNUserNotificationCenter.current()
            try? await center.add(.init(identifier: token, content: content, trigger: nil))
            if self?.notice != token {
                center.removePendingNotificationRequests(withIdentifiers: [token])
                center.removeDeliveredNotifications(withIdentifiers: [token])
            }
        }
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
        target = nil
        canNotify = false
        clearNotice()
        tunnel.disconnect()
        // Publish before iOS can suspend us, even if teardown is delayed.
        set(final, message)
        operation = nil
        events = nil
        frames = nil
        timeout = nil
        Task { await opened?.disconnect() }
        releaseLease()
    }
}
