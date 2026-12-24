#if os(macOS)
import PhoneDibsCore
import Foundation
import PhoneLink

/// The service's session with the KVM. Its password never leaves this process.
final class KVMLink: @unchecked Sendable {
    private let lock = NSLock()
    private var open: KVM?

    func forget() {
        lock.withLock {
            open?.close()
            open = nil
        }
    }

    /// Runs something with a logged-in KVM, once more after a fresh login if the old session has expired.
    func use<T>(_ work: (KVM) throws -> T) throws -> T {
        let (kvm, fresh) = try lock.withLock { () -> (KVM, Bool) in
            if let open { return (open, false) }
            let new = try connect()
            open = new
            return (new, true)
        }
        do { return try work(kvm) } catch where !fresh {
            forget()
            return try work(try lock.withLock { () -> KVM in
                let new = try connect()
                open = new
                return new
            })
        }
    }

    private func connect() throws -> KVM {
        #if PHONEDIBS_TEST
        if let test = ProcessInfo.processInfo.environment["PHONEDIBS_TEST_KVM"]?.split(separator: " ").map(String.init), test.count == 3 {
            let kvm = try KVM(host: test[0], fingerprint: test[1])
            try kvm.use(token: String(decoding: try Data(contentsOf: URL(fileURLWithPath: test[2])), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
            return kvm
        }
        #endif
        guard let record = try Keychain.loadKVM() else { throw PhoneError("there is no KVM yet. A person can add one with: phonedibs kvm add") }
        func login(_ host: String) throws -> KVM {
            let kvm = try KVM(host: host, fingerprint: record.fingerprint)
            do { try kvm.login(user: record.user, password: record.password) } catch { kvm.close(); throw error }
            return kvm
        }
        let host = Settings.load().kvmHost ?? record.host
        do { return try login(host) } catch let problem {
            // Another network, another address: the certificate tells which device it is.
            guard (try? KVM.look(host)) != record.fingerprint, let moved = (try? Neighbours.https())?.first(where: { (try? KVM.look($0)) == record.fingerprint }) else { throw problem }
            let kvm = try login(moved)
            Settings.change { $0.kvmHost = moved }
            return kvm
        }
    }
}

extension Service {
    /// Call without the lock.
    func kvmDesk(_ r: Request, _ line: Line) throws -> Reply {
        switch r.op {
        case .kvmFind:
            do { return Reply(.ok, try Neighbours.https().filter(KVM.isKVM).joined(separator: "\n")) } catch is Neighbours.Blocked {
                return Reply(.error, "macOS does not let PhoneDibs into the local network yet. Allow it in System Settings > Privacy & Security > Local Network")
            }
        case .kvmLook:
            return Reply(.ok, try KVM.look(r.name ?? ""))
        case .kvmAdd:
            guard let host = r.name, let entry = r.entry, let mark = r.fingerprint, mark.wholeMatch(of: /[0-9a-f]{64}/) != nil else { return Reply(.error, "address, login or fingerprint missing") }
            var record = KVMRecord(host: host, user: entry.user, password: entry.password, fingerprint: mark)
            try Presence.confirm("connect the KVM at \(plain(host)) with the certificate \(short(mark))" + (r.source.map { " and copy its password from “\(plain($0))” in your Keychain" } ?? ""))
            if let source = r.source {
                guard !source.isEmpty, !source.hasPrefix("phonedibs") else { return Reply(.error, "which Keychain entry?") }
                let old = try Keychain.foreign(source)
                record.password = old.password
                if record.user.isEmpty { record.user = old.user }
            }
            let kvm = try KVM(host: host, fingerprint: mark)
            defer { kvm.close() }
            try kvm.login(user: record.user, password: record.password)
            try Keychain.saveKVM(record)
            Settings.change { $0.kvmHost = nil }
            self.kvm.forget()
            return Reply(.ok, "connected")
        case .kvmRemove:
            try Presence.confirm("forget the KVM and its password")
            try Keychain.remove(Keychain.kvm)
            Settings.change { $0.kvmHost = nil }
            kvm.forget()
            return Reply(.ok, "forgotten")
        case .kvmState:
            let s = try kvm.use { try $0.state() }
            return Reply(.ok, "keyboard \(s.keyboard ? "ready" : "not connected"), picture \(s.picture ? "on" : "off")")
        case .kvmVideo:
            try kvm.use { kvm in
                var begun = false
                try kvm.video(patience: min(max(r.wait ?? 8, 1), 20)) { data, _ in
                    if !begun { begun = true; if !line.send(Reply(.ok)) { return false } }
                    return !line.peerGone && line.sendRaw(data)
                }
            }
            return Reply(.ok)
        default:
            return try kvmInput(r)
        }
    }

    private func kvmInput(_ r: Request) throws -> Reply {
        let step = "KVM keyboard"
        if r.keys == ["ShiftLeft"], r.text == nil {  // only wakes the screen, so it needs no turn
            try kvm.use { try $0.press("ShiftLeft") }
            return Reply(.ok)
        }
        let turn: (Client, UInt64)? = changed.withLock {
            update()
            guard let c = r.client, let lease = broker.lease, broker.begin(c.id, generation: lease.generation, step: step, now: uptime()) else { return nil }
            return (c, lease.generation)
        }
        guard let (c, generation) = turn else { return Reply(.busy, "not run: you do not have the phone. First: phonedibs acquire") }
        defer { changed.withLock { broker.end(c.id, generation: generation, step: step, now: uptime()) } }
        try kvm.use { kvm in
            if let text = r.text { try kvm.type(text) }
            for chord in (r.keys ?? []).prefix(40) {
                try kvm.press(chord)
                usleep(150_000)
            }
        }
        return Reply(.ok)
    }
}

/// Enough of a fingerprint to compare by eye.
func short(_ mark: String) -> String { mark.prefix(16).enumerated().map { $0 > 0 && $0 % 4 == 0 ? " \($1)" : "\($1)" }.joined().uppercased() }
#endif
