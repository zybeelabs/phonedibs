import Foundation

/// Is this really a phone of their own? Counts only: no account name, contact or number leaves the phone.
/// Google Meet (tachyon) shows up as an account although it belongs to the Google account.
public struct Finding: Sendable, Equatable {
    public var good: Bool
    public var text: String

    public init(good: Bool, text: String) {
        self.good = good
        self.text = text
    }
}

public enum HomeCheck {
    public static func run(_ serial: String) throws -> [Finding] {
        let answer = try Adb.shell(serial, """
            echo version=$(getprop ro.build.version.release); echo patch=$(getprop ro.build.version.security_patch); echo sim=$(getprop gsm.sim.state); \
            echo accounts=$(dumpsys account | grep '^ *Account {' | grep -vc 'apps.tachyon}'); \
            echo contacts=$(content query --uri content://com.android.contacts/contacts --projection _id 2>/dev/null | grep -c '^Row')
            """)
        let findings = judge(answer, today: Date())
        guard !findings.isEmpty else { throw PhoneError("the phone did not answer the check") }
        return findings
    }

    static func judge(_ answer: String, today: Date) -> [Finding] {
        var v: [String: String] = [:]
        for line in answer.split(whereSeparator: \.isNewline) {
            let pair = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if pair.count == 2 { v[pair[0]] = pair[1] }
        }
        var out: [Finding] = []
        func add(_ good: Bool, _ yes: String, _ no: String) { out.append(Finding(good: good, text: good ? yes : no)) }
        if let n = v["accounts"].flatMap(Int.init) {
            add(n == 1, "One account, its own", n == 0 ? "No account yet. Give the phone one of its own" : "\(n) accounts. Keep only the one that belongs to the agents")
        }
        if let sim = v["sim"] {  // no answer is no all-clear
            add(!["LOADED", "READY", "PIN"].contains(where: sim.contains), "No SIM card", "There is a SIM card. Agents could call, text and read your codes")
        }
        if let n = v["contacts"].flatMap(Int.init) { add(n == 0, "No contacts", "\(n) contacts. They do not belong here") }
        if let release = v["version"], let major = Int(release.prefix { $0.isNumber }) {
            add(major >= 11, "Android \(major)", "Android \(major) is old; 11 or later works best")
        }
        if let patch = v["patch"], let date = try? Date(patch, strategy: .iso8601.year().month().day()) {
            add(today.timeIntervalSince(date) < 366 * 86400, "Security update from \(patch.prefix(7))", "The last security update is from \(patch.prefix(7)). Use only harmless accounts")
        }
        return out
    }
}
