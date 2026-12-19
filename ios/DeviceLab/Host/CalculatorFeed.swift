import CellUseRuntime
import CoreGraphics
import DeviceHubClient

/// Per-session interlock: a later frame can arrive while Vision is working.
/// Cancel a pending decision on visible change; never reuse a stale result.
/// This is not an app identity check or a guarantee against every race.
@MainActor
final class CalculatorFeed {
    private var reference: [UInt8]?

    func receive(_ frame: RemoteDisplayFrame, inputReady: Bool, into runtime: CellUseRuntime) {
        let checking = runtime.snapshot.status == .deciding
        if checking {
            guard inputReady, let reference, let next = Self.sample(frame.image),
                  Self.stable(reference, next) else {
                self.reference = nil
                runtime.cancel("screenChangedDuringDecision")
                return
            }
        }
        runtime.receive(frame, inputReady: inputReady)
        guard runtime.snapshot.status == .deciding else {
            reference = nil
            return
        }
        if !checking {
            reference = Self.sample(frame.image)
            if reference == nil { runtime.cancel("screenChangedDuringDecision") }
        }
    }

    // Compare each incoming frame with the original, not the previous one:
    // a gradual transition must not move the baseline. Allow compression noise.
    private static func stable(_ a: [UInt8], _ b: [UInt8]) -> Bool {
        guard a.count == b.count else { return false }
        var different = 0
        for i in a.indices where abs(Int(a[i]) - Int(b[i])) >= 28 {
            different += 1
            if different >= 4 { return false }
        }
        return true
    }

    private static func sample(_ image: CGImage) -> [UInt8]? {
        let width = 144, height = 312
        guard (320...2048).contains(image.width), (568...4096).contains(image.height) else { return nil }
        var result = [UInt8](repeating: 0, count: width * height)
        let drawn = result.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width,
                                          space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? result : nil
    }
}
