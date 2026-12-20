import Foundation

@main
enum PairingEndpointTests {
    private static func checkChoice() {
        // Both pending and committed records count as occupied, even if not connectable.
        let cases: [(original: Int, comparison: Int, normal: PairingChoice, requested: PairingChoice)] = [
            (0, 0, .original, .comparison),
            (1, 0, .original, .blocked),
            (0, 1, .comparison, .blocked),
            (1, 1, .blocked, .blocked),
            (2, 0, .blocked, .blocked),
            (0, 2, .blocked, .blocked),
            (2, 1, .blocked, .blocked),
            (1, 2, .blocked, .blocked),
            (2, 2, .blocked, .blocked)
        ]
        for test in cases {
            for request in [false, true] {
                let choice = PairingChoice.select(original: test.original, comparison: test.comparison,
                                                  requestComparison: request)
                precondition(choice == (request ? test.requested : test.normal),
                             "Unexpected vault choice for \(test.original), \(test.comparison), request=\(request)")
            }
        }
        print("PASS: 18 pairing vault choices (empty, unique, conflicting, comparison blocked when occupied)")
    }

    @MainActor
    private static func checkResolution() {
        // TXT encoding and decoding only: never instantiate a resolver or open a socket.
        let current = NetService.data(fromTXTRecord: ["name": Data("OpenPocket-A1B2".utf8)])
        let old = NetService.data(fromTXTRecord: ["name": Data("OpenPocket-A1B1".utf8)])
        let missing = NetService.data(fromTXTRecord: ["flags": Data("1".utf8)])
        func classify(_ txt: Data?, port: Int = 53210, label: String = "OpenPocket-A1B2") -> PairingResolution.Result {
            PairingResolution.classify(expectedPort: 53210, label: label, resolvedPort: port, txt: txt)
        }
        precondition(classify(current) == .matched)
        precondition(classify(old) == .stale)
        precondition(classify(current, port: 53211) == .stale)
        precondition(classify(nil) == .unavailable)
        precondition(classify(missing) == .unavailable)
        precondition(classify(current, label: "") != .matched)
        print("PASS: Bonjour match, stale name, stale port, missing TXT, missing name, missing expected label")
    }

    static func main() {
        checkChoice()
        checkResolution()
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
