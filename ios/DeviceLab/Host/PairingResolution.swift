import Foundation

/// Resolve only our own already-published DNS-SD instance. Never browse,
/// connect to the one-shot listener, or log addresses, identifiers or TXT.
@MainActor
final class PairingResolution: NSObject, @preconcurrency NetServiceDelegate {
    enum Result: String {
        case pending = "正在核对本机广播"
        case matched = "本机广播与监听端口一致"
        case stale = "本机广播与本次监听不一致"
        case unavailable = "本机广播未能解析"
    }

    private let service: NetService
    private let port: UInt16
    private let label: String
    private var reply: ((Result) -> Void)?

    init(instance: UUID, port: UInt16, label: String) {
        service = NetService(domain: "local.", type: "_remotepairing-pairable-host._tcp.",
                             name: instance.uuidString)
        self.port = port
        self.label = label
    }

    func start(_ reply: @escaping (Result) -> Void) {
        self.reply = reply
        service.delegate = self
        service.resolve(withTimeout: 4)
    }

    func stop() {
        reply = nil
        service.delegate = nil
        service.stop()
    }

    private func finish(_ result: Result) {
        let callback = reply
        stop()
        callback?(result)
    }

    static func classify(expectedPort: UInt16, label: String, resolvedPort: Int, txt: Data?) -> Result {
        guard let txt, let name = NetService.dictionary(fromTXTRecord: txt)["name"] else { return .unavailable }
        return resolvedPort == Int(expectedPort) && name == Data(label.utf8) ? .matched : .stale
    }

    func netServiceDidResolveAddress(_ sender: NetService) {
        guard sender === service else { return }
        finish(Self.classify(expectedPort: port, label: label,
                             resolvedPort: sender.port, txt: sender.txtRecordData()))
    }

    func netService(_ sender: NetService, didNotResolve errorDict: [String: NSNumber]) {
        guard sender === service else { return }
        finish(.unavailable)
    }
}
