#if os(macOS)
import CoreMedia
import Foundation
import ImageIO
import UniformTypeIdentifiers
import VideoToolbox

public enum Snapshot {
    /// The current screen as a PNG, taken from the first video frame.
    public static func png(serial: String, server: Data) throws -> Data { try png(image(serial: serial, server: server)) }

    public static func image(serial: String, server: Data, maxSize: Int = 0) throws -> CGImage {
        guard Adb.isAwake(serial) else { throw PhoneError("the phone's screen is off") }
        let mirror = Mirror(serial: serial, server: server)
        DispatchQueue.global().asyncAfter(deadline: .now() + 8) { mirror.stop() }
        var image: CGImage?
        do {
            try mirror.run(maxSize: maxSize, bitRate: 8_000_000) { event in
                guard image == nil, case let .frame(sample, key) = event, key else { return }
                image = decode(sample)
                mirror.stop()
            }
        } catch {
            if image == nil, !(error is CancellationError) { throw error }
        }
        guard let image else { throw PhoneError("no picture from the phone") }
        return image
    }

    public static func png(_ image: CGImage) throws -> Data {
        let out = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil) else { throw PhoneError("cannot write PNG") }
        CGImageDestinationAddImage(target, image, nil)
        CGImageDestinationFinalize(target)
        return out as Data
    }

    public static func decode(_ sample: CMSampleBuffer) -> CGImage? {
        guard let format = CMSampleBufferGetFormatDescription(sample) else { return nil }
        var session: VTDecompressionSession?
        nonisolated(unsafe) var image: CGImage?  // written once, before the wait below returns
        VTDecompressionSessionCreate(allocator: nil, formatDescription: format, decoderSpecification: nil, imageBufferAttributes: nil,
                                     outputCallback: nil, decompressionSessionOut: &session)
        guard let session else { return nil }
        VTDecompressionSessionDecodeFrame(session, sampleBuffer: sample, flags: [], infoFlagsOut: nil) { _, _, buffer, _, _ in
            if let buffer { VTCreateCGImageFromCVPixelBuffer(buffer, options: nil, imageOut: &image) }
        }
        VTDecompressionSessionWaitForAsynchronousFrames(session)
        VTDecompressionSessionInvalidate(session)
        return image
    }
}
#endif
