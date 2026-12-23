import PhoneDibsCore
import Foundation
import PhoneLink

/// The vault's side of the service. Passwords come in here and go to the Keychain or the phone, never into a reply.
extension Service {
    /// Call without the lock.
    func desk(_ r: Request, _ line: Line) -> Reply {
        do {
            switch r.op {
            case .vaultList:
                return Reply(.ok, try Keychain.names().joined(separator: "\n"))
            case .vaultAdd:
                guard var entry = r.entry else { return Reply(.error, "entry missing") }
                if r.source != nil { entry.password = "-" }
                if let problem = entry.problem { return Reply(.error, problem) }
                let places = (entry.sites + entry.apps).joined(separator: ", ")
                if let source = r.source {
                    guard !source.isEmpty, !source.hasPrefix("phonedibs") else { return Reply(.error, "which Keychain entry?") }
                    try Presence.confirm("copy “\(plain(source))” from your Keychain as login “\(entry.name)” for \(places)")
                    let old = try Keychain.foreign(source)
                    entry.password = old.password
                    if entry.user.isEmpty { entry.user = old.user }
                    if let problem = entry.problem { return Reply(.error, problem) }
                } else {
                    try Presence.confirm("save the login “\(entry.name)” for \(places)")
                }
                try Keychain.save(entry)
                changed.withLock { grants.forget(entry.name) }
                return Reply(.ok, "saved \(entry.name)")
            case .vaultRemove:
                guard let name = r.name, isName(name), try Keychain.names().contains(name) else { return Reply(.error, "there is no such entry") }
                try Presence.confirm("delete the login “\(name)”")
                try Keychain.remove(name)
                changed.withLock { grants.forget(name) }
                return Reply(.ok, "deleted \(name)")
            case .decide:
                guard let decision = r.decision, let ask = changed.withLock({ grants.asks.first { $0.id == r.ask } }) else { return Reply(.error, "nobody is asking for this any more") }
                if decision != .no {
                    try Presence.confirm("let the agent “\(ask.label) \(ask.client)” sign in with “\(ask.entry)” in \(ask.place)")
                }
                changed.withLock {
                    grants.decide(ask.id, decision, now: Date())
                    changed.broadcast()
                }
                return Reply(.ok, decision == .no ? "refused" : "allowed")
            case .fill:
                return try fill(r, line)
            default:
                return try kvmDesk(r, line)
            }
        } catch {
            return Reply(.error, error.localizedDescription)
        }
    }

    private func fill(_ r: Request, _ line: Line) throws -> Reply {
        guard let c = r.client, let name = r.name, isName(name) else { return Reply(.error, "which entry?") }
        let step = "sign in", user = r.user == true
        let generation: UInt64? = changed.withLock {
            update()
            guard let lease = broker.lease, broker.begin(c.id, generation: lease.generation, step: step, now: uptime()) else { return nil }
            return lease.generation
        }
        guard let generation else { return Reply(.busy, "not run: you do not have the phone. First: phonedibs acquire") }
        defer {
            changed.withLock {
                grants.withdraw(c.id, name)
                broker.end(c.id, generation: generation, step: step, now: uptime())
                changed.broadcast()
            }
        }
        guard let phone = try Adb.phones().first else { throw PhoneError("no phone connected") }
        guard let entry = try Keychain.load(name) else { throw PhoneError("there is no entry \(name). A person can add it with: phonedibs vault add \(name)") }

        func look() throws -> (Field, Place) {
            let field = try Field.focused(phone.serial)
            let place = field.page.map { Place.site(scheme: $0.scheme, host: $0.host) } ?? .app(field.app)
            guard entry.allows(place) else { throw PhoneError("\(name) may not be used in \(place)") }
            guard field.kind == (user ? .text : .password) else { throw PhoneError("the cursor is not in a \(user ? "text" : "password") field; tap into it first") }
            return (field, place)
        }
        let (_, place) = try look()
        if let reply = waitForPermission(c, name, place, generation, line, until: uptime() + min(max(r.wait ?? 90, 0), 600)) { return reply }
        // Look again: a person may have taken a while to answer.
        let (field, now) = try look()
        try field.fill(user ? entry.user : entry.password, enter: r.enter == true, server: try videoServer())
        return Reply(.ok, "typed the \(user ? "user name" : "password") of \(name) in \(now)")
    }

    /// Nil when allowed.
    private func waitForPermission(_ c: Client, _ name: String, _ place: Place, _ generation: UInt64, _ line: Line, until deadline: Double) -> Reply? {
        changed.lock()
        defer { changed.unlock() }
        while true {
            update()
            if broker.lease?.generation != generation { return Reply(.revoked, "you lost the phone; nothing was typed") }
            if grants.isRefused(c.id, name, now: Date()) { return Reply(.error, "a person refused this. Do not ask again") }
            if broker.takenOverAt == nil, grants.use(c.id, name, now: Date()) { return nil }
            if line.peerGone { return Reply(.busy) }
            if uptime() >= deadline { return Reply(.busy, "not run: nobody has allowed it yet. Ask the person to click the key in the menu bar, then run this again") }
            if broker.takenOverAt == nil {
                let before = grants.asks.count
                grants.ask(c, name, place)
                if grants.asks.count != before { changed.broadcast() }
            }
            changed.wait(until: Date() + min(0.5, deadline - uptime()))
        }
    }
}

/// Clients name their own process; the socket knows who is really there.
func belongs(_ fd: Int32, to pid: Int32) -> Bool {
    var peer: pid_t = 0, size = socklen_t(MemoryLayout<pid_t>.size)
    guard getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &peer, &size) == 0 else { return false }
    for _ in 0..<40 {
        if peer == pid { return true }
        guard let p = ProcessInfoLite(peer) else { return false }
        peer = p.parent
    }
    return false
}
