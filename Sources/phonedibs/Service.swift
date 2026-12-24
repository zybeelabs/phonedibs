import PhoneDibsCore
import Foundation
import PhoneLink

private struct Saved: Codable {
    var generation: UInt64
    var holder: Client?
}

final class Service: @unchecked Sendable {
    private let paths: Paths
    let changed = NSCondition()
    var broker: Broker
    var grants = Grants()
    #if os(macOS)
    let kvm = KVMLink()
    #endif
    private var saved: Saved
    private var connections = 0
    private var lastSeen = uptime()
    private var stopping = false

    init(_ paths: Paths, timeouts: Timeouts) {
        self.paths = paths
        let old = (try? Data(contentsOf: URL(fileURLWithPath: paths.state))).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) }
        saved = old ?? Saved(generation: 0, holder: nil)
        let holder = saved.holder.flatMap { isAlive($0) ? $0 : nil }
        broker = Broker(timeouts: timeouts, restoring: holder, generation: saved.generation, now: uptime())
    }

    /// Returns false when another service is already running; its socket stays untouched.
    func run(idleExit: Double, watchTouches: Bool) -> Bool {
        var folder = stat()
        guard lstat(paths.home, &folder) == 0, folder.st_mode & S_IFMT == S_IFDIR, folder.st_uid == getuid(), chmod(paths.home, 0o700) == 0
        else { fatalError("\(paths.home) is not a folder of this user") }
        var none = rlimit(rlim_cur: 0, rlim_max: 0)
        // no memory dumps with passwords in them
        #if os(Linux)
        setrlimit(__rlimit_resource_t(RLIMIT_CORE.rawValue), &none)
        #else
        setrlimit(RLIMIT_CORE, &none)
        #endif
        let lock = open(paths.lock, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard lock >= 0, flock(lock, LOCK_EX | LOCK_NB) == 0 else { return false }
        unlink(paths.socket)
        let server = streamSocket(AF_UNIX)
        _ = fcntl(server, F_SETFD, FD_CLOEXEC)  // an adb server started from here must not keep it
        guard var a = address(paths.socket) else { fatalError("socket path too long: \(paths.socket)") }
        let size = socklen_t(MemoryLayout<sockaddr_un>.size)
        let bound = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(server, $0, size) } }
        guard bound == 0, chmod(paths.socket, 0o600) == 0, listen(server, 128) == 0 else { fatalError("cannot listen: \(errno)") }

        Thread.detachNewThread { [self] in
            while true {
                let fd = accept(server, nil, nil)
                guard fd >= 0 else { continue }
                guard isOwn(fd) else { close(fd); continue }
                _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
                Thread.detachNewThread { autoreleasepool { self.serve(fd) } }
            }
        }
        if watchTouches { Thread.detachNewThread { [self] in followTouches() } }
        changed.lock()
        while !stopping {
            update()
            if connections > 0 || broker.lease != nil || !broker.queue.isEmpty || broker.takenOverAt != nil { lastSeen = uptime() }
            if uptime() - lastSeen > idleExit { break }
            _ = changed.wait(until: Date() + 1)
        }
        unlink(paths.socket)
        changed.unlock()
        usleep(200_000)  // lets the answer to `stop` out
        return true
    }

    /// Pauses the agents while somebody touches the phone. Never returns.
    private func followTouches() {
        while true {
            changed.lock()
            while connections == 0, broker.lease == nil, broker.queue.isEmpty { _ = changed.wait(until: Date() + 5) }
            changed.unlock()
            if let phone = try? Adb.phones().first, let touches = try? TouchSensor.open(phone.serial) {
                var rest = ""
                while let more = touches.readSome() {
                    let lines = (rest + String(decoding: more, as: UTF8.self)).split(separator: "\n", omittingEmptySubsequences: false)
                    rest = String(lines.last?.suffix(200) ?? "")
                    guard lines.dropLast().contains(where: TouchSensor.isTouch) else { continue }
                    changed.withLock {
                        broker.touched(now: uptime())
                        changed.broadcast()
                    }
                }
            }
            sleep(3)
        }
    }

    /// Call with the lock held.
    func update() {
        broker.expire(now: uptime(), alive: isAlive)
        guard saved.generation != broker.generation || saved.holder != broker.lease?.client else { return }
        saved = Saved(generation: broker.generation, holder: broker.lease?.client)
        try? JSONEncoder().encode(saved).writePrivately(to: paths.state)
        changed.broadcast()
    }

    private func serve(_ fd: Int32) {
        let line = Line(fd: fd)
        guard var r = line.receive(Request.self) else { return }
        r.sanitize()
        guard r.v == 1 else { _ = line.send(Reply(.error, "unsupported protocol version \(r.v)")); return }
        if let c = r.client, !belongs(fd, to: c.pid) { _ = line.send(Reply(.error, "the caller is not part of process \(c.pid)")); return }
        changed.lock()
        connections += 1
        lastSeen = uptime()
        var reply = Reply(.ok)
        switch r.op {
        case .status: break
        case .watch: watch(line)
        case .takeover: broker.takeOver(now: uptime())
        case .handback: broker.handBack(now: uptime())
        case .evict: broker.evict(why: "removed by the user")
        case .stop: stopping = true
        case .fill, .vaultAdd, .vaultList, .vaultRemove, .decide, .kvmFind, .kvmLook, .kvmAdd, .kvmRemove, .kvmState, .kvmKeys, .kvmType, .kvmVideo:
            changed.unlock()
            reply = desk(r, line)
            changed.lock()
        case .release: if let c = r.client { broker.release(c.id) }
        case .acquire, .run:
            if let c = r.client { reply = wait(for: c, r, line) } else { reply = Reply(.error, "client missing") }
        }
        update()
        reply.status = Status(broker, asks: grants.asks, now: uptime())
        connections -= 1
        changed.broadcast()
        changed.unlock()
        _ = line.send(reply)
    }

    /// Call with the lock held. Sends the status now and after every change.
    private func watch(_ line: Line) {
        var last = ""
        while !line.peerGone {
            update()
            let now = "\(broker.lease?.generation ?? 0) \(broker.lease?.steps ?? []) \(broker.queue.map { "\($0.client.id)\($0.connections)" }) \(broker.takenOverAt ?? 0) \(Int(broker.resumeAt ?? 0)) \(grants.asks.map(\.id))"
            if now != last, !line.send(Reply(.ok, status: Status(broker, asks: grants.asks, now: uptime()))) { return }
            last = now
            _ = changed.wait(until: Date() + 1)
        }
    }

    /// Call with the lock held.
    private func wait(for c: Client, _ r: Request, _ line: Line) -> Reply {
        let deadline = uptime() + min(max(r.wait ?? 90, 0), 3600)
        let step = r.step ?? "run"
        broker.connect(c, now: uptime())
        defer { broker.disconnect(c.id, now: uptime()) }
        while true {
            update()
            if line.peerGone { return Reply(.busy) }
            if let lease = broker.claim(c.id, now: uptime()) {
                update()
                if r.op == .acquire, broker.takenOverAt == nil { return Reply(.granted, broker.takeLossReason(c.id)) }
                if r.op == .run, broker.begin(c.id, generation: lease.generation, step: step, now: uptime()) {
                    return hold(c, lease.generation, step, line)
                }
            }
            let left = deadline - uptime()
            if left <= 0 { return Reply(.busy, explain(c)) }
            _ = changed.wait(until: Date() + min(left, 0.5))
        }
    }

    /// Call with the lock held. The connection is the step: it ends when the client hangs up.
    private func hold(_ c: Client, _ generation: UInt64, _ step: String, _ line: Line) -> Reply {
        _ = line.send(Reply(.granted, broker.takeLossReason(c.id)))
        changed.broadcast()
        var paused = false
        while true {
            update()
            if broker.lease?.generation != generation {
                return Reply(.revoked, broker.takeLossReason(c.id) ?? "released")
            }
            if line.peerGone {
                broker.end(c.id, generation: generation, step: step, now: uptime())
                return Reply(.ok)
            }
            if paused != (broker.takenOverAt != nil) {
                paused.toggle()
                _ = line.send(Reply(paused ? .paused : .resumed))
            }
            _ = changed.wait(until: Date() + 0.1)
        }
    }

    private func explain(_ c: Client) -> String {
        let place = broker.place(of: c.id).map { "place \($0) of \(broker.queue.count)" } ?? "waiting"
        let who = broker.takenOverAt != nil ? "paused for a moment" : broker.lease.map { "\($0.client.id) \($0.client.label) has it" } ?? "free"
        return "not run: \(place), \(who). Your place is kept for \(duration(broker.timeouts.place)). Wait with: phonedibs acquire --wait 540"
    }
}
