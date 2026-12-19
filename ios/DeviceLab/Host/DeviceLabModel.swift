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
    private(set) var goalDraft: String?

    func editGoal(_ text: String) {
        guard canSelectPlan else { return }
        goalDraft = text
    }

    func discardGoal() {
        guard canSelectPlan else { return }
        goalDraft = nil
    }

    func applyGoal(_ preview: CalculatorPlan) {
        // Reject a stale preview if a keyboard edit arrives before the tap.
        guard canSelectPlan, let goalDraft, CalculatorGoal.parse(goalDraft) == preview else { return }
        self.goalDraft = nil
        plan = preview
        phase = .idle
        status = "目标已设置，尚未执行。请连接并单独授权。"
    }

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
        guard canSelectPlan, goalDraft == nil, tens.count == 1, ones.count == 1,
              let next = CalculatorPlan(tens + ones), next.digits != plan.digits else { return }
        plan = next
        // A prior result is not evidence for the newly selected two keys.
        phase = .idle
        status = "已更换目标。请重新连接并授权本次操作。"
    }

    @ObservationIgnored private(set) lazy var controller = DeviceLabController(model: self)
}
