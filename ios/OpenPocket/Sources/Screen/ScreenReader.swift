import Vision
import ImageIO

/// No photo-library enumeration, live capture, network, or persistence.
/// Bounding boxes are normalized, with origin at the top-left for SwiftUI.
struct ScreenReader {
    struct Line: Identifiable, Sendable {
        let id = UUID()
        let text: String
        let rect: CGRect
    }
    struct Reading: Sendable {
        let preview: CGImage
        let lines: [Line]
        func matching(_ phrase: String) -> [Line] {
            let query = phrase.trimmingCharacters(in: .whitespacesAndNewlines)
            return query.isEmpty ? lines : lines.filter { $0.text.localizedStandardContains(query) }
        }
    }
    enum Issue: LocalizedError {
        case unreadable, oversized, failed
        var errorDescription: String? {
            switch self {
            case .unreadable: return "无法读取这张图片，请选取一张清晰的截图。"
            case .oversized: return "图片太大，请选取 20 MB 以内的普通截图。"
            case .failed: return "系统文字识别不可用，请稍后重试。"
            }
        }
    }

    static func read(_ data: Data) async throws -> Reading {
        guard data.count <= 20_000_000 else { throw Issue.oversized }
        try Task.checkCancellation()
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = info[kCGImagePropertyPixelWidth] as? Int, let h = info[kCGImagePropertyPixelHeight] as? Int,
              w > 0, h > 0, w <= 12000, h <= 12000, w * h <= 50_000_000,
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 2400
              ] as CFDictionary) else { throw Issue.unreadable }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["zh-Hans", "en-US"]
        request.usesLanguageCorrection = false
        do {
            try VNImageRequestHandler(cgImage: image).perform([request])
        } catch { throw Issue.failed }
        try Task.checkCancellation()
        let lines: [Line] = (request.results ?? []).prefix(200).compactMap { result in
            guard let best = result.topCandidates(1).first, !best.string.isEmpty else { return nil }
            var rect = result.boundingBox
            rect.origin.y = 1 - rect.maxY
            return Line(text: best.string, rect: rect)
        }
        return Reading(preview: image, lines: lines)
    }
}
