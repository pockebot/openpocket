import Foundation
import DeviceHubCore
import DeviceHubClient

/// Ignore the initial still. Only decoded, current-generation video may
/// authorize the live path. Sequence gaps are normal on a latest-only stream.
struct LiveFrameGate {
    static let maximumAge: TimeInterval = 1.5
    enum Disposition { case skip, reject, accept }
    private var sequence: UInt64?
    private var received: Date?
    private var size: PixelSize?

    mutating func admit(_ frame: RemoteDisplayFrame, session: UUID, now: Date = Date()) -> Disposition {
        guard frame.metadata.generation.rawValue == session else { return .reject }
        guard case .videoFrame(let m) = frame.metadata else {
            return sequence == nil ? .skip : .reject
        }
        guard m.orientation == .portrait, (0...Self.maximumAge).contains(now.timeIntervalSince(m.receivedAt)),
              m.pixelSize.width == frame.image.width, m.pixelSize.height == frame.image.height,
              (size == nil || size == m.pixelSize) else { return .reject }
        if let sequence, m.sequenceNumber <= sequence { return .reject }
        if let received, m.receivedAt < received { return .reject }
        sequence = m.sequenceNumber
        received = m.receivedAt
        size = m.pixelSize
        return .accept
    }
}
