import Foundation
import Security
import Observation

/// The credential and its destination are one device-only item. The key is
/// never copied to a text field, UserDefaults, the task log or a backup.
struct ModelVault {
    private struct Record: Codable {
        var endpoint: String
        var model: String
        var key: String
    }

    enum Failure: LocalizedError {
        case read, write, keyRequired
        var errorDescription: String? {
            switch self {
            case .read: return "无法读取钥匙串。请解锁设备后重试。"
            case .write: return "没有保存模型配置。请解锁设备后重试。"
            case .keyRequired: return "首次使用或更改地址时，请重新输入 API 密钥。"
            }
        }
    }

    private static var query: [String: Any] {
        #if DEBUG && targetEnvironment(simulator)
        let account = UITestIsolation.id.map { "ui-test." + $0 } ?? "default"
        #else
        let account = "default"
        #endif
        return [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "ai.openpocket.mobile") + ".planner",
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: false
        ]
    }

    static func load() throws -> PocketModelConfig? {
        var request = query
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let blob = result as? Data,
              let value = try? JSONDecoder().decode(Record.self, from: blob),
              let endpoint = URL(string: value.endpoint) else { throw Failure.read }
        return PocketModelConfig(endpoint: endpoint, model: value.model, apiKey: value.key)
    }

    static func save(endpoint: String, model: String, newKey: String) throws -> PocketModelConfig {
        let address = PocketPlanner.trim(endpoint)
        guard let url = URL(string: address), url.absoluteString == address,
              !address.contains(where: \.isWhitespace) else { throw PlanError.invalidEndpoint }
        var key = PocketPlanner.trim(newKey)
        if key.isEmpty {
            guard let previous = try load(), previous.endpoint.absoluteString == address else {
                throw Failure.keyRequired
            }
            key = previous.apiKey
        }
        let config = PocketModelConfig(endpoint: url, model: PocketPlanner.trim(model), apiKey: key)
        // Validate against the actual transport rules, without initiating a network request.
        _ = try ModelPlanner.request("", using: config)
        let data = try JSONEncoder().encode(Record(endpoint: address, model: config.model, key: key))
        let update = [kSecValueData as String: data]
        var status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Failure.write }
        return config
    }

    static func clear() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure.write }
    }
}


@MainActor
@Observable
final class ModelSettings {
    var model: PocketModelConfig?
    private(set) var readFailure: String?

    init() { reload() }

    func reload() {
        do {
            model = try ModelVault.load()
            readFailure = nil
        } catch {
            model = nil
            readFailure = error.localizedDescription
        }
    }
}
