import Foundation

/// A minimal DevTools client for the page in front, straight through adb. No port is opened on the Mac.
final class DevTools {
    private let stream: AdbStream
    private var id = 0

    static func frontPage(_ serial: String) throws -> DevTools {
        let stream = try Adb.open(serial, "localabstract:chrome_devtools_remote")
        stream.setTimeout(5)
        try stream.write(Data("GET /json/list HTTP/1.1\r\nHost: localhost\r\n\r\n".utf8))
        let head = try header(stream)
        guard let n = head.firstMatch(of: /(?i)content-length:\s*(\d{1,7})/).flatMap({ Int($0.1) }),
              let pages = try JSONSerialization.jsonObject(with: try stream.read(n)) as? [[String: Any]],
              let page = pages.first(where: { $0["type"] as? String == "page" })?["id"] as? String,
              page.wholeMatch(of: /[A-Za-z0-9\-]{1,64}/) != nil else { throw PhoneError("Chrome shows no page") }
        return try DevTools(serial, page)
    }

    private init(_ serial: String, _ page: String) throws {
        stream = try Adb.open(serial, "localabstract:chrome_devtools_remote")
        stream.setTimeout(5)
        let key = Data((0..<16).map { _ in UInt8.random(in: 0...255) }).base64EncodedString()
        try stream.write(Data(("GET /devtools/page/\(page) HTTP/1.1\r\nHost: localhost\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
            + "Sec-WebSocket-Version: 13\r\nSec-WebSocket-Key: \(key)\r\n\r\n").utf8))
        guard try Self.header(stream).hasPrefix("HTTP/1.1 101") else { throw PhoneError("Chrome refused the connection") }
    }

    private static func header(_ stream: AdbStream) throws -> String {
        var data = Data()
        while !data.suffix(4).elementsEqual([13, 10, 13, 10]) {
            data.append(try stream.read(1))
            guard data.count < 8192 else { throw PhoneError("unexpected answer from Chrome") }
        }
        return String(decoding: data, as: UTF8.self)
    }

    /// Errors never repeat what was sent: it may contain a password.
    func call(_ method: String, _ params: [String: Any] = [:]) throws -> [String: Any] {
        id += 1
        try send(try JSONSerialization.data(withJSONObject: ["id": id, "method": method, "params": params]))
        for _ in 0..<500 {
            guard let answer = try JSONSerialization.jsonObject(with: try receive()) as? [String: Any], answer["id"] as? Int == id else { continue }
            guard let result = answer["result"] as? [String: Any], result["exceptionDetails"] == nil else { throw PhoneError("the page changed; look again") }
            return result
        }
        throw PhoneError("Chrome does not answer")
    }

    private func send(_ payload: Data) throws {
        var frame = Data([0x81])
        switch payload.count {
        case ..<126: frame.append(0x80 | UInt8(payload.count))
        case ..<65536: frame.append(0x80 | 126); withUnsafeBytes(of: UInt16(payload.count).bigEndian) { frame.append(contentsOf: $0) }
        default: frame.append(0x80 | 127); withUnsafeBytes(of: UInt64(payload.count).bigEndian) { frame.append(contentsOf: $0) }
        }
        let mask = (0..<4).map { _ in UInt8.random(in: 0...255) }
        frame.append(contentsOf: mask)
        frame.append(contentsOf: payload.enumerated().map { $1 ^ mask[$0 % 4] })
        try stream.write(frame)
    }

    private func receive() throws -> Data {
        var message = Data()
        while true {
            let head = [UInt8](try stream.read(2))
            var size = Int(head[1] & 0x7f)
            if size == 126 { size = try stream.read(2).reduce(0) { $0 << 8 | Int($1) } }
            if size == 127 { size = try stream.read(8).reduce(0) { ($0 & 0xffff_ffff) << 8 | Int($1) } }
            guard size + message.count <= 4 << 20 else { throw PhoneError("Chrome sent too much") }
            let part = size > 0 ? try stream.read(size) : Data()
            switch head[0] & 0x0f {
            case 0, 1, 2:
                message.append(part)
                if head[0] & 0x80 != 0 { return message }
            case 8: throw PhoneError("Chrome closed the page")
            default: continue
            }
        }
    }
}
