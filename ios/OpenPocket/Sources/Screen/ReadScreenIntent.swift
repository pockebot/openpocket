#if os(iOS)
import AppIntents
import UniformTypeIdentifiers

/// A user can put this after Take Screenshot in their own Shortcut. The
/// result is data, not an instruction: nothing is clicked, sent or stored.
@available(iOS 18.0, *)
struct ReadScreenIntent: AppIntent {
    static var title: LocalizedStringResource = "用 OpenPocket 读取图片文字"
    static var description = IntentDescription("离线识别快捷指令传入的一张图片，返回可核对的文本。不会读取其他照片。")
    static var authenticationPolicy: IntentAuthenticationPolicy { .requiresLocalDeviceAuthentication }

    @Parameter(title: "图片", supportedContentTypes: [.image])
    var image: IntentFile

    @Parameter(title: "只查找这些文字")
    var phrase: String?

    static var parameterSummary: some ParameterSummary {
        Summary("识别 \(\.$image) 中的文字") { \.$phrase }
    }

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let reading = try await ScreenReader.read(image.data)
        let result = reading.matching(phrase ?? "").map(\.text).joined(separator: "\n")
        return .result(value: String(result.prefix(12_000)))
    }
}
#endif
