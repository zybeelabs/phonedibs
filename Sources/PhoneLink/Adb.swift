import Foundation
import PhoneDibsCore

public struct PhoneError: LocalizedError, Sendable {
    public var errorDescription: String?
    public init(_ message: String) { errorDescription = message }
}

// Inside AdbStream these names mean its own methods.
private func systemClose(_ fd: Int32) { _ = close(fd) }
private func systemRead(_ fd: Int32, _ to: UnsafeMutableRawPointer, _ count: Int) -> Int { read(fd, to, count) }
private func systemWrite(_ fd: Int32, _ from: UnsafeRawPointer, _ count: Int) -> Int { write(fd, from, count) }

/// One connection to the local adb server. Speaks its protocol directly, so no adb process per call.
public final class AdbStream: @unchecked Sendable {
    private let fd: Int32

    fileprivate init() throws {
        fd = streamSocket(AF_INET)
        var a = sockaddr_in()
        a.sin_family = sa_family_t(AF_INET)
        a.sin_port = UInt16(5037).bigEndian
        a.sin_addr.s_addr = inet_addr("127.0.0.1")
        let size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let ok = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, size) } }
        guard ok == 0 else { systemClose(fd); throw PhoneError("adb is not running") }
        #if os(macOS)  // elsewhere the program ignores the signal as a whole
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, 4)
        #endif
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
    }

    deinit { systemClose(fd) }

    public func setTimeout(_ seconds: Int) {
        var t = timeval(tv_sec: seconds, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &t, socklen_t(MemoryLayout<timeval>.size))
    }

    /// Ends a blocked read in another thread.
    public func stop() { shutdown(fd, Int32(SHUT_RDWR)) }

    func request(_ service: String) throws {
        try write(Data(String(format: "%04x", service.utf8.count).utf8) + Data(service.utf8))
        if try read(4) != Data("OKAY".utf8) {
            let message = (try? lengthPrefixed()) ?? Data()
            throw PhoneError("adb: \(String(decoding: message, as: UTF8.self))")
        }
    }

    func lengthPrefixed() throws -> Data {
        guard let n = Int(String(decoding: try read(4), as: UTF8.self), radix: 16), n >= 0 else { throw PhoneError("adb: unexpected answer") }
        return try read(n)
    }

    public func read(_ count: Int) throws -> Data {
        var data = Data(count: count)
        try data.withUnsafeMutableBytes { raw in
            var got = 0
            while got < count {
                let n = systemRead(fd, raw.baseAddress! + got, count - got)
                guard n > 0 else { throw PhoneError("the phone closed the connection") }
                got += n
            }
        }
        return data
    }

    public func readToEnd() -> Data {
        var all = Data(), chunk = [UInt8](repeating: 0, count: 16384)
        while case let n = systemRead(fd, &chunk, chunk.count), n > 0 { all.append(contentsOf: chunk[0..<n]) }
        return all
    }

    /// Everything up to the end, or nil if it is more than expected.
    public func readToEnd(atMost limit: Int) -> Data? {
        var all = Data()
        while let more = readSome() {
            all.append(more)
            if all.count > limit { return nil }
        }
        return all
    }

    /// Whatever arrives next; nil at the end.
    public func readSome() -> Data? {
        var chunk = [UInt8](repeating: 0, count: 4096)
        let n = systemRead(fd, &chunk, chunk.count)
        return n > 0 ? Data(chunk[0..<n]) : nil
    }

    public func write(_ data: Data) throws {
        try data.withUnsafeBytes { raw in
            var sent = 0
            while sent < raw.count {
                let n = systemWrite(fd, raw.baseAddress! + sent, raw.count - sent)
                guard n > 0 else { throw PhoneError("adb closed the connection") }
                sent += n
            }
        }
    }
}

public struct Phone: Sendable, Equatable {
    public var serial: String
    public var model: String
}

