import Foundation

/// Only called for a user-authorized, offline, two-tap calculator run.
/// Do not pass observations, session data, raw errors or user text here.
enum OfflineReceipt {
    enum Reason: String, Codable { case armed, verified, stopped, failed }
    // Only closed categories may cross the device boundary, never OCR output.
    enum FailureStage: String, Codable, Sendable {
        case sequence, stale, geometry, image, layout, labels, display, header
        case readoutGlyph, keyGlyph, vision, confidence, conflict, insufficient, clearKey, unknown
        case readoutCount, readoutPosition, readoutConflict

        var message: String {
            switch self {
            case .header: "顶部出现了无法确认的内容。请检查通知、弹窗和历史面板。"
            case .geometry: "画面尺寸或按键位置不符合竖屏基础模式。"
            case .image: "无法解码本次画面。"
            case .layout: "未识别到完整的深色基础计算器布局。"
            case .labels: "检测到不符合计算器布局的标签。"
            case .readoutGlyph: "无法辨认计算器显示区的数字。"
            case .keyGlyph: "未能逐一辨认十个数字键。"
            case .display: "计算器读数与预期不符，或有多余读数。"
            case .readoutCount: "文字识别在显示区发现多个读数。"
            case .readoutPosition: "显示区文字与数字图形的位置不一致。"
            case .readoutConflict: "显示区文字与数字图形的识别结果不一致。"
            case .conflict: "文字识别与按键图形不一致。"
            case .confidence: "本机文字识别置信度不足。"
            case .vision: "本机文字识别服务不可用。"
            case .insufficient: "本机文字识别无法独立确认足够的数字键。"
            case .clearKey: "未能确认计算器的清除键。"
            case .stale: "识别时画面已过期。"
            case .sequence: "本次画面的顺序不正确。"
            case .unknown: "未能完成本机画面识别。"
            }
        }
    }

    private struct Record: Encodable {
        let version: String
        let build: String
        let runID: UUID
        let timestampMs: Int64
        let observations: Int
        let acceptedTaps: Int
        let verified: Bool
        let reason: Reason
        let failureStage: FailureStage?
    }

    /// The armed marker replaces any previous success before processing input.
    /// A missing, interrupted or unwritable record is not evidence of success.
    @discardableResult
    static func write(runID: UUID, observations: Int = 0, acceptedTaps: Int = 0,
                      reason: Reason, failureStage: FailureStage? = nil) -> Bool {
        guard let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
              let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
              (0...3).contains(observations), (0...2).contains(acceptedTaps),
              acceptedTaps <= observations,
              failureStage == nil || reason == .failed,
              reason != .armed || observations == 0,
              reason != .verified || (observations == 3 && acceptedTaps == 2)
        else { return false }
        let record = Record(version: version, build: build, runID: runID,
                            timestampMs: Int64(Date().timeIntervalSince1970 * 1000),
                            observations: observations, acceptedTaps: acceptedTaps,
                            verified: reason == .verified, reason: reason, failureStage: failureStage)
        let file = URL.cachesDirectory.appending(path: "OpenPocket-Offline-Control.json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        do {
            try encoder.encode(record).write(to: file, options: [.atomic, .completeFileProtection])
            return true
        } catch {
            return false
        }
    }
}
