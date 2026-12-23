import CoreGraphics
import DibsCore
import Foundation
import PhoneLink

let kvmUsage = """
dibs kvm: sees and wakes the phone when adb is gone (GL.iNet Comet, PiKVM)

  dibs kvm                     is it there?
  dibs kvm find                look for one on this network
  dibs kvm add [HOST] [--user admin] [--from KEYCHAIN-ENTRY]   only for a person, with Touch ID
  dibs kvm remove
  dibs kvm shot FILE.png       picture over HDMI
  dibs kvm read                text on that picture
  dibs kvm press KEY ...       for example Enter, Escape, MetaLeft+KeyI
  dibs kvm type TEXT
  dibs kvm heal                switch Wireless debugging back on and reconnect adb (Samsung, English)
"""

/// The screen through adb, or through the KVM if adb is gone.
func screen() throws -> CGImage {
    if let phone = try Adb.phones().first { return try Snapshot.image(serial: phone.serial, server: try videoServer()) }
    do { return try kvmScreen() } catch { throw PhoneError("no phone over adb, and \(error.localizedDescription)") }
}

func kvmScreen() throws -> CGImage {
    guard let line = paths.open(service: service), line.send(Request(.kvmVideo)), let first = line.receive(Reply.self) else { throw PhoneError("service unreachable") }
    guard first.event == .ok else { throw PhoneError(first.message ?? "no picture") }
    var picture = KVMPicture()
    while let data = line.receiveRaw() {
        if let sample = picture.sample(data), let image = Snapshot.decode(sample), let phone = KVMPicture.phone(in: image, aspect: Settings.load().phoneAspect ?? 9 / 19.5) { return phone }
    }
    throw PhoneError("no picture from the KVM")
}

func kvmCommand(_ words: [String], wait: Double) {
    var words = words[...]
    func input(_ edit: (inout Request) -> Void) -> Reply {
        var r = Request(.kvmKeys, client: me)
        edit(&r)
        return ask(r)
    }
    do {
        switch words.popFirst() ?? "state" {
        case "state": answer(ask(Request(.kvmState)))
        case "find":
            let found = ask(Request(.kvmFind)).message ?? ""
            print(found.isEmpty ? "no KVM found on this network" : found)
        case "add": try addKVM(words)
        case "remove": answer(ask(Request(.kvmRemove)))
        case "shot":
            guard let file = words.first else { fail("shot needs a file", 2) }
            try Snapshot.png(try kvmScreen()).writePrivately(to: file)
            print(file)
        case "read": for l in try Reader.lines(try kvmScreen()) { print(l.text) }
        case "press": answer(input { $0.keys = Array(words) })
        case "type": answer(input { $0.op = .kvmType; $0.text = words.joined(separator: " ") })
        case "heal": heal(wait: wait)
        default: print(kvmUsage)
        }
    } catch { fail(error.localizedDescription, 1) }
}

private func addKVM(_ words: ArraySlice<String>) throws {
    var words = words, host = "", source: String?
    var entry = Entry(name: "kvm", user: "admin", password: "", apps: [], sites: [])
    while let word = words.popFirst() {
        switch word {
        case "--user": entry.user = words.popFirst() ?? ""
        case "--from": source = words.popFirst()
        default: host = word
        }
    }
    if host.isEmpty {
        print("looking for a KVM on this network ...")
        let found = (ask(Request(.kvmFind)).message ?? "").split(separator: "\n").map(String.init)
        guard found.count == 1 else { fail(found.isEmpty ? "found none; name its address" : "found several, name one: \(found.joined(separator: " "))", 1) }
        host = found[0]
    }
    var look = Request(.kvmLook)
    look.name = host
    let answered = ask(look)
    guard answered.event == .ok, let mark = answered.message else { fail(answered.message ?? "no answer", 1) }
    print("KVM at \(host), certificate \(short(mark)). From now on only this certificate is accepted.")
    var r = Request(.kvmAdd)
    r.name = host
    r.fingerprint = mark
    r.source = source
    if source == nil { entry.password = hiddenLine("Password for \(entry.user): ") }
    r.entry = entry
    answer(ask(r))
}