public enum Adb {
    public static func connect() throws -> AdbStream {
        if let stream = try? AdbStream() { return stream }
        let home = NSHomeDirectory()
        #if os(Linux)
        let places = ["/usr/bin/adb", "/usr/local/bin/adb", home + "/Android/Sdk/platform-tools/adb", "/opt/android-sdk/platform-tools/adb"]
        let hint = "Install it with your package manager: android-tools (Arch, Fedora) or adb (Debian, Ubuntu)"
        #else
        let places = ["/opt/homebrew/bin/adb", "/usr/local/bin/adb", home + "/Library/Android/sdk/platform-tools/adb"]
        let hint = "Install it with: brew install android-platform-tools"
        #endif
        guard let adb = places.first(where: FileManager.default.isExecutableFile(atPath:)) else {
            throw PhoneError("adb not found. \(hint)")
        }
        #if os(Linux)
        // Foundation's Process waits until everything it handed down is closed, and the adb server stays.
        var status: Int32 = 0
        guard let child = spawnProcess([adb, "start-server"], flags: 0, log: "/dev/null") else { throw PhoneError("cannot run adb") }
        while waitpid(child, &status, 0) < 0, errno == EINTR {}
        #else
        let p = Process()
        p.executableURL = URL(fileURLWithPath: adb)
        p.arguments = ["start-server"]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        #endif
        return try AdbStream()
    }

    /// Connected phones, each once even if adb lists it under several addresses.
    public static func phones() throws -> [Phone] {
        let stream = try connect()
        try stream.request("host:devices-l")
        var seen = Set<String>(), phones: [Phone] = []
        for line in String(decoding: try stream.lengthPrefixed(), as: UTF8.self).split(separator: "\n") {
            let words = line.split(separator: " ").map(String.init)
            guard words.count > 2, words[1] == "device" else { continue }
            let value = { (key: String) in words.first { $0.hasPrefix(key + ":") }.map { String($0.dropFirst(key.count + 1)) } }
            let model = (value("model") ?? "Android").replacingOccurrences(of: "_", with: " ")
            if seen.insert(model + (value("device") ?? "")).inserted { phones.append(Phone(serial: words[0], model: model)) }
        }
        return phones
    }

    /// Connects over the network, like `adb connect`.
    public static func join(_ address: String) throws {
        guard address.wholeMatch(of: /\d{1,3}(\.\d{1,3}){3}:\d{4,5}/) != nil else { throw PhoneError("not an address") }
        let stream = try connect()
        stream.setTimeout(8)
        try stream.request("host:connect:" + address)
        _ = try stream.lengthPrefixed()
    }

    public static func open(_ serial: String, _ service: String) throws -> AdbStream {
        let stream = try connect()
        try stream.request("host:transport:" + serial)
        try stream.request(service)
        return stream
    }

    public static func shell(_ serial: String, _ command: String) throws -> String {
        String(decoding: try open(serial, "shell:" + command).readToEnd(), as: UTF8.self)
    }

    public static func isAwake(_ serial: String) -> Bool {
        ((try? shell(serial, "dumpsys power | grep mWakefulness=")) ?? "").contains("Awake")
    }

    public static func wake(_ serial: String) { _ = try? shell(serial, "input keyevent 224") }

    public static func push(_ serial: String, _ data: Data, to path: String) throws {
        func word(_ n: Int) -> Data { withUnsafeBytes(of: UInt32(n).littleEndian) { Data($0) } }
        let stream = try open(serial, "sync:")
        let target = Data("\(path),33188".utf8)
        try stream.write(Data("SEND".utf8) + word(target.count) + target)
        for start in stride(from: 0, to: data.count, by: 65536) {
            let part = data[start..<min(start + 65536, data.count)]
            try stream.write(Data("DATA".utf8) + word(part.count) + part)
        }
        try stream.write(Data("DONE".utf8) + word(Int(Date().timeIntervalSince1970)))
        guard try stream.read(4) == Data("OKAY".utf8) else { throw PhoneError("could not copy the video helper to the phone") }
    }
}
