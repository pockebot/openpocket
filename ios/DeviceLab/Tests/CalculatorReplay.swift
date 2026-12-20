import CoreGraphics
import Foundation
import ImageIO
import PhoneProbeCore
import UniformTypeIdentifiers

/// Offline first observation only. Never connect a device or call a model.
/// Use an explicitly supplied, cleared calculator PNG, without notifications.
enum CalculatorReplay {
    static func run(target: String, masked: Bool) async {
        let mode = masked ? "masked" : "live-policy"
        guard let plan = CalculatorPlan(target), let (png, image) = readPNG(masked: masked) else {
            print("FAIL: expected an allowed target and a portrait calculator PNG on stdin")
            exit(2)
        }
        do {
            DigitGlyphs.prepare()
            let frame = CalculatorAgentTests.observation(png, width: image.width, height: image.height)
            let decision = try await CalculatorAgent(plan: plan).nextAction(for: frame)
            guard case .tap(let x, let y) = decision.action, let digit = Int(plan.first),
                  abs(x - (0.148 + 0.235 * Double((digit - 1) % 3))) < 0.02,
                  abs(y - (0.557 + 0.108 * Double(2 - (digit - 1) / 3))) < 0.02 else {
                print("FAIL: unexpected offline decision")
                exit(1)
            }
            print("PASS: \(mode) offline first frame, zero display, requested digit center; no input sent")
        } catch {
            let reason = (error as? CalculatorAgent.Rejection).map { String(describing: $0) } ?? "processing"
            print("FAIL: \(mode) offline first frame rejected (\(reason)); no input sent")
            guard masked else { exit(1) }
            // Counts only. Do not print the image, path, coordinates or observed text.
            if let d = try? CalculatorOCR.read(image).diagnostics {
                print("Column scan: \(d.missingDigits.count) missing, \(d.ambiguousDigits.count) ambiguous")
            }
            if let labels = try? CalculatorLabels.fullLabels(image) {
                let keys = labels.filter { $0.y >= 0.42 }
                let clear = keys.filter { ["AC", "C"].contains($0.text) }.count
                let ops = keys.filter { ["%", "÷", "×", "x", "X", "−", "-", "+", "="].contains($0.text) }.count
                let digits = keys.filter { $0.text.count == 1 && $0.text.allSatisfy(\.isNumber) }.count
                print("Whole image: \(digits) digits, \(clear) clear keys, \(ops) operators")
            }
            exit(1)
        }
    }

    private static func readPNG(masked: Bool) -> (Data, CGImage)? {
        let input = FileHandle.standardInput.readData(ofLength: 16_777_217)
        guard (1...16_777_216).contains(input.count),
              let source = CGImageSourceCreateWithData(input as CFData, nil),
              CGImageSourceGetType(source) as String? == UTType.png.identifier,
              CGImageSourceGetCount(source) == 1, CGImageSourceGetStatus(source) == .statusComplete,
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = info[kCGImagePropertyPixelWidth] as? Int, (320...2048).contains(w),
              let h = info[kCGImagePropertyPixelHeight] as? Int, (640...4096).contains(h),
              (0.435...0.49).contains(Double(w) / Double(h)),
              (info[kCGImagePropertyOrientation] as? Int ?? 1) == 1,
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        if !masked { return (input, image) }
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let hidden = (h + 4) / 5
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: h - hidden, width: w, height: hidden))
        let data = NSMutableData()
        guard let redacted = context.makeImage(),
              let out = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(out, redacted, nil)
        guard CGImageDestinationFinalize(out) else { return nil }
        return (data as Data, redacted)
    }
}
