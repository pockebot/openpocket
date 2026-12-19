import Foundation

// Stand-in for the iPhone-only action registry. The integration target has separate tests.
enum DeviceIntegration {
    static func supports(_ text: String) -> Bool { text == "计时 30秒" }
    static func isReserved(_ text: String) -> Bool { text.hasPrefix("计时") }
    static func perform(_ text: String) async throws -> String { text }
}

@main
enum PlannerTests {
    static func response(_ json: String, _ reason: String = "stop") throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            "choices":[["finish_reason":reason,"message":["content":json]]]
        ])
    }
    static func main() async throws {
        let plan = try await PocketPlanner.plan("记笔记 周五开会；添加待办 准备演示\n计算 (12+3)*4;搜索 开会")
        precondition(plan == [.addNote("周五开会"), .addTask("准备演示"), .calculate("(12+3)*4"), .search("开会")])
        for separator in ["\r", "\r\n", "\u{2028}", "\u{2029}", "\u{0085}"] {
            let split = try await PocketPlanner.plan("计算 2+2" + separator + "搜索 提示")
            precondition(split.count == 2)
            do {
                _ = try await PocketPlanner.plan("不认识" + separator + "内容", model: .init(
                    endpoint: URL(string:"http://invalid.local")!, model:"", apiKey:""))
                preconditionFailure("Forwarded multiline input")
            } catch PlanError.unrecognized {}
        }
        let reply = ["type":"finish","summary":"回答"]
        precondition((try? ModelPlanner.validate([reply, reply])) == nil)
        precondition((try? ModelPlanner.validate([reply, ["type":"add_task","text":"不该执行"]])) == nil)
        let device = try await PocketPlanner.plan("计时 30秒")
        precondition(device == [.device("计时 30秒")])
        let map = try await PocketPlanner.plan("打开地图")
        precondition(map == [.open(URL(string:"https://maps.apple.com/")!)])
        let invalid = ["", "；", "计时 非法", "计算 1/0", "打开 file:///tmp", "打开 https://user@somewhere.org",
                       "打开 shortcuts://run-shortcut?name=x", "记笔记 a；未知命令", "搜索 ", "添加待办",
                       String(repeating: "note demo;", count: 9), String(repeating: "a", count: 2001)]
        for text in invalid {
            do {
                _ = try await PocketPlanner.plan(text)
                preconditionFailure("Accepted invalid instruction")
            } catch {}
        }
        do {
            _ = try await PocketPlanner.plan("计时 非法", model: .init(endpoint: URL(string:"http://invalid.local")!, model:"", apiKey:""))
            preconditionFailure("Forwarded malformed private input")
        } catch PlanError.invalid {}
        for link in ["打开 file:///tmp", "打开 http://foo.local", "打开 https://me:secret@example.org"] {
            do {
                _ = try await PocketPlanner.plan(link)
                preconditionFailure("Link should not trigger model fallback")
            } catch PlanError.invalidLink {}
        }
        for endpoint in ["https://example.org/v1","https://example.org/v1/chat/completions"] {
            let request = try ModelPlanner.request("整理", using: .init(endpoint: URL(string: endpoint)!, model:"test",apiKey:"demo"))
            precondition(request.url?.absoluteString == "https://example.org/v1/chat/completions")
            precondition(request.httpMethod == "POST")
            precondition(!String(decoding: request.httpBody!, as: UTF8.self).contains("Bearer"))
        }
        for endpoint in ["http://example.org", "https://a@b.com", "https://b.com/?a=b", "https://a.com/#fragment"] {
            do {
                _ = try ModelPlanner.request("x", using: .init(endpoint: URL(string:endpoint)!, model:"test", apiKey:"demo"))
                preconditionFailure("Accepted unsafe endpoint")
            } catch {}
        }
        let good = try ModelPlanner.decode(response(#"{"actions":[{"type":"add_task","text":"整理"},{"type":"calculate","expression":"1+1"}]}"#))
        precondition(good == [.addTask("整理"), .calculate("1+1")])
        for item in [#"{"type":"device","text":"计时 30秒"}"#, #"{"type":"open","text":"https://a.com"}"#,
                     #"{"type":"shell","text":"test"}"#, #"{"type":"add_task","text":"a","other":""}"#,
                     #"{"type":"add_note","text":" "}"#, #"{"type":"calculate","expression":"1/0"}"#] {
            do {
                _ = try ModelPlanner.decode(response("{\"actions\":[\(item)]}"))
                preconditionFailure("Accepted unsafe model action")
            } catch {}
        }
        print("PASS: local plan, device handoff, URL policy, atomic rejection, model allowlist")
    }
}
