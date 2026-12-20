import Foundation

/// Only called for a user-authorized, offline, two-tap calculator run.
/// Do not pass observations, session data, raw errors or user text here.
enum OfflineReceipt {
    enum Reason: String, Codable { case armed, verified, stopped, failed }
    // Only closed categories may cross the device boundary, never OCR output.
    enum FailureStage: String, Codable, Sendable {
        case sequence, stale, geometry, image, layout, labels, display, header
        case readoutGlyph, keyGlyph, vision, confidence, conflict, insufficient, clearKey, unknown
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
