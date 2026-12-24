import Foundation

/// Protocol v1: one JSON object per line over a Unix socket. See docs/protocol.md.
public struct Request: Codable, Sendable {
    public enum Op: String, Codable, Sendable { case status, watch, acquire, run, release, takeover, handback, evict, stop
        case fill, vaultAdd, vaultList, vaultRemove, decide
        case kvmFind, kvmLook, kvmAdd, kvmRemove, kvmState, kvmKeys, kvmType, kvmVideo
    }
    public var v = 1
    public var op: Op
    public var client: Client?
    public var step: String?
    public var wait: Double?
    /// Vault: the entry to use or change, and what to do with it.
    public var name: String?
    public var entry: Entry?
    /// Take the password from this existing Keychain entry; macOS asks the user.
    public var source: String?
    public var user, enter: Bool?
    public var ask: Int?
    public var decision: Decision?
    /// KVM: `name` is its address.
    public var fingerprint: String?
    public var keys: [String]?
    public var text: String?

    public init(_ op: Op, client: Client? = nil, step: String? = nil, wait: Double? = nil) {
        self.op = op
        self.client = client
        self.step = step
        self.wait = wait
    }

    /// Names come from other programs and end up in terminals and in front of agents.
    public mutating func sanitize() {
        if var c = client {
            c.id = plain(c.id)
            c.label = plain(c.label)
            client = c
        }
        step = step.map(plain)
    }
}

public struct Reply: Codable, Sendable {
    public enum Event: String, Codable, Sendable { case ok, granted, busy, paused, resumed, revoked, error }
    public var event: Event
    public var message: String?
    public var status: Status?

    public init(_ event: Event, _ message: String? = nil, status: Status? = nil) {
        self.event = event
        self.message = message
        self.status = status
    }
}

public struct Status: Codable, Sendable {
    public struct Holder: Codable, Sendable {
        public var id, label: String
        public var heldFor, idleFor: Double
        public var steps: [String]
    }
    public struct Waiter: Codable, Sendable {
        public var id, label: String
        public var waitingFor: Double
        public var connected: Bool
    }
    public var takenOver: Bool
    /// Only when a touch started the pause.
    public var resumesIn: Double?
    /// A hand on the phone matters only to agents that are at work.
    public var handsOn: Double? { holder == nil && queue.isEmpty ? nil : resumesIn }
    public var paused: Bool { takenOver && resumesIn == nil }
    public var holder: Holder?
    public var queue: [Waiter]
    /// Agents that want to use a login and wait for a person.
    public var asks: [Ask]

    public init(_ b: Broker, asks: [Ask] = [], now: Double) {
        self.asks = asks
        takenOver = b.takenOverAt != nil
        resumesIn = b.resumeAt.map { max(0, $0 - now) }
        let clock = b.takenOverAt ?? now
        holder = b.lease.map {
            Holder(id: $0.client.id, label: $0.client.label, heldFor: now - $0.since,
                   idleFor: $0.steps.isEmpty ? max(0, clock - $0.lastUsed) : 0, steps: $0.steps.map(\.name))
        }
        queue = b.queue.map { Waiter(id: $0.client.id, label: $0.client.label, waitingFor: now - $0.since, connected: $0.connections > 0) }
    }

    public var text: String {
        var line = paused ? "agents are paused" : handsOn.map { "hands on, back to work in \(duration($0))" } ?? (holder == nil ? "free" : "at work")
        if let h = holder {
            line += "\n  now   \(h.id) \(h.label), \(duration(h.heldFor))"
            line += h.steps.isEmpty ? ", idle \(duration(h.idleFor))" : ", running \(h.steps.joined(separator: " + "))"
        }
        for (i, w) in queue.enumerated() {
            line += "\n  \(i + 1).    \(w.id) \(w.label), waiting \(duration(w.waitingFor))\(w.connected ? "" : " (away)")"
        }
        for a in asks { line += "\n  key   \(a.client) \(a.label) wants to sign in with \(a.entry) in \(a.place); a person answers with: phonedibs vault allow \(a.id)" }
        return line
    }
}

/// Letters, digits and a few harmless signs, at most 60 characters.
public func plain(_ text: String) -> String {
    String(text.map { $0.isLetter || $0.isNumber || "-_.:/ ".contains($0) ? $0 : "?" }.prefix(60))
}

public extension Data {
    /// Readable by this user only, from the first byte on.
    func writePrivately(to path: String) throws {
        let part = "\(path).\(getpid()).part"
        #if os(Linux)
        let created = createPrivately(part, self)
        #else
        let created = FileManager.default.createFile(atPath: part, contents: self, attributes: [.posixPermissions: 0o600])
        #endif
        guard created, rename(part, path) == 0 else {
            unlink(part)
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: path])
        }
    }
}

public func duration(_ s: Double) -> String {
    let s = max(0, Int(s))
    return s < 90 ? "\(s)s" : "\(s / 60)m\(s % 60)s"
}

/// Buffered lines over a socket.
public final class Line: @unchecked Sendable {
    public let fd: Int32
    private var buffer = Data()
    public init(fd: Int32) { self.fd = fd }
    deinit { close(fd) }

    /// Ends a blocked `receive` in another thread.
    public func stop() { shutdown(fd, Int32(SHUT_RDWR)) }

    public func send(_ value: some Encodable) -> Bool {
        guard var data = try? JSONEncoder().encode(value) else { return false }
        data.append(10)
        return data.withUnsafeBytes { raw in
            var sent = 0
            while sent < raw.count {
                let n = write(fd, raw.baseAddress! + sent, raw.count - sent)
                if n <= 0 { return false }
                sent += n
            }
            return true
        }
    }

    public func sendRaw(_ data: Data) -> Bool {
        let framed = withUnsafeBytes(of: UInt32(data.count).bigEndian) { Data($0) } + data
        return framed.withUnsafeBytes { raw in
            var sent = 0
            while sent < raw.count {
                let n = write(fd, raw.baseAddress! + sent, raw.count - sent)
                if n <= 0 { return false }
                sent += n
            }
            return true
        }
    }

    public func receiveRaw() -> Data? {
        func take(_ n: Int) -> Data? {
            while buffer.count < n {
                var chunk = [UInt8](repeating: 0, count: 65536)
                let got = read(fd, &chunk, chunk.count)
                if got <= 0 { return nil }
                buffer.append(contentsOf: chunk[0..<got])
            }
            defer { buffer = Data(buffer.dropFirst(n)) }
            return Data(buffer.prefix(n))
        }
        guard let n = take(4)?.reduce(0, { $0 << 8 | Int($1) }), n < 16 << 20 else { return nil }
        return take(n)
    }

    public func receive<T: Decodable>(_: T.Type) -> T? {
        while true {
            if let end = buffer.firstIndex(of: 10) {
                let line = buffer[buffer.startIndex..<end]
                buffer = Data(buffer[(end + 1)...])
                return try? JSONDecoder().decode(T.self, from: line)
            }
            var chunk = [UInt8](repeating: 0, count: 4096)
            let n = read(fd, &chunk, chunk.count)
            if n <= 0 || buffer.count > 1 << 20 { return nil }
            buffer.append(contentsOf: chunk[0..<n])
        }
    }

    public var peerGone: Bool {
        var p = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        guard poll(&p, 1, 0) > 0 else { return false }
        var byte: UInt8 = 0
        return recv(fd, &byte, 1, Int32(MSG_PEEK | MSG_DONTWAIT)) == 0 || p.revents & Int16(POLLHUP | POLLERR | POLLNVAL) != 0
    }
}
