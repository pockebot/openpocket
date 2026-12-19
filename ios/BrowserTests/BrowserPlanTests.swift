import Foundation

@main enum BrowserPlanTests {
    static func main() throws {
        let local = try BrowserStep.parse("输入 目的地 西湖；点击 查询\n点击 直达车; 检查 08:45", readOnly: false)
        precondition(local == [.type(field: "目的地", text: "西湖"), .tapElement("查询"),
                               .tapElement("直达车"), .verify("08:45")])
        let external = try BrowserStep.parse("查找 City Park；检查 桥", readOnly: true)
        precondition(external == [.find("City Park"), .verify("桥")])
        for text in ["点击 发送", "检查 价格；输入 目的地 北京", "运行 JS", "输入 搜索 南山"] {
            precondition((try? BrowserStep.parse(text, readOnly: true)) == nil)
        }
        for text in ["", "输入 搜索", "点击", "点击 查\t询", "点击 A；打开 网页",
                     String(repeating: "点击 查询；", count: 9), "查找 " + String(repeating: "x", count: 101)] {
            precondition((try? BrowserStep.parse(text, readOnly: false)) == nil)
        }
        let url = try BrowserStep.address(" https://example.org/docs/how-to.html ")
        precondition(url.absoluteString == "https://example.org/docs/how-to.html")
        for url in ["file:///tmp", "javascript:1", "https://localhost/", "https://www.example.org:123",
                    "https://evil@host.org", "https://1.2.3.4", "https://[::1]/", "https://host.local",
                    "https://example.org/?q=s", "https://example.org/#secret", "https://x.internal/",
                    "http://example.org/", "https://example.org:443/test", "https://1.0.0.0x7f/",
                    "https://example.org%2fhost/", "https://example.org\n.dev/", "https://-example.com/"] {
            precondition((try? BrowserStep.address(url)) == nil, url)
        }
        print("PASS: browser step grammar, read-only isolation, public URL syntax")
    }
}
