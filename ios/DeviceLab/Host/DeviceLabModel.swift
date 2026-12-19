import Observation

/// Deliberately ephemeral: no pairing code, consent, or connection status
/// survives the lifetime of this view's session.
@MainActor
@Observable
final class DeviceLabModel {
    enum Phase {
        case idle, connecting, unpaired, pairing, paired
        case starting, ready, armed, running, stopping, stopped, verified, failed
    }

    var phase: Phase = .idle
    var status = "仅限设备所有者在这台 iPhone 上验证。"
    var pairingCode: String?
    private(set) var plan: CalculatorPlan = .demo

    var canSelectPlan: Bool {
        switch phase {
        case .idle, .stopped, .failed, .verified: return true
        default: return false
        }
    }

    var tens: String { plan.first }
    var ones: String { plan.second }

    func select(tens: String, ones: String) {
        // A menu presented before connecting can still deliver a late selection.
        guard canSelectPlan, tens.count == 1, ones.count == 1,
              let next = CalculatorPlan(tens + ones), next.digits != plan.digits else { return }
        plan = next
        // A prior result is not evidence for the newly selected two keys.
        phase = .idle
        status = "已更换目标。请重新连接并授权本次操作。"
    }

    @ObservationIgnored private(set) lazy var controller = DeviceLabController(model: self)
}
