#if os(macOS)
import CoreGraphics
import CoreMedia
import CoreText
import Foundation
import Vision

/// Text on a picture of the screen, read on the Mac.
public enum Reader {
    public struct Line: Sendable {
        public var text: String
        /// Middle of the text, 0 to 1 from the top left.
        public var x, y: Double
    }

    /// macOS prepares its model at the first use after an installation, which takes about half a minute.
    public static func warmUp() {
        guard let c = CGContext(data: nil, width: 400, height: 120, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return }
        c.setFillColor(gray: 1, alpha: 1)
        c.fill(CGRect(x: 0, y: 0, width: 400, height: 120))
        let font = CTFontCreateWithName("Helvetica" as CFString, 48, nil)
        c.textPosition = CGPoint(x: 20, y: 40)
        CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: "Robin 417", attributes: [.init(kCTFontAttributeName as String): font])), c)
        if let image = c.makeImage() { _ = try? lines(image) }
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

    /// Upright, the phone stands in the middle between black bars; on its side it fills the picture.
    public static func phone(in image: CGImage, aspect: Double) -> CGImage? {
        if isWide(image, aspect: aspect) { return image }
        let width = min(Double(image.width), Double(image.height) * aspect)
        return image.cropping(to: CGRect(x: (Double(image.width) - width) / 2, y: 0, width: width, height: Double(image.height)))
    }

    /// A sleeping phone sends black.
    public static func isDark(_ image: CGImage) -> Bool {
        let n = 48
        var gray = [UInt8](repeating: 0, count: n * n)
        guard let c = CGContext(data: &gray, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return false }
        c.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
        return !gray.contains { $0 > 24 }
    }

    /// Anything visible where the black bars would be?
    public static func isWide(_ image: CGImage, aspect: Double) -> Bool {
        let w = 96, h = 54, bar = Int(Double(w) * (1 - Double(image.height) * aspect / Double(image.width)) / 2) - 3
        var gray = [UInt8](repeating: 0, count: w * h)
        guard bar > 0, let c = CGContext(data: &gray, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return false }
        c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        var bright = 0
        for y in 0..<h { for x in 0..<w where (x < bar || x >= w - bar) && gray[y * w + x] > 40 { bright += 1 } }
        return bright > h * bar / 25
    }

    /// At the phone's own size, so that a position in the picture is a position to tap.
    public static func resized(_ image: CGImage, _ width: Int, _ height: Int) -> CGImage {
        guard let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return image }
        c.interpolationQuality = .high
        c.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return c.makeImage() ?? image
    }
}
#endif
