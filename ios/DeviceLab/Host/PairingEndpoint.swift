import Foundation

/// DeviceHub publishes the same Bonjour service ID across retries. Avoid
/// moving its port every time a user switches back from Settings. This is
/// only a port preference; DeviceHub still owns the socket and authentication.
struct PairingEndpoint {
    private static let preference = "OpenPocket.deviceLab.pairingPort"
    static let allowed: ClosedRange<UInt16> = 49152...65535
    let port: UInt16

    init(defaults: UserDefaults = .standard) {
        if let value = UInt16(exactly: defaults.integer(forKey: Self.preference)),
           Self.allowed.contains(value) {
            port = value
        } else {
            port = .random(in: Self.allowed)
        }
    }

    func published(defaults: UserDefaults = .standard) {
        defaults.set(Int(port), forKey: Self.preference)
    }

    // A busy port must not trap all subsequent user-initiated attempts.
    func failedBeforePublication(defaults: UserDefaults = .standard) {
        if defaults.integer(forKey: Self.preference) == Int(port) {
            defaults.removeObject(forKey: Self.preference)
        }
    }
}
