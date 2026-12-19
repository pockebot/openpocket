import Foundation

/// Only the submitted sentence leaves the phone, never device data or the local workspace.
enum ModelPlanner {
    final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    static func request(_ prompt: String, using config: PocketModelConfig) throws -> URLRequest {
        let url = config.endpoint
        guard url.scheme?.lowercased() == "https", url.host?.isEmpty == false,
              url.user == nil, url.password == nil, url.fragment == nil, url.query == nil,
              (1...200).contains(PocketPlanner.trim(config.model).count),
              (1...4096).contains(config.apiKey.utf8.count),
              config.apiKey.utf8.allSatisfy({ (33...126).contains($0) }) else {
            throw PlanError.invalidEndpoint
        }
        let endpoint = url.path.hasSuffix("/chat/completions") ? url : url.appendingPathComponent("chat/completions")
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(config.apiKey)", forHTTPHeaderField: "Authorization")
        let instructions = """
        You plan tasks for OpenPocket. Respond in the user's language. Output only one JSON object:
        {"actions":[{"type":"add_note","text":"..."},{"type":"finish","summary":"..."}]}.
        Use at most 8 actions. Types: add_note(text), add_task(text), search(text), calculate(expression),
        finish(summary). A finish action is a short answer, not a claim to have acted.
        Use only actions explicitly requested. Do not create example notes, change settings, request
        secrets, open apps or claim access to files, accounts or other apps. Never use URLs as actions.
        For an unsupported task, explain the limitation using finish only. No Markdown.
        """
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": PocketPlanner.trim(config.model), "stream": false,
            "messages": [["role":"system", "content":instructions], ["role":"user", "content":prompt]]
        ])
        return request
    }

    static func plan(_ instruction: String, using config: PocketModelConfig) async throws -> [PocketAction] {
        let req = try request(instruction, using: config)
        let settings = URLSessionConfiguration.ephemeral
        settings.urlCache = nil
        settings.httpCookieStorage = nil
        settings.urlCredentialStorage = nil
        settings.timeoutIntervalForResource = 40
        let session = URLSession(configuration: settings, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        do {
            let (bytes, response) = try await session.bytes(for: req)
            guard let http = response as? HTTPURLResponse else { throw PlanError.network }
            guard (200...299).contains(http.statusCode) else { throw PlanError.http(http.statusCode) }
            var data = Data()
            for try await byte in bytes {
                guard data.count < 128 * 1024 else { throw PlanError.badPlan }
                data.append(byte)
            }
            try Task.checkCancellation()
            return try decode(data)
        } catch let issue as PlanError { throw issue }
        catch {
            try Task.checkCancellation()
            throw PlanError.network
        }
    }

    static func decode(_ data: Data) throws -> [PocketAction] {
        guard let response = try? JSONSerialization.jsonObject(with: data) as? [String:Any],
              let choices = response["choices"] as? [[String:Any]],
              let first = choices.first, first["finish_reason"] as? String == "stop",
              let message = first["message"] as? [String:Any],
              let json = message["content"] as? String,
              let plan = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String:Any],
              plan.count == 1, let actions = plan["actions"] as? [[String:String]] else { throw PlanError.badPlan }
        return try validate(actions)
    }

    static func validate(_ actions: [[String:String]]) throws -> [PocketAction] {
        guard (1...8).contains(actions.count) else { throw PlanError.badPlan }
        return try actions.enumerated().map { index, item in
            guard item.count == 2, let kind = item["type"] else { throw PlanError.badPlan }
            let field = kind == "calculate" ? "expression" : (kind == "finish" ? "summary" : "text")
            let text = PocketPlanner.trim(item[field] ?? "")
            guard (1...2000).contains(text.count) else { throw PlanError.badPlan }
            switch kind {
            case "add_note": return .addNote(text)
            case "add_task": return .addTask(text)
            case "search": return .search(text)
            case "calculate":
                _ = try PocketPlanner.calculate(text)
                return .calculate(text)
            case "finish" where index == actions.count - 1: return .answer(text)
            default: throw PlanError.badPlan
            }
        }
    }
}
