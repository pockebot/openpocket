import Foundation

@main
enum PairingEndpointTests {
    static func main() {
        let suite = "OpenPocket.EndpointTests." + UUID().uuidString
        let store = UserDefaults(suiteName: suite)!
        defer { store.removePersistentDomain(forName: suite) }
        let key = "OpenPocket.deviceLab.pairingPort"
        let dynamic: ClosedRange<UInt16> = 49152...65535
        let first = PairingEndpoint(defaults: store)
        precondition(dynamic.contains(first.port))
        precondition(store.object(forKey: key) == nil, "Not yet advertised")

        first.published(defaults: store)
        let retry = PairingEndpoint(defaults: UserDefaults(suiteName: suite)!)
        precondition(retry.port == first.port, "Keep the published port across retries")

        // Simulate another attempt publishing before the previous one fails.
        let replacement = first.port == 65535 ? 49152 : 65535
        store.set(replacement, forKey: key)
        retry.failedBeforePublication(defaults: store)
        let newer = PairingEndpoint(defaults: store)
        precondition(store.integer(forKey: key) == replacement && newer.port == replacement)

        newer.failedBeforePublication(defaults: store)
        precondition(store.object(forKey: key) == nil, "Forget the busy port")
        // A fresh draw can legally equal the old port; test the preference instead.
        let recovered = PairingEndpoint(defaults: store)
        precondition(dynamic.contains(recovered.port))
        recovered.published(defaults: store)
        precondition(store.integer(forKey: key) == recovered.port)

        for bad in [-1, 0, 80, 49151, 65536, Int.max] {
            store.set(bad, forKey: key)
            let endpoint = PairingEndpoint(defaults: store)
            precondition(dynamic.contains(endpoint.port))
            endpoint.published(defaults: store)
            precondition(store.integer(forKey: key) == endpoint.port)
        }
        print("PASS: private dynamic pairing port, published retry, stale failure, busy recovery, invalid preferences")
    }
}
