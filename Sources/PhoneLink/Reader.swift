import CoreGraphics
import CoreMedia
import Foundation
import Vision

/// Text on a picture of the screen, read on the Mac.
public enum Reader {
    public struct Line: Sendable {
        public var text: String
        /// Middle of the text, 0 to 1 from the top left.
        public var x, y: Double
    }

    public static func lines(_ image: CGImage) throws -> [Line] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).compactMap { found in
            found.topCandidates(1).first.map { Line(text: $0.string, x: found.boundingBox.midX, y: 1 - found.boundingBox.midY) }
        }.sorted { abs($0.y - $1.y) < 0.008 ? $0.x < $1.x : $0.y < $1.y }
    }
}

/// Turns the KVM's H.264 into samples and cuts the phone out of the wide HDMI picture.
public struct KVMPicture {
    private var format: CMVideoFormatDescription?
    public init() {}

    public mutating func sample(_ data: Data) -> CMSampleBuffer? {
        let units = H264.units(data)
        if units.contains(where: { ($0.first ?? 0) & 0x1f == 7 }), let new = H264.format(units) { format = new }
        let slices = units.filter { [1, 5].contains(($0.first ?? 0) & 0x1f) }
        guard let format, !slices.isEmpty else { return nil }
        return H264.sample(slices, format)
    }

    public static func phone(in image: CGImage, aspect: Double) -> CGImage? {
        let width = min(Double(image.width), Double(image.height) * aspect)
        return image.cropping(to: CGRect(x: (Double(image.width) - width) / 2, y: 0, width: width, height: Double(image.height)))
    }
}