// MARK: getting adb back

/// Wireless debugging is off after every restart of the phone. The keyboard switches it on, and reading the screen
/// after each step tells where we are. Written for Samsung's One UI in English.
private func heal(wait: Double) {
    if let phone = try? Adb.phones().first { print("adb is fine: \(phone.model)"); return }
    let start = Date()
    guard let turn = paths.open(service: service), turn.send(Request(.run, client: me, step: "getting adb back", wait: wait)), let first = turn.receive(Reply.self) else { fail("service unreachable", 69) }
    guard first.event == .granted else { fail(first.message ?? "not run", 75) }

    func press(_ keys: String...) throws {
        var r = Request(.kvmKeys, client: me)
        r.keys = keys
        let reply = ask(r)
        guard reply.event == .ok else { throw PhoneError(reply.message ?? "the KVM keyboard failed") }
        usleep(900_000)
    }
    func look() throws -> [Reader.Line] { try Reader.lines(try kvmScreen()) }
    func has(_ lines: [Reader.Line], _ text: String, above limit: Double = 1) -> Bool { lines.contains { $0.y < limit && $0.text.localizedCaseInsensitiveContains(text) } }
    /// On or off, if this is the Wireless debugging page.
    func debugging(_ lines: [Reader.Line]) -> Bool? {
        guard has(lines, "Wireless debugging", above: 0.15) else { return nil }
        return lines.first { $0.y < 0.24 && ["on", "off"].contains($0.text.lowercased()) }.map { $0.text.lowercased() == "on" }
    }
    do {
        try press("ShiftLeft")  // any key wakes the screen; Shift does nothing else
        var lines = try look()
        if lines.contains(where: { $0.text.range(of: #"\bPIN\b"#, options: .regularExpression) != nil }) { throw PhoneError("the phone is locked with a PIN") }
        try press("MetaLeft+KeyI")
        lines = try look()
        for _ in 0..<8 where debugging(lines) == nil {
            if has(lines, "Settings", above: 0.3), has(lines, "Connections") {
                try press("ControlLeft+KeyF")
                var r = Request(.kvmType, client: me)
                r.text = "pairing code"
                _ = ask(r)
                for _ in 0..<6 {
                    usleep(600_000)
                    lines = try look()
                    if has(lines, "Pair device with pairing code") { break }
                }
                guard has(lines, "Pair device with pairing code") else { throw PhoneError("the search in Settings did not find Wireless debugging") }
                try press("Tab", "Tab", "Tab", "Enter")
            } else {
                try press("Escape", "MetaLeft+KeyI")
            }
            lines = try look()
        }
        if debugging(lines) == false {
            try press("Enter")
            lines = try look()
        }
        if has(lines, "Allow wireless debugging") {
            throw PhoneError("the phone asks whether to allow wireless debugging on this network. A person has to answer that on the phone itself")
        }
        guard debugging(lines) == true else { throw PhoneError("could not switch Wireless debugging on; look with: dibs kvm shot FILE.png") }
        if let shown = lines.lazy.compactMap({ $0.text.firstMatch(of: /\d{1,3}(\.\d{1,3}){3}:\d{4,5}/) }).first { try? Adb.join(String(shown.output.0)) }
        for _ in 0..<40 {
            if let phone = try? Adb.phones().first {
                _ = try? Adb.shell(phone.serial, "am force-stop com.android.settings.intelligence; am force-stop com.android.settings; input keyevent 3")
                print("adb is back after \(Int(Date().timeIntervalSince(start)))s: \(phone.model)")
                return
            }
            usleep(500_000)
        }
        throw PhoneError("Wireless debugging is on, but adb does not find the phone. Are Mac and phone on the same network?")
    } catch { fail(error.localizedDescription, 1) }
}
