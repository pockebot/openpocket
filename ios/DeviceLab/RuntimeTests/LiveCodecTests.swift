import CoreGraphics
import DeviceHubCore
import DeviceHubMedia
import Foundation
import ImageIO
import Synchronization
import Testing
import UniformTypeIdentifiers
import VideoToolbox

/// Compress the existing synthetic fixture in memory, then use the same
/// decoder, generation gate and visual admission policy as the live path.
@Test func hevcCalculatorRoundTrip() async throws {
    let generation = SessionGeneration(rawValue: UUID())
    let input = try CodecFixture.encode(generation)
    let decoder = HEVCVideoDecoder(generation: generation)
    do {
        try await decoder.decode(input)
        try await decoder.waitForPendingFrames()
    } catch {
        try? await decoder.stop()
        throw error
    }
    // Finish before reading: a missing callback must fail, never hang.
    try await decoder.stop()
    var stream = decoder.frames.makeAsyncIterator()
    let next = try await stream.next()
    let frame = try #require(next)
    var gate = LiveFrameGate()
    let admission = gate.admit(frame, session: generation.rawValue)
    try #require(admission == .accept)
    let bytes = NSMutableData()
    let writer = try #require(CGImageDestinationCreateWithData(
        bytes as CFMutableData, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(writer, frame.image, nil)
    try #require(CGImageDestinationFinalize(writer))
    let visual = try VisualFrame(png: bytes as Data, width: frame.image.width, height: frame.image.height)
    #expect(visual.permits(key: "7", x: 0.148, y: 0.557))
    #expect(!visual.permits(key: "8", x: 0.148, y: 0.557))
}

private enum CodecFixture {
    private static func check(_ code: OSStatus) throws {
        guard code == noErr else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(code)) }
    }

    static func encode(_ generation: SessionGeneration) throws -> HEVCDecodeInput {
        let source = try #require(CGImageSourceCreateWithData(VisualFrameTests.png("0") as CFData, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let size = PixelSize(width: image.width, height: image.height)
        var storage: CVPixelBuffer?
        try check(CVPixelBufferCreate(nil, size.width, size.height, kCVPixelFormatType_32BGRA,
                                      [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &storage))
        let pixels = try #require(storage)
        try check(CVPixelBufferLockBaseAddress(pixels, []))
        do {
            defer { CVPixelBufferUnlockBaseAddress(pixels, []) }
            let context = try #require(CGContext(data: CVPixelBufferGetBaseAddress(pixels),
                width: size.width, height: size.height, bitsPerComponent: 8,
                bytesPerRow: CVPixelBufferGetBytesPerRow(pixels), space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: size.width, height: size.height))
        }
        var handle: VTCompressionSession?
        try check(VTCompressionSessionCreate(allocator: nil, width: Int32(size.width), height: Int32(size.height),
            codecType: kCMVideoCodecType_HEVC, encoderSpecification: nil, imageBufferAttributes: nil,
            compressedDataAllocator: nil, outputCallback: nil, refcon: nil, compressionSessionOut: &handle))
        let encoder = try #require(handle)
        defer { VTCompressionSessionInvalidate(encoder) }
        let result = Mutex<Result<HEVCDecodeInput, Error>?>(nil)
        try check(VTCompressionSessionEncodeFrame(encoder, imageBuffer: pixels, presentationTimeStamp: .zero,
            duration: .invalid, frameProperties: nil, infoFlagsOut: nil) { status, _, buffer in
                result.withLock { value in
                    value = Result {
                        try check(status)
                        return try input(for: #require(buffer), generation: generation, size: size)
                    }
                }
            })
        try check(VTCompressionSessionCompleteFrames(encoder, untilPresentationTimeStamp: .invalid))
        let encoded = result.withLock { $0 }
        return try #require(encoded).get()
    }

    private static func input(for buffer: CMSampleBuffer, generation: SessionGeneration,
                              size: PixelSize) throws -> HEVCDecodeInput {
        let format = try #require(CMSampleBufferGetFormatDescription(buffer))
        func parameter(_ index: Int) throws -> Data {
            var pointer: UnsafePointer<UInt8>?
            var length = 0
            try check(CMVideoFormatDescriptionGetHEVCParameterSetAtIndex(format, parameterSetIndex: index,
                parameterSetPointerOut: &pointer, parameterSetSizeOut: &length, parameterSetCountOut: nil,
                nalUnitHeaderLengthOut: nil))
            return Data(bytes: try #require(pointer), count: length)
        }
        let config = try HEVCConfiguration(videoParameterSet: parameter(0), sequenceParameterSet: parameter(1),
                                           pictureParameterSet: parameter(2))
        let block = try #require(CMSampleBufferGetDataBuffer(buffer))
        var bytes = Data(count: CMBlockBufferGetDataLength(block))
        try bytes.withUnsafeMutableBytes { raw in
            try check(CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: raw.count,
                                                 destination: #require(raw.baseAddress)))
        }
        let sample = try HEVCCompressedSample(generation: generation, sequenceNumber: 1, receivedAt: Date(),
                                              orientation: .portrait, pixelSize: size, bytes: bytes)
        return HEVCDecodeInput(configuration: config, sample: sample)
    }
}
