import CoreMedia
import Foundation

/// The phone's screen as H.264, from a scrcpy server that runs only as long as this object does.
/// scrcpy's protocol is internal and changes between versions: version, hash and parser belong together.
public final class Mirror: @unchecked Sendable {
    public static let version = "5.2"

    public enum Event {
        case size(width: Int, height: Int)
        case frame(CMSampleBuffer, key: Bool)
    }

    private let serial: String
    private let server: Data
    private let lock = NSLock()
    private var streams: [AdbStream] = []
    private var stopped = false

    public init(serial: String, server: Data) {
        self.serial = serial
        self.server = server
    }

    public func stop() {
        lock.withLock {
            stopped = true
            streams.forEach { $0.stop() }
            streams = []
        }
    }

    private func keep(_ stream: AdbStream) throws -> AdbStream {
        try lock.withLock {
            if stopped { throw CancellationError() }
            streams.append(stream)
            return stream
        }
    }

    /// Blocks until `stop()` or an error.
    public func run(maxSize: Int = 1024, fps: Int = 30, bitRate: Int = 2_000_000, _ handle: (Event) -> Void) throws {
        defer { stop() }
        let id = String(format: "%08x", UInt32.random(in: 1...0x7fff_ffff))
        let jar = "/data/local/tmp/phonedibs-\(id).jar"
        try Adb.push(serial, server, to: jar)
        let command = "CLASSPATH=\(jar) app_process / com.genymobile.scrcpy.Server \(Self.version) scid=\(id) log_level=warn "
            + "tunnel_forward=true audio=false control=false power_on=false send_device_meta=false send_dummy_byte=false "
            + "max_size=\(maxSize) max_fps=\(fps) video_bit_rate=\(bitRate)"
        let log = try keep(Adb.open(serial, "shell:\(command); rm -f \(jar)"))

        var video: AdbStream?
        for _ in 0..<50 where video == nil {
            if lock.withLock({ stopped }) { throw CancellationError() }
            video = try? Adb.open(serial, "localabstract:scrcpy_\(id)")
            if video == nil { usleep(100_000) }
        }
        guard let video else {
            log.stop()
            throw PhoneError("the phone did not start its video. \(String(decoding: log.readToEnd().suffix(300), as: UTF8.self))")
        }
        let stream = try keep(video)
        guard try stream.read(4) == Data("h264".utf8) else { throw PhoneError("unexpected video format") }
        var format: CMVideoFormatDescription?
        while true {
            let head = [UInt8](try stream.read(12))
            let last = head[8...].reduce(0) { $0 << 8 | Int($1) }
            if head[0] & 0x80 != 0 {
                let width = head[4..<8].reduce(0) { $0 << 8 | Int($1) }
                guard 1...16384 ~= width, 1...16384 ~= last else { throw PhoneError("damaged video stream") }
                handle(.size(width: width, height: last))
                continue
            }
            guard last > 0, last < 16 << 20 else { throw PhoneError("damaged video stream") }
            let units = H264.units(try stream.read(last))
            if head[0] & 0x40 != 0 {
                format = H264.format(units)
            } else if let format, let sample = H264.sample(units, format) {
                handle(.frame(sample, key: head[0] & 0x20 != 0))
            }
        }
    }
}

enum H264 {
    /// Splits an Annex B buffer at its start codes.
    static func units(_ data: Data) -> [Data] {
        let b = [UInt8](data)
        var starts: [(code: Int, body: Int)] = [], i = 0
        while i + 2 < b.count {
            if b[i] == 0, b[i + 1] == 0, b[i + 2] == 1 {
                starts.append((i > 0 && b[i - 1] == 0 ? i - 1 : i, i + 3))
                i += 3
            } else {
                i += 1
            }
        }
        return starts.enumerated().map { n, s in Data(b[s.body..<(n + 1 < starts.count ? starts[n + 1].code : b.count)]) }
    }

    static func format(_ units: [Data]) -> CMVideoFormatDescription? {
        guard let sps = units.first(where: { $0.first.map { $0 & 0x1f } == 7 }).map([UInt8].init),
              let pps = units.first(where: { $0.first.map { $0 & 0x1f } == 8 }).map([UInt8].init) else { return nil }
        var format: CMVideoFormatDescription?
        sps.withUnsafeBufferPointer { s in
            pps.withUnsafeBufferPointer { p in
                _ = CMVideoFormatDescriptionCreateFromH264ParameterSets(
                    allocator: nil, parameterSetCount: 2, parameterSetPointers: [s.baseAddress!, p.baseAddress!],
                    parameterSetSizes: [s.count, p.count], nalUnitHeaderLength: 4, formatDescriptionOut: &format)
            }
        }
        return format
    }

    static func sample(_ units: [Data], _ format: CMVideoFormatDescription) -> CMSampleBuffer? {
        var data = Data()
        for unit in units {
            withUnsafeBytes(of: UInt32(unit.count).bigEndian) { data.append(contentsOf: $0) }
            data.append(unit)
        }
        var block: CMBlockBuffer?, sample: CMSampleBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(
            allocator: nil, memoryBlock: nil, blockLength: data.count, blockAllocator: nil, customBlockSource: nil,
            offsetToData: 0, dataLength: data.count, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block) == noErr, let block,
            data.withUnsafeBytes({ CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: data.count) }) == noErr
        else { return nil }
        var size = data.count
        CMSampleBufferCreateReady(allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: 1, sampleTimingEntryCount: 0,
                                  sampleTimingArray: nil, sampleSizeEntryCount: 1, sampleSizeArray: &size, sampleBufferOut: &sample)
        if let sample, let list = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true) as? [NSMutableDictionary] {
            list.first?[kCMSampleAttachmentKey_DisplayImmediately] = true
        }
        return sample
    }
}
