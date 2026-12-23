import Foundation

/// scrcpy's protocol is internal and changes between versions: version, hash and our parsers belong together.
enum Scrcpy {
    static let version = "5.2"

    /// Starts the server and returns its first socket. It ends when the streams given to `keep` close.
    static func start(_ serial: String, _ server: Data, _ options: String, keep: (AdbStream) throws -> AdbStream, stopped: () -> Bool = { false }) throws -> AdbStream {
        let id = String(format: "%08x", UInt32.random(in: 1...0x7fff_ffff))
        let jar = "/data/local/tmp/phonedibs-\(id).jar"
        try Adb.push(serial, server, to: jar)
        let command = "CLASSPATH=\(jar) app_process / com.genymobile.scrcpy.Server \(version) scid=\(id) log_level=warn "
            + "tunnel_forward=true audio=false power_on=false send_device_meta=false send_dummy_byte=false \(options)"
        let log = try keep(Adb.open(serial, "shell:\(command); rm -f \(jar)"))
        for _ in 0..<50 {
            if stopped() { throw CancellationError() }
            if let socket = try? Adb.open(serial, "localabstract:scrcpy_\(id)") { return socket }
            usleep(100_000)
        }
        log.stop()
        throw PhoneError("the helper on the phone did not start. \(String(decoding: log.readToEnd().suffix(300), as: UTF8.self))")
    }
}

enum Keyboard {
    static func type(_ serial: String, _ text: String, enter: Bool, server: Data) throws {
        var streams: [AdbStream] = []
        defer { streams.forEach { $0.stop() } }
        let control = try Scrcpy.start(serial, server, "video=false control=true clipboard_autosync=false", keep: { streams.append($0); return $0 })
        streams.append(control)
        func word(_ n: Int) -> Data { withUnsafeBytes(of: UInt32(n).bigEndian) { Data($0) } }
        try control.write(Data([1]) + word(text.utf8.count) + Data(text.utf8))
        if enter {
            for action in [UInt8(0), 1] { try control.write(Data([0, action]) + word(66) + word(0) + word(0)) }
        }
        usleep(400_000)  // the server handles its queue before the connection closes
    }
}
