import Foundation

/// Protocol v1: one JSON object per line over a Unix socket. See docs/protocol.md.
public struct Request: Codable, Sendable {
    public enum Op: String, Codable, Sendable { case status, watch, acquire, run, release, takeover, handback, evict, stop }
    public var v = 1
    public var op: Op
    public var client: Client?
    public var step: String?
    public var wait: Double?

    public init(_ op: Op, client: Client? = nil, step: String? = nil, wait: Double? = nil) {
        self.op = op
        self.client = client
        self.step = step
        self.wait = wait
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
    public var holder: Holder?
    public var queue: [Waiter]

    public init(_ b: Broker, now: Double) {
        takenOver = b.takenOverAt != nil
        let clock = b.takenOverAt ?? now
        holder = b.lease.map {
            Holder(id: $0.client.id, label: $0.client.label, heldFor: now - $0.since,
                   idleFor: $0.steps.isEmpty ? max(0, clock - $0.lastUsed) : 0, steps: $0.steps.map(\.name))
        }
        queue = b.queue.map { Waiter(id: $0.client.id, label: $0.client.label, waitingFor: now - $0.since, connected: $0.connections > 0) }
    }

    public var text: String {
        var line = takenOver ? "agents are paused" : holder == nil ? "free" : "in use"
        if let h = holder {
            line += "\n  now   \(h.id) \(h.label), \(duration(h.heldFor))"
            line += h.steps.isEmpty ? ", idle \(duration(h.idleFor))" : ", running \(h.steps.joined(separator: " + "))"
        }
        for (i, w) in queue.enumerated() {
            line += "\n  \(i + 1).    \(w.id) \(w.label), waiting \(duration(w.waitingFor))\(w.connected ? "" : " (away)")"
        }
        return line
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
    public func stop() { shutdown(fd, SHUT_RDWR) }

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
