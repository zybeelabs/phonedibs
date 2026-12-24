#if os(macOS)
import PhoneDibsCore
import Foundation
import LocalAuthentication
import PhoneLink
import Security

struct KVMRecord: Codable {
    var host, user, password, fingerprint: String
}

/// Entries in the login keychain. Only the program that saved them reads them without asking the user.
/// User name and allowed places are inside the secret, so nobody can widen them from outside.
enum Keychain {
    #if PHONEDIBS_TEST
    static let prefix = "phonedibs-test."
    #else
    static let prefix = "phonedibs."
    #endif

    private static func query(_ name: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: prefix + name, kSecAttrAccount: name]
    }

    static func save(_ entry: Entry) throws { try store(entry.name, JSONEncoder().encode(entry)) }
    static func load(_ name: String) throws -> Entry? { try raw(name).map { try JSONDecoder().decode(Entry.self, from: $0) } }

    /// The slash keeps it out of reach for `fill` and `vault`: it is no valid name there.
    static let kvm = "kvm/main"
    static func saveKVM(_ record: KVMRecord) throws { try store(kvm, JSONEncoder().encode(record)) }
    static func loadKVM() throws -> KVMRecord? { try raw(kvm).map { try JSONDecoder().decode(KVMRecord.self, from: $0) } }

    private static func store(_ name: String, _ secret: Data) throws {
        try? remove(name)
        var item = query(name)
        item[kSecAttrLabel] = "PhoneDibs: \(name)"
        item[kSecValueData] = secret
        try check(SecItemAdd(item as CFDictionary, nil))
    }

    private static func raw(_ name: String) throws -> Data? {
        var item = query(name), found: CFTypeRef?
        item[kSecReturnData] = true
        let status = SecItemCopyMatching(item as CFDictionary, &found)
        if status == errSecItemNotFound { return nil }
        try check(status)
        return found as? Data
    }

    /// Somebody else's entry. macOS itself asks the user whether PhoneDibs may read it.
    static func foreign(_ service: String) throws -> (user: String, password: String) {
        var found: CFTypeRef?
        let item: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecReturnData: true, kSecReturnAttributes: true]
        try check(SecItemCopyMatching(item as CFDictionary, &found))
        guard let values = found as? [CFString: Any], let data = values[kSecValueData] as? Data else { throw PhoneError("this entry has no password") }
        return (values[kSecAttrAccount] as? String ?? "", String(decoding: data, as: UTF8.self))
    }

    static func names() throws -> [String] {
        var found: CFTypeRef?
        let all: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecMatchLimit: kSecMatchLimitAll, kSecReturnAttributes: true]
        let status = SecItemCopyMatching(all as CFDictionary, &found)
        if status == errSecItemNotFound { return [] }
        try check(status)
        return (found as? [[CFString: Any]] ?? []).compactMap { $0[kSecAttrService] as? String }
            .filter { $0.hasPrefix(prefix) }.map { String($0.dropFirst(prefix.count)) }.filter(isName).sorted()
    }

    static func remove(_ name: String) throws {
        let status = SecItemDelete(query(name) as CFDictionary)
        if status != errSecItemNotFound { try check(status) }
    }

    private static func check(_ status: OSStatus) throws {
        if status != errSecSuccess { throw PhoneError("Keychain: \(SecCopyErrorMessageString(status, nil) as String? ?? "error \(status)")") }
    }
}

/// Proof that a person sits at the Mac. An agent cannot answer this dialog.
enum Presence {
    private static let one = NSLock()

    static func confirm(_ reason: String) throws {
        #if PHONEDIBS_TEST
        guard ProcessInfo.processInfo.environment["PHONEDIBS_TEST_PRESENCE"] == "yes" else { throw PhoneError("not confirmed") }
        #else
        guard one.try() else { throw PhoneError("another question is already open") }
        defer { one.unlock() }
        let context = LAContext(), done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var yes = false  // written before the signal, read after it
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { ok, _ in
            yes = ok
            done.signal()
        }
        if done.wait(timeout: .now() + 120) == .timedOut { context.invalidate() }
        guard yes else { throw PhoneError("not confirmed") }
        #endif
    }
}
#endif
