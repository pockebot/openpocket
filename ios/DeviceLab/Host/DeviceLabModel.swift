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

    @ObservationIgnored private(set) lazy var controller = DeviceLabController(model: self)
}
